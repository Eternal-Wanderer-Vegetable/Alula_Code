import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../workspace/local_file_uri.dart';
import 'workspace_state.dart';

class LocalHistorySettings {
  LocalHistorySettings(Iterable<Map<String, Object?>> configurations) {
    final settings = <String, Object?>{};
    for (final configuration in configurations) {
      settings.addAll(configuration);
      if (configuration['workbench.localHistory.exclude']
          case final Map rules) {
        for (final MapEntry(:key, :value) in rules.entries) {
          if (key is String && value is bool) _excludes[key] = value;
        }
      }
    }
    enabled = settings['workbench.localHistory.enabled'] != false;
    maxEntries =
        _number(settings['workbench.localHistory.maxFileEntries'], 50, 500);
    maxBytes = _number(
      settings['workbench.localHistory.maxFileSize'],
      256 * 1024,
      maxSnapshotBytes,
      scale: 1024,
    );
    mergeWindow = Duration(
      milliseconds: _number(
        settings['workbench.localHistory.mergeWindow'],
        10000,
        86400000,
        scale: 1000,
      ),
    );
  }

  static const maxSnapshotBytes = 16 * 1024 * 1024;

  late final bool enabled;
  late final int maxEntries;
  late final int maxBytes;
  late final Duration mergeWindow;
  final _excludes = <String, bool>{};

  static int _number(Object? value, int fallback, int max, {int scale = 1}) {
    if (value is! num || !value.isFinite) return fallback;
    return (value * scale).clamp(0, max).floor();
  }

  bool excludes(String resource, String? workspaceRoot) {
    final absolute = _slashPath(p.normalize(resource));
    final relative = workspaceRoot == null
        ? absolute
        : _slashPath(p.relative(resource, from: workspaceRoot));
    for (final MapEntry(key: pattern, value: enabled) in _excludes.entries) {
      if (!enabled || pattern.isEmpty) continue;
      final normalized = _slashPath(pattern);
      final subject = p.posix.isAbsolute(normalized) || p.isAbsolute(pattern)
          ? absolute
          : relative;
      try {
        if (Glob(normalized, context: p.posix, caseSensitive: Platform.isLinux)
            .matches(subject)) {
          return true;
        }
      } on FormatException {
        // An invalid pattern does not disable the remaining rules.
      }
    }
    return false;
  }

  static String _slashPath(String path) =>
      Platform.isWindows ? path.replaceAll('\\', '/') : path;
}

class LocalHistoryEntry {
  const LocalHistoryEntry._(this.id, this.timestamp, this.name, this._snapshot);

  final String id;
  final DateTime timestamp;
  final String? name;
  final String _snapshot;

  factory LocalHistoryEntry._fromJson(Map<String, Object?> json) {
    final id = json['id'] as String;
    final snapshot = json['snapshot'] as String;
    if (!_entryId.hasMatch(id) || !_entryId.hasMatch(snapshot)) {
      throw const FormatException('Invalid local history entry ID');
    }
    return LocalHistoryEntry._(
      id,
      DateTime.fromMillisecondsSinceEpoch(json['time'] as int),
      json['name'] as String?,
      snapshot,
    );
  }

  Map<String, Object?> _toJson() => {
        'id': id,
        'time': timestamp.millisecondsSinceEpoch,
        if (name != null) 'name': name,
        'snapshot': _snapshot,
      };

  static final _entryId = RegExp(r'^[0-9a-f]+-[0-9a-f]+$');
}

/// Stores committed file bytes separately from the bounded per-resource index.
class LocalHistoryStore {
  const LocalHistoryStore(this.directory);

  final String directory;

  static final _random = Random.secure();
  static final _writers = <String, Future<void>>{};
  static int _queuedWrites = 0;
  static int _queuedBytes = 0;

  String _resourceKey(String resource) =>
      localFilePathKey(p.normalize(p.absolute(resource)));

  String get _storageRoot => p.normalize(p.absolute(directory));

  Directory _bucket(String key) =>
      Directory(p.join(_storageRoot, workspaceStateFileKey(key)));

  /// Waits for the queued writes for this profile before disposing it.
  Future<void> flush() async {
    final root = localFilePathKey(_storageRoot);
    await Future.wait([
      for (final writer in _writers.entries)
        if (localFilePathKey(p.dirname(writer.key)) == root) writer.value,
    ]);
  }

  Future<List<LocalHistoryEntry>> entries(String resource) {
    final key = _resourceKey(resource);
    return _readIndex(_bucket(key), key);
  }

  Future<List<int>?> readVersion(String resource, String id) async {
    final key = _resourceKey(resource);
    final bucket = _bucket(key);
    for (final entry in await _readIndex(bucket, key)) {
      if (entry.id == id) {
        return _readBytes(
          File(p.join(bucket.path, '${entry._snapshot}.snapshot')),
          LocalHistorySettings.maxSnapshotBytes,
        );
      }
    }
    return null;
  }

  Future<bool> record(
    String resource,
    LocalHistorySettings settings, {
    String? workspaceRoot,
    String? name,
    DateTime? timestamp,
  }) async {
    if (!settings.enabled) return false;
    if (name == null && settings.excludes(resource, workspaceRoot)) {
      return false;
    }
    final source = File(resource);
    final stat = source.statSync();
    final limit = name == null
        ? settings.maxBytes
        : LocalHistorySettings.maxSnapshotBytes;
    if (stat.type != FileSystemEntityType.file || stat.size > limit) {
      return false;
    }
    final time = timestamp ?? (name == null ? stat.modified : DateTime.now());
    final key = _resourceKey(resource);
    final bucket = _bucket(key);
    if (settings.maxEntries == 0 && !bucket.existsSync()) return false;
    // Take the snapshot during the save callback, before another save can
    // replace the file. Only the bounded byte capture runs on the caller.
    final capture = settings.maxEntries == 0 ? 0 : stat.size;
    if (_queuedWrites >= 64 ||
        _queuedBytes + capture > 2 * LocalHistorySettings.maxSnapshotBytes) {
      throw StateError('Local history write queue is full');
    }
    final bytes = settings.maxEntries == 0 ? null : _capture(source, capture);
    if (bytes == null && settings.maxEntries != 0) return false;
    _queuedWrites++;
    _queuedBytes += capture;

    final pending = Completer<void>();
    final previous = _writers[bucket.path];
    _writers[bucket.path] = pending.future;
    try {
      if (previous != null) await previous;
      await bucket.create(recursive: true);
      final lock = await File(p.join(bucket.path, 'write.lock'))
          .open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.blockingExclusive);
        return await _write(bucket, key, settings, time, name, bytes);
      } finally {
        await lock.close();
      }
    } finally {
      if (identical(_writers[bucket.path], pending.future)) {
        _writers.remove(bucket.path);
      }
      _queuedWrites--;
      _queuedBytes -= capture;
      pending.complete();
    }
  }

  static List<int>? _capture(File source, int size) {
    final handle = source.openSync();
    try {
      final bytes = handle.readSync(size + 1);
      return bytes.length == size ? bytes : null;
    } finally {
      handle.closeSync();
    }
  }

  static Future<List<int>?> _readBytes(File file, int limit) async {
    final handle = file.openSync();
    try {
      final size = await handle.length();
      if (size > limit) return null;
      return await handle.read(size);
    } finally {
      await handle.close();
    }
  }

  Future<bool> _write(
    Directory bucket,
    String key,
    LocalHistorySettings settings,
    DateTime timestamp,
    String? name,
    List<int>? bytes,
  ) async {
    final entries = await _readIndex(bucket, key);
    final index = File(p.join(bucket.path, 'entries.json'));
    final nonce = '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}-'
        '${_random.nextInt(1 << 32).toRadixString(16)}';
    final temporary = File(p.join(bucket.path, '$nonce.tmp'));
    final snapshot = File(p.join(bucket.path, '$nonce.snapshot'));
    try {
      if (bytes != null) {
        final latest = entries.firstOrNull;
        final elapsed =
            latest == null ? null : timestamp.difference(latest.timestamp);
        final merge = latest != null &&
            latest.name == name &&
            elapsed! >= Duration.zero &&
            elapsed <= settings.mergeWindow;
        // The index is the publication point. Existing snapshot bytes remain
        // readable if a write stops before the index is replaced.
        await temporary.writeAsBytes(bytes, flush: true);
        await temporary.rename(snapshot.path);
        if (merge) entries.removeAt(0);
        entries.insert(
            0,
            LocalHistoryEntry._(
                merge ? latest.id : nonce, timestamp, name, nonce));
      }
      if (entries.length > settings.maxEntries) {
        entries.removeRange(settings.maxEntries, entries.length);
      }
      await temporary.writeAsString(
          jsonEncode({
            'resource': key,
            'entries': entries.map((entry) => entry._toJson()).toList(),
          }),
          flush: true);
      await temporary.rename(index.path);
    } on FileSystemException {
      for (final file in [temporary, snapshot]) {
        if (await file.exists()) await _deleteSnapshot(file);
      }
      rethrow;
    }

    final retained = {
      for (final entry in entries) '${entry._snapshot}.snapshot'
    };
    await for (final file in bucket.list(followLinks: false)) {
      final filename = p.basename(file.path);
      if (file is File &&
          (filename.endsWith('.snapshot') || filename.endsWith('.tmp')) &&
          !retained.contains(filename)) {
        await _deleteSnapshot(file);
      }
    }
    return true;
  }

  Future<void> _deleteSnapshot(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // A reader may have the snapshot open. Retry on the next write.
    }
  }

  Future<List<LocalHistoryEntry>> _readIndex(
      Directory bucket, String key) async {
    final index = File(p.join(bucket.path, 'entries.json'));
    if (!await index.exists()) return [];
    final data = jsonDecode(await index.readAsString()) as Map<String, Object?>;
    if (data['resource'] != key) {
      throw const FormatException('Local history resource mismatch');
    }
    return (data['entries'] as List)
        .cast<Map<String, Object?>>()
        .map(LocalHistoryEntry._fromJson)
        .toList();
  }
}
