import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../workbench/notifications.dart';

class _PromptOffer {
  _PromptOffer(this.root, this.marker);

  final String root;
  final File marker;
  WorkbenchNotification? notification;
}

/// Each open repository has one first successful remote operation. The user's
/// decision belongs to the profile and survives closing that repository.
class GitAutoFetchPrompt {
  GitAutoFetchPrompt(this._center);

  static const _source = 'git.autoFetch';
  final NotificationCenter _center;
  final _seen = <String>{};
  _PromptOffer? _active;
  WorkbenchNotification? _retired;
  String? _informed;
  bool _disposed = false;

  Future<void> offer(
    String root,
    String settingsPath, {
    required bool enabled,
    required Future<void> Function() enable,
  }) async {
    if (_disposed ||
        !_seen.add(root) ||
        enabled ||
        _active != null ||
        !p.isAbsolute(settingsPath) ||
        settingsPath.contains('\x00')) {
      return;
    }
    final marker =
        File(p.join(p.dirname(settingsPath), 'git-autofetch-informed'));
    if (_informed == marker.path) return;
    final offer = _active = _PromptOffer(root, marker);
    try {
      if (await FileSystemEntity.type(marker.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        return;
      }
      if (_active != offer ||
          _center.items.any((item) => item.sourceId == _source)) {
        return;
      }
      WorkbenchNotificationAction choice(String key, String label) =>
          WorkbenchNotificationAction(
            key: 'git-autofetch-$key',
            label: label,
            // Distinguish an explicit deferral from closing the notification.
            keepOpen: true,
            run: () async {
              if (_active != offer) return;
              _release();
              final remember = key == 'later' ? null : _remember(marker);
              _dismiss(offer.notification);
              try {
                if (key == 'yes' && !_disposed && _seen.contains(root)) {
                  await enable();
                }
              } finally {
                await remember;
              }
            },
          );
      offer.notification = _center.notify(
        severity: WorkbenchNotificationSeverity.info,
        message: '是否允许 Alula Code 定期运行“git fetch”以获取远端更新？',
        source: 'Git',
        sourceId: _source,
        actions: [
          choice('yes', '是'),
          choice('no', '否'),
          choice('later', '稍后询问'),
        ],
      );
      if (_active != offer) {
        _dismiss(offer.notification);
        return;
      }
      _center.addListener(_changed);
      _changed();
    } on FileSystemException {
      // A profile unavailable for reading must not fail the Git operation.
    } finally {
      if (_active == offer && offer.notification == null) _release();
    }
  }

  Future<void> _remember(File marker) async {
    _informed = marker.path;
    try {
      await marker.create(recursive: true, exclusive: true);
    } on FileSystemException {
      // Preserve the session decision if the profile is read-only or another
      // window already recorded a decision. Never overwrite a marker.
    }
  }

  void _changed() {
    final offer = _active;
    if (offer == null || _center.byId(offer.notification!.id) != null) return;
    _release();
    unawaited(_remember(offer.marker));
  }

  void _release() {
    if (_active?.notification != null) _center.removeListener(_changed);
    _active = null;
  }

  void _dismiss(WorkbenchNotification? item) {
    if (item != null) _center.clearNotification(item);
  }

  void retain(Iterable<String> open) {
    _seen.retainAll(open);
    final offer = _active;
    if (offer == null || _seen.contains(offer.root)) return;
    _release();
    // Reconciliation can occur during build. Invalidate actions immediately
    // and notify the center only once that synchronous work has completed.
    final item = offer.notification;
    if (item == null) return;
    _retired = item;
    scheduleMicrotask(() {
      if (_disposed || _retired != item) return;
      _retired = null;
      _dismiss(item);
    });
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _seen.clear();
    final item = _active?.notification;
    _release();
    _dismiss(item);
    _dismiss(_retired);
    _retired = null;
  }
}
