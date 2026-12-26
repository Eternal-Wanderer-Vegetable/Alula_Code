part of 'git_cli.dart';

/// The supervisor accepts individual --exclude arguments, never a path to a
/// settings-controlled file. Reproduce the line handling of an ignore file
/// before asking Git to interpret wildcards, anchoring and negation.
List<String> _setupPatterns(List<String> lines, void Function(String) warn) {
  final result = <String>[];
  for (var pattern in lines) {
    if (pattern.contains(RegExp(r'[\r\n\x00]'))) {
      warn('已跳过含换行或空字符的工作树规则。');
      continue;
    }
    if (pattern.startsWith('#')) continue;
    if (pattern.length > 4096 || utf8.encode(pattern).length > 4096) {
      warn('工作树规则超过 4096 字节，已跳过该组设置。');
      return [];
    }
    var end = pattern.length;
    while (end > 0 && pattern[end - 1] == ' ') {
      var i = end - 1;
      while (i > 0 && pattern[i - 1] == r'\') {
        i--;
      }
      if ((end - 1 - i).isOdd) break;
      end--;
    }
    pattern = pattern.substring(0, end);
    if (pattern.isEmpty) continue;
    if (result.length >= 128) {
      // Never truncate the list: a later negative pattern may remove a match.
      warn('工作树规则超过 128 项，已跳过该组设置。');
      return [];
    }
    result.add('--exclude=$pattern');
  }
  return result;
}

Iterable<String> _setupAncestors(String path) sync* {
  var index = path.indexOf('/');
  while (index > 0 && index < path.length - 1) {
    yield path.substring(0, index);
    index = path.indexOf('/', index + 1);
  }
}

/// --directory may list "cache/" AND "cache/file.log" for "*.log".
/// Only a collapsed directory matched as a whole can be shared.
Set<String> _folderMatches(Set<String> entries) {
  final collapsed = {
    for (final path in entries)
      if (path.endsWith('/')) path.substring(0, path.length - 1)
  };
  for (final path in entries) {
    collapsed.removeAll(_setupAncestors(path));
  }
  return collapsed;
}

bool _setupPathValid(String path) {
  if (path.contains(r'\') || path.contains('\ufffd') || p.isAbsolute(path)) {
    return false;
  }
  for (final part in path.split('/')) {
    if (part.isEmpty ||
        part == '.' ||
        part == '..' ||
        part.toLowerCase() == '.git' ||
        (Platform.isWindows &&
            (part.contains(':') ||
                part.endsWith('.') ||
                part.endsWith(' ') ||
                part.toLowerCase() == 'git~1'))) {
      return false;
    }
  }
  return true;
}

extension GitWorktreeSetup on GitCli {
  /// Best effort after a successful add. Never invoked by stash migration.
  Future<List<String>> setupWorktree(
    GitCli target, {
    required List<String> include,
    required List<String> symlinks,
    required bool Function() current,
    Future<void> Function(String, String) linkDirectory =
        createWorktreeDirectoryLink,
  }) async {
    final warnings = <String>[];
    void warn(String message) {
      if (warnings.length < 8) {
        warnings.add(message);
      } else if (warnings.length == 8) {
        warnings.add('还有其他未处理的工作树项目。');
      }
    }

    final links = _setupPatterns(symlinks, warn);
    final copies = _setupPatterns(include, warn);
    if (links.isEmpty && copies.isEmpty) return warnings;

    Future<Set<String>> paths(GitCli cli,
        {List<String>? rules, bool directory = false}) async {
      final result = await cli._git([
        'ls-files',
        if (rules != null) ...['--others', '--ignored'],
        '-z',
        if (directory) '--directory',
        ...?rules
      ], current: current);
      final raw = result.stdout as String;
      if (raw.isEmpty) return {};
      if (!raw.endsWith('\x00') || raw.contains('\ufffd')) {
        throw GitError('无法完整读取 Git 路径。');
      }
      return raw.split('\x00').toSet()..remove('');
    }

    const standard = ['--exclude-standard'];
    late final Set<String> ignored, tracked;
    String key(String name) =>
        Platform.isWindows || Platform.isMacOS ? name.toLowerCase() : name;
    try {
      if (!current() ||
          p.equals(root, target.root) ||
          p.isWithin(target.root, root) ||
          !p.equals(root, await Directory(root).resolveSymbolicLinks()) ||
          !p.equals(target.root,
              await Directory(target.root).resolveSymbolicLinks())) {
        throw GitError('工作树根目录无效。');
      }
      await resolveWorktree(target);
      ignored = await paths(this, rules: standard);
      if (ignored.isEmpty) return warnings;
      tracked = (await paths(target)).map(key).toSet();
    } catch (_) {
      warn('无法确认工作树或文件清单，已跳过链接和复制。');
      return warnings;
    }
    final trackedParents = tracked.expand(_setupAncestors).toSet();
    final linked = <String>{};

    Future<FileSystemEntityType> type(String path) =>
        FileSystemEntity.type(path, followLinks: false);
    Future<void> directory(String path, {required bool create}) async {
      if (create &&
          await type(path) == FileSystemEntityType.notFound &&
          current()) {
        await Directory(path).create();
      }
      if (await type(path) != FileSystemEntityType.directory ||
          await type(p.join(path, '.git')) != FileSystemEntityType.notFound) {
        throw GitError('路径包含链接、文件或嵌套仓库。');
      }
    }

    Future<void> install(String path, {required bool link}) async {
      final label = path.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '�');
      try {
        if (!_setupPathValid(path)) throw GitError('无效路径。');
        final name = key(path);
        if (tracked.contains(name) ||
            trackedParents.contains(name) ||
            _setupAncestors(name).any(tracked.contains)) {
          warn('与工作树已跟踪路径冲突，已跳过 $label。');
          return;
        }
        final src = p.normalize(p.join(root, path));
        final dst = p.normalize(p.join(target.root, path));
        if (!p.isWithin(root, src) ||
            !p.isWithin(target.root, dst) ||
            p.equals(src, target.root) ||
            p.isWithin(src, target.root) ||
            p.isWithin(target.root, src)) {
          throw GitError('路径超出范围或包含工作树。');
        }
        for (final parent in _setupAncestors(path)) {
          await directory(p.join(root, parent), create: false);
        }
        if (link) {
          await directory(src, create: false);
        } else if (await type(src) != FileSystemEntityType.file) {
          throw GitError('源路径不是普通文件。');
        }
        for (final parent in _setupAncestors(path)) {
          await directory(p.join(target.root, parent), create: true);
        }
        if (await type(dst) != FileSystemEntityType.notFound) {
          warn('目标已存在，已跳过 $label。');
          return;
        }
        if (!current()) throw GitError('工作树已变化。');
        if (link) {
          await linkDirectory(src, dst);
          linked.add(path);
        } else {
          // An exclusive create checks for a late collision. Stream raw bytes
          // instead of reading an entire ignored file into the editor.
          final output = await File(dst).create(exclusive: true);
          await File(src)
              .openRead()
              .pipe(output.openWrite(mode: FileMode.writeOnlyAppend));
        }
      } catch (_) {
        warn(link ? '无法链接目录 $label，请检查路径和链接权限。' : '无法复制文件 $label，请检查源文件和目标路径。');
      }
    }

    if (links.isNotEmpty) {
      try {
        final matched = await paths(this, rules: links);
        final ignoredDirs =
            _folderMatches(await paths(this, rules: standard, directory: true));
        final matchedDirs =
            _folderMatches(await paths(this, rules: links, directory: true));
        final candidates = <String>{};
        for (final file in ignored.where(matched.contains)) {
          var whole = false, selected = false;
          for (final parent in _setupAncestors(file)) {
            whole |= ignoredDirs.contains(parent);
            selected |= matchedDirs.contains(parent);
            if (whole && selected) {
              candidates.add(parent);
              break;
            }
          }
        }
        for (final folder in candidates) {
          if (!current()) break;
          await install(folder, link: true);
        }
      } catch (_) {
        warn('无法读取工作树链接目录，已跳过链接。');
      }
    }
    if (copies.isNotEmpty && current()) {
      try {
        final matched = await paths(this, rules: copies);
        for (final file in ignored.where(matched.contains)) {
          if (!current()) break;
          if (_setupAncestors(file).any(linked.contains)) continue;
          await install(file, link: false);
        }
      } catch (_) {
        warn('无法读取工作树复制清单，已跳过复制。');
      }
    }
    if (!current()) warn('工作树已变化，已停止处理剩余项目。');
    return warnings;
  }
}
