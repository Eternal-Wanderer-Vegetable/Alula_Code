import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:path/path.dart' as p;

part 'terminal_shell_history.dart';

const terminalHistorySetting = 'terminal.integrated.shellIntegration.history';
const clearTerminalHistory =
    'workbench.action.terminal.clearPreviousSessionHistory';
const _maximum = 1000;
const _fileBudget = 4 * 1024 * 1024;
const _bucketBudget = 1024 * 1024;

final _control = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]');
bool _valid(String s) =>
    s.isNotEmpty && s.length <= 4096 && !_control.hasMatch(s);

enum TerminalHistorySource { current, previous, native }

class TerminalHistoryEntry {
  const TerminalHistoryEntry(this.value, this.source, {this.file});
  final String value;
  final TerminalHistorySource source;
  final TerminalShellSource? file;
}

typedef _Edits = Map<String, String?>;
typedef _Snapshot = ({Map<String, String> commands, Map<String, String> dirs});
typedef _Change = ({_Edits commands, _Edits dirs, bool clear});

String? _read(String path) {
  final type = FileSystemEntity.typeSync(path, followLinks: false);
  if (type == FileSystemEntityType.notFound) return null;
  if (type != FileSystemEntityType.file) throw const FormatException();
  final file = File(path).openSync();
  try {
    final length = file.lengthSync();
    if (length > _fileBudget) throw const FormatException();
    final bytes = file.readSync(length + 1);
    if (bytes.length != length) throw const FormatException();
    return utf8.decode(bytes);
  } finally {
    file.closeSync();
  }
}

_Snapshot _load(String path) {
  final text = _read(path);
  if (text == null || text.isEmpty) return (commands: {}, dirs: {});
  final data = jsonDecode(text);
  if (data is! Map || data['version'] != 1) throw const FormatException();
  Map<String, String> bucket(String key) {
    final entries = data[key];
    if (entries is! Map || entries.length > _maximum) {
      throw const FormatException();
    }
    final out = <String, String>{};
    for (final entry in entries.entries) {
      if (entry.key is! String ||
          entry.value is! String ||
          !_valid(entry.key) ||
          entry.value.length > 128) {
        throw const FormatException();
      }
      out[entry.key] = entry.value;
    }
    return out;
  }

  return (commands: bucket('commands'), dirs: bucket('dirs'));
}

void _apply(Map<String, String> bucket, _Edits changes, int limit) {
  for (final edit in changes.entries) {
    bucket.remove(edit.key);
    if (edit.value != null) bucket[edit.key] = edit.value!;
  }
  var cost = 0, count = 0;
  for (final key in bucket.keys.toList().reversed) {
    cost += utf8.encode(jsonEncode([key, bucket[key]])).length;
    if (++count > limit || cost > _bucketBudget) bucket.remove(key);
  }
}

// Read and merge under an application-wide lock. Contention, corrupt files
// and inaccessible directories never block the UI or the PTY acknowledgment.
bool _write(String path, int limit, _Change change) {
  final target = File(path);
  target.parent.createSync(recursive: true);
  final lockPath = '$path.lock';
  final type = FileSystemEntity.typeSync(lockPath, followLinks: false);
  if (type != FileSystemEntityType.file &&
      type != FileSystemEntityType.notFound) {
    return false;
  }
  final lock = File(lockPath).openSync(mode: FileMode.append);
  try {
    for (var attempt = 0;; attempt++) {
      try {
        lock.lockSync(FileLock.exclusive);
        break;
      } on FileSystemException {
        if (attempt >= 24) rethrow;
        sleep(const Duration(milliseconds: 10));
      }
    }
    final data = _load(path);
    if (change.clear) data.commands.clear();
    _apply(data.commands, change.commands, limit);
    _apply(data.dirs, change.dirs, limit);
    final tmp = File('$path.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp');
    tmp.createSync(exclusive: true);
    try {
      tmp.writeAsStringSync(
          jsonEncode(
              {'version': 1, 'commands': data.commands, 'dirs': data.dirs}),
          flush: true);
      tmp.renameSync(path);
    } finally {
      if (tmp.existsSync()) tmp.deleteSync();
    }
    return true;
  } finally {
    lock.closeSync();
  }
}

Future<_Snapshot> _snapshot(String path) async {
  try {
    return await Isolate.run(() => _load(path));
  } on Object {
    return (commands: <String, String>{}, dirs: <String, String>{});
  }
}

Future<bool> _save(String path, int limit, _Change change) async {
  try {
    return await Isolate.run(() => _write(path, limit, change));
  } on Object {
    return false;
  }
}

/// Owned by a workbench window. Application history is shared by windows
/// and profiles using the same user-data directory, never by workspace path.
class TerminalHistory {
  TerminalHistory(
      {required this.path,
      required this.setting,
      this.environment,
      bool? windows})
      : windows = windows ?? Platform.isWindows;
  final String path;
  final Object? Function() setting;
  final bool windows;
  final Map<String, String>? environment;
  final _files = <String, Future<List<String>>>{};
  final _commands = <String, String?>{};
  final _dirs = <String, String?>{};
  bool _clear = false;
  Future<void>? _worker;
  bool lastWriteSucceeded = true;
  int get limit {
    final value = setting();
    return value is num && value.isFinite
        ? value.clamp(0, _maximum).floor()
        : 100;
  }

  TerminalHistorySession session(String shell, {String authority = ''}) =>
      TerminalHistorySession._(this, shell, authority);

  void _edit(String value, String? tag, bool directory) {
    final edits = directory ? _dirs : _commands;
    edits.remove(value);
    edits[value] = tag;
    if (edits.length > _maximum) edits.remove(edits.keys.first);
    _worker ??= Future.microtask(_drain);
  }

  Future<void> _drain() async {
    try {
      while (_clear || _commands.isNotEmpty || _dirs.isNotEmpty) {
        final change = (
          commands: Map<String, String?>.of(_commands),
          dirs: Map<String, String?>.of(_dirs),
          clear: _clear
        );
        _clear = false;
        _commands.clear();
        _dirs.clear();
        final max = limit;
        if (max == 0) {
          if (!change.clear) continue;
          change.dirs.clear();
        }
        lastWriteSucceeded =
            await _save(path, max == 0 ? _maximum : max, change);
      }
    } finally {
      _worker = null;
    }
  }

  Future<void> flush() async {
    await _worker;
  }

  Future<void> remove(String value, {bool directory = false}) {
    _edit(value, null, directory);
    return flush();
  }

  // Workspace pins share the same bounded, locked writer. Only opaque item
  // identifiers are stored. Pins cannot resurrect deleted or hidden entries.
  Future<List<String>> recentPins(String scope) async {
    if (!RegExp(r'^[a-f0-9]{16}$').hasMatch(scope)) return const [];
    final data = await _snapshot('$path.pins/$scope.json');
    return data.commands.keys.toList(growable: false);
  }

  Future<bool> setRecentPin(String scope, String id, bool pinned) {
    if (!RegExp(r'^[a-f0-9]{16}$').hasMatch(scope) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(id)) {
      return Future.value(false);
    }
    return _save('$path.pins/$scope.json', 64, (
      commands: <String, String?>{id: pinned ? '' : null},
      dirs: <String, String?>{},
      clear: false
    ));
  }

  Future<void> clearPrevious() {
    _clear = true;
    _commands.clear();
    _files.clear();
    _worker ??= Future.microtask(_drain);
    return flush();
  }
}

class TerminalHistorySession {
  TerminalHistorySession._(this._owner, this.shell, this.authority);
  final TerminalHistory _owner;
  final String shell;
  final String authority;
  final _commands = <String, int>{};
  final _dirs = <String, int>{};
  int _geometry = 0;

  // ConPTY can repaint the screen after a resize without replaying the
  // original OSC markers. Keep the text but retire those output ranges.
  void invalidateRanges() => _geometry++;
  bool canPreview(String command) => _commands[command] == _geometry;

  bool get enabled => _owner.limit > 0;

  void record(List events) {
    final max = _owner.limit;
    if (max == 0 || shell.length > 128 || authority.length > 128) return;
    for (final event in events) {
      if (event is! Map) continue;
      final directory = event['cwd'] != null;
      final raw = event[directory ? 'cwd' : 'command'];
      if (raw is! String) continue;
      final value = directory ? raw : raw.trim();
      if (!_valid(value) ||
          value.trim().isEmpty ||
          (directory && (value.contains('\r') || value.contains('\n')))) {
        continue;
      }
      final current = directory ? _dirs : _commands;
      current.remove(value);
      current[value] = _geometry;
      while (current.length > _maximum) {
        current.remove(current.keys.first);
      }
      _owner._edit(value, directory ? authority : shell, directory);
    }
  }

  Future<List<TerminalHistoryEntry>> entries(
      {bool directories = false,
      bool native = true,
      bool refreshNative = false,
      String? executing}) async {
    final max = _owner.limit;
    if (max == 0) return const [];
    await _owner.flush();
    final stored = await _snapshot(_owner.path);
    final entries = <TerminalHistoryEntry>[];
    final seen = <String>{};
    String key(String value) => directories && _owner.windows
        ? p.windows.normalize(value).toLowerCase()
        : value;
    if (!directories && executing != null) seen.add(key(executing.trim()));
    void add(String value, TerminalHistorySource source,
        {TerminalShellSource? file}) {
      if (seen.add(key(value))) {
        entries.add(TerminalHistoryEntry(value, source, file: file));
      }
    }

    for (final value
        in (directories ? _dirs : _commands).keys.toList().reversed) {
      add(value, TerminalHistorySource.current);
    }
    final bucket = directories ? stored.dirs : stored.commands;
    for (final value in bucket.keys.toList().reversed.take(max)) {
      if (bucket[value] == (directories ? authority : shell)) {
        add(value, TerminalHistorySource.previous);
      }
    }
    if (native && !directories && authority.isEmpty) {
      final source = terminalShellSource(shell,
          windows: _owner.windows,
          environment: _owner.environment ?? Platform.environment);
      if (source != null) {
        if (refreshNative) _owner._files.remove(shell);
        final values = await _owner._files
            .putIfAbsent(shell, () => _readShell(source, shell));
        for (final value in values) {
          add(value, TerminalHistorySource.native, file: source);
        }
      }
    }
    return enabled ? entries : const [];
  }
}
