import 'dart:convert';

import '../editor/line_diff.dart';
import 'git_cli.dart';

typedef GitBlameCommit = ({
  String id,
  String author,
  String email,
  int timestamp,
  String subject,
});

/// All coordinates here are one-based. A trailing editor-only empty line
/// has no Git record, unlike an empty line terminated by a newline.
class GitBlameLine {
  const GitBlameLine._(this.commit, this.path, this.originalLine, this.staged);
  static const working = GitBlameLine._(null, null, null, false);
  static const index = GitBlameLine._(null, null, null, true);
  final GitBlameCommit? commit;
  final String? path;
  final int? originalLine;
  final bool staged;
}

class GitBlameBase {
  GitBlameBase._(this.head, this.index, this.lines);
  final String head, index;
  final List<GitBlameLine> lines;
}

int _count(String text) =>
    '\n'.allMatches(text).length +
    (text.isEmpty || text.endsWith('\n') ? 0 : 1);

String _filename(String raw) {
  if (!raw.startsWith('"')) return raw;
  if (!raw.endsWith('"') || raw.length < 2) throw const FormatException();
  final bytes = utf8.encode(raw.substring(1, raw.length - 1));
  final out = <int>[];
  const escaped = {
    97: 7,
    98: 8,
    116: 9,
    110: 10,
    118: 11,
    102: 12,
    114: 13,
    34: 34,
    92: 92
  };
  for (var i = 0; i < bytes.length; i++) {
    if (bytes[i] != 92) {
      out.add(bytes[i]);
      continue;
    }
    if (++i == bytes.length) throw const FormatException();
    final value = escaped[bytes[i]];
    if (value != null) {
      out.add(value);
      continue;
    }
    if (i + 3 > bytes.length) throw const FormatException();
    final octal = int.parse(String.fromCharCodes(bytes, i, i + 3), radix: 8);
    if (octal < 0 || octal > 255) throw const FormatException();
    out.add(octal);
    i += 2;
  }
  return utf8.decode(out);
}

/// Incremental output can arrive out of file order. Later ranges of the
/// same commit omit author metadata but still supply a filename.
GitBlameBase parseGitBlame(GitBlameRaw data) {
  final count = _count(data.head);
  if (count > 8192) throw const FormatException();
  final lines = List<GitBlameLine?>.filled(count, null);
  final commits = <String, GitBlameCommit>{};
  final header = RegExp(r'^([0-9a-f]{40}|[0-9a-f]{64}) (\d+) (\d+) (\d+)$');
  final rows = LineSplitter.split(data.incremental).iterator;
  while (rows.moveNext()) {
    final match = header.firstMatch(rows.current);
    if (match == null) throw const FormatException();
    final id = match[1]!;
    final source = int.parse(match[2]!);
    final start = int.parse(match[3]!) - 1;
    final size = int.parse(match[4]!);
    if (source < 1 || start < 0 || size < 1 || start > count - size) {
      throw const FormatException();
    }
    String? author, email, subject, path;
    int? timestamp;
    while (rows.moveNext()) {
      final s = rows.current;
      if (s.startsWith('filename ')) {
        path = _filename(s.substring(9));
        break;
      }
      if (s.startsWith('author ')) author = s.substring(7);
      if (s.startsWith('author-mail <') && s.endsWith('>')) {
        email = s.substring(13, s.length - 1);
      }
      if (s.startsWith('author-time ')) timestamp = int.parse(s.substring(12));
      if (s.startsWith('summary ')) subject = s.substring(8);
    }
    if (path == null || path.isEmpty) throw const FormatException();
    var commit = commits[id];
    if (commit == null) {
      if (author == null || email == null || timestamp == null) {
        throw const FormatException();
      }
      commit = commits[id] = (
        id: id,
        author: author,
        email: email,
        timestamp: timestamp,
        subject: subject ?? ''
      );
    }
    for (var i = 0; i < size; i++) {
      if (lines[start + i] != null) throw const FormatException();
      lines[start + i] = GitBlameLine._(commit, path, source + i, false);
    }
  }
  if (lines.contains(null)) throw const FormatException();
  return GitBlameBase._(
      data.head, data.index, List.unmodifiable(lines.cast<GitBlameLine>()));
}

/// The editor supplies the live buffer, including unsaved insertions.
/// Index -> buffer wins over HEAD -> buffer for overlapping changes.
List<GitBlameLine> projectGitBlame(({GitBlameBase base, String text}) input) {
  final base = input.base;
  final text = input.text.replaceAll('\r\n', '\n');
  final length = _count(text);
  if (length > 8192 ||
      text.length > GitBlameReader.maxSize ||
      text.contains('\x00')) {
    throw const FormatException();
  }
  if (text == base.head && base.index == text) return base.lines;
  const options = LineDiffOptions(ignoreTrimWhitespace: false);
  final total = computeLineDiff(base.head, text, options: options);
  final primary = base.index == base.head
      ? total
      : computeLineDiff(base.index, text, options: options);
  if (total.isApproximate || primary.isApproximate) {
    throw const FormatException();
  }
  final lines = List<GitBlameLine>.filled(length, GitBlameLine.index);
  int delta = 0, next = 1;
  void unchanged(int end) {
    for (; next < end && next <= length; next++) {
      final at = next - 1 + delta;
      if (at >= 0 && at < base.lines.length) lines[next - 1] = base.lines[at];
    }
  }

  for (final h in total.hunks) {
    unchanged(h.modifiedStartLine);
    next = h.modifiedEndLineExclusive;
    delta += h.originalLineCount - h.modifiedLineCount;
  }
  unchanged(length + 1);
  for (final h in primary.hunks) {
    for (var i = h.modifiedStartLine;
        i < h.modifiedEndLineExclusive && i <= length;
        i++) {
      lines[i - 1] = GitBlameLine.working;
    }
  }
  return List.unmodifiable(lines);
}
