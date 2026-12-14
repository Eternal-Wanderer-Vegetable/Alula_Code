part of 'alula_core.dart';

typedef TypeScriptCodeFix = ({
  String name,
  String title,
  Object? fixId,
  String? fixAllTitle,
  Object? changes,
  bool hasCommands,
});

typedef TypeScriptRefactor = ({
  String refactor,
  String action,
  String title,
  String kind,
  String? disabled,
});

typedef TypeScriptFileCodeEdit = ({
  String file,
  bool create,
  List<TypeScriptDocumentEdit> edits,
});

typedef TypeScriptRefactorAnchor = ({String? file, int line, int column});

bool typeScriptActionHasCommands(Object? value) =>
    value != null && (value is! List || value.isNotEmpty);

List<TypeScriptCodeFix> typeScriptCodeFixes(Object? body) => [
      if (body is List)
        for (final fix in body.take(128))
          if (fix
              case {
                'fixName': final String name,
                'description': final String title
              })
            (
              name: name,
              title: title,
              fixId: fix['fixId'],
              fixAllTitle: fix['fixAllDescription'] as String?,
              changes: fix['changes'],
              hasCommands: typeScriptActionHasCommands(fix['commands']),
            ),
    ];

List<TypeScriptRefactor> typeScriptRefactors(Object? body) {
  if (body is! List) return const [];
  final actions = <TypeScriptRefactor>[];
  for (final group in body.whereType<Map>()) {
    if (group
        case {'name': final String refactor, 'actions': final List entries}) {
      for (final entry in entries.whereType<Map>()) {
        if (entry
            case {
              'name': final String action,
              'description': final String title
            }) {
          actions.add((
            refactor: refactor,
            action: action,
            title: title,
            kind: entry['kind'] as String? ?? 'refactor',
            disabled: (entry['notApplicableReason'] ??
                group['notApplicableReason']) as String?,
          ));
          if (actions.length == 128) return actions;
        }
      }
    }
  }
  return actions;
}

TypeScriptRefactorAnchor? typeScriptRefactorAnchor(Map body) {
  if (body['renameLocation']
      case {'line': final int line, 'offset': final int offset}
      when line > 0 && offset > 0) {
    return (
      file: body['renameFilename'] as String?,
      line: line - 1,
      column: offset - 1
    );
  }
  return null;
}

List<TypeScriptFileCodeEdit>? typeScriptCodeActionEdits(Object? changes) {
  if (changes is! List || changes.length > 128) return null;
  final files = <TypeScriptFileCodeEdit>[];
  var count = 0;
  for (final file in changes) {
    if (file
        case {
          'fileName': final String path,
          'textChanges': final List values
        }) {
      final edits = <TypeScriptDocumentEdit>[];
      final insertions = <(int, int), int>{};
      for (final value in values) {
        final range = _tsCompletionSpan(value);
        if (range == null ||
            value is! Map ||
            value['newText'] is! String ||
            ++count > 10000) {
          return null;
        }
        final text = (value['newText'] as String).replaceAll('\r\n', '\n');
        final edit = (
          line: range.line,
          column: range.column,
          endLine: range.endLine,
          endColumn: range.endColumn,
          text: text,
        );
        if (range.line == range.endLine && range.column == range.endColumn) {
          final position = (range.line, range.column);
          final previous = insertions[position];
          if (previous != null) {
            // The protocol can emit successive insertions at one unchanged offset.
            edits[previous] = (
              line: edit.line,
              column: edit.column,
              endLine: edit.endLine,
              endColumn: edit.endColumn,
              text: edits[previous].text + text,
            );
            continue;
          }
          insertions[position] = edits.length;
        }
        edits.add(edit);
      }
      files.add((file: path, create: file['isNewFile'] == true, edits: edits));
    } else {
      return null;
    }
  }
  return files;
}
