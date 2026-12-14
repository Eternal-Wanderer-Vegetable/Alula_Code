/// Validation and UTF-16 range planning for atomic multi-document edits.
library;

import '../bridge/alula_core.dart';

class WorkspaceTextPosition {
  const WorkspaceTextPosition(this.line, this.character);

  final int line;
  final int character;
}

class WorkspaceTextRange {
  const WorkspaceTextRange({required this.start, required this.end});

  final WorkspaceTextPosition start;
  final WorkspaceTextPosition end;
}

class WorkspaceEditAnnotation {
  const WorkspaceEditAnnotation({
    required this.id,
    required this.label,
    this.description,
    this.needsConfirmation = false,
  });

  final String id;
  final String label;
  final String? description;
  final bool needsConfirmation;
}

class WorkspaceTextEdit {
  const WorkspaceTextEdit({
    required this.range,
    required this.newText,
    this.annotation,
  });

  final WorkspaceTextRange range;
  final String newText;
  final WorkspaceEditAnnotation? annotation;
}

sealed class WorkspaceEditChange {
  const WorkspaceEditChange();
}

class WorkspaceDocumentEdit extends WorkspaceEditChange {
  const WorkspaceDocumentEdit({
    required this.uri,
    required this.edits,
    this.version,
  });

  final String uri;
  final int? version;
  final List<WorkspaceTextEdit> edits;
}

enum WorkspaceResourceOperation { create, rename, delete }

class WorkspaceResourceEdit extends WorkspaceEditChange {
  const WorkspaceResourceEdit({
    required this.operation,
    required this.uri,
    this.newUri,
    this.overwrite = false,
    this.ignoreIfExists = false,
    this.ignoreIfNotExists = false,
    this.recursive = false,
    this.annotation,
  });

  final WorkspaceResourceOperation operation;
  final String uri;
  final String? newUri;
  final bool overwrite;
  final bool ignoreIfExists;
  final bool ignoreIfNotExists;
  final bool recursive;
  final WorkspaceEditAnnotation? annotation;
}

class WorkspaceEdit {
  const WorkspaceEdit(this.documents, {this.transactionId})
      : _orderedChanges = null;

  factory WorkspaceEdit.ordered(
    List<WorkspaceEditChange> changes, {
    String? transactionId,
  }) {
    final frozen = List<WorkspaceEditChange>.unmodifiable([
      for (final change in changes)
        if (change
            case WorkspaceDocumentEdit(
              :final uri,
              :final version,
              :final edits
            ))
          WorkspaceDocumentEdit(
            uri: uri,
            version: version,
            edits: List.unmodifiable(edits),
          )
        else
          change,
    ]);
    return WorkspaceEdit._ordered(frozen, transactionId);
  }

  WorkspaceEdit._ordered(List<WorkspaceEditChange> changes, this.transactionId)
      : _orderedChanges = changes,
        documents =
            List.unmodifiable(changes.whereType<WorkspaceDocumentEdit>());

  List<WorkspaceEditChange> get orderedChanges => _orderedChanges ?? documents;
  bool get hasResourceChanges =>
      _orderedChanges?.any(
        (change) => change is WorkspaceResourceEdit,
      ) ??
      false;

  final List<WorkspaceEditChange>? _orderedChanges;

  /// Decodes an ordered LSP WorkspaceEdit. Text positions at this
  /// boundary are UTF-16, including for previously unopened documents.
  factory WorkspaceEdit.fromLspJson(Map<String, Object?> value) {
    Map<String, Object?> object(Object? source, String field) {
      if (source is Map<String, Object?>) return source;
      throw WorkspaceEditException('Invalid workspace edit field: $field.');
    }

    WorkspaceTextPosition position(Object? source) {
      final fields = object(source, 'position');
      final line = fields['line'];
      final character = fields['character'];
      if (line is! int ||
          character is! int ||
          line < 0 ||
          character < 0 ||
          line > 0x7fffffff ||
          character > 0x7fffffff) {
        throw const WorkspaceEditException('Invalid workspace edit position.');
      }
      return WorkspaceTextPosition(line, character);
    }

    final annotations = value.containsKey('changeAnnotations')
        ? object(value['changeAnnotations'], 'changeAnnotations')
        : const <String, Object?>{};
    final parsedAnnotations = <String, WorkspaceEditAnnotation>{};
    WorkspaceEditAnnotation annotation(String id) =>
        parsedAnnotations.putIfAbsent(id, () {
          final fields = object(annotations[id], 'changeAnnotations.$id');
          final label = fields['label'];
          final description = fields['description'];
          final confirmation = fields['needsConfirmation'];
          if (label is! String ||
              label.trim().isEmpty ||
              (description != null && description is! String) ||
              (confirmation != null && confirmation is! bool)) {
            throw WorkspaceEditException(
                'Invalid workspace edit annotation: $id.');
          }
          return WorkspaceEditAnnotation(
            id: id,
            label: label,
            description: description as String?,
            needsConfirmation: confirmation == true,
          );
        });

    List<WorkspaceTextEdit> edits(Object? source) {
      if (source is! List) {
        throw const WorkspaceEditException('Invalid workspace text edit list.');
      }
      return List.unmodifiable(source.map((entry) {
        final fields = object(entry, 'text edit');
        final range = object(fields['range'], 'range');
        final text = fields['newText'];
        final annotationId = fields['annotationId'];
        if (text is! String ||
            (fields.containsKey('annotationId') && annotationId is! String)) {
          throw const WorkspaceEditException('Invalid workspace text edit.');
        }
        return WorkspaceTextEdit(
          range: WorkspaceTextRange(
            start: position(range['start']),
            end: position(range['end']),
          ),
          newText: text,
          annotation: annotationId is String ? annotation(annotationId) : null,
        );
      }));
    }

    WorkspaceResourceEdit resource(Map<String, Object?> fields) {
      final kind = fields['kind'];
      final operation = switch (kind) {
        'create' => WorkspaceResourceOperation.create,
        'rename' => WorkspaceResourceOperation.rename,
        'delete' => WorkspaceResourceOperation.delete,
        _ => throw WorkspaceEditException(
            'Invalid workspace resource operation: $kind.'),
      };
      String uri(String key) {
        final value = fields[key];
        if (value is String && value.isNotEmpty) return value;
        throw WorkspaceEditException('Invalid workspace edit field: $key.');
      }

      final options = fields.containsKey('options')
          ? object(fields['options'], 'options')
          : const <String, Object?>{};
      bool flag(String key) {
        final value = options[key];
        if (!options.containsKey(key)) return false;
        if (value is bool) return value;
        throw WorkspaceEditException(
            'Invalid workspace resource option: $key.');
      }

      final annotationId = fields['annotationId'];
      if (fields.containsKey('annotationId') && annotationId is! String) {
        throw const WorkspaceEditException(
            'Invalid workspace resource annotation.');
      }
      final ignoreIfExists = flag('ignoreIfExists');
      return WorkspaceResourceEdit(
        operation: operation,
        uri: uri(
            operation == WorkspaceResourceOperation.rename ? 'oldUri' : 'uri'),
        newUri: operation == WorkspaceResourceOperation.rename
            ? uri('newUri')
            : null,
        overwrite: flag('overwrite'),
        ignoreIfExists: !options.containsKey('overwrite') && ignoreIfExists,
        ignoreIfNotExists: flag('ignoreIfNotExists'),
        recursive: flag('recursive'),
        annotation: annotationId is String ? annotation(annotationId) : null,
      );
    }

    final documents = <WorkspaceEditChange>[];
    if (value.containsKey('documentChanges')) {
      final changes = value['documentChanges'];
      if (changes is! List) {
        throw const WorkspaceEditException('Invalid documentChanges list.');
      }
      for (final change in changes) {
        final fields = object(change, 'documentChanges entry');
        if (fields.containsKey('kind')) {
          documents.add(resource(fields));
          continue;
        }
        final document = object(fields['textDocument'], 'textDocument');
        final uri = document['uri'];
        final version = document['version'];
        if (uri is! String ||
            uri.isEmpty ||
            (version != null &&
                (version is! int || version < 0 || version > 0x7fffffff))) {
          throw const WorkspaceEditException(
              'Invalid workspace edit document.');
        }
        documents.add(WorkspaceDocumentEdit(
          uri: uri,
          version: version as int?,
          edits: edits(fields['edits']),
        ));
      }
    } else if (value.containsKey('changes')) {
      for (final entry in object(value['changes'], 'changes').entries) {
        documents.add(WorkspaceDocumentEdit(
          uri: entry.key,
          edits: edits(entry.value),
        ));
      }
    }
    return WorkspaceEdit.ordered(documents);
  }

  final List<WorkspaceDocumentEdit> documents;
  final String? transactionId;
}

class WorkspaceDocumentSnapshot {
  const WorkspaceDocumentSnapshot({
    required this.id,
    required this.uri,
    required this.version,
    required this.text,
    this.writable = true,
    this.isOpen = true,
  });

  final int id;
  final String uri;
  final int version;
  final String text;
  final bool writable;
  final bool isOpen;
}

class PlannedWorkspaceDocumentEdit {
  const PlannedWorkspaceDocumentEdit({
    required this.id,
    required this.uri,
    required this.baseVersion,
    required this.before,
    required this.after,
    required this.ops,
  });

  final int id;
  final String uri;
  final int baseVersion;
  final String before;
  final String after;
  final List<TextOp> ops;
}

class WorkspaceEditPlan {
  const WorkspaceEditPlan(
      {required this.transactionId, required this.documents});

  final String transactionId;
  final List<PlannedWorkspaceDocumentEdit> documents;
}

class WorkspaceEditException implements Exception {
  const WorkspaceEditException(this.message);

  final String message;

  @override
  String toString() => 'WorkspaceEditException: $message';
}

class _ResolvedEdit {
  const _ResolvedEdit(this.start, this.end, this.newText);

  final int start;
  final int end;
  final String newText;
}

class _TextIndex {
  _TextIndex(this.text) {
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) {
        contentEnds.add(i > 0 && text.codeUnitAt(i - 1) == 0x0D ? i - 1 : i);
        lineStarts.add(i + 1);
      }
    }
    contentEnds.add(text.length);
  }

  final String text;
  final List<int> lineStarts = [0];
  final List<int> contentEnds = [];

  int offset(WorkspaceTextPosition position) {
    if (position.line < 0 || position.line >= lineStarts.length) {
      throw WorkspaceEditException('Line is out of bounds: ${position.line}.');
    }
    if (position.character < 0) {
      throw WorkspaceEditException(
        'Character is out of bounds: ${position.character}.',
      );
    }
    final lineStart = lineStarts[position.line];
    final lineEnd = contentEnds[position.line];
    final result = lineStart + position.character;
    if (result > lineEnd || result > text.length) {
      throw WorkspaceEditException(
        'Character ${position.character} exceeds line ${position.line}.',
      );
    }
    return result;
  }
}

class WorkspaceEditPlanner {
  const WorkspaceEditPlanner();

  WorkspaceEditPlan plan(
    WorkspaceEdit edit,
    Iterable<WorkspaceDocumentSnapshot> snapshots,
  ) {
    if (edit.hasResourceChanges) {
      throw const WorkspaceEditException(
          'Resource changes require an ordered transaction.');
    }
    if (edit.documents.isEmpty) {
      throw const WorkspaceEditException('The edit has no text documents.');
    }
    final byUri = <String, WorkspaceDocumentSnapshot>{};
    for (final snapshot in snapshots) {
      if (byUri.containsKey(snapshot.uri)) {
        throw WorkspaceEditException('Duplicate open URI: ${snapshot.uri}');
      }
      byUri[snapshot.uri] = snapshot;
    }

    final seenUris = <String>{};
    final planned = <PlannedWorkspaceDocumentEdit>[];
    for (final document in edit.documents) {
      if (!seenUris.add(document.uri)) {
        throw WorkspaceEditException('Duplicate edit URI: ${document.uri}');
      }
      final snapshot = byUri[document.uri];
      if (snapshot == null) {
        throw WorkspaceEditException('Document is not open: ${document.uri}');
      }
      if (!snapshot.writable) {
        throw WorkspaceEditException('Document is read-only: ${document.uri}');
      }
      if (document.version != null && !snapshot.isOpen) {
        throw WorkspaceEditException(
          'A versioned edit requires an open document: ${document.uri}.',
        );
      }
      if (document.version != null && document.version != snapshot.version) {
        throw WorkspaceEditException(
          'Version mismatch for ${document.uri}: '
          'edit v${document.version}, open v${snapshot.version}.',
        );
      }
      final index = _TextIndex(snapshot.text);
      final resolved = document.edits
          .map((textEdit) => _resolve(index, textEdit))
          .toList()
        ..sort((a, b) => a.start.compareTo(b.start));
      _validateNonOverlapping(document.uri, resolved);
      if (resolved.isEmpty ||
          resolved.every(
              (item) => item.start == item.end && item.newText.isEmpty)) {
        continue;
      }
      planned.add(PlannedWorkspaceDocumentEdit(
        id: snapshot.id,
        uri: snapshot.uri,
        baseVersion: snapshot.version,
        before: snapshot.text,
        after: _applyResolved(snapshot.text, resolved),
        ops: _toOps(resolved),
      ));
    }
    if (planned.isEmpty) {
      throw const WorkspaceEditException('The edit contains no changes.');
    }
    return WorkspaceEditPlan(
      transactionId: edit.transactionId ?? _newTransactionId(),
      documents: List.unmodifiable(planned),
    );
  }

  _ResolvedEdit _resolve(_TextIndex index, WorkspaceTextEdit edit) {
    final start = index.offset(edit.range.start);
    final end = index.offset(edit.range.end);
    if (start > end) {
      throw const WorkspaceEditException(
          'Range start must not follow its end.');
    }
    if (!_isCodePointBoundary(index.text, start) ||
        !_isCodePointBoundary(index.text, end)) {
      throw const WorkspaceEditException(
        'Range splits a UTF-16 surrogate pair.',
      );
    }
    return _ResolvedEdit(start, end, edit.newText);
  }

  bool _isCodePointBoundary(String text, int offset) {
    if (offset <= 0 || offset >= text.length) return true;
    final before = text.codeUnitAt(offset - 1);
    final after = text.codeUnitAt(offset);
    return !(before >= 0xD800 &&
        before <= 0xDBFF &&
        after >= 0xDC00 &&
        after <= 0xDFFF);
  }

  void _validateNonOverlapping(String uri, List<_ResolvedEdit> edits) {
    for (var i = 1; i < edits.length; i++) {
      final previous = edits[i - 1];
      final current = edits[i];
      final overlap = current.start < previous.end ||
          (current.start == previous.start &&
              (current.start == current.end || previous.start == previous.end));
      if (overlap) {
        throw WorkspaceEditException('Overlapping edits for $uri.');
      }
    }
  }

  String _applyResolved(String text, List<_ResolvedEdit> edits) {
    final output = StringBuffer();
    var cursor = 0;
    for (final edit in edits) {
      output
        ..write(text.substring(cursor, edit.start))
        ..write(edit.newText);
      cursor = edit.end;
    }
    output.write(text.substring(cursor));
    return output.toString();
  }

  List<TextOp> _toOps(List<_ResolvedEdit> edits) {
    final descending = edits.reversed;
    final ops = <TextOp>[];
    for (final edit in descending) {
      final length = edit.end - edit.start;
      if (length > 0) ops.add(TextOp.delete(edit.start, length));
      if (edit.newText.isNotEmpty) {
        ops.add(TextOp.insert(edit.start, edit.newText));
      }
    }
    return List.unmodifiable(ops);
  }

  static String _newTransactionId() =>
      'workspace-${DateTime.now().microsecondsSinceEpoch}-${_transactionSequence++}';

  static int _transactionSequence = 0;
}

int mapWorkspaceEditOffset(int offset, List<TextOp> descendingOps) {
  // The plan's operations are descending, but selection mapping is easiest
  // when their original-document ranges are processed in ascending order.
  final edits = <({int start, int end, String inserted})>[];
  for (var i = 0; i < descendingOps.length;) {
    final op = descendingOps[i];
    if (op.type == OpType.delete) {
      final next = i + 1 < descendingOps.length ? descendingOps[i + 1] : null;
      final inserted = next != null &&
              next.type == OpType.insert &&
              next.offsetUtf16 == op.offsetUtf16
          ? (next.text ?? '')
          : '';
      edits.add((
        start: op.offsetUtf16,
        end: op.offsetUtf16 + (op.lenUtf16 ?? 0),
        inserted: inserted,
      ));
      i += inserted.isNotEmpty ? 2 : 1;
    } else {
      edits.add((
        start: op.offsetUtf16,
        end: op.offsetUtf16,
        inserted: op.text ?? '',
      ));
      i++;
    }
  }
  edits.sort((a, b) => a.start.compareTo(b.start));
  var delta = 0;
  for (final edit in edits) {
    if (offset < edit.start) break;
    final mappedStart = edit.start + delta;
    if (offset <= edit.end) return mappedStart + edit.inserted.length;
    delta += edit.inserted.length - (edit.end - edit.start);
  }
  return offset + delta;
}
