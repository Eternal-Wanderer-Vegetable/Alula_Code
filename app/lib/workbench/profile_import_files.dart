import 'dart:io';

import 'package:path/path.dart' as p;

typedef _ImportFile = ({
  File target,
  File replacement,
  File? backup,
  FileStat original,
});

/// Stages selected resources and keeps originals available until the catalog
/// update succeeds. Callers serialize imports under the profile catalog lock.
class ProfileImportFiles {
  ProfileImportFiles(String root) : _root = Directory(root).absolute;

  final Directory _root;
  Directory? _staging;
  final _published = <_ImportFile>[];
  final _created = <Directory>[];

  Future<void> apply(Map<String, String> contents) async {
    if (contents.isEmpty) return;
    await _root.parent.create(recursive: true);
    await _createDestination(_root);
    final staging = await _root.parent.createTemp('.import-');
    _staging = staging;
    final files = <_ImportFile>[];
    for (final MapEntry(key: relative, value: text) in contents.entries) {
      final path = p.normalize(p.join(_root.path, relative));
      if (!p.isWithin(_root.path, path)) {
        throw FileSystemException('导入资源路径超出档案目录', path);
      }
      final target = File(path);
      if (target.parent.path != _root.path) {
        await _createDestination(target.parent);
      }
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type != FileSystemEntityType.file &&
          type != FileSystemEntityType.notFound) {
        throw FileSystemException('导入目标不是普通文件', path);
      }
      final original = await target.stat();
      if (original.type == FileSystemEntityType.file &&
          (original.mode & 0x92) == 0) {
        throw FileSystemException('导入目标为只读文件', path);
      }
      final replacement = File(p.join(staging.path, 'new-${files.length}'));
      await replacement.writeAsString(text, flush: true);
      final backup = type == FileSystemEntityType.file
          ? await target.copy(p.join(staging.path, 'old-${files.length}'))
          : null;
      files.add((
        target: target,
        replacement: replacement,
        backup: backup,
        original: original,
      ));
    }

    for (final file in files) {
      final current = await file.target.stat();
      if (current.type != file.original.type ||
          current.size != file.original.size ||
          current.modified != file.original.modified) {
        throw FileSystemException('导入目标已在磁盘上更改', file.target.path);
      }
      await file.replacement.rename(file.target.path);
      _published.add(file);
    }
  }

  Future<void> _createDestination(Directory directory) async {
    final type =
        await FileSystemEntity.type(directory.path, followLinks: false);
    if (type == FileSystemEntityType.directory) return;
    if (type != FileSystemEntityType.notFound) {
      throw FileSystemException('导入目标目录无效', directory.path);
    }
    await directory.create();
    _created.add(directory);
  }

  Future<void> rollback() async {
    FileSystemException? failure;
    for (final file in _published.reversed) {
      try {
        final backup = file.backup;
        if (backup == null) {
          await file.target.delete();
        } else {
          await backup.rename(file.target.path);
        }
      } on FileSystemException catch (error) {
        failure ??= error;
      }
    }
    if (failure != null) {
      throw FileSystemException(
        '无法恢复导入目标，原资源备份仍可读取',
        _staging?.path,
        failure.osError,
      );
    }
    for (final directory in _created.reversed) {
      if (await directory.exists() && await directory.list().isEmpty) {
        await directory.delete();
      }
    }
    await _discardStaging();
  }

  Future<void> finish() async {
    try {
      await _discardStaging();
    } on FileSystemException catch (error) {
      stderr.writeln('无法移除已提交的档案导入备份：$error');
    }
  }

  Future<void> _discardStaging() async {
    final staging = _staging;
    if (staging == null) return;
    if (await FileSystemEntity.type(staging.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        !p.isWithin(
          await _root.parent.resolveSymbolicLinks(),
          await staging.resolveSymbolicLinks(),
        )) {
      throw FileSystemException('无法清理档案导入备份', staging.path);
    }
    await staging.delete(recursive: true);
    _staging = null;
  }
}
