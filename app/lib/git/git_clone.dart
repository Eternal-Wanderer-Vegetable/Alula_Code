part of 'git_cli.dart';

final class GitCloneSource {
  const GitCloneSource._(this.address, this.name);
  final String address;
  final String name;

  factory GitCloneSource.parse(String input) {
    var source = input.trim().replaceFirst(RegExp(r'^git\s+clone\s+'), '');
    if (source.length >= 2 &&
        (source[0] == '"' || source[0] == "'") &&
        source.endsWith(source[0])) {
      source = source.substring(1, source.length - 1);
    }
    if (source.startsWith('https://') ||
        source.startsWith('ssh://') ||
        source.startsWith('git@')) {
      source = source.replaceFirst(RegExp(r'/+$'), '');
    }
    final error = validateRemoteUrl(source);
    if (error != null || source != source.trim()) {
      throw GitError(error ?? '仓库地址无效。', diagnostic: 'invalidSource');
    }
    final path =
        _localRemote(source) ?? source.replaceFirst(RegExp(r'^git@[^:]+:'), '');
    final leaf = path
        .replaceFirst(RegExp(r'[/\\]+$'), '')
        .split(RegExp(r'[/\\]'))
        .last
        .replaceFirst(RegExp(r'\.git$'), '');
    final name = leaf.isEmpty ? 'repository' : leaf;
    if (utf8.encode(name).length > 255 ||
        name.toLowerCase() == '.git' ||
        RegExp(r'[<>:"|?*]|[. ]$').hasMatch(name) ||
        RegExp(r'^(?:con|prn|aux|nul|conin\$|conout\$|com[1-9¹²³]|lpt[1-9¹²³]) *(?:\.|$)',
                caseSensitive: false)
            .hasMatch(name)) {
      throw GitError('无法从仓库地址生成有效的文件夹名称。', diagnostic: 'invalidSource');
    }
    return GitCloneSource._(source, name);
  }
}

extension GitClone on GitCli {
  Future<String> cloneRepository(
    GitCloneSource source, {
    required bool Function() current,
    bool recursive = false,
    GitCloneControl? control,
  }) async {
    GitError cancelled() =>
        GitError('已取消主仓克隆。可重新选择目录后重试。', diagnostic: 'cancelled');
    if (!current()) throw cancelled();
    if (runner != null ||
        !p.isAbsolute(root) ||
        root.contains('\x00') ||
        p.split(root).any((s) => s == '.' || s == '..')) {
      throw GitError('请选择有效的本地父目录。', diagnostic: 'cloneDestination');
    }
    try {
      if (!await Directory(root).exists()) {
        throw GitError('请选择已存在的本地父目录。', diagnostic: 'cloneDestination');
      }
      final local = _localRemote(source.address);
      if (local != null &&
          await FileSystemEntity.type(local, followLinks: false) !=
              FileSystemEntityType.directory) {
        throw GitError('请选择有效的本地仓库。', diagnostic: 'invalidSource');
      }
      for (var i = 0; i < 20; i++) {
        if (!current()) throw cancelled();
        final leaf = i == 0 ? source.name : '${source.name}-$i';
        final target = p.join(root, leaf);
        if (utf8.encode(leaf).length > 255) break;
        if (await FileSystemEntity.type(target, followLinks: false) !=
            FileSystemEntityType.notFound) {
          continue;
        }
        await _git(
            ['clone', if (recursive) '--recursive', '--', source.address, leaf],
            current: current, cloneControl: control);
        return target;
      }
      throw GitError(gitDiagnostic('cloneDestination'),
          diagnostic: 'cloneDestination');
    } on FileSystemException {
      throw GitError(gitDiagnostic('permission'), diagnostic: 'permission');
    } on GitRunFailure catch (e) {
      if (e.status == 'cancelled') throw cancelled();
      throw GitError('${e.toString()} 请检查目标目录后重试。', diagnostic: e.status);
    } on GitUnavailable catch (e) {
      throw GitError(e.message, diagnostic: 'unavailable');
    } on GitError catch (e) {
      if (!current() && e.diagnostic == null) throw cancelled();
      rethrow;
    }
  }
}
