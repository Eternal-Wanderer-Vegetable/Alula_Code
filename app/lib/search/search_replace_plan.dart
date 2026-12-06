import 'dart:async';
import 'dart:isolate';

import '../editor/find_replace.dart';
import '../editor/workspace_edit.dart';
import '../editor/workspace_search_decorations.dart';
import 'search_service.dart';

typedef SearchReplacementSource = ({
  WorkspaceDocumentSnapshot snapshot,
  List<SearchHit> hits,
});

typedef SearchReplacementOptions = ({
  String query,
  String replacement,
  bool isRegExp,
  bool caseSensitive,
  bool preserveCase,
});

// Bound the source retained by the preview, including all selected documents.
const maxSearchReplacementUtf16 = 8 * 1024 * 1024;

Future<WorkspaceEdit?> prepareSearchReplacement({
  required List<SearchReplacementSource> sources,
  required SearchReplacementOptions options,
  required Future<void> cancelSignal,
}) async {
  if (options.isRegExp && options.query.length > maxFindRegexPatternUtf16) {
    throw const WorkspaceEditException('正则表达式超过长度限制。');
  }
  final port = ReceivePort();
  Isolate? worker;
  try {
    worker = await Isolate.spawn(
      _runSearchReplacement,
      (port.sendPort, sources, options),
    );
    final result = await Future.any<Object?>([
      port.first.timeout(const Duration(seconds: 2)),
      cancelSignal.then((_) => null),
    ]);
    if (result is WorkspaceEditException) throw result;
    return result as WorkspaceEdit?;
  } on TimeoutException {
    throw const WorkspaceEditException('生成替换预览超时。');
  } finally {
    worker?.kill(priority: Isolate.immediate);
    port.close();
  }
}

void _runSearchReplacement(
    (
      SendPort,
      List<SearchReplacementSource>,
      SearchReplacementOptions,
    ) request) {
  final (port, sources, options) = request;
  try {
    final regex = options.isRegExp
        ? RegExp(options.query.replaceAll('\r\n', '\n'),
            unicode: true,
            multiLine: true,
            caseSensitive: options.caseSensitive)
        : null;
    final expand = regex == null
        ? null
        : compileSearchRegexReplacement(options.replacement,
            preserveCase: options.preserveCase);
    var replacementUnits = 0;
    final documents = <WorkspaceDocumentEdit>[];
    for (final source in sources) {
      final text = source.snapshot.text;
      final lines = [0];
      for (var i = 0; i < text.length; i++) {
        if (text.codeUnitAt(i) == 10) lines.add(i + 1);
      }
      WorkspaceTextPosition position(int startLine, int offset) {
        var line = startLine;
        while (line + 1 < lines.length && lines[line + 1] <= offset) {
          line++;
        }
        return WorkspaceTextPosition(line, offset - lines[line]);
      }

      Never changed(SearchHit hit) =>
          throw WorkspaceEditException('匹配已变化或无法验证，请重新搜索：${hit.path}');
      final edits = <WorkspaceTextEdit>[];
      for (final hit in source.hits) {
        final row = hit.line - 1;
        if (row < 0 || row >= lines.length || hit.matchRanges.isEmpty) {
          changed(hit);
        }
        final start = lines[row];
        final expected = hit.lineText.replaceAll('\r\n', '\n');
        final end = start + expected.length;
        if (end > text.length ||
            !text.startsWith(expected, start) ||
            (!expected.endsWith('\n') &&
                end < text.length &&
                text.codeUnitAt(end) != 10)) {
          changed(hit);
        }
        final verified = projectWorkspaceSearchHit(hit, expected);
        if (verified == null) changed(hit);
        for (final range in verified.matchRanges) {
          final from = start + range.startUtf16;
          final to = start + range.endUtf16;
          if (from < start || to < from || to > end) changed(hit);
          final original = text.substring(from, to);
          final String replacement;
          if (regex == null) {
            replacement = options.preserveCase
                ? buildPreserveCaseReplacement(original, options.replacement)
                : options.replacement;
          } else {
            final match = regex.matchAsPrefix(text, from);
            if (match is! RegExpMatch || match.end != to) changed(hit);
            replacement = expand!(match);
          }
          if (original == replacement) continue;
          replacementUnits += replacement.length;
          if (replacementUnits > maxSearchReplacementUtf16) {
            throw const WorkspaceEditException('替换文本超过预览上限，请缩小搜索范围。');
          }
          edits.add(WorkspaceTextEdit(
            range: WorkspaceTextRange(
              start: position(row, from),
              end: position(row, to),
            ),
            newText: replacement,
          ));
        }
      }
      if (edits.isNotEmpty) {
        documents.add(WorkspaceDocumentEdit(
          uri: source.snapshot.uri,
          version: source.snapshot.version,
          edits: List.unmodifiable(edits),
        ));
      }
    }
    final edit = WorkspaceEdit(List.unmodifiable(documents));
    if (documents.isNotEmpty) {
      const WorkspaceEditPlanner()
          .plan(edit, sources.map((source) => source.snapshot));
    }
    port.send(edit);
  } on WorkspaceEditException catch (error) {
    port.send(error);
  } catch (error) {
    port.send(WorkspaceEditException('无法生成替换预览：$error'));
  }
}
