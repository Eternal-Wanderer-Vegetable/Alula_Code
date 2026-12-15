import 'package:flutter/foundation.dart';

import '../bridge/alula_core.dart';

const int maxEditorTextDragUtf16 = 65536;

enum EditorTextDropOperation { move, copy }

@immutable
class EditorTextDragSelection {
  const EditorTextDragSelection({
    required this.documentId,
    required this.documentVersion,
    required this.startUtf16,
    required this.endUtf16,
  });

  static const String localDataKind = 'alula.editorTextSelection.v1';

  final int documentId;
  final int documentVersion;
  final int startUtf16;
  final int endUtf16;

  int get lengthUtf16 => endUtf16 - startUtf16;

  @override
  bool operator ==(Object other) =>
      other is EditorTextDragSelection &&
      other.documentId == documentId &&
      other.documentVersion == documentVersion &&
      other.startUtf16 == startUtf16 &&
      other.endUtf16 == endUtf16;

  @override
  int get hashCode => Object.hash(
        documentId,
        documentVersion,
        startUtf16,
        endUtf16,
      );

  Map<String, Object?> toLocalData() => {
        'kind': localDataKind,
        'documentId': documentId,
        'documentVersion': documentVersion,
        'startUtf16': startUtf16,
        'endUtf16': endUtf16,
      };

  static EditorTextDragSelection? tryParseLocalData(Object? value) {
    if (value is! Map) return null;
    final kind = value['kind'];
    final documentId = value['documentId'];
    final documentVersion = value['documentVersion'];
    final startUtf16 = value['startUtf16'];
    final endUtf16 = value['endUtf16'];
    if (kind != localDataKind ||
        documentId is! int ||
        documentVersion is! int ||
        startUtf16 is! int ||
        endUtf16 is! int ||
        documentVersion <= 0 ||
        startUtf16 < 0 ||
        endUtf16 <= startUtf16 ||
        endUtf16 - startUtf16 > maxEditorTextDragUtf16) {
      return null;
    }
    return EditorTextDragSelection(
      documentId: documentId,
      documentVersion: documentVersion,
      startUtf16: startUtf16,
      endUtf16: endUtf16,
    );
  }
}

@immutable
class EditorTextDragPayload {
  const EditorTextDragPayload({
    required this.selection,
    required this.selectedText,
    required this.token,
  });

  static const String selectedTextKey = 'selectedText';
  static const String tokenKey = 'token';

  final EditorTextDragSelection selection;
  final String selectedText;
  final int token;

  Map<String, Object?> toLocalData() => {
        ...selection.toLocalData(),
        selectedTextKey: selectedText,
        tokenKey: token,
      };

  static EditorTextDragPayload? tryParseLocalData(Object? value) {
    if (value is! Map) return null;
    final selection = EditorTextDragSelection.tryParseLocalData(value);
    final selectedText = value[selectedTextKey];
    final token = value[tokenKey];
    if (selection == null ||
        selectedText is! String ||
        selectedText.length != selection.lengthUtf16 ||
        token is! int ||
        token <= 0) {
      return null;
    }
    return EditorTextDragPayload(
      selection: selection,
      selectedText: selectedText,
      token: token,
    );
  }
}

@immutable
class EditorTextDragDropRequest {
  const EditorTextDragDropRequest({
    required this.payload,
    required this.targetDocumentId,
    required this.targetDocumentVersion,
    required this.targetOffsetUtf16,
    required this.operation,
  });

  final EditorTextDragPayload payload;
  final int targetDocumentId;
  final int targetDocumentVersion;
  final int targetOffsetUtf16;
  final EditorTextDropOperation operation;
}

@immutable
class EditorExternalTextDropTarget {
  const EditorExternalTextDropTarget({
    required this.targetDocumentId,
    required this.targetDocumentVersion,
    required this.targetOffsetUtf16,
  });

  final int targetDocumentId;
  final int targetDocumentVersion;
  final int targetOffsetUtf16;
}

@immutable
class EditorExternalTextDropRequest {
  const EditorExternalTextDropRequest({
    required this.externalTextTarget,
    required this.plainText,
    this.fileUris = const [],
  });

  final EditorExternalTextDropTarget externalTextTarget;
  final String plainText;
  final List<Uri> fileUris;
}

@immutable
class EditorExternalTextDropPlan {
  const EditorExternalTextDropPlan({
    required this.plainText,
    required this.forwardOperations,
    required this.inverseOperations,
    required this.caretAfterInsertUtf16,
    required this.resultLengthUtf16,
  });

  final String plainText;
  final List<TextOp> forwardOperations;
  final List<TextOp> inverseOperations;
  final int caretAfterInsertUtf16;
  final int resultLengthUtf16;
}

/// Plans one bounded plain-text insertion from an external drag source.
/// Document offsets and limits use UTF-16 code units.
EditorExternalTextDropPlan? planEditorExternalPlainTextDrop({
  required int targetDocumentId,
  required int targetDocumentVersion,
  required int currentDocumentId,
  required int currentDocumentVersion,
  required int targetDocumentLengthUtf16,
  required int targetOffsetUtf16,
  required String text,
}) {
  if (targetDocumentId != currentDocumentId ||
      targetDocumentVersion <= 0 ||
      targetDocumentVersion != currentDocumentVersion ||
      targetDocumentLengthUtf16 < 0 ||
      targetOffsetUtf16 < 0 ||
      targetOffsetUtf16 > targetDocumentLengthUtf16 ||
      text.isEmpty ||
      text.length > maxEditorTextDragUtf16 ||
      !_hasValidUtf16(text)) {
    return null;
  }

  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (normalized.isEmpty || normalized.length > maxEditorTextDragUtf16) {
    return null;
  }
  final insertedLength = normalized.length;
  return EditorExternalTextDropPlan(
    plainText: normalized,
    forwardOperations: [TextOp.insert(targetOffsetUtf16, normalized)],
    inverseOperations: [TextOp.delete(targetOffsetUtf16, insertedLength)],
    caretAfterInsertUtf16: targetOffsetUtf16 + insertedLength,
    resultLengthUtf16: targetDocumentLengthUtf16 + insertedLength,
  );
}

bool _hasValidUtf16(String text) {
  for (var index = 0; index < text.length; index++) {
    final unit = text.codeUnitAt(index);
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (index + 1 >= text.length) return false;
      final next = text.codeUnitAt(index + 1);
      if (next < 0xDC00 || next > 0xDFFF) return false;
      index++;
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return false;
    }
  }
  return true;
}

@immutable
class EditorTextDragEditPlan {
  const EditorTextDragEditPlan({
    required this.forward,
    required this.inverse,
    required this.insertOffsetUtf16,
    required this.afterCaretUtf16,
    required this.resultLengthUtf16,
  });

  final List<TextOp> forward;
  final List<TextOp> inverse;
  final int insertOffsetUtf16;
  final int afterCaretUtf16;
  final int resultLengthUtf16;
}

/// Plans a bounded, single-document drag edit. All offsets are UTF-16 units.
/// The returned operation lists are sequential: each operation uses offsets in
/// the text produced by the preceding operation.
EditorTextDragEditPlan? planSameDocumentTextDrag({
  required EditorTextDragSelection source,
  required int targetDocumentId,
  required int targetDocumentVersion,
  required int targetDocumentLengthUtf16,
  required int targetOffsetUtf16,
  required String selectedText,
  required EditorTextDropOperation operation,
}) {
  final sourceLength = source.lengthUtf16;
  if (source.documentId != targetDocumentId ||
      source.documentVersion != targetDocumentVersion ||
      targetDocumentVersion <= 0 ||
      source.startUtf16 < 0 ||
      source.endUtf16 > targetDocumentLengthUtf16 ||
      targetOffsetUtf16 < 0 ||
      targetOffsetUtf16 > targetDocumentLengthUtf16 ||
      sourceLength <= 0 ||
      sourceLength > maxEditorTextDragUtf16 ||
      selectedText.length != sourceLength) {
    return null;
  }

  final targetInsideSource = targetOffsetUtf16 > source.startUtf16 &&
      targetOffsetUtf16 < source.endUtf16;
  if (targetInsideSource) return null;

  if (operation == EditorTextDropOperation.copy) {
    return EditorTextDragEditPlan(
      forward: [TextOp.insert(targetOffsetUtf16, selectedText)],
      inverse: [TextOp.delete(targetOffsetUtf16, sourceLength)],
      insertOffsetUtf16: targetOffsetUtf16,
      afterCaretUtf16: targetOffsetUtf16 + sourceLength,
      resultLengthUtf16: targetDocumentLengthUtf16 + sourceLength,
    );
  }

  if (targetOffsetUtf16 == source.startUtf16 ||
      targetOffsetUtf16 == source.endUtf16) {
    return null;
  }

  final insertOffset = targetOffsetUtf16 < source.startUtf16
      ? targetOffsetUtf16
      : targetOffsetUtf16 - sourceLength;
  final forward = targetOffsetUtf16 < source.startUtf16
      ? <TextOp>[
          TextOp.insert(insertOffset, selectedText),
          TextOp.delete(source.startUtf16 + sourceLength, sourceLength),
        ]
      : <TextOp>[
          TextOp.delete(source.startUtf16, sourceLength),
          TextOp.insert(insertOffset, selectedText),
        ];
  return EditorTextDragEditPlan(
    forward: forward,
    inverse: [
      TextOp.delete(insertOffset, sourceLength),
      TextOp.insert(source.startUtf16, selectedText),
    ],
    insertOffsetUtf16: insertOffset,
    afterCaretUtf16: insertOffset + sourceLength,
    resultLengthUtf16: targetDocumentLengthUtf16,
  );
}

@immutable
class EditorCrossDocumentTextMovePlan {
  const EditorCrossDocumentTextMovePlan({
    required this.sourceForwardOperations,
    required this.sourceInverseOperations,
    required this.targetForwardOperations,
    required this.targetInverseOperations,
    required this.sourceCaretUtf16,
    required this.targetCaretUtf16,
    required this.sourceResultLengthUtf16,
    required this.targetResultLengthUtf16,
  });

  final List<TextOp> sourceForwardOperations;
  final List<TextOp> sourceInverseOperations;
  final List<TextOp> targetForwardOperations;
  final List<TextOp> targetInverseOperations;
  final int sourceCaretUtf16;
  final int targetCaretUtf16;
  final int sourceResultLengthUtf16;
  final int targetResultLengthUtf16;
}

/// Plans both sides of an atomic cross-document text move. Versions, offsets,
/// and lengths use UTF-16 code units.
EditorCrossDocumentTextMovePlan? planEditorCrossDocumentTextMove({
  required EditorTextDragDropRequest request,
  required int currentSourceDocumentId,
  required int currentSourceDocumentVersion,
  required int sourceDocumentLengthUtf16,
  required String currentSourceText,
  required int currentTargetDocumentId,
  required int currentTargetDocumentVersion,
  required int targetDocumentLengthUtf16,
}) {
  final source = request.payload.selection;
  final selectedText = request.payload.selectedText;
  final sourceLength = source.lengthUtf16;
  if (request.operation != EditorTextDropOperation.move ||
      source.documentId == request.targetDocumentId ||
      source.documentId != currentSourceDocumentId ||
      source.documentVersion <= 0 ||
      source.documentVersion != currentSourceDocumentVersion ||
      source.startUtf16 < 0 ||
      sourceDocumentLengthUtf16 < 0 ||
      source.endUtf16 > sourceDocumentLengthUtf16 ||
      sourceLength <= 0 ||
      sourceLength > maxEditorTextDragUtf16 ||
      selectedText.length != sourceLength ||
      selectedText != currentSourceText ||
      !_hasValidUtf16(selectedText) ||
      request.targetDocumentId != currentTargetDocumentId ||
      request.targetDocumentVersion <= 0 ||
      request.targetDocumentVersion != currentTargetDocumentVersion ||
      targetDocumentLengthUtf16 < 0 ||
      request.targetOffsetUtf16 < 0 ||
      request.targetOffsetUtf16 > targetDocumentLengthUtf16) {
    return null;
  }

  final sourceStart = source.startUtf16;
  final targetOffset = request.targetOffsetUtf16;
  return EditorCrossDocumentTextMovePlan(
    sourceForwardOperations: [TextOp.delete(sourceStart, sourceLength)],
    sourceInverseOperations: [TextOp.insert(sourceStart, selectedText)],
    targetForwardOperations: [TextOp.insert(targetOffset, selectedText)],
    targetInverseOperations: [TextOp.delete(targetOffset, sourceLength)],
    sourceCaretUtf16: sourceStart,
    targetCaretUtf16: targetOffset + sourceLength,
    sourceResultLengthUtf16: sourceDocumentLengthUtf16 - sourceLength,
    targetResultLengthUtf16: targetDocumentLengthUtf16 + sourceLength,
  );
}

/// Plans a copy from one open Rust document into another. Cross-document
/// moves are handled separately so both documents can be committed atomically.
EditorTextDragEditPlan? planEditorCrossDocumentTextCopy({
  required EditorTextDragDropRequest request,
  required int currentSourceDocumentId,
  required int currentSourceDocumentVersion,
  required int sourceDocumentLengthUtf16,
  required String currentSourceText,
  required int currentTargetDocumentId,
  required int currentTargetDocumentVersion,
  required int targetDocumentLengthUtf16,
}) {
  final source = request.payload.selection;
  final selectedText = request.payload.selectedText;
  final sourceLength = source.lengthUtf16;
  if (request.operation != EditorTextDropOperation.copy ||
      source.documentId == request.targetDocumentId ||
      source.documentId != currentSourceDocumentId ||
      source.documentVersion <= 0 ||
      source.documentVersion != currentSourceDocumentVersion ||
      source.startUtf16 < 0 ||
      sourceDocumentLengthUtf16 < 0 ||
      source.endUtf16 > sourceDocumentLengthUtf16 ||
      sourceLength <= 0 ||
      sourceLength > maxEditorTextDragUtf16 ||
      selectedText.length != sourceLength ||
      selectedText != currentSourceText ||
      !_hasValidUtf16(selectedText) ||
      request.targetDocumentId != currentTargetDocumentId ||
      request.targetDocumentVersion <= 0 ||
      request.targetDocumentVersion != currentTargetDocumentVersion ||
      targetDocumentLengthUtf16 < 0 ||
      request.targetOffsetUtf16 < 0 ||
      request.targetOffsetUtf16 > targetDocumentLengthUtf16) {
    return null;
  }

  return EditorTextDragEditPlan(
    forward: [TextOp.insert(request.targetOffsetUtf16, selectedText)],
    inverse: [TextOp.delete(request.targetOffsetUtf16, sourceLength)],
    insertOffsetUtf16: request.targetOffsetUtf16,
    afterCaretUtf16: request.targetOffsetUtf16 + sourceLength,
    resultLengthUtf16: targetDocumentLengthUtf16 + sourceLength,
  );
}
