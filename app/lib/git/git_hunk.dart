import 'git_change_preview.dart';
import 'git_cli.dart';
import 'git_diff_patch.dart';
import 'git_diff_whitespace_projection.dart';

const gitHunkCommands = {
  'git.diff.stageHunk': '暂存差异块',
  'git.stageChange': '暂存更改块',
  'git.unstageChange': '取消暂存更改块',
};

typedef GitHunkTarget = ({GitChangePreview preview, int sourceRow});

bool canApplyGitHunk(GitChangePreview item) {
  final source = item.source;
  return item.gitDiff &&
      !item.binary &&
      !item.dirty &&
      (source.staged ? source.entry.x : source.entry.y) == 'M' &&
      item.patch?.startsWith('diff --git ') == true;
}

// The view navigates aligned changes, not @@ sections. An @@ section may
// contain several changes separated by a single line of context.
String gitHunkPatch(GitHunkTarget target) {
  final item = target.preview;
  Never invalid() => throw GitError('无法对应原始补丁，请刷新后重新选择。');
  if (!canApplyGitHunk(item)) invalid();
  final parsed = parseGitDiffPatch(item.patch!);
  final projection = projectGitDiffPatchIgnoringTrimWhitespace(parsed);
  if (!parsed.canRender || !projection.canRender) invalid();
  final change = projection.changes
      .where((c) => c.firstRowIndex == target.sourceRow)
      .firstOrNull;
  if (change == null) invalid();
  final selected = <int>{};
  for (final row in projection.rows.skip(change.sideBySideRowIndex)) {
    if (row.kind == GitDiffProjectionRowKind.marker) continue;
    if (row.kind != GitDiffProjectionRowKind.changed &&
        row.kind != GitDiffProjectionRowKind.inserted &&
        row.kind != GitDiffProjectionRowKind.deleted) {
      break;
    }
    if (row.originalLine != null) selected.add(row.originalLine!.rowIndex);
    if (row.modifiedLine != null) selected.add(row.modifiedLine!.rowIndex);
  }
  final lines = parsed.lines;
  var header = target.sourceRow;
  while (header >= 0 && lines[header].kind != GitDiffPatchLineKind.hunk) {
    header--;
  }
  if (header < 0 || selected.isEmpty) invalid();

  // Keep the index side of unselected changes as context. For -R the index
  // is the new side. Do not copy mode changes or rename metadata.
  final reverse = item.source.staged;
  final contextSide =
      reverse ? GitDiffPatchLineKind.added : GitDiffPatchLineKind.removed;
  final body = StringBuffer();
  int? start;
  var oldCount = 0, newCount = 0;
  var emitted = false;
  for (final line in lines.skip(header + 1)) {
    final kind = line.kind;
    if (kind == GitDiffPatchLineKind.hunk) break;
    if (kind == GitDiffPatchLineKind.metadata) invalid();
    if (kind == GitDiffPatchLineKind.marker) {
      if (emitted) body.writeln(line.text);
      continue;
    }
    start ??= reverse ? line.modifiedLineNumber : line.originalLineNumber;
    final take = selected.remove(line.rowIndex);
    emitted =
        take || kind == GitDiffPatchLineKind.context || kind == contextSide;
    if (!emitted) continue;
    final prefix = !take
        ? ' '
        : kind == GitDiffPatchLineKind.added
            ? '+'
            : '-';
    if (prefix != '+') oldCount++;
    if (prefix != '-') newCount++;
    body
      ..write(prefix)
      ..writeln(line.text);
  }
  if (selected.isNotEmpty) invalid();
  final path = item.path;
  // With diff.context=0 a pure insertion may have no index-side line
  // number. Never guess that an unanchored block belongs at the start.
  final base = reverse ? item.right.text : item.left!.text;
  if (start == null && base != '') invalid();
  final first = start ?? 1;
  final oldStart = oldCount == 0 ? first - 1 : first;
  final newStart = newCount == 0 ? first - 1 : first;
  return '${gitPatchHeader(path)}@@ -$oldStart,$oldCount +$newStart,$newCount @@\n$body';
}

String gitPatchHeader(String path) {
  if (path.contains(RegExp(r'[\x00-\x1f]')) ||
      path.split('/').any((e) => e.isEmpty || e == '.' || e == '..')) {
    throw GitError('补丁路径无效。');
  }
  final escaped = path.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
  return '--- "a/$escaped"\n+++ "b/$escaped"\n';
}

Future<void> applyGitHunk(
  GitCli git,
  GitHunkTarget target, {
  required String? head,
  required num similarityThreshold,
  required bool Function() current,
}) async {
  final item = target.preview;
  final staged = item.source.staged;
  if (!current()) throw GitError('差异已变化，请重新选择。');
  await git.applyHunk(gitHunkPatch(target), reverse: staged, current: current,
      verify: () async {
    if (!current()) return false;
    final status =
        await git.readStatus(similarityThreshold: similarityThreshold);
    final entry = status.entries.where((e) => e.path == item.path).firstOrNull;
    if (!current() ||
        entry == null ||
        status.head != head ||
        entry.isConflict ||
        (staged ? entry.x : entry.y) != 'M') {
      return false;
    }
    final fresh = await GitChangePreview.open(git, entry,
        head: head, staged: staged, similarityThreshold: similarityThreshold);
    return current() &&
        fresh.left?.uri == item.left?.uri &&
        fresh.right.uri == item.right.uri &&
        fresh.left?.text == item.left?.text &&
        fresh.right.text == item.right.text &&
        fresh.patch == item.patch;
  });
}
