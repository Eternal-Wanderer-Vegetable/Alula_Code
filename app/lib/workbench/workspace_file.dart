import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../workspace/local_file_uri.dart';
import 'jsonc.dart';
import 'workspace_state.dart';

const _workspaceExtension = '.code-workspace';
const workspaceFileSchema = 'vscode://schemas/workspaceConfig';
const _maxWorkspaceFileBytes = 4 * 1024 * 1024;

bool isWorkspaceFilePath(String path) =>
    p.extension(path).toLowerCase() == _workspaceExtension;

/// The local workspace definition. Settings, tasks and launch are read as data
/// for their respective services.
class WorkspaceFile {
  const WorkspaceFile._({
    required this.path,
    required this.roots,
    required this.schema,
    required this.settings,
    required this.tasks,
    required this.launch,
  });

  final String path;
  final WorkspaceRoots roots;
  final String schema;
  final Map<String, Object?> settings;
  final Map<String, Object?> tasks;
  final Map<String, Object?> launch;

  String get label => p.basenameWithoutExtension(path);

  static WorkspaceFile read(String path) => parse(path, _readSource(path));

  static String _readSource(String path) {
    final absolute = p.normalize(p.absolute(path));
    if (!isWorkspaceFilePath(absolute)) {
      throw const FormatException('请选择 .code-workspace 文件');
    }
    final file = File(absolute).openSync();
    try {
      final bytes = file.readSync(_maxWorkspaceFileBytes + 1);
      if (bytes.length > _maxWorkspaceFileBytes) {
        throw const FormatException('工作区文件超过 4 MiB');
      }
      final text = utf8.decode(bytes);
      final bom = bytes.length >= 3 &&
          bytes[0] == 0xef &&
          bytes[1] == 0xbb &&
          bytes[2] == 0xbf;
      return bom ? '\uFEFF$text' : text;
    } finally {
      file.closeSync();
    }
  }

  static WorkspaceFile parse(String path, String source) =>
      _parse(path, source);

  static WorkspaceFile _parse(
    String path,
    String source, {
    Map<String, Map<String, Object?>>? storedFolders,
  }) {
    final absolute = p.normalize(p.absolute(path));
    final text =
        source.startsWith('\uFEFF') ? ' ${source.substring(1)}' : source;
    final Object? decoded;
    try {
      decoded = decodeJsonc(text);
    } on FormatException catch (error) {
      final offset = error.offset ?? 0;
      final lines = text.substring(0, offset).split(RegExp(r'\r\n|\n|\r'));
      throw FormatException(
        '第 ${lines.length} 行，第 ${lines.last.length + 1} 列：${error.message}',
      );
    }
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('工作区配置必须是对象');
    }
    final config = decoded;
    final folders = config['folders'];
    if (folders is! List<Object?>) {
      throw const FormatException('folders 必须是数组');
    }
    final paths = <String>[];
    final names = <String, String>{};
    final seen = <String>{};
    for (final (index, folder) in folders.indexed) {
      final field = 'folders[$index]';
      if (folder is! Map<String, Object?>) {
        throw FormatException('$field 必须是对象');
      }
      final name = folder['name'];
      if (folder.containsKey('name') && name is! String) {
        throw FormatException('$field.name 必须是字符串');
      }
      final folderPath = _resolveFolder(folder, p.dirname(absolute), field);
      if (folderPath == null) continue;
      final key = localFilePathKey(folderPath);
      if (!seen.add(key)) continue;
      storedFolders?[key] = folder;
      paths.add(folderPath);
      if (name is String && name.isNotEmpty) names[folderPath] = name;
    }
    final schema = config[r'$schema'];
    if (config.containsKey(r'$schema') &&
        (schema is! String || schema.trim().isEmpty)) {
      throw const FormatException(r'$schema 必须是非空字符串');
    }

    Map<String, Object?> section(String key) {
      if (!config.containsKey(key)) return const {};
      final value = config[key];
      if (value is! Map<String, Object?>) {
        throw FormatException('$key 必须是对象');
      }
      return Map.unmodifiable(value);
    }

    return WorkspaceFile._(
      path: absolute,
      roots: WorkspaceRoots.untitled(paths, names: names, preserveNames: true),
      schema: schema as String? ?? workspaceFileSchema,
      settings: section('settings'),
      tasks: section('tasks'),
      launch: section('launch'),
    );
  }

  /// Prepare and validate the destination before committing any disk changes.
  /// Use live root order and labels while retaining the rest of the source JSONC.
  static (WorkspaceFile, String) prepareSaveAs(
    String path,
    WorkspaceRoots roots, {
    String? sourcePath,
  }) {
    final target = p.normalize(p.absolute(path));
    if (!isWorkspaceFilePath(target)) {
      throw const FormatException('请选择 .code-workspace 文件');
    }
    final targetBase = p.dirname(target);
    final storedFolders = <String, Map<String, Object?>>{};
    final String? source;
    if (sourcePath == null) {
      source = null;
    } else {
      source = _readSource(sourcePath);
      _parse(sourcePath, source, storedFolders: storedFolders);
    }
    final folders = <Map<String, Object?>>[];
    for (final root in roots.paths) {
      final absolute = p.normalize(p.absolute(root));
      final record = {...?storedFolders[localFilePathKey(absolute)]};
      final oldPath = record['path'];
      final forceAbsolute = record.containsKey('uri') ||
          (oldPath is String && p.isAbsolute(oldPath));
      var relocated =
          forceAbsolute ? absolute : p.relative(absolute, from: targetBase);
      if (Platform.isWindows && !relocated.startsWith(r'\\')) {
        relocated = relocated.replaceAll('\\', '/');
      }
      record
        ..remove('uri')
        ..['path'] = relocated;
      if (roots.customNames[root] case final name?) {
        record['name'] = name;
      } else {
        record.remove('name');
      }
      folders.add(record);
    }
    const encoder = JsonEncoder.withIndent('  ');
    final content = source == null
        ? '${encoder.convert({'folders': folders})}\n'
        : _replaceFolders(source, encoder.convert(folders));
    if (utf8.encode(content).length > _maxWorkspaceFileBytes) {
      throw const FormatException('工作区文件超过 4 MiB');
    }
    return (parse(target, content), content);
  }

  static String _replaceFolders(String source, String folders) {
    // The validated tree guarantees a top-level array. Ignore strings and
    // nested fields, and replace the last occurrence if the key was repeated.
    final masked = maskJsonc(source);
    final syntax = RegExp(r'["\[\]{}]');
    final stringSyntax = RegExp(r'["\\]');
    final nonWhitespace = RegExp(r'\S');
    var offset = 0;
    var depth = 0;
    int? start;
    int? end;
    while (true) {
      final index = masked.indexOf(syntax, offset);
      if (index < 0) break;
      offset = index + 1;
      switch (masked[index]) {
        case '"':
          while (true) {
            final special = masked.indexOf(stringSyntax, offset);
            offset = special + 1;
            if (masked[special] == '"') break;
            offset++;
          }
          if (depth != 1) continue;
          final colon = masked.indexOf(nonWhitespace, offset);
          if (colon >= 0 &&
              masked[colon] == ':' &&
              jsonDecode(masked.substring(index, offset)) == 'folders') {
            final array = masked.indexOf(nonWhitespace, colon + 1);
            if (masked[array] == '[') start = array;
          }
        case '[':
        case '{':
          depth++;
        case ']':
        case '}':
          depth--;
          if (depth == 1 &&
              masked[index] == ']' &&
              start != null &&
              (end ?? 0) < start) {
            end = offset;
          }
      }
    }
    final newLine = source.contains('\r\n') ? '\r\n' : '\n';
    return source.replaceRange(
        start!, end!, folders.replaceAll('\n', '$newLine  '));
  }

  static String? _resolveFolder(
    Map<String, Object?> folder,
    String base,
    String field,
  ) {
    final hasPath = folder.containsKey('path');
    if (hasPath == folder.containsKey('uri')) {
      throw FormatException('$field 必须指定 path 或 uri');
    }
    if (hasPath) {
      final path = folder['path'];
      if (path is! String || path.contains('\u0000')) {
        throw FormatException('$field.path 必须是有效的路径字符串');
      }
      if (path.isEmpty) return null;
      return p.normalize(p.join(base, path));
    }
    final uri = folder['uri'];
    if (uri is! String) throw FormatException('$field.uri 必须是字符串');
    try {
      return p.normalize(localPathFromFileUri(uri));
    } on FormatException {
      throw FormatException('$field.uri 必须是本地文件 URI');
    }
  }
}
