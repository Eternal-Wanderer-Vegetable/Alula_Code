import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'profile_import_progress.dart';

final _idPattern = RegExp(r'^[0-9a-f]{32}$');
final _snippetPath = RegExp(
  r'^snippets/[^<>:"/\\|?*\x00-\x1f]+[.](?:json|code-snippets)$',
  caseSensitive: false,
);
final _devicePath = RegExp(
  r'^snippets/(?:aux|con|nul|prn|com[1-9¹²³]|lpt[1-9¹²³])(?:[ .]|$)',
  caseSensitive: false,
);

typedef _ImportFile = ({String path, bool hadOriginal});
typedef _PreparedFile = ({_ImportFile entry, FileStat original});

bool _isResourcePath(String path) =>
    const {'settings.json', 'keybindings.json', 'tasks.json', 'ui-state.json'}
        .contains(path) ||
    (path.length <= 249 &&
        _snippetPath.hasMatch(path) &&
        !_devicePath.hasMatch(path));

/// The marker is published only after the complete rollback plan and backups
/// are flushed. The caller holds the profile catalog lock for all operations.
class ProfileImportFiles {
  ProfileImportFiles(
    String root, {
    required this.token,
    required this.marker,
    required this.progress,
  }) : _root = Directory(root).absolute;

  final Directory _root;
  final String token;
  final File marker;
  final void Function(ProfileImportProgress) progress;

  Directory? _staging;
  File? _markerDraft;

  Future<void> apply(Map<String, String> contents) async {
    if (contents.isEmpty) return;
    await _root.parent.create(recursive: true);
    final staging = Directory(p.join(_root.parent.path, '.import-$token'));
    if (await FileSystemEntity.type(staging.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw FileSystemException('导入备份目录已存在', staging.path);
    }
    await staging.create();
    _staging = staging;

    final newDirectories = <String>{};
    if (!await _directoryExists(_root)) newDirectories.add('');
    final files = <_PreparedFile>[];
    for (final MapEntry(key: relative, value: text) in contents.entries) {
      final path = p.split(relative).join('/');
      progress((phase: ProfileImportPhase.prepare, resource: path));
      if (!_isResourcePath(path)) {
        throw FileSystemException('导入资源路径无效', path);
      }
      final target = _resource(_root, path);
      if (path.startsWith('snippets/') &&
          !await _directoryExists(target.parent)) {
        newDirectories.add('snippets');
      }
      final type = await _fileType(target);
      final original = await target.stat();
      final hadOriginal = type == FileSystemEntityType.file;
      if (hadOriginal && (original.mode & 0x92) == 0) {
        throw FileSystemException('导入目标为只读文件', target.path);
      }
      final index = files.length;
      await _replacement(staging, index).writeAsString(text, flush: true);
      if (hadOriginal) {
        await target.openRead().pipe(_backup(staging, index).openWrite());
      }
      files.add(
          (entry: (path: path, hadOriginal: hadOriginal), original: original));
    }

    final plan = _ImportPlan(
      token: token,
      profileId: p.basename(_root.path),
      files: files.map((file) => file.entry).toList(),
      newDirectories: newDirectories,
    );
    final markerDraft = File('${marker.path}.tmp-$token');
    _markerDraft = markerDraft;
    await markerDraft.writeAsString(jsonEncode(plan.toJson()), flush: true);
    await markerDraft.rename(marker.path);
    _markerDraft = null;

    for (final directory in newDirectories) {
      await _directory(_root, directory).create();
    }
    for (final (index, item) in files.indexed) {
      final path = item.entry.path;
      progress((phase: ProfileImportPhase.write, resource: path));
      final target = _resource(_root, path);
      final type = await _fileType(target);
      final current = await target.stat();
      if (type != item.original.type ||
          current.size != item.original.size ||
          current.modified != item.original.modified) {
        throw FileSystemException('导入目标已在磁盘上更改', target.path);
      }
      if (type == FileSystemEntityType.file && (current.mode & 0x92) == 0) {
        throw FileSystemException('导入目标为只读文件', target.path);
      }
      await _replacement(staging, index).rename(target.path);
    }
  }

  Future<void> rollback() async {
    if (await marker.exists()) {
      await recover(marker, committed: null);
    } else if (_staging case final staging?) {
      await _discardStaging(staging, _root.parent);
    }
    if (_markerDraft case final draft? when await draft.exists()) {
      await draft.delete();
    }
  }

  Future<void> finish() async {
    try {
      await recover(marker, committed: token);
    } on ProfileImportException catch (error) {
      // The catalog is already committed; leave the marker available for retry.
      stderr.writeln(error);
    }
  }

  static Future<void> recover(File marker, {required String? committed}) async {
    String? resource;
    try {
      if (await _fileType(marker) == FileSystemEntityType.notFound) return;
      final plan = await _ImportPlan.read(marker);
      final profiles = Directory(p.join(marker.parent.path, 'profiles'));
      final staging = Directory(p.join(profiles.path, '.import-${plan.token}'));
      final stageExists = await _directoryExists(staging);
      if (stageExists) await _verifyStaging(staging, profiles);
      if (committed != plan.token) {
        if (!stageExists) {
          throw FileSystemException('导入备份目录缺失', staging.path);
        }
        final root = Directory(p.join(profiles.path, plan.profileId));
        await _directoryExists(root);
        for (var index = plan.files.length - 1; index >= 0; index--) {
          final entry = plan.files[index];
          resource = entry.path;
          if (await _fileType(_replacement(staging, index)) ==
              FileSystemEntityType.file) {
            continue;
          }
          final target = _resource(root, entry.path);
          final type = await _fileType(target);
          if (entry.hadOriginal) {
            final original = _backup(staging, index);
            if (await _fileType(original) != FileSystemEntityType.file) {
              throw FileSystemException('导入原文件备份缺失', original.path);
            }
            if (!await _directoryExists(target.parent)) {
              throw FileSystemException('恢复目标目录缺失', target.parent.path);
            }
            // Keep the backup until every resource has been restored. Recovery
            // can itself be interrupted and safely repeated on the next load.
            final restored =
                await original.copy(p.join(staging.path, 'restore-$index'));
            await restored.rename(target.path);
          } else if (type == FileSystemEntityType.file) {
            await target.delete();
          }
        }
        for (final name in ['snippets', '']) {
          if (!plan.newDirectories.contains(name)) continue;
          final directory = _directory(root, name);
          if (await _directoryExists(directory) &&
              await directory.list().isEmpty) {
            await directory.delete();
          }
        }
      }
      await marker.delete();
      if (stageExists) await _discardStaging(staging, profiles);
    } on Exception catch (error) {
      throw ProfileImportException(
        (phase: ProfileImportPhase.recovery, resource: resource),
        error,
      );
    }
  }

  static File _resource(Directory root, String path) =>
      File(p.joinAll([root.path, ...path.split('/')]));

  static Directory _directory(Directory root, String name) =>
      name.isEmpty ? root : Directory(p.join(root.path, name));

  static File _replacement(Directory staging, int index) =>
      File(p.join(staging.path, 'new-$index'));

  static File _backup(Directory staging, int index) =>
      File(p.join(staging.path, 'old-$index'));

  static Future<bool> _directoryExists(Directory directory) async {
    final type =
        await FileSystemEntity.type(directory.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return false;
    if (type == FileSystemEntityType.directory) return true;
    throw FileSystemException('导入目录无效', directory.path);
  }

  static Future<FileSystemEntityType> _fileType(File file) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.file ||
        type == FileSystemEntityType.notFound) {
      return type;
    }
    throw FileSystemException('导入目标不是普通文件', file.path);
  }

  static Future<void> _verifyStaging(Directory staging, Directory root) async {
    if (!p.isWithin(
      await root.resolveSymbolicLinks(),
      await staging.resolveSymbolicLinks(),
    )) {
      throw FileSystemException('导入备份目录无效', staging.path);
    }
  }

  static Future<void> _discardStaging(Directory staging, Directory root) async {
    if (!await _directoryExists(staging)) return;
    await _verifyStaging(staging, root);
    await staging.delete(recursive: true);
  }
}

class _ImportPlan {
  const _ImportPlan({
    required this.token,
    required this.profileId,
    required this.files,
    required this.newDirectories,
  });

  final String token;
  final String profileId;
  final List<_ImportFile> files;
  final Set<String> newDirectories;

  Map<String, Object?> toJson() => {
        'version': 1,
        'token': token,
        'profile': profileId,
        'files': [
          for (final file in files)
            {'path': file.path, 'hadOriginal': file.hadOriginal},
        ],
        'newDirectories': newDirectories.toList(),
      };

  static Future<_ImportPlan> read(File marker) async {
    // A Windows profile can contain 256 snippet names of 240 UTF-16 units.
    // Keep room for three UTF-8 bytes per unit and the JSON fields.
    const limit = 256 * 1024;
    final handle = await marker.open();
    try {
      final bytes = await handle.read(limit + 1);
      if (bytes.length > limit) throw const FormatException('导入恢复记录超过上限。');
      final value = jsonDecode(utf8.decode(bytes));
      if (value
          case {
            'version': 1,
            'token': final String token,
            'profile': final String profile,
            'files': final List rows,
            'newDirectories': final List dirs,
          }
          when _idPattern.hasMatch(token) &&
              _idPattern.hasMatch(profile) &&
              rows.isNotEmpty &&
              rows.length <= 260 &&
              dirs.every((name) => name == '' || name == 'snippets')) {
        final paths = <String>{};
        final files = <_ImportFile>[];
        for (final row in rows) {
          if (row
              case {
                'path': final String path,
                'hadOriginal': final bool hadOriginal
              } when _isResourcePath(path) && paths.add(path.toLowerCase())) {
            files.add((path: path, hadOriginal: hadOriginal));
          } else {
            throw const FormatException('导入恢复记录包含无效资源。');
          }
        }
        return _ImportPlan(
          token: token,
          profileId: profile,
          files: files,
          newDirectories: dirs.cast<String>().toSet(),
        );
      }
      throw const FormatException('导入恢复记录格式无效。');
    } finally {
      await handle.close();
    }
  }
}
