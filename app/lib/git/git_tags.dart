part of 'git_cli.dart';

typedef GitGraphTag = ({String root, String id, String ref, String objectId});

class GitTagSelection {
  const GitTagSelection(this.catalog, [this.item]);
  final GitReferenceCatalog catalog;
  final GitRefChoice? item;
}

String normalizeGitTag(String value) => value.replaceAll(
    RegExp(r'^\.|/\.|\.\.|~|\^|:|/$|\.lock$|\.lock/|\\|\*|\s|^\s*$|\.$'), '-');

String? gitTagNameError(String name, GitReferenceCatalog catalog) {
  if (name.isEmpty ||
      name.startsWith('-') ||
      name == '@' ||
      name == 'HEAD' ||
      name.contains('@{') ||
      !GitGraphHistory._ref.hasMatch('refs/tags/$name') ||
      name.contains('..') ||
      name.contains('\x7f') ||
      name.endsWith('.') ||
      name.split('/').any((part) =>
          part.isEmpty || part.startsWith('.') || part.endsWith('.lock')) ||
      utf8.encode(name).length > 4096) {
    return '标签名称无效，请修改后重试。';
  }
  if (catalog.rows
      .any((item) => item.kind == GitRefKind.tags && item.name == name)) {
    return '标签“$name”已存在，请更换名称。';
  }
  return null;
}

extension GitLocalTags on GitCli {
  Future<void> createTag(GitReferenceCatalog catalog, String name,
      {String? history,
      String? message,
      required bool Function() current}) async {
    final tip = history ?? catalog.head;
    if (!current() ||
        root != catalog.root ||
        tip == null ||
        !GitGraphHistory._oid.hasMatch(tip)) {
      throw GitError('创建标签的目标无效，请重新选择提交。');
    }
    final problem = gitTagNameError(name, catalog);
    if (problem != null) throw GitError(problem);
    final annotated = message != null && message.isNotEmpty;
    if (annotated &&
        (message.contains('\x00') || utf8.encode(message).length > 8192)) {
      throw GitError('标签说明不能包含空字符，且最多为 8192 个 UTF-8 字节。');
    }
    final ref = 'refs/tags/$name';
    try {
      await _git(['check-ref-format', ref], current: current);
    } on GitError {
      throw GitError('Git 不接受此标签名称，请修改后重试。');
    }
    final reader = GitCommitDetails(this);
    try {
      if (history != null) await reader.read(history);
      final existing = await reader.comparisonRefs();
      if (existing.length >= 1024) throw GitGraphCatalogLimit();
      if (existing.any((r) => r.id == ref)) throw GitError('标签已存在，请刷新后重试。');
      await reader.validateReferences(catalog, const []);
      // Never use the active branch, a short ref name or a moving HEAD
      // as the target. Never sign implicitly or replace an existing tag.
      await _git([
        'tag',
        '--no-sign',
        if (annotated) ...['-a', '-m', message],
        '--',
        name,
        tip,
      ], current: current);
      final objects = <String, String>{};
      final refs = await reader._owner.references(tagObjects: objects);
      if (!refs.any((r) => r.id == ref && r.tip == tip && r.target.isEmpty) ||
          (objects[ref] != tip) != annotated) {
        throw GitError('创建后标签类型或指向与预期不符，请刷新仓库检查。');
      }
    } finally {
      reader.close();
    }
  }

  Future<void> deleteTag(GitReferenceCatalog catalog, GitRefChoice item,
      {required bool Function() current}) async {
    if (!current() ||
        root != catalog.root ||
        item.kind != GitRefKind.tags ||
        !catalog.rows.contains(item)) {
      throw GitError('请选择当前仓库中的本地标签。');
    }
    final reader = GitCommitDetails(this);
    try {
      await reader.validateReferences(catalog, [item]);
      // Git compares the original object ID while holding the ref lock.
      // --no-deref protects a branch even if the ref became symbolic.
      await _git(['update-ref', '--no-deref', '-d', item.ref.id, item.objectId],
          current: current);
      if ((await reader.comparisonRefs()).any((r) => r.id == item.ref.id)) {
        throw GitError('标签仍然存在，请刷新仓库检查。');
      }
    } finally {
      reader.close();
    }
  }
}
