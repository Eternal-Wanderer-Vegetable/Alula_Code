part of 'workbench_page.dart';

const _typeScriptEditorLanguages = {
  'javascript',
  'javascriptreact',
  'typescript',
  'typescriptreact',
};
const _typeScriptFormatKeys = {
  'insertSpaceAfterCommaDelimiter': true,
  'insertSpaceAfterConstructor': false,
  'insertSpaceAfterSemicolonInForStatements': true,
  'insertSpaceBeforeAndAfterBinaryOperators': true,
  'insertSpaceAfterKeywordsInControlFlowStatements': true,
  'insertSpaceAfterFunctionKeywordForAnonymousFunctions': true,
  'insertSpaceBeforeFunctionParenthesis': false,
  'insertSpaceAfterOpeningAndBeforeClosingNonemptyParenthesis': false,
  'insertSpaceAfterOpeningAndBeforeClosingNonemptyBrackets': false,
  'insertSpaceAfterOpeningAndBeforeClosingNonemptyBraces': true,
  'insertSpaceAfterOpeningAndBeforeClosingEmptyBraces': true,
  'insertSpaceAfterOpeningAndBeforeClosingTemplateStringBraces': false,
  'insertSpaceAfterOpeningAndBeforeClosingJsxExpressionBraces': false,
  'insertSpaceAfterTypeAssertion': false,
  'placeOpenBraceOnNewLineForFunctions': false,
  'placeOpenBraceOnNewLineForControlBlocks': false,
  'indentSwitchCase': true,
};
const _typeScriptSemanticKinds = [
  'class',
  'enum',
  'interface',
  'namespace',
  'typeParameter',
  'type',
  'parameter',
  'variable',
  'enumMember',
  'property',
  'function',
  'method',
];
const _typeScriptSemanticModifiers = [
  'declaration',
  'static',
  'async',
  'readonly',
  'defaultLibrary',
  'local',
];

typedef _TypeScriptEditorContext = ({
  _TypeScriptNavigationKey key,
  _ExplorerSettings settings,
});

({int line, int column})? _typeScriptEditorPosition(Object? value) {
  if (value case {'line': final int line, 'offset': final int column}
      when line > 0 && column > 0) {
    return (line: line - 1, column: column - 1);
  }
  return null;
}

extension _WorkbenchTypeScriptDecorations on _WorkbenchTypeScript {
  T resourceSetting<T>(OpenDoc doc, String name, T fallback,
      {String? legacyName}) {
    final language = _workbench._documentLanguage(doc);
    final legacy =
        language.startsWith('javascript') ? 'javascript' : 'typescript';
    final settings =
        _workbench._currentExplorerSettings.configuration.forResource(doc.uri);
    final unified = settings.inspect('js/ts.$name', languageId: language);
    final value =
        unified.source == null || unified.source == ConfigurationLayer.defaults
            ? settings.getValue('$legacy.${legacyName ?? name}',
                    languageId: language) ??
                unified.value
            : unified.value;
    return value is T ? value : fallback;
  }

  _TypeScriptEditorContext? editorContext(OpenDoc doc) {
    final key = navigationKey(doc);
    return key == null
        ? null
        : (key: key, settings: _workbench._currentExplorerSettings);
  }

  bool editorContextIsCurrent(OpenDoc doc, _TypeScriptEditorContext context) =>
      navigationKey(doc) == context.key &&
      identical(context.settings, _workbench._currentExplorerSettings);

  bool formattingEnabled(OpenDoc doc) =>
      navigationKey(doc) != null &&
      resourceSetting(doc, 'format.enabled', true, legacyName: 'format.enable');

  Future<List<WorkspaceTextEdit>?> formatEditor(
    OpenDoc doc,
    int version,
    List<FormattingSelection> ranges,
    Map<String, Object> options,
    bool Function() isCurrent, {
    String? triggerCharacter,
  }) async {
    final source = completionSource(doc);
    if (source == null || !formattingEnabled(doc)) return null;
    bool current() =>
        isCurrent() &&
        doc.doc.version == version &&
        completionSourceIsCurrent(doc, source);
    if (!current()) return null;
    final formatting = <String, Object?>{
      'tabSize': options['tabSize'],
      'indentSize': options['tabSize'],
      'convertTabsToSpaces': options['insertSpaces'],
      'newLineCharacter': '\n',
      for (final option in _typeScriptFormatKeys.entries)
        option.key: resourceSetting(doc, 'format.${option.key}', option.value),
      'semicolons': resourceSetting(doc, 'format.semicolons', 'ignore'),
    };
    final edits = <WorkspaceTextEdit>[];
    for (final range in ranges) {
      if (!current()) return null;
      final from = doc.doc.positionAt(range.start);
      final to = doc.doc.positionAt(range.end);
      if (from.version != version ||
          to.version != version ||
          from.offsetUtf16 != range.start ||
          to.offsetUtf16 != range.end) {
        return null;
      }
      final response = await _projectRequest(
        doc,
        triggerCharacter == null ? 'format' : 'formatonkey',
        arguments: {
          'line': from.line + 1,
          'offset': from.character + 1,
          if (triggerCharacter == null) ...{
            'endLine': to.line + 1,
            'endOffset': to.character + 1,
          } else
            'key': triggerCharacter,
        },
        editorFeature: (
          preferences: source.options.preferences,
          formatOptions: formatting
        ),
        isCurrent: current,
      );
      final body = response?['body'];
      if (!current() || body is! List || body.length > 16000) return null;
      final native = typeScriptCodeActionEdits([
        {'fileName': doc.path, 'textChanges': body},
      ]);
      if (native == null) return null;
      for (final item in native.single.edits) {
        final start = WorkspaceTextPosition(item.line, item.column);
        final end = WorkspaceTextPosition(item.endLine, item.endColumn);
        if (triggerCharacter != null &&
            start.character == 0 &&
            start.line == end.line &&
            item.text.isEmpty) {
          final line = doc.doc.positionOffset(start.line, 0);
          final boundary = doc.doc.lineBoundary(line.offsetUtf16);
          final length = boundary.endUtf16 - boundary.startUtf16;
          if (length == end.character &&
              length > 0 &&
              doc.doc
                  .readRange(line.offsetUtf16, maxLenUtf16: length)
                  .text
                  .trim()
                  .isEmpty) {
            continue;
          }
        }
        edits.add(WorkspaceTextEdit(
          range: WorkspaceTextRange(start: start, end: end),
          newText: item.text,
        ));
      }
    }
    return edits;
  }

  Future<SemanticTokensResult?> readSemanticTokens(
    OpenDoc doc,
    int version,
    (int, int) window,
    bool Function() isCurrent,
  ) async {
    final (start, end) = window;
    final response = await _projectRequest(
      doc,
      'encodedSemanticClassifications-full',
      arguments: {'start': start, 'length': end - start, 'format': '2020'},
      isCurrent: isCurrent,
    );
    if (!isCurrent()) return null;
    final body = response?['body'];
    final spans = body is Map ? body['spans'] : null;
    if (spans is! List || spans.length % 3 != 0 || spans.length > 300000) {
      return null;
    }
    final result = <Map<String, Object?>>[];
    var previousEnd = start;
    for (var i = 0; i < spans.length; i += 3) {
      final offset = spans[i];
      final length = spans[i + 1];
      final code = spans[i + 2];
      if (offset is! int || length is! int || code is! int || length <= 0) {
        return null;
      }
      final type = (code >> 8) - 1;
      if (type < 0 || type >= _typeScriptSemanticKinds.length) continue;
      final left = math.max(offset, start);
      final right = math.min(offset + length, end);
      if (left >= right) continue;
      if (left < previousEnd) return null;
      previousEnd = right;
      final kind = [
        _typeScriptSemanticKinds[type],
        for (var bit = 0; bit < _typeScriptSemanticModifiers.length; bit++)
          if (code & (1 << bit) != 0) _typeScriptSemanticModifiers[bit],
      ].join('.');
      result.add({'start_utf16': left, 'end_utf16': right, 'kind': kind});
    }
    return SemanticTokensResult(version, result);
  }

  Map<String, Object?>? inlayPreferences(OpenDoc doc) {
    if (!_typeScriptAtLeast(sdkFor(doc)?.version, 4, 4)) return null;
    final names = switch (
        resourceSetting(doc, 'inlayHints.parameterNames.enabled', 'none')) {
      'all' => 'all',
      'literals' => 'literals',
      _ => 'none',
    };
    final kinds = {
      'includeInlayFunctionParameterTypeHints': 'parameterTypes.enabled',
      'includeInlayVariableTypeHints': 'variableTypes.enabled',
      'includeInlayPropertyDeclarationTypeHints':
          'propertyDeclarationTypes.enabled',
      'includeInlayFunctionLikeReturnTypeHints':
          'functionLikeReturnTypes.enabled',
      'includeInlayEnumMemberValueHints': 'enumMemberValues.enabled',
    };
    final preferences = {
      for (final option in kinds.entries)
        option.key: resourceSetting(doc, 'inlayHints.${option.value}', false),
    };
    if (names == 'none' && !preferences.containsValue(true)) return null;
    return {
      ...preferences,
      'includeInlayParameterNameHints': names,
      'interactiveInlayHints': true,
      'includeInlayParameterNameHintsWhenArgumentMatchesName': !resourceSetting(
          doc,
          'inlayHints.parameterNames.suppressWhenArgumentMatchesName',
          true),
      'includeInlayVariableTypeHintsWhenTypeMatchesName': !resourceSetting(
          doc, 'inlayHints.variableTypes.suppressWhenTypeMatchesName', true),
    };
  }

  Future<List<EditorInlayHint>?> readInlayHints(
    OpenDoc doc,
    EditorInlayRange range,
    Map<String, Object?> preferences,
    _LocationVersions targets,
    bool Function() current,
  ) async {
    final source = completionSource(doc);
    if (source == null || range.$2 - range.$1 > 100000) return null;
    final response = await _projectRequest(
      doc,
      'provideInlayHints',
      arguments: {'start': range.$1, 'length': range.$2 - range.$1},
      editorFeature: (
        preferences: {...source.options.preferences, ...preferences},
        formatOptions: source.options.formatOptions,
      ),
      isCurrent: current,
    );
    final body = response?['body'];
    if (!current() || body is! List || body.length > 4096) return null;
    final hints = <EditorInlayHint>[];
    for (final hint in body.whereType<Map>()) {
      final position = _typeScriptEditorPosition(hint['position']);
      if (position == null) continue;
      final offset = doc.doc.positionOffset(position.line, position.column);
      if (offset.line != position.line ||
          offset.character != position.column ||
          offset.offsetUtf16 < range.$1 ||
          offset.offsetUtf16 > range.$2) {
        continue;
      }
      final parts = hint['displayParts'];
      final text = hint['text'];
      final label = parts is List
          ? parts
              .take(64)
              .whereType<Map>()
              .map(_inlayPart)
              .nonNulls
              .toList(growable: false)
          : null;
      if ((label == null || label.isEmpty) && (text is! String || text.isEmpty)) {
        continue;
      }
      hints.add(EditorInlayHint({
        'offsetUtf16': offset.offsetUtf16,
        'kind': switch (hint['kind']) {
          'Type' => 1,
          'Parameter' => 2,
          _ => null
        },
        'paddingLeft': hint['whitespaceBefore'] == true,
        'paddingRight': hint['whitespaceAfter'] == true,
        'label': label != null && label.isNotEmpty ? label : text,
      }, targetVersions: targets));
    }
    return hints;
  }

  Map<String, Object?>? _inlayPart(Map part) {
    final text = part['text'];
    if (text is! String || text.isEmpty) return null;
    final span = part['span'];
    final target = span is Map ? typeScriptDefinition(0, [span]) : null;
    return {
      'value': text,
      if (target != null)
        'target': {
          'uri': target.uri,
          'line': target.line,
          'character': target.character,
          'endLine': target.endLine ?? target.line,
          'endCharacter': target.endCharacter ?? target.character,
        },
    };
  }
}
