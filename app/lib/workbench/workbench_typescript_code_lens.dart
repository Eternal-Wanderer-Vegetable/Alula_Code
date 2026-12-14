part of 'workbench_page.dart';

typedef _TypeScriptLensSettings = ({
  bool references,
  bool allFunctions,
  bool implementations,
  bool interfaceMethods,
  bool classMethods,
});

const _referenceMemberKinds = {
  'method',
  'getter',
  'setter',
  'constructor',
  'property'
};

extension _WorkbenchTypeScriptCodeLens on _WorkbenchTypeScript {
  _TypeScriptLensSettings? lensSettings(OpenDoc doc) {
    if (navigationKey(doc) == null) return null;
    final references =
        resourceSetting(doc, 'referencesCodeLens.enabled', false);
    final implementations =
        resourceSetting(doc, 'implementationsCodeLens.enabled', false);
    if (!references && !implementations) return null;
    return (
      references: references,
      allFunctions:
          resourceSetting(doc, 'referencesCodeLens.showOnAllFunctions', false),
      implementations: implementations,
      interfaceMethods: resourceSetting(
          doc, 'implementationsCodeLens.showOnInterfaceMethods', false),
      classMethods: resourceSetting(
          doc, 'implementationsCodeLens.showOnAllClassMethods', false),
    );
  }

  Future<List<EditorCodeLens>?> readLenses(
    OpenDoc doc,
    _TypeScriptLensSettings options,
    bool Function() current,
  ) async {
    final response = await _projectRequest(doc, 'navtree', isCurrent: current);
    final tree = response?['body'];
    if (!current() || tree is! Map) return null;
    final lenses = <EditorCodeLens>[];
    final seen = <(String, int, int)>{};
    var visited = 0;

    void visit(Map node, Map? parent, int depth) {
      if (++visited > 5000 || depth > 64 || lenses.length >= 512) return;
      final kind = node['kind'];
      final parentKind = parent?['kind'];
      final modifiers = (node['kindModifiers'] as String? ?? '').split(',');
      final name = node['text'];
      final span = _navTreeMainSpan(node);
      final parentStart = _typeScriptEditorPosition(
          parent == null ? null : _navTreeMainSpan(parent)?['start']);
      final references = options.references &&
          (parentKind == 'enum' ||
              switch (kind) {
                'function' => modifiers.contains('export') ||
                    (options.allFunctions && node['nameSpan'] != null),
                'const' || 'let' || 'var' => modifiers.contains('export'),
                'class' => name != '<class>',
                'interface' || 'type' || 'enum' => true,
                _ => _referenceMemberKinds.contains(kind) &&
                    const {'class', 'interface', 'type'}.contains(parentKind) &&
                    parentStart != _typeScriptEditorPosition(span?['start']),
              });
      final implementations = options.implementations &&
          (kind == 'interface' ||
              ((kind == 'class' || _referenceMemberKinds.contains(kind)) &&
                  modifiers.contains('abstract')) ||
              (kind == 'method' &&
                  options.interfaceMethods &&
                  parentKind == 'interface') ||
              (kind == 'method' &&
                  options.classMethods &&
                  parentKind == 'class' &&
                  !modifiers.contains('private')));
      if (references || implementations) {
        final range = _typeScriptLensName(doc, node, span);
        if (range != null) {
          final (line, start, end) = range;
          for (final (type, include) in [
            ('references', references),
            ('implementation', implementations),
          ]) {
            if (!include || !seen.add((type, line, start))) continue;
            lenses.add(EditorCodeLens({
              'typeScriptKind': type,
              'range': {
                'start': {'line': line, 'character': start},
                'end': {'line': line, 'character': end},
              },
            }));
          }
        }
      }
      if (node['childItems'] case final List children) {
        for (final child in children.whereType<Map>()) {
          if (visited >= 5000 || lenses.length >= 512) break;
          visit(child, node, depth + 1);
        }
      }
    }

    if (tree['childItems'] case final List children) {
      for (final child in children.whereType<Map>()) {
        if (visited >= 5000 || lenses.length >= 512) break;
        visit(child, null, 0);
      }
    }
    return lenses;
  }

  Future<EditorCodeLens?> resolveLens(
    OpenDoc doc,
    EditorCodeLens lens,
    int version,
    bool Function() current,
  ) async {
    final targets = await lensTargets(doc, lens, version, current);
    if (targets == null || !current()) return null;
    final noun = lens.json['typeScriptKind'] == 'references' ? '引用' : '实现';
    return EditorCodeLens({
      ...lens.json,
      'command': {'title': '${targets.length} 处$noun'},
    });
  }

  Future<List<DefinitionTarget>?> lensTargets(
    OpenDoc doc,
    EditorCodeLens lens,
    int version,
    bool Function() current,
  ) async {
    if (!current()) return null;
    final (line, column, _) = lens.range;
    final start = doc.doc.positionOffset(line, column);
    if (start.version != version ||
        start.line != line ||
        start.character != column) {
      return null;
    }
    if (lens.json['typeScriptKind'] == 'references') {
      final result = await navigationReferences(
        doc,
        start.offsetUtf16,
        version,
        includeDeclaration: false,
        fileReferences: false,
        isCurrent: current,
      );
      return result?.targets;
    }
    final body = await _positionRequest(
      doc,
      start.offsetUtf16,
      version,
      'implementation',
      isCurrent: current,
    );
    if (!current() || body is! List) return null;
    final result = typeScriptDefinition(version, body);
    return [
      for (final target in result?.targets ?? const <DefinitionTarget>[])
        if (target.uri != doc.uri ||
            target.line != line ||
            target.character != column)
          target,
    ];
  }
}

Map? _navTreeMainSpan(Map node) => node['spans'] is List
    ? (node['spans'] as List).whereType<Map>().firstOrNull
    : null;

(int, int, int)? _typeScriptLensName(OpenDoc doc, Map node, Map? span) {
  final nameSpan = node['nameSpan'];
  if (nameSpan is Map) {
    final start = _typeScriptEditorPosition(nameSpan['start']);
    final end = _typeScriptEditorPosition(nameSpan['end']);
    if (start != null &&
        end != null &&
        start.line == end.line &&
        start.column < end.column) {
      return (start.line, start.column, end.column);
    }
  }
  final start = _typeScriptEditorPosition(span?['start']);
  final name = node['text'];
  if (start == null || name is! String || name.isEmpty || name.length > 512) {
    return null;
  }
  final offset = doc.doc.positionOffset(start.line, start.column);
  if (offset.line != start.line || offset.character != start.column) {
    return null;
  }
  final boundary = doc.doc.lineBoundary(offset.offsetUtf16);
  final count = math.min(boundary.endUtf16 - offset.offsetUtf16, 1024);
  if (count <= 0) return null;
  final text = doc.doc.readRange(offset.offsetUtf16, maxLenUtf16: count).text;
  final index = text.indexOf(name);
  if (index < 0) return null;
  return (start.line, start.column + index, start.column + index + name.length);
}
