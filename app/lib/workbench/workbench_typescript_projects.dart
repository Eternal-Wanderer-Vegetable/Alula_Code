part of 'workbench_page.dart';

extension _WorkbenchTypeScriptProjects on _WorkbenchTypeScript {
  Map<String, Object?> _inferredCompilerOptions([String? version]) {
    final settings =
        _workbench._currentExplorerSettings.configuration.forResource();
    const prefix = 'js/ts.implicitProjectConfig.';
    final checkJs = settings.inspect('${prefix}checkJs');
    final target = settings.inspect('${prefix}target');
    final modern = _typeScriptAtLeast(version, 5, 4);
    return {
      'module': settings.getValue('${prefix}module') ??
          (modern ? 'Preserve' : 'ESNext'),
      'moduleResolution': modern ? 'Bundler' : 'Node',
      'target': target.source == ConfigurationLayer.defaults &&
              !_typeScriptAtLeast(version, 5, 7)
          ? 'ES2022'
          : target.value ?? 'ES2022',
      'jsx': _typeScriptAtLeast(version, 4, 1) ? 'react-jsx' : 'Preserve',
      if (_typeScriptAtLeast(version, 5, 0)) 'allowImportingTsExtensions': true,
      if (checkJs.source != ConfigurationLayer.defaults &&
          checkJs.value is bool)
        'checkJs': checkJs.value,
      'experimentalDecorators':
          settings.getValue('${prefix}experimentalDecorators') ?? false,
      'strictNullChecks':
          settings.getValue('${prefix}strictNullChecks') ?? true,
      'strictFunctionTypes':
          settings.getValue('${prefix}strictFunctionTypes') ?? true,
      'strict': settings.getValue('${prefix}strict') ?? true,
      'sourceMap': true,
      'allowJs': true,
      'allowSyntheticDefaultImports': true,
      'allowNonTsExtensions': true,
      'resolveJsonModule': true,
    };
  }

  void _configureProject(
    AlulaTypeScript bridge,
    int id,
    String root,
    Map<String, Object?> options,
  ) {
    if (mapEquals(_projectOptions[root], options)) return;
    try {
      bridge.configureInferredProject(id, options);
      _projectOptions[root] = options;
      _navigationRevisions.update(root, (value) => value + 1, ifAbsent: () => 1);
      _workbench._scheduleOutlineRefresh();
    } on AlulaException catch (error) {
      debugPrint('TypeScript inferred compiler options: $error');
    }
  }

  void _forgetProject(String root) {
    _projectOptions.remove(root);
    _navigationRevisions.remove(root);
    final notice = _projectNotices.remove(root);
    if (notice != null) _workbench._notifications.dismiss(notice);
  }

  Future<Map<String, Object?>?> _projectRequest(
    OpenDoc document,
    String command, {
    Map<String, Object?> arguments = const {},
    TypeScriptWorkspaceSymbolOptions? workspaceSymbols,
    TypeScriptCompletionOptions? completion,
    TypeScriptOrganizeImportsOptions? organizeImports,
    TypeScriptCompletionOptions? rename,
    TypeScriptCompletionOptions? codeAction,
    TypeScriptCompletionOptions? editorFeature,
    bool Function()? isCurrent,
  }) async {
    final bridge = _bridge;
    final binding = _binding(document);
    if (bridge == null || binding == null || !_available) return null;
    await _refreshing;
    if (isCurrent?.call() == false ||
        _attached[document.id] != binding ||
        document._shared.closed ||
        _binding(document) != binding ||
        !_available) {
      return null;
    }
    final version = document.doc.version;
    return _sendProjectRequest(
      bridge,
      document.id,
      version,
      command,
      arguments: arguments,
      workspaceSymbols: workspaceSymbols,
      completion: completion,
      organizeImports: organizeImports,
      rename: rename,
      codeAction: codeAction,
      editorFeature: editorFeature,
      isCurrent: () =>
          isCurrent?.call() != false &&
          _available &&
          !document._shared.closed &&
          document.doc.version == version &&
          _attached[document.id] == binding &&
          _binding(document) == binding,
    );
  }

  Future<Map<String, Object?>?> _sendProjectRequest(
    AlulaTypeScript bridge,
    int documentId,
    int version,
    String command, {
    required Map<String, Object?> arguments,
    TypeScriptWorkspaceSymbolOptions? workspaceSymbols,
    TypeScriptCompletionOptions? completion,
    TypeScriptOrganizeImportsOptions? organizeImports,
    TypeScriptCompletionOptions? rename,
    TypeScriptCompletionOptions? codeAction,
    TypeScriptCompletionOptions? editorFeature,
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) return null;
    TypeScriptRequest? request;
    var completed = false;
    try {
      request = bridge.request(
        documentId,
        command,
        version: version,
        arguments: arguments,
        workspaceSymbols: workspaceSymbols,
        completion: completion,
        organizeImports: organizeImports,
        rename: rename,
        codeAction: codeAction,
        editorFeature: editorFeature,
      );
      final timer = Stopwatch()..start();
      while (timer.elapsed < const Duration(seconds: 8) && isCurrent()) {
        final result = bridge.poll(documentId, request);
        if (result['status'] != 'pending') {
          completed = true;
          final response = result['response'];
          if (response is Map<String, Object?> && response['success'] == true) {
            return response;
          }
          return null;
        }
        final delay = Completer<bool>();
        late final Timer poll;
        poll = Timer(const Duration(milliseconds: 18), () {
          _projectPolls.remove(poll);
          delay.complete(true);
        });
        _projectPolls[poll] = delay;
        if (!await delay.future) break;
      }
    } on AlulaException catch (error) {
      debugPrint('TypeScript project request $command: $error');
    } finally {
      if (request != null && !completed) {
        try {
          bridge.cancel(documentId, request);
        } on AlulaException catch (error) {
          debugPrint('TypeScript project request cancellation: $error');
        }
      }
    }
    return null;
  }

  Future<void> openProjectConfig() async {
    final doc = _workbench._active;
    final binding = doc == null ? null : _binding(doc);
    if (doc == null || binding == null || !_available) return;
    final response = await _projectRequest(
      doc,
      'projectInfo',
      arguments: {'needFileNameList': false},
    );
    if (!_available || !identical(doc, _workbench._active)) return;
    final body = response?['body'];
    final config = body is Map ? body['configFileName'] : null;
    if (config is! String || config.isEmpty) {
      _projectMessage('无法确定当前文件的项目配置。');
      return;
    }
    if (config.startsWith('/dev/null/')) {
      _showInferredProject(binding);
      return;
    }
    if (!p.isAbsolute(config) || !File(config).existsSync()) {
      _projectMessage('找不到项目配置文件：$config');
      return;
    }
    await _workbench._openFileAndFocus(p.normalize(config));
    _showConfigProblem(doc.id, binding.root, config: config);
  }

  Future<void> reloadProjects() async {
    final active = _workbench._active;
    final file = active?.path;
    if (!_available || file == null) return;
    final root = containingWorkspaceRoot(_workbench._workspaceRoots, file);
    if (root == null) return;
    final doc = _binding(active!) != null
        ? active
        : _workbench._allDocs
            .where((doc) => _binding(doc)?.root == root)
            .firstOrNull;
    if (doc == null) return;
    final bridge = _bridge;
    if (bridge == null) return;
    await _refreshing;
    if (!_available || _attached[doc.id]?.root != root) return;
    try {
      bridge.reloadProjects(doc.id);
      _navigationRevisions.update(root, (value) => value + 1, ifAbsent: () => 1);
      _workbench._typeScriptSdkStatusChanged();
      _diagnostics.schedule(root, force: true);
    } on AlulaException {
      _projectMessage('项目重载失败，请重试。');
      return;
    }
    // Older SDKs handle reloadProjects without an acknowledgement. The
    // subsequent ordered query provides a response after the reload runs.
    final response = await _projectRequest(
      doc,
      'projectInfo',
      arguments: {'needFileNameList': false},
    );
    if (!_available || _binding(doc)?.root != root) return;
    if (response == null) {
      _projectMessage('项目重载失败，请重试。');
      return;
    }
    _showConfigProblem(doc.id, root);
  }

  void _showInferredProject(TypeScriptDocumentBinding binding) {
    final isJavaScript = binding.language.startsWith('javascript');
    final name = isJavaScript ? 'jsconfig.json' : 'tsconfig.json';
    final path = p.join(binding.root, name);
    _workbench._notifications.notify(
      severity: WorkbenchNotificationSeverity.info,
      message: '当前文件由推断项目管理。',
      source: 'TypeScript',
      sourceId: 'alula.typescript.project',
      actions: [
        WorkbenchNotificationAction(
          label: '配置 $name',
          run: () async {
            if (!_available ||
                !_workbench._workspaceRoots.paths.contains(binding.root)) {
              return;
            }
            if (File(path).existsSync()) {
              await _workbench._openFileAndFocus(path);
              return;
            }
            final options =
                _inferredCompilerOptions(_sdkStates[binding.root]?.version)
                  ..remove('allowNonTsExtensions')
                  ..remove('allowImportingTsExtensions');
            if (isJavaScript) options.remove('sourceMap');
            final content = const JsonEncoder.withIndent('  ').convert({
              'compilerOptions': options,
              'exclude': ['node_modules', '**/node_modules/*'],
            });
            await _workbench._newUntitledFile(
                name: name, initialText: '$content\n');
          },
        ),
      ],
    );
  }

  void _projectMessage(String message) {
    _workbench._notifications.notify(
      severity: WorkbenchNotificationSeverity.warning,
      message: message,
      source: 'TypeScript',
      sourceId: 'alula.typescript.project',
    );
  }

  void _showConfigProblem(int docId, String root, {String? config}) {
    final bridge = _bridge;
    if (!_available || bridge == null || !_attached.containsKey(docId)) return;
    final previous = _projectNotices.remove(root);
    if (previous != null) _workbench._notifications.dismiss(previous);
    final seen = <String>{};
    try {
      for (final event in bridge.configurationEvents(docId).reversed) {
        final configPath = event['configFile'];
        final diagnostics = event['diagnostics'];
        if (configPath is! String ||
            diagnostics is! List ||
            (config != null && !_workbench._pathsEqual(config, configPath)) ||
            containingWorkspaceRoot(_workbench._workspaceRoots, configPath) !=
                root ||
            !seen.add(_workbench._canonicalPath(configPath)) ||
            !File(configPath).existsSync()) {
          continue;
        }
        for (final diagnostic in diagnostics.whereType<Map>()) {
          final message = diagnostic['text'];
          if (diagnostic['category'] != 'error' || message is! String) continue;
          final location = diagnostic['start'];
          final line = location is Map ? location['line'] as int? : null;
          final column = location is Map ? location['offset'] as int? : null;
          final source = diagnostic['fileName'];
          final path =
              source is String && p.isAbsolute(source) ? source : configPath;
          final notice = _workbench._notifications.notify(
            severity: WorkbenchNotificationSeverity.error,
            message:
                '${p.basename(path)}${line == null ? '' : ':$line'} · $message',
            source: 'TypeScript',
            sourceId: 'alula.typescript.project',
            actions: [
              WorkbenchNotificationAction(
                label: '转到配置错误',
                run: () => _openConfigProblem(path, line, column),
              ),
            ],
          );
          _projectNotices[root] = notice.id;
          return;
        }
      }
    } on AlulaException catch (error) {
      debugPrint('TypeScript project diagnostics: $error');
    }
  }

  Future<void> _openConfigProblem(String path, int? line, int? column) async {
    if (!_available || !File(path).existsSync()) return;
    await _workbench._openFileAndFocus(path);
    final target = _workbench._active;
    final opened = target?.path;
    if (!_available ||
        target == null ||
        opened == null ||
        !_workbench._pathsEqual(opened, path) ||
        line == null ||
        line < 1) {
      return;
    }
    if (target.isDirty) {
      _projectMessage('配置诊断对应磁盘上已保存的内容。');
      return;
    }
    final selection = _workbench._documentLocationSelection(
      target.doc,
      startLine: line,
      endLine: line,
      startColumn: column ?? 1,
      endColumn: column ?? 1,
    );
    _workbench._setDocSelection(target, selection);
    _workbench._focusEditorAfterLayout(_workbench._focused, target);
  }
}
