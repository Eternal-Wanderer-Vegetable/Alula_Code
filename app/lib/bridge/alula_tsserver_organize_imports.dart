part of 'alula_core.dart';

typedef TypeScriptOrganizeImportsOptions = ({
  String mode,
  TypeScriptCompletionOptions configuration,
});

typedef TypeScriptDocumentEdit = ({
  int line,
  int column,
  int endLine,
  int endColumn,
  String text,
});

({int line, int column})? _tsEditPosition(
  AlulaDoc document,
  int version,
  int line,
  int column,
) {
  try {
    final position = document.positionOffset(line, column);
    if (position.version != version || position.line != line) return null;
    if (position.character == column) return (line: line, column: column);

    // An offset after the newline can still be reported on the previous line.
    final boundary = document.lineBoundary(position.offsetUtf16);
    if (boundary.version != version ||
        boundary.endUtf16 != position.offsetUtf16) {
      return null;
    }
    final next = document.positionOffset(line + 1, 0);
    final newlineLength = next.offsetUtf16 - position.offsetUtf16;
    return next.version == version &&
            next.line == line + 1 &&
            newlineLength > 0 &&
            newlineLength <= 2 &&
            column == position.character + newlineLength
        ? (line: next.line, column: next.character)
        : null;
  } on AlulaException {
    return null;
  }
}

TypeScriptDocumentEdit? _tsDocumentEdit(
  Object? value,
  AlulaDoc document,
  int version,
) {
  final span = _tsCompletionSpan(value);
  if (span == null || value is! Map || value['newText'] is! String) return null;
  final start = _tsEditPosition(document, version, span.line, span.column);
  final end = _tsEditPosition(document, version, span.endLine, span.endColumn);
  if (start == null || end == null) return null;
  return (
    line: start.line,
    column: start.column,
    endLine: end.line,
    endColumn: end.column,
    text: (value['newText'] as String).replaceAll('\r\n', '\n'),
  );
}

List<TypeScriptDocumentEdit>? typeScriptOrganizeImportsEdits(
  Object? body, {
  required AlulaDoc document,
  required int version,
  required bool Function(String) isDocument,
}) {
  if (body is! List) return null;
  if (body.isEmpty) return const [];
  if (body.length != 1) return null;
  final file = body.single;
  if (file
      case {
        'fileName': final String path,
        'textChanges': final List changes,
      }
      when file['isNewFile'] != true &&
          isDocument(path) &&
          changes.length <= 4096) {
    final edits = <TypeScriptDocumentEdit>[];
    for (final change in changes) {
      final edit = _tsDocumentEdit(change, document, version);
      if (edit == null) return null;
      edits.add(edit);
    }
    return edits;
  }
  return null;
}
