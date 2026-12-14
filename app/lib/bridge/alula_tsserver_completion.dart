part of 'alula_core.dart';

final class TypeScriptCompletionEntry {
  const TypeScriptCompletionEntry({
    required this.name,
    required this.source,
    required this.identifier,
    required this.hasAction,
    required this.insertText,
    required this.kind,
    required this.snippet,
    required this.metadata,
  });

  final String name;
  final String source;
  final Object identifier;
  final bool hasAction;
  final String insertText;
  final int kind;
  final bool snippet;
  final Map<String, Object?> metadata;
}

typedef TypeScriptCompletions = ({
  List<TypeScriptCompletionEntry> entries,
  bool incomplete,
});

typedef TypeScriptCompletionDetails = ({
  CompletionDetails presentation,
  List<Map<String, Object?>>? additionalEdits,
  String? callSnippet,
});

Map<String, Object?> _tsCompletionPosition(int line, int column) => {
      'line': line,
      'character': column,
    };

Map<String, Object?> _tsCompletionRange(_TsSpan span) => {
      'start': _tsCompletionPosition(span.line, span.column),
      'end': _tsCompletionPosition(span.endLine, span.endColumn),
    };

_TsSpan? _tsCompletionSpan(Object? value) =>
    value is Map ? _tsSpan(value['start'], value['end']) : null;

int _tsCompletionKind(String kind) => switch (kind) {
      'method' => 2,
      'function' || 'local function' => 3,
      'construct' || 'constructor' => 4,
      'var' || 'let' || 'local var' || 'parameter' || 'alias' => 6,
      'class' || 'local class' || 'type' => 7,
      'interface' => 8,
      'module' || 'external module name' => 9,
      'property' || 'getter' || 'setter' || 'accessor' => 10,
      'string' => 12,
      'enum' => 13,
      'keyword' || 'primitive type' => 14,
      'script' => 17,
      'directory' => 19,
      'enum member' => 20,
      'const' => 21,
      'type parameter' => 25,
      _ => 1,
    };

String? _tsCallSnippet(TypeScriptCompletionEntry entry, Object? displayParts) {
  if (entry.snippet ||
      (entry.kind != 2 && entry.kind != 3) ||
      displayParts is! List) {
    return null;
  }
  final names = <String>[];
  final optional = <String>[];
  var started = false;
  var parentheses = 0;
  var braces = 0;
  var trailing = false;
  for (final (index, part) in displayParts.indexed) {
    if (part is! Map || part['text'] is! String) continue;
    final value = part['text'] as String;
    if (parentheses == 0 &&
        braces == 0 &&
        const {'functionName', 'methodName', 'propertyName'}
            .contains(part['kind'])) {
      started = true;
    }
    if (part['kind'] == 'parameterName' &&
        started &&
        parentheses == 1 &&
        braces == 0 &&
        value != 'this') {
      final next =
          index + 1 < displayParts.length ? displayParts[index + 1] : null;
      if (next is Map && next['text'] == '?') {
        optional.add(value);
        trailing = true;
      } else {
        names.addAll(optional);
        optional.clear();
        names.add(value);
      }
    }
    if (part['kind'] != 'punctuation') continue;
    switch (value) {
      case '(':
        parentheses++;
      case ')':
        parentheses--;
      case '{':
        braces++;
      case '}':
        braces--;
      case '...' when parentheses == 1 && braces == 0:
        trailing = true;
    }
    if (started &&
        ((parentheses == 0 && value == ')') ||
            (parentheses == 1 && braces == 0 && value == '...'))) {
      break;
    }
  }
  if (!started) return null;
  String escape(String value) =>
      value.replaceAllMapped(RegExp(r'[\\$}]'), (match) => '\\${match[0]}');
  final arguments = [
    for (final (index, name) in names.indexed)
      '\${${index + 1}:${escape(name)}}',
  ].join(', ');
  return '${escape(entry.insertText)}($arguments${trailing ? '\$${names.length + 1}' : ''})\$0';
}

TypeScriptCompletions? typeScriptCompletions(
  Object? body, {
  required int line,
  required int column,
  required bool autoImports,
  required bool paths,
  required bool nameSuggestions,
  required bool callCommitCharacter,
}) {
  if (body is! Map || body['entries'] is! List) return null;
  final entries = body['entries'] as List;
  final defaultSpan = _tsCompletionSpan(body['optionalReplacementSpan']);
  final newIdentifier = body['isNewIdentifierLocation'] == true;
  final result = <TypeScriptCompletionEntry>[];
  for (final entry in entries.whereType<Map>()) {
    if (entry case {'name': final String name, 'kind': final String kind}
        when name.isNotEmpty) {
      final hasAction = entry['hasAction'] == true;
      final path =
          const {'directory', 'script', 'external module name'}.contains(kind);
      if ((!autoImports && hasAction) ||
          (!paths && path) ||
          (!nameSuggestions && kind == 'warning')) {
        continue;
      }
      final rawSource = entry['source'];
      final data = entry['data'];
      final labelDetails = entry['labelDetails'];
      final labelSource =
          labelDetails is Map ? labelDetails['description'] : null;
      final displaySource = _tsDisplayParts(entry['sourceDisplay']);
      final source = labelSource is String && labelSource.isNotEmpty
          ? labelSource
          : displaySource.isNotEmpty
              ? displaySource
              : rawSource is String
                  ? rawSource
                  : 'TypeScript';
      final text =
          entry['insertText'] is String ? entry['insertText'] as String : name;
      final modifiers = (entry['kindModifiers'] as String? ?? '').split(',');
      final explicit = _tsCompletionSpan(entry['replacementSpan']);
      final span = explicit ?? defaultSpan;
      final commit =
          entry['commitCharacters'] ?? body['defaultCommitCharacters'];
      final ordinaryCommit =
          !newIdentifier && !path && kind != 'string' && kind != 'warning';
      final characters = <String>{
        if (commit is List)
          ...commit.whereType<String>()
        else if (ordinaryCommit) ...const ['.', ',', ';'],
        if (ordinaryCommit && callCommitCharacter) '(',
      };
      final metadata = <String, Object?>{
        if (entry['sortText'] case final String value) 'sortText': value,
        if (entry['filterText'] case final String value) 'filterText': value,
        if (kind == 'script' && modifiers.first.startsWith('.'))
          'detail':
              name.endsWith(modifiers.first) ? name : name + modifiers.first,
        if (labelDetails is Map && labelDetails['detail'] is String)
          'detail': labelDetails['detail'],
        if (modifiers.contains('deprecated')) 'deprecated': true,
        if (entry['isRecommended'] == true) 'preselect': true,
        if (characters.isNotEmpty) 'commitCharacters': characters.toList(),
        if (span != null &&
            span.line == line &&
            span.endLine == line &&
            span.column <= column &&
            span.endColumn >= column)
          'textEdit': {
            'newText': text,
            if (explicit != null)
              'range': _tsCompletionRange(span)
            else ...{
              'insert': {
                'start': _tsCompletionPosition(line, span.column),
                'end': _tsCompletionPosition(line, column),
              },
              'replace': _tsCompletionRange(span),
            }
          },
      };
      result.add(TypeScriptCompletionEntry(
        name: name,
        source: source,
        identifier: rawSource is String || data is Map
            ? {
                'name': name,
                if (rawSource is String) 'source': rawSource,
                if (data is Map) 'data': data,
              }
            : name,
        hasAction: hasAction,
        insertText: text,
        kind: _tsCompletionKind(kind),
        snippet: entry['isSnippet'] == true && entry['insertText'] is String,
        metadata: metadata,
      ));
      if (result.length == 4096) break;
    }
  }
  return (
    entries: result,
    incomplete: body['isIncomplete'] == true ||
        result.length < entries.length && result.length == 4096
  );
}

TypeScriptCompletionDetails? typeScriptCompletionDetails(
  Object? body,
  TypeScriptCompletionEntry entry, {
  required bool Function(String) isDocument,
  required AlulaDoc document,
  required int version,
}) {
  if (body is! List || body.length != 1) return null;
  final detail = body.single;
  if (detail is! Map || detail['name'] != entry.name) return null;
  final edits = <Map<String, Object?>>[];
  final actions = detail['codeActions'];
  Map<String, Object?>? editPosition(int line, int column) {
    try {
      final position = document.positionOffset(line, column);
      if (position.version != version || position.line != line) return null;
      if (position.character == column) {
        return _tsCompletionPosition(line, column);
      }
      // A native text change after the newline can retain the preceding line.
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
          ? _tsCompletionPosition(next.line, next.character)
          : null;
    } on AlulaException {
      return null;
    }
  }

  bool readEdits() {
    if (actions == null) return !entry.hasAction;
    if (actions is! List) return false;
    for (final action in actions) {
      if (action is! Map ||
          (action['commands'] != null &&
              (action['commands'] is! List ||
                  (action['commands'] as List).isNotEmpty)) ||
          action['changes'] is! List) {
        return false;
      }
      for (final change in action['changes'] as List) {
        if (change
            case {
              'fileName': final String file,
              'textChanges': final List changes,
            } when change['isNewFile'] != true && isDocument(file)) {
          for (final edit in changes) {
            final span = _tsCompletionSpan(edit);
            if (span == null ||
                edit is! Map ||
                edit['newText'] is! String ||
                edits.length >= 64) {
              return false;
            }
            final start = editPosition(span.line, span.column);
            final end = editPosition(span.endLine, span.endColumn);
            if (start == null || end == null) return false;
            edits.add({
              'range': {'start': start, 'end': end},
              'newText': (edit['newText'] as String).replaceAll('\r\n', '\n'),
            });
          }
        } else {
          return false;
        }
      }
    }
    return edits.isNotEmpty || !entry.hasAction;
  }

  final signature = _tsDisplayParts(detail['displayParts']);
  final documentation = _tsDocumentation(detail);
  return (
    presentation: CompletionDetails(
      detail: signature.isEmpty ? null : signature,
      documentation: documentation.isEmpty ? null : documentation,
    ),
    additionalEdits: readEdits() ? edits : null,
    callSnippet: _tsCallSnippet(entry, detail['displayParts']),
  );
}
