import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'git_cli.dart';

/// An explicit Git rename. Explorer moves do not go through this plan.
final class GitMovePlan {
  GitMovePlan._(this._git, this.from, this.to, this._entry, this._receipt);

  final GitCli _git;
  final String from, to;
  final String _entry, _receipt;
  bool _started = false;
  bool _moved = false;

  /// After a successful mv, editors must follow the new path even when a
  /// subsequent status read fails. Never replay a successful move.
  bool get moved => _moved;

  static Future<GitMovePlan> prepare(GitCli git, String from, String to) async {
    final source = _relative(from);
    final target = _relative(to.trim());
    if (source == target) throw GitError('目标路径与源文件相同。');
    await _checkDisk(git.root, source, target);
    final top = await git.worktreeRoot(reportUnsafe: true);
    if (top == null || !p.equals(top, git.root)) {
      throw GitError('请在源文件所在的 Git 仓库内重命名。');
    }
    final entry = await git.moveEntry(source, target);
    // The native receipt pins the worktree bytes, index and branch. Git mv
    // carries the staged blob across without adding later worktree edits.
    final receipt = await git.inspectDiscard(source, deleted: false);
    return GitMovePlan._(git, source, target, entry, receipt);
  }

  Future<void> execute({bool Function()? current}) async {
    if (_started || current?.call() == false) {
      throw GitError('重命名操作已失效，请重新选择文件。');
    }
    _started = true;
    await _checkDisk(_git.root, from, to);
    if (await _git.moveEntry(from, to) != _entry ||
        await _git.inspectDiscard(from, deleted: false) != _receipt) {
      throw GitError('源文件或索引已变化，请刷新后重试。');
    }
    await _git.move(from, to, receipt: _receipt, current: current);
    _moved = true;
    await _checkDisk(_git.root, to, from);
    if (await _git.moveEntry(to, from) != _entry) {
      throw GitError('已移动文件，但索引版本已变化，请刷新并检查更改。');
    }
  }

  static String _relative(String input) {
    final path = Platform.isWindows ? input.replaceAll(r'\', '/') : input;
    if (path.length > 4096 ||
        utf8.encode(path).length > 4096 ||
        RegExp(r'[\\\x00\r\n]|^[a-zA-Z]:').hasMatch(path) ||
        path.split('/').any((part) =>
            part.isEmpty ||
            part == '.' ||
            part == '..' ||
            part.toLowerCase() == '.git' ||
            (Platform.isWindows &&
                (part.contains(':') ||
                    part.endsWith('.') ||
                    part.endsWith(' ') ||
                    part.toLowerCase() == 'git~1')))) {
      throw GitError('重命名需要仓库内的有效相对路径。');
    }
    return path;
  }

  static Future<void> _checkDisk(String root, String from, String to) async {
    Future<FileSystemEntityType> type(String path) =>
        FileSystemEntity.type(path, followLinks: false);
    Future<String> endpoint(String relative) async {
      var dir = root;
      final parts = relative.split('/');
      for (final part in parts.take(parts.length - 1)) {
        dir = p.join(dir, part);
        if (await type(dir) != FileSystemEntityType.directory ||
            await type(p.join(dir, '.git')) != FileSystemEntityType.notFound ||
            (await File(p.join(dir, 'HEAD')).exists() &&
                await Directory(p.join(dir, 'objects')).exists() &&
                await Directory(p.join(dir, 'refs')).exists())) {
          throw GitError('不能跨仓库、链接或不存在的目录移动文件。');
        }
      }
      return p.join(dir, parts.last);
    }

    try {
      if (!p.isAbsolute(root) ||
          await type(root) != FileSystemEntityType.directory) {
        throw GitError('无法访问仓库根目录。');
      }
      final source = await endpoint(from);
      final target = await endpoint(to);
      if (await type(source) != FileSystemEntityType.file) {
        throw GitError('源文件已移动、删除或不是普通文件。');
      }
      final dest = await type(target);
      if (dest == FileSystemEntityType.notFound) return;
      // A case-insensitive volume may resolve both spellings before mv.
      if (dest == FileSystemEntityType.file &&
          from.toLowerCase() == to.toLowerCase() &&
          await FileSystemEntity.identical(source, target)) {
        return;
      }
      throw GitError('目标路径已存在，不能覆盖文件或移动到目录。');
    } on FileSystemException {
      throw GitError('无法检查重命名路径，请核对文件和目录权限。');
    }
  }
}
