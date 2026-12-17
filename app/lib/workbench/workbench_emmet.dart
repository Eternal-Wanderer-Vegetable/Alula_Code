part of 'workbench_page.dart';

typedef _EmmetInsertion = ({TextSelection range, String template});

final class _EmmetSession {
  const _EmmetSession(this.root, this.owner, this.started);

  final String root;
  final AlulaDoc owner;
  final Future<bool> started;
}

final class _WorkbenchEmmet {
  _WorkbenchEmmet(this._workbench);

  static const command = 'editor.emmet.action.expandAbbreviation';
  static const _xml = {'xml', 'xsl'};
  static const _stylesheets = {'css', 'scss', 'sass', 'less', 'stylus'};
  static const _languages = {
    'html',
    'jade',
    'slim',
    'haml',
    ..._xml,
    ..._stylesheets,
    'javascriptreact',
    'typescriptreact',
  };
  static const _aliases = {'pug', 'jsx', 'jsx-tags', 'sass-indented'};
  static const _mapping = {'handlebars': 'html', 'php': 'html'};
  static const _numbers = '0123456789';
  static const _stylesheetTriggers = ':!-$_numbers';
  static const _markupTriggers = '!.}:*\$]/>$_numbers';

  final _WorkbenchPageState _workbench;
  _EmmetSession? _session;
  final _balance = _EmmetBalanceHistory();
  Future<void>? stopping;

  bool get _available =>
      _workbench.mounted &&
      !_workbench._disposing &&
      !_workbench._closingWorkbenchWindow &&
      (_workbench._workspaceTrust != null ||
          _workbench._initialWorkspaceTrust == null) &&
      _workbench._languageServicesTrusted;

  ConfigurationLayers _settings(OpenDoc doc) =>
      _workbench._currentExplorerSettings.configuration.forResource(doc.uri);

  Object? _setting(OpenDoc doc, String key) => _settings(doc)
      .getValue('emmet.$key', languageId: _workbench._documentLanguage(doc));

  List<String> _strings(Object? value) => value is List
      ? value.whereType<String>().toList(growable: false)
      : const [];

  String? _language(OpenDoc doc) {
    final language = _workbench._documentLanguage(doc);
    final excluded = _strings(_setting(doc, 'excludeLanguages'));
    if (excluded.contains(language)) return null;
    final settings = _setting(doc, 'includeLanguages');
    final map = {
      ..._mapping,
      if (settings is Map) ...settings,
    };
    final mapped = map[language];
    final effective =
        mapped is String && _languages.contains(mapped) ? mapped : language;
    return !excluded.contains(effective) &&
            (_languages.contains(effective) || _aliases.contains(effective))
        ? effective
        : null;
  }

  bool _eligible(OpenDoc doc) =>
      !doc._shared.closed && !doc.doc.readOnly && _language(doc) != null;

  bool _enabled(OpenDoc doc) => _available && _eligible(doc);

  bool isTabEnabled(OpenDoc doc) =>
      _eligible(doc) &&
      (_available || _workbench._initialWorkspaceTrust != null) &&
      _setting(doc, 'triggerExpansionOnTab') == true;

  bool hasInlineSuggestions(OpenDoc doc) =>
      _setting(doc, 'useInlineCompletions') == true && hasSuggestions(doc);

  Future<_InlineChoice?> inlineSuggestion(
      OpenDoc doc, int caret, bool Function() current) async {
    if (!hasInlineSuggestions(doc)) return null;
    final results = await completions(doc, caret, current);
    if (!current() || results.isEmpty) return null;
    // The pinned extension checks only the first ordinary proposal. In
    // particular "d" must not turn the first "dd" proposal into a snippet.
    final item = results.first;
    final edit = completionEdit(item, doc.doc,
        version: doc.doc.version,
        fallback: (start: caret, end: caret),
        caret: caret,
        replace: true);
    final range = edit.main.range;
    final length = range.end - range.start;
    if (length <= 0 || length > 4096 || edit.main.text.length > 4096) {
      return null;
    }
    final source = doc.doc.readRange(range.start, maxLenUtf16: length);
    if (source.version != doc.doc.version ||
        source.text != item.label ||
        source.startUtf16 != range.start ||
        source.endUtf16 != range.end) {
      return null;
    }
    final expansion = await expandSnippetTemplate(edit.main.text);
    if (!current() || inlineCandidates([expansion.text]).isEmpty) return null;
    return _InlineChoice(expansion.text,
        edit: InlineEdit(range.start, range.end, expansion.text,
            isInlineEdit: true),
        snippet: expansion);
  }

  bool hasSuggestions(OpenDoc doc) =>
      _enabled(doc) && _setting(doc, 'showExpandedAbbreviation') != 'never';

  Future<void> expandActive() async {
    if (_workbench._active case final doc?) await expand(doc);
  }

  void reconcile() {
    if (_session != null && !_workbench._allDocs.any(_enabled)) close();
  }

  bool isTrigger(OpenDoc doc, String character) {
    if (!hasSuggestions(doc)) return false;
    final language = _language(doc);
    final triggers =
        _stylesheets.contains(language) ? _stylesheetTriggers : _markupTriggers;
    return triggers.contains(character);
  }

  String _rootFor(OpenDoc doc) =>
      _workbench._workspaceRoot ??
      (doc.path == null
          ? Directory.current.absolute.path
          : p.dirname(doc.path!));

  Future<_EmmetSession?> _service(OpenDoc doc, {bool math = false}) async {
    bool allowed() =>
        _available &&
        (math ? !doc._shared.closed && !doc.doc.readOnly : _eligible(doc));
    if (!allowed()) return null;
    final root = _rootFor(doc);
    if (_session case final session? when session.root == root) {
      return await session.started && identical(_session, session)
          ? session
          : null;
    }
    if (_session != null) close();
    if (stopping case final stopped?) await stopped;
    if (!allowed() || root != _rootFor(doc)) return null;
    if (_session != null) return _service(doc, math: math);
    final command =
        _workbench._bundledLanguageServerCommand('emmet_server.mjs');
    final core = _workbench._core;
    if (command == null || core == null) return null;
    final owner = core.openDoc(_workbench._nextDocId++, '');
    final starting = startEmmetLanguageService(owner.id, root, command);
    final session = _session = _EmmetSession(root, owner, starting);
    try {
      if (await starting && identical(_session, session)) return session;
    } on Exception catch (error) {
      debugPrint('Emmet server: $error');
    }
    if (identical(_session, session)) close();
    return null;
  }

  List<Map<String, Object>> _ranges(List<TextSelection> selections) => [
        for (final range in selections)
          {
            'start': range.start,
            'end': range.end,
            if (range.baseOffset > range.extentOffset) 'reversed': true,
          },
      ];

  Future<List<Map<String, Object?>>> _request(
    OpenDoc doc,
    String mode,
    List<TextSelection> selections,
    bool Function() current, {
    String? input,
  }) async {
    try {
      final session =
          await _service(doc, math: mode == 'evaluateMathExpression');
      if (session == null || !current()) return const [];
      final language = _workbench._documentLanguage(doc);
      final config = _settings(doc);
      Future<List<Map<String, Object?>>> request([List<String>? approved]) =>
          readEmmetAbbreviations(session.owner.id, {
            'doc': doc.id,
            'version': doc.doc.version,
            'mode': mode,
            if (input != null) 'input': input,
            'language': language,
            'selections': _ranges(selections),
            'settings': {
              for (final key in const [
                'includeLanguages',
                'excludeLanguages',
                'showExpandedAbbreviation',
                'showAbbreviationSuggestions',
                'showSuggestionsAsSnippets',
                'variables',
                'syntaxProfiles',
                'preferences',
                'extensionsPath',
                'optimizeStylesheetParsing',
              ])
                key: config.getValue('emmet.$key', languageId: language),
              if (mode == 'toggleComment')
                'insertSpace': config.getValue('editor.comments.insertSpace',
                    languageId: language),
              if (mode == 'updateImageSize') ...{
                'documentPath': doc.path,
                'imageWorkspaceTrusted': _workbench._languageServicesTrusted,
                if (approved == null)
                  'promptForImageUrls': true
                else
                  'approvedImageUrls': approved,
              },
              'workspaceRoots': _workbench._workspaceRoots.paths,
              'indentation': doc.insertSpaces
                  ? ' ' * doc._shared.indentation.indentSize
                  : '\t',
            },
          });
      bool valid() => current() && identical(_session, session);
      var result = await request();
      if (mode == 'updateImageSize' &&
          result.isNotEmpty &&
          result.first.containsKey('imageUrl')) {
        if (!valid()) return const [];
        final urls = [for (final row in result) row['imageUrl'] as String];
        if (!await _confirmImageUrls(urls) || !valid()) return const [];
        result = await request(urls);
      }
      return valid() ? result : const [];
    } on Exception catch (error) {
      debugPrint('Emmet request: $error');
      return const [];
    }
  }

  // Approvals apply to this command and these exact URLs only. Never take
  // network approval from document text, command arguments or settings.
  Future<bool> _confirmImageUrls(List<String> urls) async {
    final accepted = await showDialog<bool>(
      context: _workbench.context,
      builder: (context) => AlertDialog(
        title: const Text('允许 Emmet 读取本机图片？'),
        scrollable: true,
        content: Text(
            '将向以下地址发送 GET 请求以读取图片尺寸。仅本次允许，不跟随重定向。\n\n${urls.join('\n\n')}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('仅允许一次'),
          ),
        ],
      ),
    );
    return accepted == true;
  }

  Future<List<SuggestCandidate>> completions(
    OpenDoc doc,
    int offset,
    bool Function() current,
  ) async {
    if (!hasSuggestions(doc)) return const [];
    final rows = await _request(
      doc,
      'complete',
      [TextSelection.collapsed(offset: offset)],
      current,
    );
    return [
      for (final row in rows)
        if (row
            case {
              'label': final String label,
              'textEdit': {'newText': final String template}
            })
          SuggestCandidate(
            label: label,
            insertText: template,
            source: 'Emmet',
            isSnippet: true,
            kind: _setting(doc, 'showSuggestionsAsSnippets') == true ? 15 : 1,
            detail: row['detail'] as String?,
            sortText: row['sortText'] as String?,
            filterText: row['filterText'] as String?,
            metadata: row,
          ),
    ];
  }

  Future<void> expand(OpenDoc doc, {bool fromTab = false}) async {
    if (!_eligible(doc) || doc.inputWindow.hasComposition) return;
    _workbench._flushInput(doc);
    final selections = doc.selectionSet;
    final version = doc.doc.version;
    final generation = _workbench._quickOpenWorkspaceGeneration;
    final uri = doc.uri;
    final language = _workbench._documentLanguage(doc);
    bool sameEditor() =>
        _workbench.mounted &&
        !_workbench._disposing &&
        !doc._shared.closed &&
        identical(_workbench._active, doc) &&
        _workbench._quickOpenWorkspaceGeneration == generation &&
        doc.doc.version == version &&
        doc.uri == uri &&
        _workbench._documentLanguage(doc) == language &&
        listEquals(doc.selectionSet, selections);

    bool current() => _enabled(doc) && sameEditor();

    Future<void> fallback() async {
      if (fromTab && sameEditor()) {
        await _workbench._applyIndentation(outdent: false, tabOperation: true);
      }
    }

    if (_workbench._workspaceTrust == null &&
        _workbench._initialWorkspaceTrust != null) {
      await _workbench._initialWorkspaceTrust;
    }
    if (!sameEditor()) return;
    if (!_enabled(doc)) {
      await fallback();
      return;
    }

    if (doc.columnSelection != null ||
        doc.crossWindowSelection != null ||
        fromTab && selections.any((selection) => !selection.isCollapsed)) {
      await fallback();
      return;
    }
    final rows = await _request(doc, 'expand', selections, current);
    if (!current()) return;
    final replacements = <_EmmetInsertion>[
      for (final row in rows)
        if (row
            case {
              'start': final int start,
              'end': final int end,
              'template': final String template
            })
          (
            range: TextSelection(baseOffset: start, extentOffset: end),
            template: template,
          ),
    ];
    if (replacements.isEmpty) {
      await fallback();
      return;
    }
    _workbench._dismissSuggestions();
    await _workbench._insertSnippetTemplateAtSelections(
      doc,
      replacements.first.template,
      language: language,
      isSourceCurrent: current,
      replacements: replacements,
    );
  }

  void close() {
    _balance.reset();
    final previous = _session;
    _session = null;
    if (previous == null) return;
    previous.owner.close();
    final waiting = _stop(previous);
    stopping = waiting;
    unawaited(waiting.whenComplete(() {
      if (identical(stopping, waiting)) stopping = null;
    }));
  }

  Future<void> _stop(_EmmetSession session) async {
    Future<void> stop() async {
      try {
        await stopEmmetLanguageService(session.root);
      } on Exception catch (error) {
        debugPrint('Emmet shutdown: $error');
      }
    }

    await stop();
    try {
      await session.started;
    } on Exception {
      // Stopping a workspace can interrupt the native startup handshake.
    }
    await stop();
  }
}

extension _EmmetTagActions on _WorkbenchEmmet {
  Future<void> tagAction(String action, [Object? arguments]) async {
    final page = _workbench;
    final doc = page._active;
    if (doc == null || doc.doc.readOnly || doc.inputWindow.hasComposition) {
      return;
    }
    final group = page._focused;
    void status(String message) {
      if (page.mounted && !page._disposing && identical(page._active, doc)) {
        page._emmetStatus(message);
      }
    }

    const unavailable = 'Emmet：当前位置没有可操作的节点';
    bool eligible() => action == 'evaluateMathExpression'
        ? !doc._shared.closed && !doc.doc.readOnly
        : _eligible(doc);
    if (!eligible() ||
        doc.columnSelection != null ||
        doc.crossWindowSelection != null ||
        !const {
              'toggleComment',
              'evaluateMathExpression',
              'updateImageSize',
              'reflectCSSValue'
            }.contains(action) &&
            _WorkbenchEmmet._stylesheets.contains(_language(doc))) {
      status(unavailable);
      return;
    }
    page._flushInput(doc);
    final selections = doc.selectionSet;
    final version = doc.doc.version;
    final generation = page._quickOpenWorkspaceGeneration;
    final language = page._documentLanguage(doc);
    final uri = doc.uri;
    if (page._workspaceTrust == null) await page._initialWorkspaceTrust;
    bool current() =>
        _available &&
        eligible() &&
        identical(page._active, doc) &&
        identical(page._focused, group) &&
        page._quickOpenWorkspaceGeneration == generation &&
        doc.doc.version == version &&
        doc.uri == uri &&
        page._documentLanguage(doc) == language &&
        !doc.inputWindow.hasComposition &&
        listEquals(doc.selectionSet, selections);
    if (!current()) {
      status('Emmet：工作区不可用或编辑状态已变化');
      return;
    }

    final wrap = action == 'wrapWithAbbreviation';
    final rename = action == 'updateTag';
    Future<List<Map<String, Object?>>> query(String? value) =>
        _request(doc, action, selections, current, input: value);
    String? input;
    if (arguments is String) {
      input = arguments;
    } else if (arguments is Map) {
      final value = arguments[wrap ? 'abbreviation' : 'tagName'];
      if (value is String) input = value;
    }
    if ((wrap || rename) && input == null) {
      String initial = '';
      if (rename) {
        final names = (await query(null)).map((row) => row['name']).toSet();
        if (!current()) return;
        if (names.isEmpty) {
          status(unavailable);
          return;
        }
        if (names.length == 1) initial = names.single as String;
      }
      final field = doc.inputFieldKey.currentState;
      final window = doc.inputWindow;
      final start = window.startUtf16;
      final source = window.text;
      bool sameWindow() =>
          current() &&
          identical(field, doc.inputFieldKey.currentState) &&
          doc.inputWindow.startUtf16 == start &&
          doc.inputWindow.text == source;

      Future<String> project(String value) async {
        final rows = await query(value);
        if (!sameWindow() || rows.isEmpty) return '';
        final ordered = rows.toList()
          ..sort((a, b) => (a['start'] as int).compareTo(b['start'] as int));
        final preview = StringBuffer();
        var cursor = 0;
        for (final row in ordered) {
          final from = (row['start'] as int) - start;
          final to = (row['end'] as int) - start;
          if (from < cursor || to < from || to > source.length) return '';
          final expansion =
              await expandSnippetTemplate(row['template'] as String);
          if (!sameWindow()) return '';
          preview.write(source.substring(cursor, from));
          preview.write(expansion.text);
          if (preview.length > source.length + 65536) return '';
          cursor = to;
        }
        preview.write(source.substring(cursor));
        return preview.toString();
      }

      var open = true;
      try {
        input = await page._emmetPrompt(initial, wrap ? project : null, (text) {
          if (open && wrap && (text == null || sameWindow())) {
            field?.previewReplacements(text);
          }
        });
      } finally {
        open = false;
        if (wrap) field?.previewReplacements(null);
      }
      if (!current()) return;
      page._focusEditorAfterLayout(group, doc);
      if (input == null || input.isEmpty) return;
    }

    final rows = await query(input);
    if (!current()) return;
    if (rows.isEmpty) {
      status(unavailable);
      return;
    }
    page._dismissSuggestions();
    if (wrap) {
      final replacements = [
        for (final row in rows)
          (
            range: TextSelection(
                baseOffset: row['start'] as int,
                extentOffset: row['end'] as int),
            template: row['template'] as String,
          ),
      ];
      await page._insertSnippetTemplateAtSelections(
          doc, replacements.first.template,
          language: language,
          isSourceCurrent: current,
          replacements: replacements);
      return;
    }

    WorkspaceTextPosition position(int offset) {
      final value = doc.doc.positionAt(offset);
      if (value.version != version || value.offsetUtf16 != offset) {
        throw const WorkspaceEditException('范围已失效');
      }
      return WorkspaceTextPosition(value.line, value.character);
    }

    try {
      final edits = [
        for (final row in rows)
          WorkspaceTextEdit(
            range: WorkspaceTextRange(
                start: position(row['start'] as int),
                end: position(row['end'] as int)),
            newText: row['text'] as String,
          ),
      ];
      page._applyFormattingEdits(
          doc,
          WorkspaceDocumentSnapshot(
            id: doc.id,
            uri: uri ?? 'untitled:emmet-$version',
            version: version,
            text: doc.text,
          ),
          selections,
          edits,
          skipEquivalent: true);
      page._focusEditorAfterLayout(group, doc);
    } on WorkspaceEditException catch (error) {
      status('Emmet：$error');
    } on AlulaException catch (error) {
      status('Emmet：$error');
    }
  }
}

extension _EmmetInput on _WorkbenchPageState {
  Future<String?> _emmetPrompt(
          String initial,
          Future<String> Function(String)? preview,
          ValueChanged<String?> publish) =>
      showDialog<String>(
          context: context,
          barrierColor: preview == null ? null : Colors.transparent,
          builder: (_) => _EmmetPrompt(initial, preview, publish));
}

class _EmmetPrompt extends StatefulWidget {
  const _EmmetPrompt(this.initial, this.preview, this.publish);
  final ValueChanged<String?> publish;
  final String initial;
  final Future<String> Function(String)? preview;

  @override
  State<_EmmetPrompt> createState() => _EmmetPromptState();
}

class _EmmetPromptState extends State<_EmmetPrompt> {
  late final _controller = TextEditingController(text: widget.initial)
    ..selection =
        TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  Timer? _debounce;
  int _revision = 0;
  bool _invalid = false;

  void _change(String value) {
    final load = widget.preview;
    if (load == null) return;
    _debounce?.cancel();
    final revision = ++_revision;
    widget.publish(null);
    if (_invalid) setState(() => _invalid = false);
    if (value.trim().isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 120), () async {
      String result;
      try {
        result = await load(value);
      } on SnippetTemplateException {
        result = '';
      }
      if (mounted && revision == _revision) {
        widget.publish(result.isEmpty ? null : result);
        setState(() => _invalid = result.isEmpty);
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        alignment: widget.preview == null ? null : Alignment.bottomCenter,
        title: widget.preview == null ? const Text('更新标签') : null,
        content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const ValueKey('emmet-tag-input'),
                  decoration: InputDecoration(
                      errorText: _invalid ? '无法预览此缩写' : null,
                      labelText: widget.preview == null ? '输入标签名' : '用缩写包裹'),
                  controller: _controller,
                  autofocus: true,
                  onChanged: _change,
                  onSubmitted: (value) => Navigator.pop(context, value),
                ),
              ],
            )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, _controller.text),
              child: const Text('确定')),
        ],
      );
}

// Retain only ranges. Neither a closed view nor a document is held by history.
final class _EmmetBalanceHistory {
  WeakReference<OpenDoc>? _view;
  int? _version;
  List<TextSelection> _last = const [];
  final _stack = <List<TextSelection>>[];

  void reset() {
    _view = null;
    _last = const [];
    _version = null;
    _stack.clear();
  }

  List<TextSelection>? previous(
      OpenDoc doc, List<TextSelection> current, String action) {
    if (!action.startsWith('balance') ||
        !identical(doc, _view?.target) ||
        _version != doc.doc.version ||
        !listEquals(_last, current)) {
      reset();
    }
    if (action != 'balanceIn' || _stack.isEmpty) return null;
    return _last = _stack.removeLast();
  }

  void record(
      OpenDoc doc, List<TextSelection> before, List<TextSelection> after) {
    _view = WeakReference(doc);
    _version = doc.doc.version;
    if (_stack.length == 64) _stack.removeAt(0);
    _stack.add(List.unmodifiable(before));
    _last = List.unmodifiable(after);
  }
}

extension _EmmetNavigation on _WorkbenchEmmet {
  Future<void> navigate(String action) async {
    final page = _workbench;
    final doc = page._active;
    if (doc == null ||
        !_eligible(doc) ||
        doc.inputWindow.hasComposition ||
        doc.columnSelection != null) {
      return;
    }
    page._flushInput(doc);
    final group = page._focused;
    final selections = doc.selectionSet;
    final version = doc.doc.version;
    final generation = page._quickOpenWorkspaceGeneration;
    final language = page._documentLanguage(doc);
    final uri = doc.uri;
    bool current() =>
        _available &&
        _eligible(doc) &&
        identical(page._active, doc) &&
        identical(page._focused, group) &&
        page._quickOpenWorkspaceGeneration == generation &&
        doc.doc.version == version &&
        doc.uri == uri &&
        page._documentLanguage(doc) == language &&
        !doc.inputWindow.hasComposition &&
        listEquals(doc.selectionSet, selections);
    if (page._workspaceTrust == null) await page._initialWorkspaceTrust;
    if (!current() || selections.length > 64) return;
    var next = _balance.previous(doc, selections, action);
    if (next == null) {
      final rows = await _request(doc, action, selections, current);
      if (!current() || rows.isEmpty || rows.length > selections.length) return;
      final ranges = <TextSelection>[];
      for (final row in rows) {
        final start = row['start'];
        final end = row['end'];
        if (start is! int ||
            end is! int ||
            start < 0 ||
            end < start ||
            end > doc.inputWindow.totalUtf16Length) {
          return;
        }
        final reversed = row['reversed'] == true;
        ranges.add(TextSelection(
          baseOffset: reversed ? end : start,
          extentOffset: reversed ? start : end,
        ));
      }
      next = normalizeSelectionSet(ranges);
    }
    if (next.isEmpty || listEquals(next, selections)) return;
    if (action == 'balanceOut') _balance.record(doc, selections, next);
    page._dismissSuggestions();
    page._setDocSelections(doc, next);
    page._focusEditorAfterLayout(group, doc);
  }
}
