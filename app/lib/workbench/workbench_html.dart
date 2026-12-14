part of 'workbench_page.dart';

typedef _LanguageServiceKey = ({String path, WorkspaceLspFamily family});

extension _LanguageServiceKeyProperties on _LanguageServiceKey {
  bool get html => family == WorkspaceLspFamily.html;
  bool get stylesheet => family == WorkspaceLspFamily.stylesheet;
  String get label => switch (family) {
        WorkspaceLspFamily.standard => 'rust-analyzer',
        WorkspaceLspFamily.html => 'HTML',
        WorkspaceLspFamily.stylesheet => 'CSS',
      };
}

extension _WorkbenchHtml on _WorkbenchPageState {
  List<String>? get _htmlServerCommand =>
      _bundledLanguageServerCommand('server.mjs');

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

  DocumentLink? _htmlLinkAt(OpenDoc doc, int offset) {
    final source = doc._shared.htmlLinksSource;
    if (doc._shared.lspRoot?.html != true ||
        source == null ||
        source.uri != doc.uri ||
        source.version != doc.doc.version) {
      return null;
    }
    return doc._shared.htmlLinks
        .where((link) => link.startUtf16 <= offset && offset < link.endUtf16)
        .firstOrNull;
  }

  Future<void> _refreshHtmlLinks(OpenDoc doc) {
    final root = doc._shared.lspRoot;
    final uri = doc.uri;
    if (!mounted ||
        _disposing ||
        doc._shared.closed ||
        root?.html != true ||
        uri == null) {
      return Future<void>.value();
    }
    final shared = doc._shared;
    final source = (uri: uri, version: doc.doc.version);
    if (shared.htmlLinksSource == source) return Future<void>.value();
    if (shared.htmlLinkRequest case final existing?) return existing;

    bool current() =>
        mounted &&
        !_disposing &&
        !shared.closed &&
        shared.lspRoot == root &&
        doc.uri == uri;
    Future<void> read() async {
      try {
        final links = await readLspDocumentLinks(doc.id, source.version);
        if (links != null && current() && doc.doc.version == source.version) {
          shared.htmlLinks = links;
          shared.htmlLinksSource = source;
        }
      } on AlulaException catch (error) {
        if (current()) debugPrint('HTML 文档链接：$error');
      } finally {
        shared.htmlLinkRequest = null;
        if (current() && doc.doc.version != source.version) {
          _scheduleSyntaxRefresh(doc.id);
        }
      }
    }

    return shared.htmlLinkRequest = read();
  }
}
