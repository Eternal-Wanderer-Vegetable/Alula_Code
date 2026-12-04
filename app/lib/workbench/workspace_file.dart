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

  static WorkspaceFile read(String path) {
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
      return parse(absolute, utf8.decode(bytes));
    } finally {
      file.closeSync();
    }
  }

  static WorkspaceFile parse(String path, String source) {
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
      if (folderPath == null || !seen.add(localFilePathKey(folderPath))) {
        continue;
      }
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
