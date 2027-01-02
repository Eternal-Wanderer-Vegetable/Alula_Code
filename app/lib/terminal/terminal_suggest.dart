import 'dart:async';

import 'package:flutter/foundation.dart';

import 'terminal_view_controller.dart';

part 'terminal_prompt.dart';

enum TerminalCompletionKind {
  file,
  folder,
  method,
  alias,
  argument,
  option,
  optionValue,
  flag,
  symbolicLinkFile,
  symbolicLinkFolder,
  commit,
  branch,
  tag,
  stash,
  remote,
  pullRequest,
  pullRequestDone
}

class TerminalCompletion {
  const TerminalCompletion(this.label, this.kind,
      {this.insertText, this.detail, this.start, this.end, this.priority = 0});
  final String label;
  final TerminalCompletionKind kind;
  final String? insertText, detail;
  final int? start, end;
  final int priority;
}

typedef TerminalSuggestion = ({
  TerminalCompletion item,
  String provider,
  int start,
  int end
});

class TerminalSuggestSettings {
  const TerminalSuggestSettings(
      {this.enabled = true,
      this.commands = false,
      this.arguments = false,
      this.unknown = false,
      this.triggers = false,
      this.providers = const {}});
  final bool enabled, commands, arguments, unknown, triggers;
  final Map<String, bool> providers;
  bool allows(String id) => providers[id] ?? id != 'lsp';
  factory TerminalSuggestSettings.read(Object? Function(String) read,
      {Iterable<String>? providerIds}) {
    Object? get(String key) => read('terminal.integrated.suggest.$key');
    final quick = get('quickSuggestions'), providers = get('providers');
    bool on(String key) =>
        quick == true && key != 'unknown' || quick is Map && quick[key] == 'on';
    return TerminalSuggestSettings(
        enabled: get('enabled') != false,
        commands: on('commands'),
        arguments: on('arguments'),
        unknown: on('unknown'),
        triggers: get('suggestOnTriggerCharacters') == true,
        providers: providers is Map
            ? {
                for (final id
                    in (providerIds ?? providers.keys.whereType<String>())
                        .take(256))
                  if (providers[id] is bool) id: providers[id] as bool
              }
            : const {});
  }
}

/// Only local, non-AI providers are admitted. No raw input, environment,
/// process handle, or shell execution callback is exposed.
class TerminalCompletionProvider {
  const TerminalCompletionProvider(this.id, this.provide,
      {this.shells = const {}, this.triggers = const {}, this.priority = 0});
  final String id;
  final Set<String> shells, triggers;
  final int priority;
  final FutureOr<Iterable<TerminalCompletion>> Function(
      TerminalCompletionRequest) provide;
}

class TerminalCompletionRequest {
  TerminalCompletionRequest._(
      this.prompt, this.explicit, this.fallback, this.trigger);
  final TerminalPrompt prompt;
  final bool explicit, fallback;
  final String? trigger;
  final _stop = Completer<void>();
  Future<void> get cancelled => _stop.future;
  bool get isCancelled => _stop.isCompleted;
  void _cancel() {
    if (!isCancelled) _stop.complete();
  }
}

typedef TerminalSuggestContext = ({
  bool focused,
  bool trusted,
  Object version,
  TerminalSuggestSettings settings
});
typedef _Ranked = ({
  TerminalSuggestion suggestion,
  int score,
  int priority,
  int order,
  bool mainBranch
});

/// One active prompt per session. Results are published incrementally.
class TerminalSuggestions extends ChangeNotifier {
  TerminalSuggestions(this._owner, this._context, this.shell, this.initialCwd,
      Iterable<TerminalCompletionProvider> sources,
      {this.delay = const Duration(milliseconds: 40),
      this.automaticTimeout = const Duration(seconds: 5),
      this.manualTimeout = const Duration(seconds: 30)})
      : providers = List.unmodifiable(sources.take(16)) {
    if (providers.isNotEmpty) _owner.addListener(_frame);
  }
  final TerminalSurface _owner;
  final TerminalSuggestContext Function() _context;
  final List<TerminalCompletionProvider> providers;
  final String shell, initialCwd;
  final Duration delay, automaticTimeout, manualTimeout;
  final _running = <TerminalCompletionRequest>{};
  // Retain slots for providers ignoring cancellation until their Futures
  // finish. A single hung source cannot take the whole isolate's budget.
  static final _outstanding = Expando<int>();
  static int _pending = 0;
  int _generation = 0;
  bool _disposed = false, _typed = false, _busy = false, _scheduled = false;
  Timer? _timer;
  Object? _version;
  TerminalPrompt? _prompt;
  List<TerminalSuggestion> _items = const [];
  bool get busy => _busy;
  List<TerminalSuggestion> get items => _items;
  TerminalPrompt? get prompt => _prompt;

  bool _eligible(TerminalSuggestContext c) =>
      !_disposed &&
      !_owner.closed &&
      c.focused &&
      c.trusted &&
      c.settings.enabled &&
      const {'pwsh', 'bash', 'fish', 'zsh'}.contains(shell) &&
      _owner.screen.integration.commands &&
      !_owner.screen.alternate &&
      _owner.screen.viewport == _owner.screen.base;

  void _publish() {
    if (_scheduled || _disposed || !hasListeners) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (!_disposed) notifyListeners();
    });
  }

  void cancel() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _typed = false;
    _version = null;
    for (final r in _running) {
      r._cancel();
    }
    _running.clear();
    if (_busy || _prompt != null) {
      _busy = false;
      _prompt = null;
      _items = const [];
      _publish();
    }
  }

  void validate() {
    if (_version == null || _disposed) return;
    final c = _context();
    if (!_eligible(c) || c.version != _version) cancel();
  }

  /// The writer supplies only admission class. Wait for the PTY's next
  /// rendered prompt rather than predicting bytes from keyboard events.
  void input(bool typed) {
    cancel();
    if (!typed || _disposed || _owner.closed) return;
    final c = _context();
    if (!_eligible(c) ||
        !(c.settings.commands || c.settings.arguments || c.settings.triggers)) {
      return;
    }
    _typed = true;
    _version = c.version;
  }

  void _frame() {
    validate();
    final typed = _typed;
    cancel();
    if (!typed || _owner.closed || _disposed) return;
    final c = _context(), s = c.settings;
    if (!_eligible(c) || !(s.commands || s.arguments || s.triggers)) return;
    _typed = true;
    _version = c.version;
    _timer = Timer(delay, () {
      _timer = null;
      validate();
      if (!_typed) return;
      _typed = false;
      unawaited(request(explicit: false));
    });
  }

  Future<void> request(
      {bool explicit = true,
      Set<TerminalCompletionKind>? kinds,
      bool directories = false}) async {
    if (_disposed) return;
    cancel();
    final owner = _owner;
    if (providers.isEmpty ||
        owner is! TerminalSelectionSource ||
        owner.closed) {
      return;
    }
    final context = _context();
    if (!_eligible(context)) return;
    final settings = context.settings;
    final enabled = providers
        .where((p) =>
            p.id.isNotEmpty &&
            p.id.length <= 128 &&
            settings.allows(p.id) &&
            (p.shells.isEmpty || p.shells.contains(shell)))
        .toList();
    if (enabled.isEmpty) return;
    final generation = _generation, revision = owner.screen.revision;
    _version = context.version;
    bool current() {
      if (_disposed ||
          owner.closed ||
          generation != _generation ||
          owner.screen.revision != revision) {
        return false;
      }
      final c = _context();
      return _eligible(c) && c.version == _version;
    }

    _busy = true;
    _publish();
    try {
      final data = await (owner as TerminalSelectionSource).selection({
        'commands': true,
        'content': owner.screen.content
      }).timeout(const Duration(milliseconds: 350));
      if (!current() || data == null) return;
      final prompt = TerminalPrompt.read(owner.screen, data, shell, initialCwd);
      if (prompt == null) return;
      final prefix = prompt.prefix;
      final quick = (prompt.command ? settings.commands : settings.arguments) &&
          prefix.isNotEmpty &&
          prefix.trimRight() == prefix;
      String? trigger;
      if (!explicit && !quick) {
        if (!settings.triggers) return;
        if (RegExp(r'\s-$').hasMatch(prefix) ||
            directories && RegExp(r'[\\/]$').hasMatch(prefix)) {
          trigger = prefix.substring(prefix.length - 1);
        } else {
          trigger = enabled
              .expand((p) => p.triggers.take(32))
              .where(
                  (s) => s.isNotEmpty && s.length <= 32 && prefix.endsWith(s))
              .firstOrNull;
          if (trigger == null) return;
        }
      }
      _prompt = prompt;
      final merged = <String, _Ranked>{};
      final allowed = kinds == null ? null : Set.of(kinds);
      await Future.wait([
        for (final (order, p) in enabled.indexed)
          _collect(
              p,
              order,
              TerminalCompletionRequest._(
                  prompt, explicit, explicit || settings.unknown, trigger),
              current,
              allowed,
              merged)
      ]);
    } on Object {
      // Metadata can disappear between enqueue and read. Never block input.
    } finally {
      if (generation == _generation && !_disposed) {
        if (!current()) {
          cancel();
        } else {
          _busy = false;
          _publish();
        }
      }
    }
  }

  Future<void> _collect(
      TerminalCompletionProvider provider,
      int order,
      TerminalCompletionRequest request,
      bool Function() current,
      Set<TerminalCompletionKind>? kinds,
      Map<String, _Ranked> merged) async {
    final count = _outstanding[provider] ?? 0;
    if (!current() || _pending >= 64 || count >= 4) return;
    _outstanding[provider] = count + 1;
    _pending++;
    _running.add(request);
    final timer = Timer(
        request.explicit ? manualTimeout : automaticTimeout, request._cancel);
    try {
      final result = await Future.any<Iterable<TerminalCompletion>>([
        Future.sync(() => provider.provide(request)).whenComplete(() {
          _outstanding[provider] = _outstanding[provider]! - 1;
          _pending--;
        }),
        request.cancelled.then((_) => const <TerminalCompletion>[]),
      ]);
      if (!current() || request.isCancelled) return;
      final source = <String, _Ranked>{};
      final prompt = request.prompt;
      for (final item in result.take(512)) {
        if (kinds != null && !kinds.contains(item.kind)) continue;
        final start = item.start ?? prompt.wordStart,
            end = item.end ?? prompt.wordEnd;
        final insert = item.insertText ?? item.label;
        if (start < 0 ||
            start > prompt.cursor ||
            end < prompt.cursor ||
            end > prompt.value.length ||
            !_boundary(prompt.value, start) ||
            !_boundary(prompt.value, end) ||
            item.label.isEmpty ||
            item.label.length > 512 ||
            insert.isEmpty ||
            insert.length > 1024 ||
            (item.detail?.length ?? 0) > 1024 ||
            _controls.hasMatch(insert) ||
            insert.contains('\n') ||
            _controls.hasMatch(item.label) ||
            item.label.contains('\n')) {
          continue;
        }
        final score = _score(prompt, item, start);
        if (score == null) continue;
        final key = shell == 'pwsh' ? item.label.toLowerCase() : item.label;
        final ranked = (
          suggestion: (
            item: item,
            provider: provider.id,
            start: start,
            end: end
          ),
          priority: provider.priority + item.priority,
          score: score,
          mainBranch: item.kind == TerminalCompletionKind.argument &&
              const {'main', 'master'}.contains(item.label) &&
              RegExp(r'^\s*git\b').hasMatch(prompt.prefix),
          order: order
        );
        final old = source[key] ?? merged[key];
        if (old == null || _compare(ranked, old) < 0) source[key] = ranked;
      }
      if (!current() || request.isCancelled || source.isEmpty) return;
      merged.addAll(source);
      final sorted = merged.values.toList()..sort(_compare);
      _items = List.unmodifiable(sorted.take(256).map((e) => e.suggestion));
      _publish();
    } on Object {
      // Discard only this source, including partial output from lazy iterables.
    } finally {
      timer.cancel();
      _running.remove(request);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (providers.isNotEmpty) _owner.removeListener(_frame);
    cancel();
    super.dispose();
  }
}

int? _score(TerminalPrompt prompt, TerminalCompletion item, int start) {
  final query = prompt.value.substring(start, prompt.cursor).toLowerCase();
  final label = item.label.toLowerCase();
  if (query.isEmpty) return 0;
  if (query.length > label.length) return null;
  if (label == query) return 3;
  if (label.startsWith(query)) return 2;
  var i = 0;
  for (final unit in query.codeUnits) {
    i = label.indexOf(String.fromCharCode(unit), i);
    if (i < 0) return null;
    i++;
  }
  return 1;
}

int _compare(_Ranked a, _Ranked b) {
  final match = b.score.compareTo(a.score);
  if (match != 0) return match;
  final priority = b.priority.compareTo(a.priority);
  if (priority != 0) return priority;
  int rank(TerminalCompletionKind kind) => switch (kind) {
        TerminalCompletionKind.method || TerminalCompletionKind.alias => 0,
        TerminalCompletionKind.argument => 1,
        _ => 2
      };
  final x = a.suggestion.item, y = b.suggestion.item;
  final kind = rank(x.kind).compareTo(rank(y.kind));
  if (kind != 0) return kind;
  if (a.mainBranch != b.mainBranch) return a.mainBranch ? -1 : 1;
  final detail = (y.detail?.isNotEmpty == true ? 1 : 0) -
      (x.detail?.isNotEmpty == true ? 1 : 0);
  if (detail != 0) return detail;
  final label = x.label.toLowerCase().compareTo(y.label.toLowerCase());
  if (label != 0) return label;
  return a.order.compareTo(b.order);
}
