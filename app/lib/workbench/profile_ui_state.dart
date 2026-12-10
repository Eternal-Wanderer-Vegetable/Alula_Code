import 'dart:convert';
import 'dart:io';

/// The pinned PROFILE/USER layout keys represented in Alula. Fields grouped
/// under a key are stored together because they describe the same view layout.
const _layoutFields = <String, List<String>>{
  'workbench.panel.alignment': ['panelAlignment'],
  'workbench.activity.showAccounts': ['activityBarAccountsVisible'],
  'workbench.activity.pinnedViewlets2': [
    'activityBarOrder',
    'activityBarPinned',
  ],
  'views.customizations': [
    'sidebarViewLocations',
    'panelViewPlacements',
    'sidebarViewPlacements',
    'activityBarBadgesDisabled',
    'problemsBadgeHidden',
  ],
};

final profileUiLayoutFields = Set<String>.unmodifiable(
  _layoutFields.values.expand((fields) => fields),
);

Map<String, Object?> captureProfileUiState(Map<String, Object?> layout) {
  final storage = <String, Object?>{};
  for (final MapEntry(:key, value: fields) in _layoutFields.entries) {
    if (fields.length == 1) {
      final value = layout[fields.single];
      if (value != null) storage[key] = value;
    } else {
      final values = {
        for (final field in fields)
          if (layout[field] case final value?) field: value,
      };
      if (values.isNotEmpty) storage[key] = values;
    }
  }
  return storage;
}

Map<String, Object?> applyProfileUiState(
  Map<String, Object?> layout,
  Map<String, Object?> storage,
) {
  final result = Map<String, Object?>.of(layout)
    ..removeWhere((key, _) => profileUiLayoutFields.contains(key));
  for (final MapEntry(:key, value: fields) in _layoutFields.entries) {
    final value = storage[key];
    if (value == null) continue;
    if (fields.length == 1) {
      result[fields.single] = value;
    } else if (value is Map<String, Object?>) {
      for (final field in fields) {
        if (value.containsKey(field)) result[field] = value[field];
      }
    }
  }
  return result;
}

Map<String, Object?> profileUiStateEdits(
  Map<String, Object?> before,
  Map<String, Object?> after,
) =>
    {
      for (final key in _layoutFields.keys)
        if (jsonEncode(before[key]) != jsonEncode(after[key])) key: after[key],
    };

/// Uses a separate small file for the profile's portable UI state. Patches
/// preserve edits to other keys made by another window.
class ProfileUiStateFile {
  ProfileUiStateFile(String path) : _file = File(path).absolute;

  static const _maxBytes = 64 * 1024;
  static final _pending = <String, Future<void>>{};
  final File _file;

  Map<String, Object?>? read() {
    if (!_file.existsSync()) return null;
    final handle = _file.openSync();
    try {
      final bytes = handle.readSync(_maxBytes + 1);
      if (bytes.length > _maxBytes) {
        throw const FormatException('配置档案界面状态文件过大');
      }
      final data = jsonDecode(utf8.decode(bytes));
      if (data
          case {'version': 1, 'storage': final Map<String, Object?> storage}) {
        return {
          for (final key in _layoutFields.keys)
            if (storage[key] case final value?) key: value,
        };
      }
      throw const FormatException('无效的配置档案界面状态文件');
    } finally {
      handle.closeSync();
    }
  }

  Future<void> write(
    Map<String, Object?> changes, {
    bool onlyIfMissing = false,
  }) async {
    if (changes.isEmpty) return;
    final path = _file.path;
    final previous = _pending[path] ?? Future<void>.value();
    final next = previous.then(
      (_) => _writeUnderLock(changes, onlyIfMissing: onlyIfMissing),
      onError: (Object _) =>
          _writeUnderLock(changes, onlyIfMissing: onlyIfMissing),
    );
    _pending[path] = next;
    try {
      await next;
    } finally {
      if (identical(_pending[path], next)) _pending.remove(path);
    }
  }

  Future<void> _writeUnderLock(
    Map<String, Object?> changes, {
    required bool onlyIfMissing,
  }) async {
    await _file.parent.create(recursive: true);
    final lock = await File('${_file.path}.lock').open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.blockingExclusive);
      final current = read();
      if (current != null && onlyIfMissing) return;
      final storage = current ?? <String, Object?>{};
      for (final key in _layoutFields.keys.where(changes.containsKey)) {
        if (changes[key] case final value?) {
          storage[key] = value;
        } else {
          storage.remove(key);
        }
      }
      final bytes = utf8.encode(jsonEncode({'version': 1, 'storage': storage}));
      if (bytes.length > _maxBytes) {
        throw const FormatException('配置档案界面状态文件过大');
      }

      final pending = File('${_file.path}.tmp');
      await pending.writeAsBytes(bytes, flush: true);
      for (var attempt = 0;; attempt++) {
        try {
          await pending.rename(_file.path);
          break;
        } on FileSystemException catch (error) {
          if (!Platform.isWindows ||
              !const {5, 32, 33}.contains(error.osError?.errorCode) ||
              attempt == 4) {
            rethrow;
          }
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
    } finally {
      await lock.close();
    }
  }
}
