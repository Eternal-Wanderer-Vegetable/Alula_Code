import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../editor/diff_view_model.dart';
import '../workspace/local_file_uri.dart';
import 'git_cli.dart';

/// A Git URI identifies the selected resource, not necessarily a commit:
/// the working-tree left side (~) prefers an existing staged resource.
class GitChangeSide {
  const GitChangeSide(this.uri, this.label, this.text);
  final Uri uri;
  final String label;
  final String? text;
  bool get readOnly => uri.scheme == 'git';
}

/// Stable for one open resource, including when the status row disappears.
class GitPreviewSource {
  GitPreviewSource(this.entry, this.staged, this.openHead, this.compare,
      {this.gitlink = false});
  final bool gitlink;
  final GitStatusEntry entry;
  final bool staged;
  final bool openHead;
  final bool compare;
}

class GitChangePreview {
  const GitChangePreview._(
      this.title, this.path, this.left, this.right, this.patch, this.source,
      {this.documentVersion, this.dirty = false});

  final GitPreviewSource source;
  final int? documentVersion;
  final bool dirty;
  bool get working => left != null && !right.readOnly && !binary;

  GitChangePreview withDocument(String text, int version,
      {required bool dirty, required bool crlf}) {
    if (!working) return this;
    final value = crlf ? text.replaceAll('\n', '\r\n') : text;
    final side = GitChangeSide(right.uri, dirty ? '工作区（未保存）' : '工作区', value);
    return GitChangePreview._(
        title,
        path,
        left,
        side,
        value == right.text ? patch : _workspacePatch(left!.text!, value),
        source,
        documentVersion: version,
        dirty: dirty);
  }

  final String title;
  final String path;
  final GitChangeSide? left;
  final GitChangeSide right;
  final String? patch;

  bool get binary =>
      patch == GitCli.binaryDiff ||
      right.text == null ||
      left != null && left!.text == null;
  bool get gitDiff => left != null && (left!.readOnly || right.readOnly);
  int get cost =>
      (left?.text?.length ?? 0) +
      (right.text?.length ?? 0) +
      (patch?.length ?? 0);

  static const _limit = 2000000;

  static Future<GitChangePreview> open(
    GitCli git,
    GitStatusEntry entry, {
    required bool staged,
    required String? head,
    required num similarityThreshold,
    bool openHead = false,
    bool compare = false,
    String? workspace,
    GitPreviewSource? owner,
    bool? preferIndex,
    bool includePatch = true,
    bool gitlink = false,
  }) async {
    final source = owner ??
        GitPreviewSource(entry, staged, openHead, compare, gitlink: gitlink);
    final path = entry.path;
    final status = staged ? entry.x : entry.y;
    final rename = status == 'R';
    final name = p.posix.basename(path);
    final old = rename ? entry.pathsForSide(staged: staged).first : path;
    final title = switch (status) {
      'D' => '$name（已删除）',
      '?' => '$name（未跟踪）',
      'A' || 'R' when !staged => '$name（意向添加）',
      'T' => '$name（类型已更改）',
      _ => staged ? '$name（暂存区）' : '$name（工作区）',
    };

    String absolute(String root, String relative) {
      final file = p.normalize(p.join(root, relative));
      if (!p.isWithin(root, file) ||
          p.isAbsolute(relative) ||
          relative.split('/').contains('..')) {
        throw GitError('资源路径已变化，请刷新仓库状态。');
      }
      return file;
    }

    // The superproject owns the patch. Neither side of a gitlink is a
    // file blob, and a checkout directory must never become editable text.
    if (source.gitlink) {
      final file = absolute(git.root, path);
      final uri = Uri.parse(localFileUri('$file.diff')).replace(
          scheme: 'git',
          query: Uri.encodeComponent(jsonEncode({
            'path': file,
            'ref': staged ? 'index' : 'wt',
            'submoduleOf': git.root,
          })));
      final text = await git.gitlinkPatch(path, staged: staged);
      if (text.length > _limit) throw GitError('子模块差异超过预览大小限制。');
      final label = staged ? 'HEAD → 索引' : '索引 → 子模块工作树';
      return GitChangePreview._(
          '$name.diff（${staged ? '暂存区' : '工作区'}）',
          path,
          null,
          GitChangeSide(uri, label, text.isEmpty ? '当前没有子模块差异。' : text),
          null,
          source);
    }

    String? decode(List<int> bytes) {
      if (bytes.take(8000).contains(0)) return null;
      try {
        return utf8.decode(bytes);
      } on FormatException {
        return null;
      }
    }

    Future<GitChangeSide> blob(String relative, String ref) async {
      final index =
          ref.isEmpty || ref == '~' && (preferIndex ?? entry.hasStagedChanges);
      final revision = index ? '' : head;
      if (revision == null) throw GitError('当前文件没有可用的 HEAD 版本。');
      final file = absolute(git.root, relative);
      final uri = Uri.parse(localFileUri(file)).replace(
          scheme: 'git',
          query: Uri.encodeComponent(jsonEncode({'path': file, 'ref': ref})));
      final bytes = await git.readFileVersion(
          (commit: revision, path: relative, exists: true),
          maxBytes: _limit);
      return GitChangeSide(uri, index ? '索引' : 'HEAD', decode(bytes));
    }

    Future<GitChangeSide> disk(String root, String label) async {
      final file = File(absolute(root, path));
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          !p.isWithin(await Directory(root).resolveSymbolicLinks(),
              await file.resolveSymbolicLinks())) {
        throw GitError('无法读取此工作区文件。');
      }
      final handle = await file.open();
      try {
        if (await handle.length() > _limit) throw GitError('文件超过预览大小限制。');
        return GitChangeSide(Uri.parse(localFileUri(file.path)), label,
            decode(await handle.read(_limit)));
      } finally {
        await handle.close();
      }
    }

    // Delete/modify has no second input. Keep both displayed versions
    // immutable and never synthesize an empty replacement for the missing one.
    if (!openHead &&
        !compare &&
        !staged &&
        const {'DU', 'UD'}.contains(entry.code)) {
      final pair = await git.mergeDeleteStages(path);
      final ours = pair.remaining.stage == 2;
      if (ours != (entry.code == 'UD')) {
        throw GitError('删除冲突的输入方向已变化，请刷新仓库。');
      }
      final file = absolute(git.root, path);
      GitChangeSide stage(GitMergeStage input) => GitChangeSide(
          Uri.parse(localFileUri(file)).replace(
              scheme: 'git',
              query: Uri.encodeComponent(jsonEncode({
                'path': file,
                'ref': '~${input.stage}',
              }))),
          input.title,
          input.text);
      return GitChangePreview._(
          '$name（${ours ? 'Ours' : 'Theirs'}）',
          path,
          stage(pair.base),
          stage(pair.remaining),
          includePatch
              ? _workspacePatch(pair.base.text, pair.remaining.text,
                  remainingStage: pair.remaining.stage)
              : null,
          source);
    }

    final linked = compare && workspace != null;
    GitChangeSide? left;
    if (linked) {
      if (await File(absolute(workspace, path)).exists()) {
        left = await disk(workspace, '主工作区');
      }
    } else if (!entry.isConflict &&
        (status == 'M' || rename || status == 'T')) {
      left = await blob(old, !staged && status == 'M' ? '~' : 'HEAD');
    }
    if (openHead) {
      if (left == null) throw GitError('“$name” 没有可用的 HEAD 版本。');
      return GitChangePreview._('$name（HEAD）', path, null, left, null, source);
    }

    final right = status == 'D' && !entry.isConflict
        ? await blob(path, 'HEAD')
        : staged
            ? await blob(path, '')
            : await disk(git.root, '工作区');
    String? patch;
    if (includePatch &&
        left != null &&
        left.text != null &&
        right.text != null) {
      patch = linked
          ? _workspacePatch(left.text!, right.text!)
          : await git.diff(
              resource: entry,
              staged: staged,
              similarityThreshold: similarityThreshold);
    }
    return GitChangePreview._(title, path, left, right, patch, source);
  }

  // A linked worktree's parent file is outside the Git pathspec. Project
  // the same two snapshots with P04's bounded line model instead.
  static String _workspacePatch(String a, String b, {int? remainingStage}) {
    if (a == b) return '';
    final diff = computeDiffViewModel(a, b);
    if (diff.fallbackReason != null) throw GitError('差异超过预览大小限制。');
    final original =
        diff.rows.where((r) => r.originalLineNumber != null).length;
    final modified =
        diff.rows.where((r) => r.modifiedLineNumber != null).length;
    final paths = remainingStage == null
        ? '--- a/workspace\n+++ b/worktree'
        : '--- a/index-stage-1\n+++ b/index-stage-$remainingStage';
    final text = StringBuffer('$paths\n@@ -1,$original +1,$modified @@\n');
    for (final row in diff.rows) {
      if (row.kind == DiffViewRowKind.unchanged) {
        text.writeln(' ${row.originalText}');
      } else {
        if (row.originalText != null) text.writeln('-${row.originalText}');
        if (row.modifiedText != null) text.writeln('+${row.modifiedText}');
      }
    }
    return text.toString();
  }
}

/// Owned by one active repository. Most recently viewed last. Never evict
/// an editable document: only immutable previews are kept here.
class GitChangeDeck {
  final _items = <GitChangePreview>[];
  Iterable<GitChangePreview> get items => _items.reversed;
  GitChangePreview? get active => _items.lastOrNull;
  int _revision = 0;
  void clear() {
    _revision++;
    _items.clear();
  }

  void close(GitChangePreview item) =>
      _items.removeWhere((e) => e.source == item.source);

  GitChangePreview? find(GitPreviewSource source) =>
      _items.where((e) => e.source == source).firstOrNull;

  void update(GitChangePreview item) {
    final index = _items.indexWhere((e) => e.source == item.source);
    if (index < 0) return;
    if (item.cost > 8000000) throw GitError('差异超过预览大小限制。');
    _items[index] = item;
    _trim();
  }

  // A fresh status supersedes all outstanding reads. Edits only replace
  // the presentation, so a late blob still gets the newest document.
  Future<void> synchronize({
    required Future<GitChangePreview> Function(GitPreviewSource) read,
    required bool Function() current,
    required void Function(GitChangePreview) publish,
    required void Function(Object) failed,
  }) async {
    final revision = ++_revision;
    bool live() => revision == _revision && current();
    for (final source in items.map((e) => e.source).toList()) {
      if (!live()) return;
      if (find(source) == null) continue;
      try {
        final item = await read(source);
        if (live() && find(source) != null) publish(item);
      } catch (error) {
        if (live() && find(source) != null) failed(error);
      }
    }
  }

  void show(GitChangePreview item) {
    if (item.cost > 8000000) throw GitError('差异超过预览大小限制。');
    _items.removeWhere((other) =>
        other.left?.uri == item.left?.uri && other.right.uri == item.right.uri);
    _items.add(item);
    _trim();
  }

  void _trim() {
    while (_items.length > 8 ||
        _items.fold<int>(0, (sum, e) => sum + e.cost) > 8000000) {
      _items.removeAt(0);
    }
  }

  void closeDiffs({bool? staged, Set<String>? paths}) {
    _items.removeWhere((item) =>
        item.gitDiff &&
        (staged == null || item.right.readOnly == staged) &&
        (paths == null || paths.contains(item.path)));
  }
}
