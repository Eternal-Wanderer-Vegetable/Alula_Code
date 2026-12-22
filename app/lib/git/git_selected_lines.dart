import 'dart:convert';
import 'dart:math' as math;

import '../editor/diff_revert_plan.dart';
import '../editor/diff_view_model.dart';
import '../editor/line_diff.dart';
import 'git_quick_diff.dart';
import 'git_revert.dart';
import 'git_change_preview.dart';
import 'git_cli.dart';
import 'git_hunk.dart';

/// Zero-based inclusive editor lines. A caret selects its current line.
typedef GitLineRange = ({int start, int end});

List<GitLineRange> _ranges(List<GitLineRange> ranges) {
  final ordered = ranges.toList()..sort((a, b) => a.start.compareTo(b.start));
  final merged = <GitLineRange>[];
  for (final range in ordered) {
    if (range.start < 0 || range.end < range.start) throw GitError('选区无效。');
    if (merged.isEmpty || range.start > merged.last.end + 1) {
      merged.add(range);
    } else {
      final last = merged.removeLast();
      // The pinned Git extension intersects overlapping line ranges and
      // joins adjacent ones. Each change uses its first intersection only.
      merged.add(range.start <= last.end
          ? (start: range.start, end: math.min(last.end, range.end))
          : (start: last.start, end: range.end));
    }
  }
  return merged;
}

/// Both documents use editor LF coordinates. Keep unchanged lines from
/// the index, including edits that were staged before this selection.
String gitSelectedLines(
    String index, String document, List<GitLineRange> selections,
    {bool reverse = false}) {
  final diff = computeLineDiff(index, document);
  if (diff.fallbackReason != null) throw GitError('差异超过精确比较预算，未暂存。');
  final ranges = _ranges(selections);
  final old = index.split('\n');
  final current = document.split('\n');
  if (ranges.any((s) => s.end >= current.length)) throw GitError('选区已变化。');
  // Ranges always address the right side. For unstaging, first intersect
  // HEAD -> index, then invert each selected change (including deletions).
  final base = reverse ? current : old;
  final result = <String>[];
  var previous = 0;
  for (final h in diff.hunks) {
    final start = h.modifiedStartLine - 1;
    final end = h.modifiedEndLineExclusive - 1;
    final deletion = h.modifiedLineCount == 0;
    final first = deletion ? math.max(0, start - 1) : start;
    final last = deletion ? math.min(current.length - 1, start) : end - 1;
    final range =
        ranges.where((s) => s.start <= last && s.end >= first).firstOrNull;
    if (range == null) continue;
    final from = deletion ? start : math.max(start, range.start);
    final to = deletion ? end : math.min(end, range.end + 1);
    final paired = h.originalLineCount == h.modifiedLineCount;
    final before = h.originalStartLine - 1 + (paired ? from - start : 0);
    final after = h.originalEndLineExclusive - 1 - (paired ? end - to : 0);
    result.addAll(base.getRange(previous, reverse ? from : before));
    result.addAll(
        reverse ? old.getRange(before, after) : current.getRange(from, to));
    previous = reverse ? to : after;
  }
  result.addAll(base.skip(previous));
  return result.join('\n');
}

// The exact index is the preimage. Keep CR bytes and final newline markers
// even when a change touches the first or last line of the file.
String _patch(String path, String old, String next) {
  List<String> lines(String text) =>
      RegExp(r'[^\n]*\n|[^\n]+$').allMatches(text).map((m) => m[0]!).toList();
  final a = lines(old), b = lines(next);
  var first = 0, last = 0;
  final limit = math.min(a.length, b.length);
  while (first < limit && a[first] == b[first]) {
    first++;
  }
  while (last < limit - first &&
      a[a.length - last - 1] == b[b.length - last - 1]) {
    last++;
  }
  final patch = StringBuffer(gitPatchHeader(path));
  patch.writeln(
      '@@ -${a.isEmpty ? 0 : 1},${a.length} +${b.isEmpty ? 0 : 1},${b.length} @@');
  void emit(String prefix, Iterable<String> lines) {
    for (final line in lines) {
      patch
        ..write(prefix)
        ..write(line);
      if (!line.endsWith('\n')) patch.writeln('\n\\ No newline at end of file');
    }
  }

  emit(' ', a.take(first));
  emit('-', a.getRange(first, a.length - last));
  emit('+', b.getRange(first, b.length - last));
  emit(' ', a.skip(a.length - last));
  return patch.toString();
}

Future<bool> applyGitSelection(
    GitCli git, String path, String document, List<GitLineRange> selections,
    {required bool Function() current,
    String? expectedIndex,
    GitQuickDiffBlock? peek}) async {
  final raw = await _readGitIndex(git, path);
  final bom = raw.startsWith('\ufeff') ? '\ufeff' : '';
  final text = raw.substring(bom.length);
  final lf = text.replaceAll('\r\n', '\n');
  if (!current() || expectedIndex != null && lf != expectedIndex) {
    throw GitError('差异上下文已变化，未暂存。');
  }
  final crlf = text.contains('\r\n');
  if (lf.contains('\r') || crlf && lf.replaceAll('\n', '\r\n') != text) {
    throw GitError('混合换行文件无法安全暂存选区。');
  }
  final String selected;
  if (peek == null) {
    selected = gitSelectedLines(lf, document, selections);
  } else {
    // A deletion can share its anchor line with an adjacent change.
    // Only write the exact captured hunk, never a selection at the anchor.
    final diff = computeDiffViewModel(lf, document);
    final index = gitRevertPeekIndex(diff, peek);
    if (index == null || diff.isApproximate) throw GitError('差异块已变化，请刷新后重试。');
    final h = diffRevertRanges(diff, [index]).single;
    selected = lf.replaceRange(h.originalStartUtf16, h.originalEndUtf16,
        document.substring(h.modifiedStartUtf16, h.modifiedEndUtf16));
  }
  if (selected == lf) return false;
  final next = bom + (crlf ? selected.replaceAll('\n', '\r\n') : selected);
  await git.applyHunk(_patch(path, raw, next),
      reverse: false,
      current: current,
      verify: () async => current() && await _readGitIndex(git, path) == raw);
  return true;
}

Future<String> _readGitIndex(GitCli git, String path) async {
  final bytes = await git.readFileVersion(
      (commit: '', path: path, exists: true),
      maxBytes: 2000000);
  if (bytes.contains(0)) throw GitError('二进制文件不支持选区暂存。');
  final bom = bytes.length >= 3 &&
      bytes[0] == 0xef &&
      bytes[1] == 0xbb &&
      bytes[2] == 0xbf;
  return (bom ? '\ufeff' : '') + utf8.decode(bytes);
}

/// Read the index twice so a concurrent stage cannot silently replace the
/// comparison base while the workbench is resolving the revert target.
Future<String> gitRevertBase(GitCli git, String path,
    {required bool Function() current, String? expected}) async {
  final raw = await _readGitIndex(git, path);
  final text = raw.startsWith('\ufeff') ? raw.substring(1) : raw;
  final lf = text.replaceAll('\r\n', '\n');
  if (lf.contains('\r') ||
      text.contains('\r\n') && lf.replaceAll('\n', '\r\n') != text) {
    throw GitError('混合换行文件无法安全还原。');
  }
  if (!current() ||
      expected != null && expected != lf ||
      await _readGitIndex(git, path) != raw ||
      !current()) {
    throw GitError('文档或索引已变化，请刷新后重新选择。');
  }
  return lf;
}

bool canUnstageGitLines(GitChangePreview item) =>
    item.source.staged &&
    !item.source.compare &&
    !item.source.openHead &&
    !item.source.entry.isConflict &&
    item.left?.readOnly == true &&
    item.right.readOnly &&
    canApplyGitHunk(item);

/// Return the new index text (LF) or null for a selection outside changes.
Future<String?> applyGitUnstageSelection(
  GitCli git,
  GitChangePreview preview,
  List<GitLineRange> selections, {
  required String? head,
  required num similarityThreshold,
  required bool Function() current,
}) async {
  Never stale() => throw GitError('暂存差异已变化，请刷新后重新选择。');
  if (!current() || head == null || !canUnstageGitLines(preview)) stale();
  final path = preview.path;
  final raw = await _readGitIndex(git, path);
  final bom = raw.startsWith('\ufeff') ? '\ufeff' : '';
  final text = raw.substring(bom.length);
  if (text != preview.right.text || !current()) stale();
  final original = preview.left!.text!;
  final crlf = text.contains('\r\n') ||
      !text.contains('\n') && original.contains('\r\n');
  String normalized(String source) {
    final lf = source.replaceAll('\r\n', '\n');
    if (lf.contains('\r') ||
        crlf && lf.replaceAll('\n', '\r\n') != source ||
        !crlf && lf != source) {
      throw GitError('换行格式不一致，无法安全取消暂存。');
    }
    return lf;
  }

  final index = normalized(text);
  final result =
      gitSelectedLines(normalized(original), index, selections, reverse: true);
  if (result == index) return null;
  final next = bom + (crlf ? result.replaceAll('\n', '\r\n') : result);
  await git.applyHunk(_patch(path, next, raw), reverse: true, current: current,
      verify: () async {
    if (!current()) return false;
    final status =
        await git.readStatus(similarityThreshold: similarityThreshold);
    final entry = status.entries.where((e) => e.path == path).firstOrNull;
    if (!current() ||
        status.head != head ||
        entry == null ||
        entry.isConflict ||
        entry.x != 'M') {
      return false;
    }
    final fresh = await GitChangePreview.open(git, entry,
        staged: true, head: head, similarityThreshold: similarityThreshold);
    return current() &&
        fresh.left?.uri == preview.left?.uri &&
        fresh.right.uri == preview.right.uri &&
        fresh.left?.text == original &&
        fresh.right.text == text &&
        fresh.patch == preview.patch &&
        await _readGitIndex(git, path) == raw;
  });
  return result;
}
