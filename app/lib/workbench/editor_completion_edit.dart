import '../bridge/alula_core.dart';
import 'editor_suggest.dart';

typedef CompletionRange = ({int start, int end});
typedef CompletionTextEdit = ({CompletionRange range, String text});
typedef CompletionCommand = ({String name, List<Object?> arguments});

class CompletionApplyException implements Exception {
  const CompletionApplyException(this.message);
  final String message;
}

class CompletionEdit {
  const CompletionEdit(this.main, this.additional, this.command);
  final CompletionTextEdit main;
  final List<CompletionTextEdit> additional;
  final CompletionCommand? command;
}

bool hasVersionedCompletionEdit(SuggestCandidate candidate) =>
    candidate.typeScript?.hasAction == true || const [
      'textEdit',
      'additionalTextEdits',
      'command'
    ].any(candidate.metadata.containsKey);

CompletionEdit completionEdit(
  SuggestCandidate candidate,
  AlulaDoc document, {
  required int version,
  required CompletionRange fallback,
  required int caret,
  required bool replace,
  List<Map<String, Object?>>? nativeAdditionalEdits,
}) {
  int offset(Object? payload) {
    if (payload case {'line': final int line, 'character': final int column}
        when line >= 0 && column >= 0) {
      final result = document.positionOffset(line, column);
      if (result.version == version &&
          result.line == line &&
          result.character == column) {
        return result.offsetUtf16;
      }
    }
    throw const CompletionApplyException('补全位置无效或已过期');
  }

  CompletionRange range(Object? payload, {bool main = false}) {
    if (payload case {'start': final Map start, 'end': final Map end}) {
      final from = offset(start);
      final to = offset(end);
      if (from <= to &&
          (!main ||
              (start['line'] == end['line'] && from <= caret && caret <= to))) {
        return (start: from, end: to);
      }
    }
    throw const CompletionApplyException('补全范围无效');
  }

  final metadata = candidate.metadata;
  var selectedRange = fallback;
  var insertion = candidate.insertText;
  if (metadata.containsKey('textEdit')) {
    final edit = metadata['textEdit'];
    if (edit case {'newText': final String text}) {
      insertion = text;
      if (edit case {'range': final Object regular}) {
        selectedRange = range(regular, main: true);
      } else if (edit
          case {
            'insert': final Object insert,
            'replace': final Object replacement
          }) {
        final insertRange = range(insert, main: true);
        final replacementRange = range(replacement, main: true);
        if (insertRange.start != replacementRange.start ||
            insertRange.end > replacementRange.end) {
          throw const CompletionApplyException('插入和替换范围不兼容');
        }
        selectedRange = replace ? replacementRange : insertRange;
      } else {
        throw const CompletionApplyException('缺少补全编辑范围');
      }
    } else {
      throw const CompletionApplyException('缺少补全编辑文本');
    }
  }
  final additional = <CompletionTextEdit>[];
  if (nativeAdditionalEdits != null || metadata.containsKey('additionalTextEdits')) {
    final edits = nativeAdditionalEdits ?? metadata['additionalTextEdits'];
    if (edits is! List || edits.length > 64) {
      throw const CompletionApplyException('附加补全编辑数量或格式无效');
    }
    for (final edit in edits) {
      if (edit
          case {'range': final Object bounds, 'newText': final String text}) {
        additional.add((range: range(bounds), text: text));
      } else {
        throw const CompletionApplyException('附加补全编辑格式无效');
      }
    }
  }

  CompletionCommand? command;
  if (metadata.containsKey('command')) {
    if (metadata['command']
        case {
          'command': final String name,
        } when name.isNotEmpty) {
      final arguments = (metadata['command'] as Map)['arguments'];
      if (arguments != null && arguments is! List) {
        throw const CompletionApplyException('接受后命令参数无效');
      }
      command = (
        name: name,
        arguments:
            arguments == null ? const [] : List<Object?>.of(arguments as List),
      );
    } else {
      throw const CompletionApplyException('接受后命令无效');
    }
  }
  return CompletionEdit(
      (range: selectedRange, text: insertion), additional, command);
}

class PlannedCompletionEdit {
  const PlannedCompletionEdit({
    required this.forward,
    required this.inverse,
    required this.insertionStart,
  });
  final List<TextOp> forward;
  final List<TextOp> inverse;
  final int insertionStart;
}

PlannedCompletionEdit planCompletionEdit(
  CompletionEdit edit,
  String expandedText,
  String Function(CompletionRange) read, {
  required int documentLength,
}) {
  final entries = [
    (edit: (range: edit.main.range, text: expandedText), main: true),
    for (final additional in edit.additional) (edit: additional, main: false),
  ]..sort(
      (left, right) => left.edit.range.start.compareTo(right.edit.range.start));
  CompletionRange? previous;
  var units = 0;
  var insertionStart = edit.main.range.start;
  for (final entry in entries) {
    final bounds = entry.edit.range;
    if (bounds.start < 0 ||
        bounds.start > bounds.end ||
        bounds.end > documentLength) {
      throw const CompletionApplyException('补全编辑超出文档范围');
    }
    if (previous != null &&
        (bounds.start < previous.end || bounds.start == previous.start)) {
      throw const CompletionApplyException('补全编辑范围冲突');
    }
    previous = bounds;
    units += bounds.end - bounds.start + entry.edit.text.length;
    if (units > 64 * 1024) {
      throw const CompletionApplyException('补全编辑超过事务上限');
    }
    if (!entry.main && bounds.end <= edit.main.range.start) {
      insertionStart += entry.edit.text.length - (bounds.end - bounds.start);
    }
  }

  final changes = [
    for (final entry in entries)
      (
        start: entry.edit.range.start,
        previous: read(entry.edit.range),
        next: entry.edit.text,
      ),
  ].where((change) => change.previous != change.next).toList(growable: false);
  List<TextOp> replace(int start, String previous, String next) => [
        if (previous.isNotEmpty) TextOp.delete(start, previous.length),
        if (next.isNotEmpty) TextOp.insert(start, next),
      ];
  return PlannedCompletionEdit(
    forward: [
      for (final change in changes.reversed)
        ...replace(change.start, change.previous, change.next),
    ],
    inverse: [
      for (final change in changes)
        ...replace(change.start, change.next, change.previous),
    ],
    insertionStart: insertionStart,
  );
}
