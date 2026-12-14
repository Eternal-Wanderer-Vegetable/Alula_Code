part of 'workbench_page.dart';

final class _WorkbenchTypeScript {
  _WorkbenchTypeScript(this._workbench);

  final _WorkbenchPageState _workbench;
  final _attached = <int, TypeScriptDocumentBinding>{};
  late final _diagnostics = _TypeScriptDiagnostics(this);
  final _exits = <String, (int, TypeScriptExitSubscription)>{};
  final _recoveredRoots = <String>{};
  final _stoppedRoots = <String>{};
  final _restarting = <String>{};
  final _projectOptions = <String, Map<String, Object?>>{};
  final _navigationRevisions = <String, int>{};
  final _projectNotices = <String, int>{};
  final _sdkStates = <String, _TypeScriptSdkState>{};
  final _failedSdks = <String, String>{};
  final _promptedSdkRoots = <String>{};
  int? _owner;
  int _epoch = 0;
  bool _dirty = false;
  Future<void>? _refreshing;
  Timer? _closingTagTimer;
  final _projectPolls = <Timer, Completer<bool>>{};

  AlulaTypeScript? get _bridge => _workbench._core?.typescript;

  late final String? _runtime = _findRuntime();

  static String? _findRuntime() {
    final executable = File(Platform.resolvedExecutable).parent.path;
    for (final root in [
      p.join(executable, 'tsserver'),
      if (Platform.isMacOS)
        p.join(p.dirname(executable), 'Resources', 'tsserver'),
      if (kDebugMode) ...[
        p.absolute('native', 'tsserver'),
        p.absolute('app', 'native', 'tsserver'),
      ],
    ]) {
      final node = p.join(root, Platform.isWindows ? 'node.exe' : 'node');
      final service = p.join(root, 'typescript', 'lib', 'tsserver.js');
      if (File(node).existsSync() && File(service).existsSync()) return root;
    }
    return null;
  }

  TypeScriptDocumentBinding? _binding(OpenDoc doc) {
    final file = doc.path;
    if (file == null || doc._shared.closed || doc.doc.readOnly) return null;
    final language = _workbench._documentLanguage(doc);
    if (!const {
      'javascript',
      'javascriptreact',
      'typescript',
      'typescriptreact',
    }.contains(language)) {
      return null;
    }
    final root = containingWorkspaceRoot(_workbench._workspaceRoots, file);
    if (root == null || _workbench._unavailableWorkspaceRoots.contains(root)) {
      return null;
    }
    return (root: root, file: file, language: language);
  }

  bool get _available =>
      !_workbench._disposing &&
      !_workbench._closingWorkbenchWindow &&
      (_workbench._workspaceTrust != null ||
          _workbench._initialWorkspaceTrust == null) &&
      _workbench._languageServicesTrusted;

  void refresh() {
    _dirty = true;
    _refreshing ??= _reconcile().whenComplete(() {
      _refreshing = null;
      if (_dirty) {
        refresh();
      } else {
        _diagnostics.reconcile();
      }
    });
  }

  Future<void> _reconcile() async {
    while (_dirty) {
      _dirty = false;
      final bridge = _bridge;
      if (bridge == null || !_available) continue;
      final wanted = <int, TypeScriptDocumentBinding>{};
      for (final doc in _workbench._allDocs) {
        final binding = _binding(doc);
        if (binding != null) wanted[doc.id] = binding;
      }
      final liveRoots = wanted.values.map((binding) => binding.root).toSet();
      _recoveredRoots.retainAll(liveRoots);
      _stoppedRoots.retainAll(liveRoots);
      for (final entry in _attached.entries.toList()) {
        if (wanted[entry.key] != entry.value) _detach(bridge, entry.key);
      }
      if (wanted.isEmpty) continue;
      final runtime = _runtime;
      if (runtime == null) continue;
      final owner = _owner ??= bridge.newOwner();
      final workspaceRoots = _workbench._workspaceRoots.paths.toSet();
      _failedSdks.removeWhere((root, _) => !workspaceRoots.contains(root));
      _promptedSdkRoots.retainAll(workspaceRoots);
      final requested = {
        for (final root in liveRoots) root: _requestedSdk(root),
      };
      final acquisitions = {
        for (final root in liveRoots) root: _acquisitionOptions(root),
      };
      for (final entry in requested.entries) {
        final current = _sdkStates[entry.key];
        if (current != null &&
            (current.requested != entry.value ||
                current.acquisition != acquisitions[entry.key])) {
          _detachRoot(bridge, entry.key);
        }
      }
      final epoch = _epoch;
      for (final entry in wanted.entries) {
        if (epoch != _epoch || _dirty) break;
        final id = entry.key;
        final binding = entry.value;
        if (_restarting.contains(binding.root) ||
            _stoppedRoots.contains(binding.root)) {
          continue;
        }
        if (_attached.containsKey(id)) {
          _configureProject(bridge, id, binding.root,
              _inferredCompilerOptions(_sdkStates[binding.root]?.version));
          _maybeOfferWorkspaceSdk(binding.root);
          continue;
        }
        try {
          final acquisition = acquisitions[binding.root]!;
          final candidate = await _attachSdk(
            id, owner, binding, runtime, requested[binding.root], acquisition, epoch,
          );
          if (candidate == null) break;
          final (status, actual) = candidate;
          final current =
              _workbench._allDocs.where((doc) => doc.id == id).firstOrNull;
          if (epoch != _epoch ||
              !_available ||
              current == null ||
              _binding(current) != binding ||
              _acquisitionOptions(binding.root) != acquisition) {
            bridge.detach(id);
            break;
          }
          _attached[id] = binding;
          if (status['alive'] != true) {
            _recover(binding.root);
            break;
          }
          _watchExit(bridge, id, binding.root);
          final next = (
            requested: requested[binding.root],
            actual: actual,
            version: status['version'] as String,
            generation: status['generation'] as int,
            serverPath: status['serverPath'] as String,
            acquisition: acquisition,
          );
          if (_sdkStates[binding.root] != next) {
            _sdkStates[binding.root] = next;
            _updateSdkStatus();
          }
          _configureProject(
              bridge, id, binding.root, _inferredCompilerOptions(next.version));
          _maybeOfferWorkspaceSdk(binding.root);
        } on Exception catch (error) {
          debugPrint('TypeScript service could not attach: $error');
        }
      }
    }
  }

  void _watchExit(AlulaTypeScript bridge, int id, String root) {
    if (_exits.containsKey(root)) return;
    TypeScriptExitSubscription? subscription;
    subscription = bridge.subscribeToExit(
      id,
      () {
        if (_exits[root]?.$2 == subscription) _recover(root);
      },
      onTypingsChanged: () {
        if (_exits[root]?.$2 == subscription) {
          _diagnostics.schedule(root, force: true);
        }
      },
    );
    if (subscription != null) {
      _exits[root] = (id, subscription);
    } else if (bridge.status(id)?['alive'] != true) {
      _recover(root);
    }
  }

  void _detach(AlulaTypeScript bridge, int id) {
    final binding = _attached.remove(id);
    if (binding == null) return;
    final root = binding.root;
    final exit = _exits[root];
    if (exit?.$1 == id) {
      _exits.remove(root)?.$2.close();
    }
    bridge.detach(id);
    _diagnostics.forget(root);
    for (final entry in _attached.entries) {
      if (entry.value.root == root) {
        _watchExit(bridge, entry.key, root);
        return;
      }
    }
    _forgetProject(root);
    _forgetSdkStatus(root);
  }

  void _detachRoot(AlulaTypeScript bridge, String root) {
    _diagnostics.forget(root);
    _forgetProject(root);
    _forgetSdkStatus(root);
    _exits.remove(root)?.$2.close();
    for (final entry in _attached.entries.toList()) {
      if (entry.value.root == root) {
        _attached.remove(entry.key);
        bridge.detach(entry.key);
      }
    }
  }

  void _recover(String root) {
    final bridge = _bridge;
    if (bridge == null) return;
    ++_epoch;
    final external = _sdkStates[root]?.actual;
    if (external != null) {
      _failSdk(root, external, '服务进程退出');
    }
    _detachRoot(bridge, root);
    if (!_recoveredRoots.add(root)) _stoppedRoots.add(root);
    refresh();
  }

  void close() {
    _closingTagTimer?.cancel();
    _closingTagTimer = null;
    ++_epoch;
    _dirty = false;
    for (final entry in _projectPolls.entries) {
      entry.key.cancel();
      entry.value.complete(false);
    }
    _projectPolls.clear();
    for (final (_, subscription) in _exits.values) {
      subscription.close();
    }
    _exits.clear();
    final bridge = _bridge;
    if (bridge != null) {
      for (final id in _attached.keys) {
        bridge.detach(id);
      }
    }
    _attached.clear();
    _diagnostics.close();
    _recoveredRoots.clear();
    _stoppedRoots.clear();
    for (final root in _projectNotices.keys.toList()) {
      _forgetProject(root);
    }
    _projectOptions.clear();
    _navigationRevisions.clear();
    _failedSdks.clear();
    _promptedSdkRoots.clear();
    if (_sdkStates.isNotEmpty) {
      _sdkStates.clear();
      _updateSdkStatus();
    }
  }

  Future<void> restart() async {
    final doc = _workbench._active;
    final root = doc == null ? null : _binding(doc)?.root;
    final bridge = _bridge;
    if (root == null || bridge == null || !_available) return;
    if (!_restarting.add(root)) return;
    ++_epoch;
    _recoveredRoots.remove(root);
    _stoppedRoots.remove(root);
    _exits.remove(root)?.$2.close();
    try {
      await stopTypeScriptWorkspace(doc!.id);
    } on Exception catch (error) {
      debugPrint('TypeScript service could not stop: $error');
    } finally {
      _detachRoot(bridge, root);
      _restarting.remove(root);
      refresh();
    }
  }

  Future<void> openLog() async {
    final id = _workbench._active?.id;
    final bridge = _bridge;
    if (id == null || bridge == null || !_attached.containsKey(id)) return;
    final snapshot = bridge.trace(id);
    final generation = (snapshot['status'] as Map)['generation'];
    await _workbench._openReadOnlyPreference(
      'TS 服务器日志',
      'alula-tsserver-log:/$generation',
      () => const JsonEncoder.withIndent('  ').convert(snapshot),
    );
  }
}
