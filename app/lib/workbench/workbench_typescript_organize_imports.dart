part of 'workbench_page.dart';

enum _TypeScriptImportAction {
  organize('source.organizeImports', '组织导入', 'All', 0, 0),
  sort('source.sortImports', '排序导入', 'SortAndCombine', 4, 3),
  removeUnused('source.removeUnusedImports', '移除未使用的导入', 'RemoveUnused', 4, 9);

  const _TypeScriptImportAction(
    this.kind,
    this.title,
    this.mode,
    this.minMajor,
    this.minMinor,
  );
  final String kind;
  final String title;
  final String mode;
  final int minMajor;
  final int minMinor;
}

extension _WorkbenchTypeScriptOrganizeImports on _WorkbenchTypeScript {
  bool supportsImportAction(OpenDoc? doc, _TypeScriptImportAction action) {
    final key = navigationKey(doc);
    return key != null &&
        _typeScriptAtLeast(
            _sdkStates[key.root]?.version, action.minMajor, action.minMinor);
  }

  List<_TypeScriptImportAction> importActions(OpenDoc doc, String? only) => [
        if (only != null)
          for (final action in _TypeScriptImportAction.values)
            if (SaveCodeActionKinds.contains(only, action.kind) &&
                supportsImportAction(doc, action))
              action,
      ];

  Future<List<WorkspaceTextEdit>?> organizeImports(
    OpenDoc doc,
    _TypeScriptImportAction action,
    int version,
    bool Function() isCurrent,
  ) async {
    final source = completionSource(doc);
    final binding = _attached[doc.id];
    if (source == null ||
        binding == null ||
        !supportsImportAction(doc, action)) {
      return null;
    }
    bool current() =>
        isCurrent() &&
        doc.doc.version == version &&
        completionSourceIsCurrent(doc, source);
    if (!current()) return null;
    final resource = source.settings.configuration.forResource(doc.uri);
    final language = binding.language;
    final legacy =
        language.startsWith('javascript') ? 'javascript' : 'typescript';
    T read<T>(String name, T fallback) {
      final key = 'preferences.organizeImports.$name';
      final unified = resource.inspect('js/ts.$key', languageId: language);
      final value = unified.source == null ||
              unified.source == ConfigurationLayer.defaults
          ? resource.getValue('$legacy.$key', languageId: language) ??
              unified.value
          : unified.value;
      return value is T ? value : fallback;
    }

    final collation = read('unicodeCollation', 'ordinal');
    final caseSensitivity = read('caseSensitivity', 'auto');
    final typeOrder = read('typeOrder', 'auto');
    final caseFirst = read<Object>('caseFirst', false);
    final accent = read<bool?>('accentCollation', null);
    final locale = read<String?>('locale', null);
    final numeric = read<bool?>('numericCollation', null);
    final reply = await _projectRequest(
      doc,
      'organizeImports',
      organizeImports: (
        mode: action.mode,
        configuration: (
          formatOptions: source.options.formatOptions,
          preferences: {
            'organizeImportsCollation': collation,
            'organizeImportsIgnoreCase': switch (caseSensitivity) {
              'caseInsensitive' => true,
              'caseSensitive' => false,
              _ => 'auto',
            },
            if (typeOrder != 'auto') 'organizeImportsTypeOrder': typeOrder,
            if (collation == 'unicode') ...{
              if (caseSensitivity != 'caseInsensitive' &&
                  caseFirst != 'default')
                'organizeImportsCaseFirst': caseFirst,
              if (accent != null) 'organizeImportsAccentCollation': accent,
              if (locale != null) 'organizeImportsLocale': locale,
              if (numeric != null) 'organizeImportsNumericCollation': numeric,
            },
          },
        ),
      ),
      isCurrent: current,
    );
    if (!current()) return null;
    final key = localFilePathKey(binding.file);
    final edits = typeScriptOrganizeImportsEdits(
      reply?['body'],
      document: doc.doc,
      version: version,
      isDocument: (path) => localFilePathKey(path) == key,
    );
    return edits
        ?.map((edit) => WorkspaceTextEdit(
              range: WorkspaceTextRange(
                start: WorkspaceTextPosition(edit.line, edit.column),
                end: WorkspaceTextPosition(edit.endLine, edit.endColumn),
              ),
              newText: edit.text,
            ))
        .toList(growable: false);
  }
}
