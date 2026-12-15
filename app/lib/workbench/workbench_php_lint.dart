part of 'workbench_page.dart';

typedef _PhpLintSettings = ({String? root, String? executable, bool onType});

final class _PhpLintDocument {
  _PhpLintDocument(this.doc, this.uri) : version = doc.doc.version;

  final OpenDoc doc;
  final String uri;
  int version;
  Timer? debounce;
  bool hasResult = false;
}

final class _WorkbenchPhpLint {
  _WorkbenchPhpLint(this._workbench);

  static const _executableSetting = 'php.validate.executablePath';

  final _WorkbenchPageState _workbench;
  final _documents = <int, _PhpLintDocument>{};
  final _ready = <int>{};
  _PhpLintSettings? _configuration;
  AlulaDoc? requestDocument;
  AlulaPhpLint? _bridge;
  _PhpLintDocument? _running;
  Future<void>? pending;
  int _ticket = 0;
  String? _lastFailure;
  bool _refreshQueued = false;

  bool hasResultFor(OpenDoc doc) =>
      _documents[doc.id]?.hasResult == true && _isFile(doc);

  bool get _trusted =>
      !_workbench._disposing &&
      !_workbench._closingWorkbenchWindow &&
      (_workbench._workspaceTrust != null ||
          _workbench._initialWorkspaceTrust == null) &&
      _workbench._languageServicesTrusted;

  _PhpLintSettings? _settings() {
    if (!_trusted) return null;
    final settings =
        _workbench._currentExplorerSettings.configuration.forResource();
    if (settings.getValue('php.validate.enable') == false) return null;
    final executable = settings.inspect(_executableSetting);
    final path = [
      executable.layerValues[ConfigurationLayer.policy],
      executable.layerValues[ConfigurationLayer.workspace],
      executable.layerValues[ConfigurationLayer.user],
    ].whereType<String>().where((value) => value.isNotEmpty).firstOrNull;
    return (
      root: _workbench._workspaceRoot,
      executable: path,
      onType: settings.getValue('php.validate.run') == 'onType',
    );
  }

  bool _isFile(OpenDoc doc) =>
      !doc._shared.closed &&
      !doc.doc.readOnly &&
      doc.path != null &&
      _workbench._documentLanguage(doc) == 'php';

  void reconcile() {
    final settings = _settings();
    if (_configuration != settings) {
      close();
      _configuration = settings;
    }
    if (settings == null) return;
    final documents = _workbench._allDocs.where(_isFile).toList();
    final openIds = documents.map((doc) => doc.id).toSet();
    for (final id in _documents.keys.toList()) {
      if (!openIds.contains(id)) _forget(id);
    }
    for (final doc in documents) {
      observe(doc);
    }
    if (_documents.isEmpty) close();
  }

  void observe(OpenDoc doc, {bool saved = false}) {
    final settings = _configuration;
    if (settings == null || !_trusted) return;
    if (!_isFile(doc)) {
      _forget(doc.id);
      return;
    }
    final uri = _workbench._problemsResourceUri(doc.path!);
    final previous = _documents[doc.id];
    if (previous?.uri != uri) {
      _forget(doc.id);
      final document = _documents[doc.id] = _PhpLintDocument(doc, uri);
      _schedule(document, settings);
      return;
    }

    final document = previous!;
    final version = doc.doc.version;
    if (version == document.version) {
      if (saved && !settings.onType) _schedule(document, settings);
      return;
    }

    document.version = version;
    if (document.hasResult) _queueProblemsRefresh();
    if (settings.onType || saved) {
      _schedule(document, settings);
    } else {
      _cancel(document);
    }
  }

  void _schedule(_PhpLintDocument document, _PhpLintSettings settings) {
    _cancel(document);
    document.debounce = Timer(
      settings.onType ? const Duration(milliseconds: 250) : Duration.zero,
      () {
        document.debounce = null;
        _ready.add(document.doc.id);
        _drain();
      },
    );
  }

  void _cancel(_PhpLintDocument document) {
    document.debounce?.cancel();
    document.debounce = null;
    _ready.remove(document.doc.id);
    if (identical(_running, document)) _bridge?.cancel();
  }

  void _forget(int id) {
    final removed = _documents.remove(id);
    if (removed == null) return;
    _cancel(removed);
    _bridge?.discard(removed.uri);
    if (removed.hasResult) _queueProblemsRefresh();
  }

  void _drain() {
    final settings = _configuration;
    final core = _workbench._core;
    if (_running != null ||
        _ready.isEmpty ||
        settings == null ||
        core == null ||
        !_trusted) {
      return;
    }
    final id = _ready.first;
    _ready.remove(id);
    final document = _documents[id];
    if (document == null || !_isFile(document.doc)) return;
    final owner = requestDocument ??= core.openDoc(_workbench._nextDocId++, '');
    final bridge = _bridge ??= AlulaPhpLint(core, owner.id);
    final ticket = ++_ticket;
    bridge.begin(ticket);
    _running = document;
    final version = document.version;
    pending =
        _run(bridge, document, settings, ticket, version).whenComplete(() {
      _running = null;
      pending = null;
      _drain();
    });
  }

  Future<void> _run(
    AlulaPhpLint bridge,
    _PhpLintDocument document,
    _PhpLintSettings settings,
    int ticket,
    int version,
  ) async {
    String status;
    try {
      status = await runPhpLint(bridge.owner, {
        'ticket': ticket,
        'doc': document.doc.id,
        'version': version,
        'file': document.doc.path,
        'uri': document.uri,
        'root': settings.root,
        'executable': settings.executable,
        'onType': settings.onType,
      });
    } on Exception catch (error) {
      debugPrint('PHP lint: $error');
      status = 'commandFailed';
    }
    if (!_trusted ||
        !identical(_bridge, bridge) ||
        !identical(_documents[document.doc.id], document) ||
        document.version != version ||
        status == 'cancelled') {
      return;
    }
    if (status == 'published') {
      document.hasResult = true;
      _lastFailure = null;
      _queueProblemsRefresh();
    } else {
      _notifyFailure(status, document, settings);
    }
  }

  void _notifyFailure(
    String failure,
    _PhpLintDocument document,
    _PhpLintSettings settings,
  ) {
    if (_lastFailure == failure) return;
    _lastFailure = failure;
    final message = switch (failure) {
      'missingExecutable' => '未找到 PHP。请安装 PHP CLI，或在设置中指定 PHP 可执行文件。',
      'invalidExecutable' => '无法启动配置的 PHP。请在设置中检查可执行文件路径。',
      'timedOut' => 'PHP 语法验证超时。请检查 PHP CLI 后重试。',
      'bufferTooLarge' => '缓冲区超出 PHP 输入验证上限。可切换为保存时验证。',
      _ => 'PHP 语法验证失败。请检查 PHP CLI 后重试。',
    };
    _workbench._notifications.notify(
      severity: WorkbenchNotificationSeverity.warning,
      message: message,
      source: 'PHP',
      sourceId: 'alula.php.lint',
      actions: [
        WorkbenchNotificationAction(
          label: '打开设置',
          key: 'php-lint-settings',
          run: () => _workbench._openSettingsGui(
            failure == 'bufferTooLarge'
                ? '@id:php.validate.run'
                : '@id:$_executableSetting',
          ),
        ),
        if (failure == 'timedOut' || failure == 'commandFailed')
          WorkbenchNotificationAction(
            label: '重试验证',
            key: 'php-lint-retry',
            run: () async {
              if (!_trusted ||
                  _configuration != settings ||
                  !identical(_documents[document.doc.id], document)) {
                return;
              }
              _lastFailure = null;
              _schedule(document, settings);
            },
          ),
      ],
    );
  }

  void close() {
    for (final document in _documents.values) {
      document.debounce?.cancel();
    }
    _documents.clear();
    _ready.clear();
    _configuration = null;
    _lastFailure = null;
    _bridge?.close();
    _bridge = null;
    if (requestDocument case final owner?) {
      requestDocument = null;
      owner.close();
      _queueProblemsRefresh();
    }
  }

  void _queueProblemsRefresh() {
    if (_refreshQueued) return;
    _refreshQueued = true;
    scheduleMicrotask(() {
      _refreshQueued = false;
      if (!_workbench._closingWorkbenchWindow) {
        _workbench._refreshPublishedProblems();
      }
    });
  }
}
