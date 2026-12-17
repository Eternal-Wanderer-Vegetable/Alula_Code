part of 'workbench_page.dart';

typedef _LanguageServiceKey = ({String path, WorkspaceLspFamily family});

extension _LanguageServiceKeyProperties on _LanguageServiceKey {
  bool get html => family == WorkspaceLspFamily.html;
  bool get stylesheet => family == WorkspaceLspFamily.stylesheet;
  bool get jsonLanguage => family == WorkspaceLspFamily.json;
  bool get markdown => family == WorkspaceLspFamily.markdown;
  bool get supportsNativeDocumentLinks =>
      html || stylesheet || jsonLanguage || markdown;
  String get label => switch (family) {
        WorkspaceLspFamily.standard => 'rust-analyzer',
        WorkspaceLspFamily.html => 'HTML',
        WorkspaceLspFamily.stylesheet => 'CSS',
        WorkspaceLspFamily.json => 'JSON',
        WorkspaceLspFamily.markdown => 'Markdown',
        WorkspaceLspFamily.php => 'PHP',
      };
}

extension _WorkbenchHtml on _WorkbenchPageState {
  List<String>? get _htmlServerCommand =>
      _bundledLanguageServerCommand('server.mjs');

  List<String>? _markdownServerCommand() {
    final command = _bundledLanguageServerCommand('markdown_server.mjs');
    return command == null
        ? null
        : [...command, jsonEncode(_workspaceRoots.paths)];
  }

  List<String>? _bundledLanguageServerCommand(String entryPoint) {
    final runtime = _typescript._runtime;
    if (runtime == null) return null;
    final executable = File(Platform.resolvedExecutable).parent.path;
    for (final dir in [
      p.join(executable, 'html-language-server'),
      if (Platform.isMacOS)
        p.join(p.dirname(executable), 'Resources', 'html-language-server'),
      if (kDebugMode) ...[
        p.absolute('native', 'html-language-server'),
        p.absolute('app', 'native', 'html-language-server'),
        p.absolute('scripts', 'html-language-server'),
        p.absolute('..', 'scripts', 'html-language-server'),
      ],
    ]) {
      final script = p.join(dir, entryPoint);
      if (File(script).existsSync() &&
          Directory(p.join(dir, 'node_modules')).existsSync()) {
        return [
          p.join(runtime, Platform.isWindows ? 'node.exe' : 'node'),
          script
        ];
      }
    }
    return null;
  }

  void _configureHtmlDocuments() {
    for (final doc in _allDocs) {
      if (doc._shared.lspRoot?.html == true) _configureHtmlDocument(doc);
    }
  }

  List<Map<String, String>> _workspaceLanguageDataSources(
    WorkspaceConfiguration configuration,
    String setting,
  ) {
    final sources = <({String base, String name})>{};

    void add(String base, Object? value) {
      if (value is! List) return;
      for (final name in value.whereType<String>()) {
        if (sources.length == 33) return;
        sources.add((base: base, name: name));
      }
    }

    final roots = configuration.roots;
    final manifest = _workspaceFile;
    for (final root in roots.paths) {
      final layers = configuration
          .forResource(localFileUri(root))
          .inspect(setting)
          .layerValues;
      add(
          root,
          layers[roots.isUntitled
              ? ConfigurationLayer.folder
              : ConfigurationLayer.workspace]);
      if (root == roots.primary) {
        if (manifest != null) {
          add(p.dirname(manifest.path), layers[ConfigurationLayer.workspace]);
        }
        add(root, layers[ConfigurationLayer.user]);
      }
    }

    return [
      for (final source in sources) {'base': source.base, 'name': source.name}
    ];
  }

  void _configureHtmlDocument(OpenDoc doc, {bool force = false}) {
    final configuration = _currentExplorerSettings.configuration;
    final settings = configuration.forResource(doc.uri);
    final options = jsonEncode({
      'customData':
          _workspaceLanguageDataSources(configuration, 'html.customData'),
      'autoClosingTags': settings.getValue('html.autoClosingTags') == true,
      'validate': {
        'scripts': settings.getValue('html.validate.scripts') != false,
        'styles': settings.getValue('html.validate.styles') != false,
      },
      'css': {
        'validate': settings.getValue('css.validate') != false,
        if (settings.getValue('css.lint') case final Map value) 'lint': value,
      },
      'format': {
        for (final name in const [
          'enable',
          'wrapLineLength',
          'unformatted',
          'contentUnformatted',
          'indentInnerHtml',
          'preserveNewLines',
          'maxPreserveNewLines',
          'indentHandlebars',
          'endWithNewline',
          'extraLiners',
          'wrapAttributes',
          'wrapAttributesIndentSize',
          'templating',
          'unformattedContentDelimiter',
        ])
          name: settings.getValue('html.format.$name'),
      },
      'attributeDefaultValue':
          settings.getValue('html.completion.attributeDefaultValue'),
      'suggest': {
        'html5': settings.getValue('html.suggest.html5') != false,
        'hideEndTagSuggestions':
            settings.getValue('html.suggest.hideEndTagSuggestions') == true,
      },
      'hover': {
        'documentation': settings.getValue('html.hover.documentation') != false,
        'references': settings.getValue('html.hover.references') != false,
      },
    });
    if (!force && doc._shared.htmlSettings == options) return;
    try {
      doc.doc.core.lsp.configureHtml(doc.id, options);
      doc._shared.htmlSettings = options;
    } on AlulaException catch (error) {
      debugPrint('无法更新 HTML 语言设置：$error');
    }
  }
}
