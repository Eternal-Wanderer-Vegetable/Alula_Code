import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../workspace/local_file_uri.dart';
import 'workspace_state.dart';

final _absoluteWindowsPath =
    RegExp(r'^(?:[a-z]:\\|\\\\[^\\]+\\[^\\]+(?:\\|$))');
final _uriDecoration = RegExp(r'[?#]');

String _trustPathKey(String path) {
  if (!path.contains('\u0000')) {
    if (Platform.isWindows) {
      // The URI round trip retains the UNC authority and accepts the extended
      // Windows spellings supported by localFileUri.
      final String key;
      try {
        key = localPathFromFileUri(localFileUri(path.replaceAll('/', r'\')))
            .toLowerCase();
      } on ArgumentError {
        throw FormatException('Expected an absolute local resource path', path);
      }
      if (_absoluteWindowsPath.hasMatch(key)) return key;
    } else if (path.startsWith('/')) {
      final key = p.posix.normalize(path);
      // The fixed desktop provider ignores path case on macOS.
      return Platform.isMacOS ? key.toLowerCase() : key;
    }
  }
  throw FormatException('Expected an absolute local resource path', path);
}

/// A snapshot of application-level grants. Evaluate it against the current
/// root set so adding, removing or reordering roots never rewrites a grant.
class WorkspaceTrustSnapshot {
  WorkspaceTrustSnapshot._(this._trustedByPath);

  final Map<String, String> _trustedByPath;

  Iterable<String> get trustedUris => _trustedByPath.values;

  /// The most specific applicable grant, or null for an untrusted resource.
  String? sourceForUri(String uri) {
    final decoration = uri.indexOf(_uriDecoration);
    final resource = decoration < 0 ? uri : uri.substring(0, decoration);
    try {
      return _sourceForPath(localPathFromFileUri(resource));
    } on FormatException {
      return null;
    }
  }

  /// A saved workspace includes its manifest as well as its live folders.
  /// Empty untitled windows follow the fixed reference's trusted default.
  bool isWorkspaceTrusted(WorkspaceRoots roots, {String? workspaceFilePath}) =>
      roots.paths.every((path) => _sourceForPath(path) != null) &&
      (workspaceFilePath == null || _sourceForPath(workspaceFilePath) != null);

  /// A directly trusted folder can lose trust only if no parent grants it.
  bool canRevokeFolder(String path) {
    final key = _trustPathKey(path);
    if (!_trustedByPath.containsKey(key)) return false;
    final parent = p.dirname(key);
    return parent == key || _sourceForPath(parent) == null;
  }

  String? _sourceForPath(String path) {
    final String key;
    try {
      key = _trustPathKey(path);
    } on FormatException {
      return null;
    }
    String? source;
    var longest = -1;
    for (final entry in _trustedByPath.entries) {
      final candidate = entry.key;
      if (candidate.length <= longest) continue;
      final prefix = candidate.endsWith(p.separator)
          ? candidate
          : '$candidate${p.separator}';
      if (key == candidate || key.startsWith(prefix)) {
        source = entry.value;
        longest = candidate.length;
      }
    }
    return source;
  }
}

/// Stores user-granted local resource identities in application data shared
/// by workspaces. Writes require an explicit grant or revocation.
class WorkspaceTrustStore {
  WorkspaceTrustStore({String? applicationDataDirectory})
      : _file = File(p.join(
          applicationDataDirectory ?? _defaultApplicationDataDirectory(),
          'workspace-trust.json',
        )).absolute;

  static const _version = 1;
  static const _maxBytes = 1024 * 1024;
  static const _maxGrants = 4096;
  static final _pendingWrites = <String, Future<void>>{};
  final File _file;

  static String _defaultApplicationDataDirectory() {
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home == null || !p.isAbsolute(home)) {
      throw StateError('Cannot locate the Alula application data directory');
    }
    return p.join(home, '.alula');
  }

  /// Reload the committed grants. An unreadable or invalid store grants no
  /// trust. Old or temporary bytes are never used to recover a revoked grant.
  Future<WorkspaceTrustSnapshot> load() async {
    try {
      if (!_file.existsSync()) return WorkspaceTrustSnapshot._(const {});
      return WorkspaceTrustSnapshot._(await _readGrants());
    } on FileSystemException {
      return WorkspaceTrustSnapshot._(const {});
    } on FormatException {
      return WorkspaceTrustSnapshot._(const {});
    }
  }

  /// Grant or revoke an exact local identity. Revoking an inherited folder
  /// requires removing its source. An explicit nested grant can outlive it.
  Future<void> setTrust(String absolutePath, {required bool trusted}) =>
      setTrustForPaths([absolutePath], trusted: trusted);

  /// Change all workspace resource grants in a single persisted transaction.
  Future<void> setTrustForPaths(
    Iterable<String> absolutePaths, {
    required bool trusted,
  }) async {
    final keys = absolutePaths.map(_trustPathKey).toSet();
    if (keys.isEmpty) return;
    final storeKey = _trustPathKey(_file.path);
    final previous = _pendingWrites[storeKey];
    final done = Completer<void>();
    _pendingWrites[storeKey] = done.future;
    try {
      await previous;
      await _saveGrants(keys, trusted);
    } finally {
      done.complete();
      if (identical(_pendingWrites[storeKey], done.future)) {
        _pendingWrites.remove(storeKey);
      }
    }
  }

  Future<Map<String, String>> _readGrants() async {
    if (!await _file.exists()) return {};
    final handle = await _file.open();
    final List<int> bytes;
    try {
      bytes = await handle.read(_maxBytes + 1);
    } finally {
      await handle.close();
    }
    if (bytes.length > _maxBytes) {
      throw const FormatException(
          'Workspace trust store exceeds its size limit');
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, Object?> ||
        data['version'] != _version ||
        data['trustedUris'] is! List ||
        (data['trustedUris'] as List).length > _maxGrants) {
      throw const FormatException('Invalid workspace trust store');
    }
    final grants = <String, String>{};
    for (final uri in data['trustedUris'] as List) {
      if (uri is! String) {
        throw const FormatException('Invalid workspace trust grant');
      }
      final path = _trustPathKey(localPathFromFileUri(uri));
      grants[path] = localFileUri(path);
    }
    return grants;
  }

  Future<void> _saveGrants(Set<String> keys, bool trusted) async {
    await _file.parent.create(recursive: true);
    final lock = await File('${_file.path}.lock').open(mode: FileMode.append);
    try {
      // Read inside the lock so independent desktop processes can both update
      // the grant list without overwriting each other's changes.
      await lock.lock(FileLock.blockingExclusive);
      final grants = await _readGrants();
      var changed = false;
      for (final key in keys) {
        if (trusted == grants.containsKey(key)) continue;
        if (trusted) {
          grants[key] = localFileUri(key);
        } else {
          grants.remove(key);
        }
        changed = true;
      }
      if (!changed) return;
      final bytes = utf8.encode(jsonEncode({
        'version': _version,
        'trustedUris': grants.values.toList(),
      }));
      if (grants.length > _maxGrants || bytes.length > _maxBytes) {
        throw const FileSystemException(
            'Workspace trust store capacity exceeded');
      }
      final temporary = File('${_file.path}.tmp');
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(_file.path);
    } finally {
      await lock.close();
    }
  }
}
