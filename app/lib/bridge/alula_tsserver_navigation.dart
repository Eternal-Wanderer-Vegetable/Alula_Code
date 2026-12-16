part of 'alula_core.dart';

typedef _TsSpan = ({int line, int column, int endLine, int endColumn});

_TsSpan? _tsSpan(Object? start, Object? end) {
  if (start case {'line': final int line, 'offset': final int column}
      when line > 0 && column > 0) {
    if (end case {'line': final int endLine, 'offset': final int endColumn}
        when endColumn > 0 &&
            (endLine > line || (endLine == line && endColumn >= column))) {
      return (
        line: line - 1,
        column: column - 1,
        endLine: endLine - 1,
        endColumn: endColumn - 1,
      );
    }
  }
  return null;
}

DefinitionTarget? _tsTarget(Map value) {
  final file = value['file'];
  final span = _tsSpan(value['start'], value['end']);
  if (file is! String || span == null || file.contains('\u0000')) return null;
  final uri = Uri.file(file, windows: Platform.isWindows);
  if (!uri.hasScheme) return null;
  final context = _tsSpan(value['contextStart'], value['contextEnd']);
  return DefinitionTarget(
    uri: uri.toString(),
    line: span.line,
    character: span.column,
    endLine: span.endLine,
    endCharacter: span.endColumn,
    targetRange: context == null
        ? null
        : DefinitionTargetRange(
            context.line,
            context.column,
            context.endLine,
            context.endColumn,
          ),
  );
}

DefinitionResult? typeScriptDefinition(int version, Object? body) {
  final values = body is Map ? body['definitions'] : body;
  if (values is! List) return null;
  final targets =
      values.take(4096).whereType<Map>().map(_tsTarget).nonNulls.toList();
  if (targets.isEmpty) return null;
  final first = targets.first;
  return DefinitionResult(
    version: version,
    uri: first.uri,
    line: first.line,
    character: first.character,
    endLine: first.endLine,
    endCharacter: first.endCharacter,
    targetRange: first.targetRange,
    alternatives: targets.skip(1).toList(),
  );
}

ReferencesResult? typeScriptReferences(
  int version,
  Object? body, {
  required bool includeDeclaration,
}) {
  final values = body is Map ? body['refs'] : null;
  if (values is! List) return null;
  final targets = <DefinitionTarget>[];
  var unavailable = 0;
  for (final value in values) {
    if (value is Map && !includeDeclaration && value['isDefinition'] == true) {
      continue;
    }
    final target =
        value is Map && targets.length < 10000 ? _tsTarget(value) : null;
    if (target == null) {
      unavailable++;
    } else {
      targets.add(target);
    }
  }
  return ReferencesResult(
    version: version,
    targets: targets,
    unavailableCount: unavailable,
  );
}

String _tsDisplayParts(Object? value) => switch (value) {
      String text => text,
      List parts => parts
          .whereType<Map>()
          .map((part) => part['text'])
          .whereType<String>()
          .join(),
      _ => '',
    };

String _tsDocumentation(Map value, {bool includeParameters = true}) {
  final docs = _tsDisplayParts(value['documentation']);
  final tags = value['tags'];
  if (tags is! List) return docs;
  return [
    if (docs.isNotEmpty) docs,
    for (final tag in tags.whereType<Map>())
      if (tag['name'] case final String name
          when includeParameters || name != 'param')
        '_@${name}_ ${_tsDisplayParts(tag['text'])}'.trimRight(),
  ].join('\n\n');
}

({DocumentPosition start, DocumentPosition end})? _tsDocumentRange(
  AlulaDoc document,
  int version,
  Object? start,
  Object? end,
) {
  final span = _tsSpan(start, end);
  if (span == null) return null;
  final from = document.positionOffset(span.line, span.column);
  final to = document.positionOffset(span.endLine, span.endColumn);
  if (from.version != version ||
      to.version != version ||
      from.line != span.line ||
      from.character != span.column ||
      to.line != span.endLine ||
      to.character != span.endColumn ||
      from.offsetUtf16 > to.offsetUtf16) {
    return null;
  }
  return (start: from, end: to);
}

HoverResult? typeScriptHover(
  AlulaDoc document,
  int version,
  String language,
  Object? body,
) {
  if (body is! Map) return null;
  final content = _tsDisplayParts(body['displayString']);
  final documentation = _tsDocumentation(body);
  final range = _tsDocumentRange(document, version, body['start'], body['end']);
  return HoverResult(
    version,
    [
      if (content.isNotEmpty)
        HoverContent(HoverFormat.code, content, language: language),
      if (documentation.isNotEmpty)
        HoverContent(HoverFormat.markdown, documentation),
    ],
    range == null
        ? null
        : (start: range.start.offsetUtf16, end: range.end.offsetUtf16),
  );
}

SignatureHelpSnapshot? typeScriptSignatureHelp(
  int version,
  Object? body, {
  String? selectedLabel,
}) {
  if (body is! Map || body['items'] is! List) return null;
  final entries = (body['items'] as List).take(128).whereType<Map>().toList();
  if (entries.isEmpty) return null;
  final signatures = <Map<String, Object?>>[];
  for (final entry in entries) {
    final label = StringBuffer(_tsDisplayParts(entry['prefixDisplayParts']));
    final separator = _tsDisplayParts(entry['separatorDisplayParts']);
    final parameters = <Map<String, Object?>>[];
    final raw = entry['parameters'];
    if (raw is List) {
      for (final parameter in raw.take(256).whereType<Map>()) {
        if (parameters.isNotEmpty) label.write(separator);
        final start = label.length;
        label.write(_tsDisplayParts(parameter['displayParts']));
        final documentation = _tsDocumentation(parameter);
        parameters.add({
          'label': [start, label.length],
          if (documentation.isNotEmpty)
            'documentation': {'kind': 'markdown', 'value': documentation},
        });
      }
    }
    label.write(_tsDisplayParts(entry['suffixDisplayParts']));
    final documentation = _tsDocumentation(entry, includeParameters: false);
    signatures.add({
      'label': label.toString(),
      'parameters': parameters,
      if (documentation.isNotEmpty)
        'documentation': {'kind': 'markdown', 'value': documentation},
    });
  }
  final selected = signatures.indexWhere(
    (item) => item['label'] == selectedLabel,
  );
  final providerIndex = body['selectedItemIndex'];
  final active = selected >= 0
      ? selected
      : providerIndex is int &&
              providerIndex >= 0 &&
              providerIndex < entries.length
          ? providerIndex
          : 0;
  final parameters = signatures[active]['parameters'] as List;
  final index = body['argumentIndex'];
  final activeParameter = index is! int || index < 0
      ? null
      : index < parameters.length
          ? index
          : entries[active]['isVariadic'] == true && parameters.isNotEmpty
              ? parameters.length - 1
              : null;
  return SignatureHelpSnapshot._(version, {
    'activeSignature': active,
    'activeParameter': activeParameter,
    'signatures': signatures,
  });
}

int _tsSymbolKind(Object? kind, {bool workspace = false}) => switch (kind) {
      'module' => 2,
      'class' || 'local class' => 5,
      'method' => 6,
      'property' || 'getter' || 'setter' => workspace ? 8 : 7,
      'constructor' || 'construct' => 9,
      'enum' => 10,
      'interface' => 11,
      'function' || 'local function' => 12,
      'enum member' => 22,
      'type' when workspace => 5,
      _ => 13,
    };

bool _tsDeprecated(Map row) =>
    (row['kindModifiers'] as String? ?? '').split(',').contains('deprecated');

List<Map<String, Object?>> typeScriptWorkspaceSymbols(Object? body) => [
      if (body is List)
        for (final row in body.take(1000).whereType<Map>())
          if (row['name'] case final String name
              when row['kind'] != 'alias' || row['containerName'] is String)
            if (_tsTarget(row) case final target?)
              {
                'name': row['kind'] == 'method' || row['kind'] == 'function'
                    ? '$name()'
                    : name,
                'kind': _tsSymbolKind(row['kind'], workspace: true),
                'containerName': row['containerName'],
                'uri': target.uri,
                'line': target.line,
                'character': target.character,
                'endLine': target.endLine,
                'endCharacter': target.endCharacter,
                if (_tsDeprecated(row)) 'deprecated': true,
                'countsDiskBom': false,
              },
    ];

Future<DocumentSymbolSnapshot?> typeScriptDocumentSymbols(
  int id,
  int version,
  Object? body,
) async {
  if (body is! Map) return null;
  final children = body['childItems'];
  if (children is! List) {
    return (version: version, symbols: const <Map<String, Object?>>[]);
  }
  return Isolate.run(() {
    final document = AlulaDoc._(AlulaCore.load(), id, version);
    final rows = <Map<String, Object?>>[];
    void addNodes(List nodes, int? parent, int depth, int? low, int? high) {
      if (depth >= 128) return;
      for (final row in nodes.whereType<Map>()) {
        if (rows.length >= 10000) return;
        final spans = row['spans'];
        final name = row['text'];
        if (spans is! List || name is! String || row['kind'] == 'alias') {
          continue;
        }
        for (final span in spans.whereType<Map>()) {
          if (rows.length >= 10000) return;
          final range = _tsDocumentRange(
            document,
            version,
            span['start'],
            span['end'],
          );
          if (range == null) continue;
          final start = range.start.offsetUtf16;
          final end = range.end.offsetUtf16;
          if (low != null && high != null && (end < low || start > high)) {
            continue;
          }
          final nameSpan = row['nameSpan'];
          final nameRange = nameSpan is Map
              ? _tsDocumentRange(
                  document,
                  version,
                  nameSpan['start'],
                  nameSpan['end'],
                )
              : null;
          final selection = nameRange?.start;
          final index = rows.length;
          rows.add({
            'name': name,
            'kind': _tsSymbolKind(row['kind']),
            'range_start_utf16': start,
            'start_utf16': selection != null &&
                    selection.offsetUtf16 >= start &&
                    selection.offsetUtf16 <= end
                ? selection.offsetUtf16
                : start,
            'end_utf16': end,
            'line': range.start.line + 1,
            'end_line':
                range.end.line == range.start.line || range.end.character > 0
                    ? range.end.line + 1
                    : range.end.line,
            if (parent != null) 'parent_index': parent,
          });
          if (row['childItems'] case final List children) {
            addNodes(children, index, depth + 1, start, end);
          }
        }
      }
    }

    try {
      addNodes(children, null, 0, null, null);
      if (document.version != version) return null;
      return (version: version, symbols: rows);
    } on AlulaException {
      return null;
    }
  });
}

/// Translate the tsserver item or edge response into the existing hierarchy
/// contract. Both protocols count UTF-16 units, tsserver starts at one.
HierarchyResult typeScriptHierarchyResult(int version, Object? body,
    {HierarchyDirection? direction}) {
  Map<String, Object?>? range(Object? value) {
    if (value is! Map) return null;
    final span = _tsSpan(value['start'], value['end']);
    if (span == null) return null;
    return {
      'start': {'line': span.line, 'character': span.column},
      'end': {'line': span.endLine, 'character': span.endColumn}
    };
  }

  final entries = <Map<String, Object?>>[];
  var remainingSites = 16384;
  for (final record in (body is List ? body : [body]).take(4096)) {
    if (record is! Map) continue;
    final item = direction == null
        ? record
        : record[direction == HierarchyDirection.incoming ? 'from' : 'to'];
    if (item is! Map) continue;
    final file = item['file'];
    final name = item['name'];
    final span = range(item['span']);
    final selection = range(item['selectionSpan']);
    if (file is! String ||
        file.contains('\u0000') ||
        name is! String ||
        span == null ||
        selection == null) {
      continue;
    }
    final uri = Uri.file(file, windows: Platform.isWindows);
    if (!uri.hasScheme) continue;
    final sites = <Map<String, Object?>>[];
    if (record['fromSpans'] case final List spans) {
      for (final value in spans.take(remainingSites)) {
        if (range(value) case final site?) sites.add(site);
      }
      remainingSites -= sites.length;
    }
    final script = item['kind'] == 'script' ||
        item['kind'] == 'module' &&
            item['selectionSpan']['start']['line'] == 1 &&
            item['selectionSpan']['start']['offset'] == 1;
    entries.add({
      'item': {
        'uri': uri.toString(),
        'name': script ? uri.pathSegments.last : name,
        'kind': switch (item['kind']) {
          'script' => 1,
          'module' => 2,
          'class' => 5,
          'method' => 6,
          'constructor' => 9,
          'interface' => 11,
          'var' || 'const' || 'let' => 13,
          _ => 12,
        },
        'detail': item['containerName'],
        'range': span,
        'selectionRange': selection,
      },
      'fromRanges': sites,
    });
  }
  return HierarchyResult._fromJson({'version': version, 'entries': entries});
}
