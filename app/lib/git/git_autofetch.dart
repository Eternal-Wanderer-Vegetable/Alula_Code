import 'dart:async';

enum GitAutoFetchOutcome {
  success,
  failed,
  authenticationFailed,
  cancelled,
  noRemote
}

class _FetchSchedule {
  _FetchSchedule(this.all, this.period);

  bool all;
  Duration period;
  Timer? timer;
  bool authenticationFailed = false;
}

class _AutoFetchJob {
  final done = Completer<void>();
  bool cancelled = false;
  bool resumeImmediately = false;
}

/// One owner per workbench. A root keeps at most one timer or running job.
/// A due but unfocused or busy root waits for an event, without polling.
class GitAutoFetchScheduler {
  GitAutoFetchScheduler({
    required this.fetch,
    required this.cancel,
    required this.busy,
  });

  final Future<GitAutoFetchOutcome> Function(
      String root, bool all, bool Function() current) fetch;
  final void Function(String root) cancel;
  final bool Function(String root) busy;
  final _enabled = <String, _FetchSchedule>{};
  // Keep ownership until completion, even if a checkout closes and reopens.
  final _active = <String, _AutoFetchJob>{};
  bool _disposed = false;
  bool _focused = true;
  bool _metered = false;
  bool _queued = false;

  static Duration _period(Object? seconds) {
    if (seconds is! num ||
        !seconds.isFinite ||
        seconds <= 0 ||
        seconds > 0x7fffffff / 1000) {
      return const Duration(seconds: 180);
    }
    final ms = (seconds * 1000).floor();
    return Duration(milliseconds: ms < 1 ? 1 : ms);
  }

  void configure(String root,
      {required Object? mode, required Object? period}) {
    if (_disposed) return;
    if (mode != true && mode != 'all') {
      _disable(root);
      return;
    }
    final all = mode == 'all';
    final delay = _period(period);
    final schedule =
        _enabled.putIfAbsent(root, () => _FetchSchedule(all, delay));
    if (schedule.all != all) {
      schedule.all = all;
      schedule.authenticationFailed = false;
    }
    // The timeout already in progress keeps its original deadline.
    schedule.period = delay;
    idle();
  }

  void retain(Iterable<String> roots) {
    final keep = roots.toSet();
    for (final root in _enabled.keys.toList()) {
      if (!keep.contains(root)) _disable(root);
    }
  }

  void _disable(String root) {
    _enabled.remove(root)?.timer?.cancel();
    _cancel(root);
  }

  void setFocused(bool value) {
    if (_focused == value) return;
    _focused = value;
    if (value) idle();
  }

  void setMetered(bool value) {
    if (_disposed || _metered == value) return;
    _metered = value;
    if (!value) {
      idle();
      return;
    }
    for (final schedule in _enabled.values) {
      schedule.timer?.cancel();
      schedule.timer = null;
    }
    for (final root in _active.keys.toList()) {
      _active[root]!.resumeImmediately = true;
      _cancel(root);
    }
  }

  bool running(String root) => _active.containsKey(root);

  void _cancel(String root) {
    final job = _active[root];
    if (job == null || job.cancelled) return;
    job.cancelled = true;
    cancel(root);
  }

  /// The caller marks the root busy before preempting and calls [idle] on
  /// release. A cancelled job still owns its command until it has exited.
  Future<void> interrupt(String root) {
    final job = _active[root];
    if (job == null) return Future.value();
    _cancel(root);
    return job.done.future;
  }

  void idle() {
    if (_disposed || _metered || !_focused || _queued || _enabled.isEmpty) {
      return;
    }
    _queued = true;
    scheduleMicrotask(() {
      _queued = false;
      for (final root in _enabled.keys.toList()) {
        // Leave Git command slots for foreground work and status reads.
        if (_disposed || _metered || !_focused || _active.length >= 2) break;
        final schedule = _enabled[root];
        if (schedule == null ||
            schedule.timer != null ||
            schedule.authenticationFailed ||
            running(root) ||
            busy(root)) {
          continue;
        }
        // A short period must not let the first two roots monopolize slots.
        _enabled.remove(root);
        _enabled[root] = schedule;
        unawaited(_run(root, schedule));
      }
    });
  }

  Future<void> _run(String root, _FetchSchedule schedule) async {
    final job = _active[root] = _AutoFetchJob();
    bool current() =>
        !_disposed &&
        !_metered &&
        !job.cancelled &&
        _active[root] == job &&
        _enabled[root] == schedule;
    GitAutoFetchOutcome result;
    try {
      result = await fetch(root, schedule.all, current);
    } catch (_) {
      // A failed transport must never turn into a tight retry loop.
      result = GitAutoFetchOutcome.failed;
    }
    if (!_disposed &&
        !_metered &&
        _enabled[root] == schedule &&
        !job.resumeImmediately) {
      if (current() && result == GitAutoFetchOutcome.authenticationFailed) {
        schedule.authenticationFailed = true;
      } else {
        schedule.timer = Timer(schedule.period, () {
          schedule.timer = null;
          idle();
        });
      }
    }
    _active.remove(root);
    job.done.complete();
    idle();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    retain(const []);
  }
}
