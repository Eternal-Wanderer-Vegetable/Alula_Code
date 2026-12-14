part of 'workbench_page.dart';

typedef _TypeScriptSuggestSource = ({
  _TypeScriptNavigationKey key,
  _ExplorerSettings settings,
  TypeScriptCompletionOptions options,
  bool paths,
  bool autoImports,
  bool nameSuggestions,
  bool completeFunctionCalls,
  bool jsDoc,
  bool autoClosingTags,
});

const _typeScriptCompletionTriggers = {'.', '"', "'", '`', '/', '@', '<', '#'};

extension _WorkbenchTypeScriptCompletion on _WorkbenchTypeScript {
  _TypeScriptSuggestSource? completionSource(OpenDoc doc) {
    final key = navigationKey(doc);
    if (key == null) return null;
    final binding = _attached[doc.id]!;
    final language = binding.language;
    final legacy =
        language.startsWith('javascript') ? 'javascript' : 'typescript';
    final settings = _workbench._currentExplorerSettings;
    final resource = settings.configuration.forResource(doc.uri);
    T read<T>(String name, T fallback, {String? legacyName}) {
      final unified = resource.inspect('js/ts.$name', languageId: language);
      final value = unified.source == null ||
              unified.source == ConfigurationLayer.defaults
          ? resource.getValue('$legacy.${legacyName ?? name}',
                  languageId: language) ??
              unified.value
          : unified.value;
      return value is T ? value : fallback;
    }

    final autoImports = read('suggest.autoImports', true);
    final quote = read('preferences.quoteStyle', 'auto');
    final specifier = read('preferences.importModuleSpecifier', 'shortest');
    final excludedFiles =
        read<List?>('preferences.autoImportFileExcludePatterns', null);
    final excludedModules =
        read<List?>('preferences.autoImportSpecifierExcludeRegexes', null);
    final oldWildcardRoot =
        _typeScriptAtLeast(_sdkStates[key.root]?.version, 5, 4)
            ? ''
            : p.rootPrefix(binding.root);
    String excludePattern(String pattern) {
      if (p.isAbsolute(pattern)) return pattern;
      if (pattern.startsWith('*')) return '$oldWildcardRoot$pattern';
      if (RegExp(r'^\.\.?([/\\]|$)').hasMatch(pattern)) {
        return p.normalize(p.join(binding.root, pattern));
      }
      return '$oldWildcardRoot**${p.separator}$pattern';
    }

    return (
      key: key,
      settings: settings,
      paths: read('suggest.paths', true),
      autoImports: autoImports,
      nameSuggestions: read('suggest.names', true),
      completeFunctionCalls: read('suggest.completeFunctionCalls', false),
      jsDoc: read('suggest.jsdoc.enabled', true,
          legacyName: 'suggest.completeJSDocs'),
      autoClosingTags:
          read('autoClosingTags.enabled', true, legacyName: 'autoClosingTags'),
      options: (
        preferences: {
          if (quote == 'single' || quote == 'double') 'quotePreference': quote,
          if (const {'relative', 'non-relative', 'project-relative'}
              .contains(specifier))
            'importModuleSpecifierPreference': specifier,
          'importModuleSpecifierEnding':
              read('preferences.importModuleSpecifierEnding', 'auto'),
          'includeCompletionsForModuleExports': autoImports,
          'includeCompletionsForImportStatements':
              read('suggest.includeCompletionsForImportStatements', true),
          'includePackageJsonAutoImports':
              read('preferences.includePackageJsonAutoImports', 'auto'),
          'preferTypeOnlyAutoImports':
              read('preferences.preferTypeOnlyAutoImports', false),
          if (excludedFiles != null)
            'autoImportFileExcludePatterns':
                excludedFiles.whereType<String>().map(excludePattern).toList(),
          if (excludedModules != null)
            'autoImportSpecifierExcludeRegexes':
                excludedModules.whereType<String>().toList(),
          'includeCompletionsWithSnippetText': true,
          'useLabelDetailsInCompletionEntries': true,
          'allowIncompleteCompletions': true,
          'jsxAttributeCompletionStyle': switch (
              read('preferences.jsxAttributeCompletionStyle', 'auto')) {
            'braces' => 'braces',
            'none' => 'none',
            _ => 'auto',
          },
          'generateReturnInDocTemplate':
              read('suggest.jsdoc.generateReturns', true),
        },
        formatOptions: {
          'newLineCharacter': '\n',
          'tabSize': doc.tabSize,
          'indentSize': doc.tabSize,
          'convertTabsToSpaces': doc.insertSpaces,
          'insertSpaceAfterCommaDelimiter':
              read('format.insertSpaceAfterCommaDelimiter', true),
          'insertSpaceAfterOpeningAndBeforeClosingNonemptyBraces': read(
              'format.insertSpaceAfterOpeningAndBeforeClosingNonemptyBraces',
              true),
          'semicolons': read('format.semicolons', 'ignore'),
        },
      ),
    );
  }

  bool completionSourceIsCurrent(
          OpenDoc doc, _TypeScriptSuggestSource source) =>
      navigationKey(doc) == source.key &&
      identical(_workbench._currentExplorerSettings, source.settings) &&
      doc.tabSize == source.options.formatOptions['tabSize'] &&
      doc.insertSpaces == source.options.formatOptions['convertTabsToSpaces'];

  bool triggersCompletion(
      OpenDoc doc, _SuggestPosition position, String typed) {
    if (_typeScriptCompletionTriggers.contains(typed)) return true;
    if (typed == '*') {
      return completionSource(doc)?.jsDoc == true &&
          _typeScriptDocCommentRange(doc, position.caret, doc.doc.version) !=
              null;
    }
    if (typed != ' ' || !_typeScriptAtLeast(sdkFor(doc)?.version, 4, 3)) {
      return false;
    }
    final source = completionSource(doc);
    if (source?.options.preferences['includeCompletionsForImportStatements'] !=
        true) {
      return false;
    }
    final local = position.caret - doc.inputWindow.startUtf16;
    final text = position.value.text;
    final start = text.lastIndexOf('\n', local - 1) + 1;
    return text.substring(start, local) == 'import ';
  }

  Future<TypeScriptCompletions?> completions(
    OpenDoc doc,
    _TypeScriptSuggestSource source,
    int offset,
    int version,
    CompletionTriggerKind trigger,
    String? triggerCharacter,
    bool Function() isCurrent,
  ) async {
    final position = doc.doc.positionAt(offset);
    if (position.version != version || position.offsetUtf16 != offset) {
      return null;
    }
    final body = await _positionRequest(
      doc,
      offset,
      version,
      'completionInfo',
      completion: source.options,
      arguments: {
        'includeExternalModuleExports': source.autoImports,
        'includeInsertTextCompletions': true,
        'triggerKind': trigger.wireValue,
        if (triggerCharacter != null) 'triggerCharacter': triggerCharacter,
      },
      isCurrent: isCurrent,
    );
    return !isCurrent()
        ? null
        : typeScriptCompletions(
            body,
            line: position.line,
            column: position.character,
            autoImports: source.autoImports,
            paths: source.paths,
            nameSuggestions: source.nameSuggestions,
            callCommitCharacter: !source.completeFunctionCalls,
          );
  }

  Future<TypeScriptCompletionDetails?> resolveCompletion(
    OpenDoc doc,
    _TypeScriptSuggestSource source,
    TypeScriptCompletionEntry entry,
    int offset,
    int version,
    bool Function() isCurrent,
  ) async {
    final file = _attached[doc.id]?.file;
    if (file == null) return null;
    final body = await _positionRequest(
      doc,
      offset,
      version,
      'completionEntryDetails',
      completion: source.options,
      arguments: {
        'entryNames': [entry.identifier]
      },
      isCurrent: isCurrent,
    );
    if (!isCurrent()) return null;
    final key = localFilePathKey(file);
    return typeScriptCompletionDetails(
      body,
      entry,
      isDocument: (path) => localFilePathKey(path) == key,
      document: doc.doc,
      version: version,
    );
  }

  Future<bool> canInsertCall(
    OpenDoc doc,
    _SuggestPosition position,
    int version,
    bool Function() isCurrent,
  ) async {
    final input = position.value.text;
    final caret = position.caret - doc.inputWindow.startUtf16;
    final lineStart = caret == 0 ? 0 : input.lastIndexOf('\n', caret - 1) + 1;
    if (RegExp(r'^[\w$]*[ \t]*\(').hasMatch(input.substring(caret)) ||
        RegExp(r'<\s*\w*$').hasMatch(input.substring(lineStart, caret))) {
      return false;
    }
    final quickInfo = await _positionRequest(
      doc,
      position.caret,
      version,
      'quickinfo',
      isCurrent: isCurrent,
    );
    final kind = quickInfo is Map ? quickInfo['kind'] : null;
    return isCurrent() &&
        !const {'var', 'let', 'const', 'alias'}.contains(kind);
  }
}
