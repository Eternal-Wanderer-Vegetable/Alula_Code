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

List<TypeScriptFileCodeEdit>? typeScriptCodeActionEdits(Object? changes,
    {bool allowNewFiles = false}) {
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
      // tsserver's simplified response encodes a new file as a single
      // (0,0)-(0,0) edit, omitting the language service's isNewFile flag.
      final newFile = allowNewFiles &&
          switch (values.singleOrNull) {
            {
              'start': {'line': 0, 'offset': 0},
              'end': {'line': 0, 'offset': 0},
            } =>
              true,
            _ => false,
          };
      for (final value in values) {
        final range = newFile
            ? (line: 0, column: 0, endLine: 0, endColumn: 0)
            : _tsCompletionSpan(value);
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
        final insertion =
            range.line == range.endLine && range.column == range.endColumn;
        final position = (range.line, range.column);
        final previous = insertions[position];
        if (previous != null) {
          // tsserver applies changes in reverse. A move can insert an import
          // immediately before deleting the declaration at the same offset.
          edits[previous] = (
            line: edit.line,
            column: edit.column,
            endLine: edit.endLine,
            endColumn: edit.endColumn,
            text: edits[previous].text + text,
          );
          if (!insertion) insertions.remove(position);
          continue;
        }
        if (insertion) insertions[position] = edits.length;
        edits.add(edit);
      }
      files.add((
        file: path,
        create: newFile || file['isNewFile'] == true,
        edits: edits
      ));
    } else {
      return null;
    }
  }
  return files;
}
