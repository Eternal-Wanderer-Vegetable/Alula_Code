import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart' as win;

import 'git_cli.dart';

/// The editor owns the original buffer, undo history, encoding and save.
abstract final class GitIgnoreEdit {
  /// Return just the insertion at EOF. Keep the selection order and repeats.
  static String append(String original, Iterable<String> paths,
      {String eol = '\n'}) {
    if (eol != '\n' && eol != '\r\n') {
      throw GitError('不支持的 .gitignore 换行符。');
    }
    final rules = paths.map(_gitIgnorePattern).join(eol);
    if (rules.isEmpty) return '';
    final last =
        original.substring(original.lastIndexOf(RegExp(r'[\r\n]')) + 1);
    return (last.trim().isEmpty ? '' : eol) + rules + eol;
  }

  static String _gitIgnorePattern(String path) {
    final relative = path.replaceAll(r'\', '/');
    if (relative.isEmpty ||
        relative.startsWith('/') ||
        RegExp(r'^[a-zA-Z]:|[\r\n\x00]').hasMatch(relative) ||
        relative
            .split('/')
            .any((s) => s == '.' || s == '..' || s.toLowerCase() == '.git')) {
      throw GitError('忽略规则需要仓库内的有效相对路径。');
    }
    // The pinned Git extension escapes only opening brackets. In particular
    // a leading ! or # and wildcard characters retain their Git meanings.
    return relative.replaceAll('[', r'\[');
  }

  /// Inspect without opening for write. False means a new document is needed.
  static Future<bool> checkTarget(String root) async {
    try {
      if (!p.isAbsolute(root) ||
          root.contains('\x00') ||
          await FileSystemEntity.type(root, followLinks: false) !=
              FileSystemEntityType.directory) {
        throw GitError('无法访问仓库根目录。');
      }
      final path = p.join(root, '.gitignore');
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        // type() can also report notFound on inaccessible paths. Use a
        // metadata-only call that preserves the OS error for this lookup.
        try {
          await File(path).length();
        } on PathNotFoundException catch (error) {
          if (error.osError?.errorCode == 2 &&
              await FileSystemEntity.type(root, followLinks: false) ==
                  FileSystemEntityType.directory) {
            return false;
          }
          rethrow;
        }
        throw GitError('检查期间 .gitignore 已变化，请重试。');
      }
      if (type != FileSystemEntityType.file) {
        throw GitError('.gitignore 必须是普通文件，不能是链接或目录。');
      }
      if (Platform.isWindows) {
        return await Isolate.run(() => _checkWindowsTarget(path));
      }
      final stat = await FileStat.stat(path);
      if (stat.type != FileSystemEntityType.file) {
        throw GitError('检查期间 .gitignore 已变化，请重试。');
      }
      if (stat.mode & 0x92 == 0) throw GitError('.gitignore 为只读文件。');
      return true;
    } on FileSystemException {
      throw GitError('无法检查 .gitignore，请核对文件和目录权限。');
    }
  }

  static bool _checkWindowsTarget(String path) => using((arena) {
        final attrs =
            win.GetFileAttributes(path.toNativeUtf16(allocator: arena));
        if (attrs == 0xffffffff) {
          throw GitError('无法检查 .gitignore，请核对文件和目录权限。');
        }
        const invalid = win.FILE_ATTRIBUTE_DIRECTORY |
            win.FILE_ATTRIBUTE_REPARSE_POINT |
            win.FILE_ATTRIBUTE_DEVICE;
        if (attrs & invalid != 0) {
          throw GitError('.gitignore 必须是普通文件，不能是链接或目录。');
        }
        if (attrs & win.FILE_ATTRIBUTE_READONLY != 0) {
          throw GitError('.gitignore 为只读文件。');
        }
        return true;
      });
}
