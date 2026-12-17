part of 'workbench_page.dart';

typedef _NpmRow = ({String path, String script, String detail});
typedef _NpmChoice = ({String command, _NpmRow? row});

typedef _NpmPackage = ({
  String root,
  String path,
  List<NpmEntry> scripts,
  bool install,
});

class _NpmTree {
  _NpmTree(this.update);
  final void Function(VoidCallback) update;
  final focus = FocusNode(debugLabel: 'npm scripts');
  final collapsed = <String>{};
  Map<int, (String, int)> buffers = const {};
  List<_NpmPackage> packages = const [];
  Timer? debounce;
  int epoch = 0;
  bool discovered = false;
  bool visible = false;
  bool expanded = true;
  bool loaded = false;
  bool truncated = false;

  void dispose() {
    epoch++;
    debounce?.cancel();
    focus.dispose();
  }
}

extension _NpmScriptExplorer on _WorkbenchPageState {
  // Keep the scan lazy. A hidden view only needs the first package.json.
  void _invalidateNpmTree({bool rootsChanged = false}) {
    if (!mounted || _disposing) return;
    final tree = _npmTree;
    tree.epoch++;
    tree.debounce?.cancel();
    tree.loaded = false;
    if (rootsChanged) {
      tree.discovered = false;
      tree.packages = const [];
      tree.buffers = const {};
      tree.collapsed.clear();
      _commands.context.setValue('npm:showScriptExplorer', false);
    }
    tree.debounce = Timer(const Duration(milliseconds: 100), _loadNpmTree);
  }

  void _checkNpmBuffers() {
    final versions = {
      for (final doc in _allDocs)
        if (doc.path case final path? when p.basename(path) == 'package.json')
          doc.id: (path, doc.doc.version),
    };
    if (mapEquals(versions, _npmTree.buffers)) return;
    _npmTree.buffers = versions;
    _invalidateNpmTree();
  }

  Future<void> _loadNpmTree() async {
    final tree = _npmTree;
    tree.debounce?.cancel();
    if (!tree.visible && tree.discovered) return;
    final epoch = ++tree.epoch;
    final generation = _quickOpenWorkspaceGeneration;
    bool current() =>
        mounted &&
        !_disposing &&
        tree.epoch == epoch &&
        _quickOpenWorkspaceGeneration == generation;
    final packages = <_NpmPackage>[];
    final roots = _workspaceRoots;
    final seen = <String>{};
    var remaining = 512;
    var truncated = false;
    var found = false;
    final discover = NpmOptions((_) => null);
    if (!tree.visible) {
      for (final root in roots.paths) {
        if (await FileSystemEntity.type(p.join(root, 'package.json'),
                followLinks: false) ==
            FileSystemEntityType.file) {
          found = true;
          break;
        }
        if (!current()) return;
      }
    }
    int compare(String a, String b) {
      final order = a.toLowerCase().compareTo(b.toLowerCase());
      return order == 0 ? a.compareTo(b) : order;
    }

    // The provider sorts only its top level. With several roots, manifests
    // within a folder stay in discovery order.
    final ordered = roots.paths.toList()
      ..sort((a, b) => compare(roots.label(a), roots.label(b)));
    scan:
    for (final root in ordered) {
      if (!current()) return;
      if (found && !tree.visible) break;
      final options = _npmOptions(root);
      await for (final path in npmManifests(root, discover, current)) {
        if (!current()) return;
        if (containingWorkspaceRoot(roots, path) != root || !seen.add(path)) {
          continue;
        }
        found = true;
        if (!tree.visible) break scan;
        if (seen.length > 64 || remaining == 0) {
          truncated = true;
          break scan;
        }
        if (!options.detect || options.excludes(p.dirname(path), root)) {
          continue;
        }
        final manifest = await _npmRead(path, root);
        if (!current()) return;
        if (manifest == null || manifest.scriptsOffset == null) continue;
        final nested = !_pathsEqual(p.dirname(path), root);
        final scripts = <NpmEntry>[];
        for (final script in manifest.scripts) {
          if ((!nested && script.name == 'install') ||
              (_languageServicesTrusted && options.hides(script.name))) {
            continue;
          }
          if (remaining == 0) {
            truncated = true;
            break;
          }
          scripts.add(script);
          remaining--;
        }
        final install = nested &&
            remaining > 0 &&
            (!_languageServicesTrusted ||
                !options.hidden.any((pattern) => pattern.contains('install')));
        if (install) remaining--;
        if (scripts.isNotEmpty || install) {
          packages.add(
              (root: root, path: path, scripts: scripts, install: install));
        }
      }
    }
    if (!current()) return;
    if (packages.map((item) => item.root).toSet().length == 1) {
      packages.sort((a, b) => compare(
          p.relative(a.path, from: a.root), p.relative(b.path, from: b.root)));
    }
    tree.update(() {
      // npmMain sets this context once per activation. Removing the last
      // manifest leaves the empty tree available until the workspace changes.
      tree.discovered = tree.discovered || found;
      tree.packages = packages;
      tree.collapsed.retainAll({
        for (final item in packages) ...[item.root, item.path]
      });
      tree.loaded = tree.visible;
      tree.truncated = truncated;
    });
    _commands.context.setValue('npm:showScriptExplorer', tree.discovered);
  }

  Future<void> _focusNpmTree() async {
    _selectSidebarView('explorer', toggleIfVisible: false);
    _npmTree.update(() {
      _npmTree.visible = true;
      _npmTree.expanded = true;
    });
    _checkNpmBuffers();
    if (!_npmTree.loaded) await _loadNpmTree();
    if (mounted && !_disposing && _npmTree.visible) {
      _npmTree.focus.requestFocus();
    }
  }

  void _hideNpmTree() {
    _npmTree.update(() {
      _npmTree.visible = false;
      _npmTree.packages = const [];
      _npmTree.loaded = false;
      _npmTree.epoch++;
    });
  }

  void _collapseNpmTree() {
    _npmTree.update(() {
      for (final package in _npmTree.packages) {
        _npmTree.collapsed.addAll([package.root, package.path]);
      }
    });
  }

  Widget _npmTreeHeader() {
    final tree = _npmTree;
    Widget action(String tooltip, IconData icon, VoidCallback run) =>
        IconButton(
            constraints: const BoxConstraints.tightFor(width: 26, height: 26),
            padding: EdgeInsets.zero,
            tooltip: tooltip,
            onPressed: run,
            icon: Icon(icon, size: 15));
    return Material(
        key: const ValueKey('npm-tree-header'),
        color: WorkbenchColors.of(context)['sideBarSectionHeader.background'] ??
            Colors.transparent,
        child: InkWell(
            onTap: () => tree.update(() => tree.expanded = !tree.expanded),
            child: Row(children: [
              Icon(tree.expanded ? Icons.expand_more : Icons.chevron_right,
                  size: 17),
              Expanded(
                  child: Text(tree.truncated ? 'NPM 脚本（部分）' : 'NPM 脚本',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold))),
              action(
                  '刷新 NPM 脚本', Icons.refresh, () => _runCommand('npm.refresh')),
              action('全部折叠', Icons.unfold_less, _collapseNpmTree),
              action('隐藏 NPM 脚本', Icons.close, _hideNpmTree),
            ])));
  }

  Widget _npmTreeBody() {
    final tree = _npmTree;
    final packages = tree.packages;
    final grouped = packages.map((item) => item.root).toSet().length > 1;
    final rows = <Widget>[];
    String? root;
    void invoke(String command, String path, [String? name]) {
      if (!tree.loaded || !identical(packages, tree.packages)) return;
      unawaited(_commands.execute('npm.$command', arguments: {
        'documentUri': Uri.file(path),
        'script': name,
      }));
    }

    Widget branch(String path, String label, bool folder) => InkWell(
        key: ValueKey('npm-node-$path'),
        onTap: () => tree.update(() {
              if (!tree.collapsed.remove(path)) tree.collapsed.add(path);
            }),
        child: Row(children: [
          SizedBox(width: folder || !grouped ? 4 : 16),
          Icon(
              tree.collapsed.contains(path)
                  ? Icons.chevron_right
                  : Icons.expand_more,
              size: 16),
          Icon(folder ? Icons.folder_outlined : Icons.data_object, size: 15),
          const SizedBox(width: 4),
          Expanded(
              child: Text(label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12))),
          if (!folder &&
              _languageServicesTrusted &&
              !_npmOptions(path).hides('install'))
            IconButton(
                padding: EdgeInsets.zero,
                tooltip: '安装依赖项',
                icon: const Icon(Icons.download, size: 14),
                onPressed: () => invoke('runInstall', path)),
          if (!folder)
            IconButton(
                padding: EdgeInsets.zero,
                tooltip: '打开脚本',
                icon: const Icon(Icons.open_in_new, size: 14),
                onPressed: () => invoke('openScript', path)),
        ]));
    for (final package in packages) {
      final path = package.path;
      if (grouped && root != package.root) {
        root = package.root;
        rows.add(branch(root, _workspaceRoots.label(root), true));
      }
      if (grouped && tree.collapsed.contains(package.root)) continue;
      rows.add(branch(path, p.relative(path, from: package.root), false));
      if (tree.collapsed.contains(path)) continue;
      final run = _languageServicesTrusted && _npmOptions(path).runOnClick;
      // The pinned extension strips the relative task suffix with its
      // separator but retains the space. Use the exact JSON key for actions.
      final suffix = _pathsEqual(p.dirname(path), package.root) ? '' : ' ';
      for (final script in package.scripts) {
        rows.add(ListTile(
          key: ValueKey('npm-script-$path-${script.name}'),
          minTileHeight: 28,
          minVerticalPadding: 0,
          contentPadding: EdgeInsets.only(left: grouped ? 34 : 22),
          dense: true,
          title: Row(children: [
            Flexible(
                child: Text(script.name + suffix,
                    overflow: TextOverflow.ellipsis)),
            const SizedBox(width: 8),
            Expanded(
                child: Text(script.value,
                    style: const TextStyle(fontSize: 11),
                    overflow: TextOverflow.ellipsis)),
            if (_languageServicesTrusted)
              SizedBox(
                  width: 24,
                  child: PopupMenuButton<String>(
                      tooltip: '脚本操作',
                      padding: EdgeInsets.zero,
                      iconSize: 16,
                      onSelected: (command) =>
                          invoke(command, path, script.name),
                      itemBuilder: (_) => const [
                            PopupMenuItem(
                                value: 'openScript', child: Text('打开脚本')),
                            PopupMenuItem(
                                value: 'runScript', child: Text('运行脚本')),
                            PopupMenuItem(
                                value: 'debugScript', child: Text('调试脚本')),
                          ])),
          ]),
          onTap: () =>
              invoke(run ? 'runScript' : 'openScript', path, script.name),
        ));
      }
      if (package.install) {
        rows.add(ListTile(
          key: ValueKey('npm-install-$path'),
          dense: true,
          minTileHeight: 28,
          minVerticalPadding: 0,
          contentPadding: EdgeInsets.only(left: grouped ? 34 : 22),
          title: const Text('install '),
          enabled: _languageServicesTrusted,
          onTap: () => invoke('runInstall', path),
        ));
      }
    }
    final detect =
        _workspaceRoots.paths.any((root) => _npmOptions(root).detect);
    return Focus(
        focusNode: tree.focus,
        key: const ValueKey('npm-script-tree'),
        child: rows.isEmpty
            ? Center(
                child: Text(!tree.loaded
                    ? '正在读取 NPM 脚本…'
                    : detect
                        ? '未找到脚本。'
                        : 'npm.autoDetect 已关闭。'))
            : ListView(itemExtent: 28, children: rows));
  }
}

extension _WorkbenchNpm on _WorkbenchPageState {
  void _registerNpmCommands() {
    const titles = {
      'runScript': '运行脚本',
      'debugScript': '调试脚本',
      'openScript': '打开脚本',
      'runInstall': '安装依赖项',
      'refresh': '刷新',
      'runSelectedScript': '运行所选脚本',
      'runScriptFromFolder': '从文件夹运行脚本',
      'packageManager': '包管理器',
      'scriptRunner': '脚本运行器',
      'runScriptFromHover': '运行脚本',
      'debugScriptFromHover': '调试脚本',
      'focus': '显示 NPM 脚本',
    };
    for (final entry in titles.entries) {
      _commands.register(Command(
        id: 'npm.${entry.key}',
        title: entry.value,
        category: 'npm',
        when: entry.key == 'focus' ? 'npm:showScriptExplorer' : null,
        showInPalette: entry.key == 'focus',
        run: () => _npmCommand(entry.key, null),
        runWithArguments: (args) => _npmCommand(entry.key, args),
      ));
    }
  }

  NpmOptions _npmOptions(String path) {
    final layers = _currentExplorerSettings.configuration
        .forResource(Uri.file(path).toString());
    return NpmOptions((key) => layers.getValue(key));
  }

  String? _npmText(OpenDoc doc) {
    if (p.basename(doc.path ?? '') != 'package.json') return null;
    final range = doc.doc.readRange(0, maxLenUtf16: npmManifestLimit);
    return range.totalUtf16Length == range.text.length ? range.text : null;
  }

  Future<NpmManifest?> _npmRead(String path, String root) async {
    final doc = _allDocs
        .where((it) => it.path != null && _pathsEqual(it.path!, path))
        .firstOrNull;
    final text = doc == null ? await readNpmText(path, root) : _npmText(doc);
    return text == null ? null : NpmManifest.parse(text);
  }

  Future<void> _npmCommand(String action, Object? args) async {
    final generation = _quickOpenWorkspaceGeneration;
    bool current() =>
        mounted && !_disposing && generation == _quickOpenWorkspaceGeneration;
    String? pathFor(Object? arg) {
      if (arg is Uri) {
        if (arg.scheme != 'file' || arg.hasQuery || arg.hasFragment) {
          return null;
        }
        try {
          final path = arg.toFilePath();
          return p.isAbsolute(path) ? p.normalize(path) : null;
        } on UnsupportedError {
          return null;
        }
      }
      if (arg is String && arg.startsWith('file:')) {
        return _pathFromFileUri(arg);
      }
      return arg is String && p.isAbsolute(arg) ? p.normalize(arg) : null;
    }

    if (action == 'focus') {
      await _focusNpmTree();
      return;
    }
    if (action == 'refresh') {
      await _loadNpmTree();
      return;
    }
    if (action == 'runScriptFromFolder') {
      final folder = pathFor(args is List ? args.firstOrNull : args);
      if (folder != null &&
          _npmOptions(folder).fromFolder &&
          containingWorkspaceRoot(
                  _workspaceRoots, p.join(folder, 'package.json')) !=
              null) {
        await _npmPicker(current, folder: folder);
      }
      return;
    }
    final active = _active;
    final selected = action == 'runSelectedScript';
    final target = selected || args == null
        ? active?.path
        : pathFor(args is Map ? args['documentUri'] : args);
    if (target == null) return;
    final path = p.basename(target) == 'package.json'
        ? target
        : p.join(target, 'package.json');
    final root = containingWorkspaceRoot(_workspaceRoots, path);
    if (root == null) return;
    final query = action == 'packageManager' || action == 'scriptRunner';
    final tools = await NpmTools.detect(
        query ? p.dirname(path) : root, _npmOptions(path));
    if (!current()) return;
    final warning = tools.multipleLocks ? '（存在多个锁文件）' : '';
    if (query) {
      _diagnosticStatus(
          'npm.$action = ${action == "packageManager" ? tools.manager : tools.runner}$warning');
      return;
    }
    if (action == 'openScript') {
      if (!await File(path).exists() || !current()) return;
      await _openFileAndFocus(path);
      if (!current() ||
          _active?.path == null ||
          !_pathsEqual(_active!.path!, path)) {
        return;
      }
    }
    final manifest = await _npmRead(path, root);
    if (!current()) return;
    if (action == 'openScript' &&
        (_active?.path == null || !_pathsEqual(_active!.path!, path))) {
      return;
    }
    if (manifest == null) {
      _diagnosticStatus('无法读取有效的 package.json');
      return;
    }
    final name = args is Map ? args['script'] : null;
    NpmEntry? entry = manifest.scripts.where((e) => e.name == name).firstOrNull;
    if (selected) {
      if (active == null || !identical(active, _active) || target != path) {
        return;
      }
      final offset = active.inputWindow.startUtf16 +
          active.editingValue.selection.baseOffset;
      entry = manifest.at(offset);
      if (entry?.group != 'scripts') entry = null;
    }
    if (action == 'openScript' && name == null) {
      _jumpToSymbol(manifest.scriptsOffset ?? 0);
      return;
    }
    final install = action == 'runInstall';
    if (!install && entry == null) {
      _diagnosticStatus('找不到指定位置的 npm 脚本');
      return;
    }
    if (action == 'openScript') {
      _jumpToSymbol(entry!.start);
      return;
    }
    if (!_languageServicesTrusted) {
      _diagnosticStatus('受限模式下不运行 npm 脚本或安装依赖项');
      return;
    }
    final plan = tools.plan(root, path,
        script: install ? null : entry!.name,
        debug: action.startsWith('debug'));
    if (!mounted || !current()) return;
    await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text('P11 ${plan.debug ? "调试" : "任务"}参数预览（未执行）'),
              content: SingleChildScrollView(
                  child: SelectableText(
                      '${plan.cwd}\n${jsonEncode(plan.definition)}\n${jsonEncode(plan.argv)}$warning')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('关闭'))
              ],
            ));
  }

  Future<void> _npmPicker(bool Function() current,
      {required String folder}) async {
    while (current()) {
      final rows = <_NpmRow>[];
      var remaining = 64;
      var truncated = false;
      final seen = <String>{};
      scan:
      for (final root in _workspaceRoots.paths) {
        final options = _npmOptions(root);
        if (containingWorkspaceRoot(
                _workspaceRoots, p.join(folder, 'package.json')) !=
            root) {
          continue;
        }
        final files = npmManifests(root, options, current, folder: folder);
        await for (final path in files) {
          if (!current()) return;
          if (containingWorkspaceRoot(_workspaceRoots, path) != root ||
              !seen.add(path)) {
            continue;
          }
          if (--remaining < 0) {
            truncated = true;
            break scan;
          }
          final manifest = await _npmRead(path, root);
          if (!current()) return;
          if (manifest == null) continue;
          for (final script in manifest.scripts) {
            if (rows.length >= 512) {
              truncated = true;
              break scan;
            }
            final relative = p.relative(p.dirname(path), from: folder);
            rows.add((
              path: path,
              script: script.name,
              detail:
                  relative == '.' ? script.value : '$relative · ${script.value}'
            ));
          }
        }
      }
      if (!mounted || !current()) return;
      final choice = await showDialog<_NpmChoice>(
          context: context,
          builder: (ctx) {
            void pick(String command, [_NpmRow? row]) =>
                Navigator.of(ctx).pop((command: command, row: row));
            return AlertDialog(
                title: Row(children: [
                  Expanded(child: Text(truncated ? 'NPM 脚本（部分结果）' : 'NPM 脚本')),
                  IconButton(
                      tooltip: '刷新',
                      icon: const Icon(Icons.refresh),
                      onPressed: () => pick('refresh'))
                ]),
                content: SizedBox(
                    width: 600,
                    height: 380,
                    child: rows.isEmpty
                        ? const Center(
                            child: Text('未发现可用的 npm 脚本，请检查清单和 npm.autoDetect。'))
                        : ListView.builder(
                            itemCount: rows.length,
                            itemBuilder: (_, index) {
                              final row = rows[index];
                              final script = row.script;
                              return ListTile(
                                  title: Text(script,
                                      overflow: TextOverflow.ellipsis),
                                  subtitle: Text(row.detail,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                  onTap: () => pick(
                                      _languageServicesTrusted
                                          ? 'runScript'
                                          : 'openScript',
                                      row),
                                  trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                            tooltip: '打开脚本',
                                            icon: const Icon(Icons.open_in_new),
                                            onPressed: () =>
                                                pick('openScript', row)),
                                        if (_languageServicesTrusted) ...[
                                          IconButton(
                                              tooltip: '运行脚本',
                                              icon:
                                                  const Icon(Icons.play_arrow),
                                              onPressed: () =>
                                                  pick('runScript', row)),
                                          IconButton(
                                              tooltip: '调试脚本',
                                              icon:
                                                  const Icon(Icons.bug_report),
                                              onPressed: () =>
                                                  pick('debugScript', row)),
                                        ],
                                      ]));
                            })),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('关闭'))
                ]);
          });
      if (!current() || choice == null) return;
      if (choice.command == 'refresh') continue;
      final row = choice.row!;
      await _commands.execute('npm.${choice.command}',
          arguments: {'documentUri': Uri.file(row.path), 'script': row.script});
      return;
    }
  }

  Future<List<SuggestCandidate>> _npmCompletions(OpenDoc doc, int caret) async {
    final text = _npmText(doc);
    if (text == null || caret > text.length) return const [];
    if (text.trim().isEmpty) {
      return const [
        SuggestCandidate(
            label: 'Default package.json',
            source: 'npm',
            isSnippet: true,
            insertText: r'''{
  "name": "${1:name}",
  "description": "${2:description}",
  "authors": "${3:author}",
  "version": "${4:1.0.0}",
  "main": "${5:pathToMain}",
  "dependencies": {}
}''')
      ];
    }
    final path = doc.path!;
    final root = containingWorkspaceRoot(_workspaceRoots, path);
    if (root == null) return const [];
    for (final section in SettingsJsonTree(text).root?.properties ??
        const <SettingsJsonProperty>[]) {
      if (!npmDependencyGroups.contains(section.key.scalar)) continue;
      for (final pair
          in section.value?.properties ?? const <SettingsJsonProperty>[]) {
        final value = pair.value;
        final inKey = pair.key.start < caret && caret <= pair.key.end;
        final start =
            inKey ? pair.key.start + 1 : (pair.colonEnd ?? text.length + 1);
        if (caret < start || start < doc.inputWindow.startUtf16) continue;
        if (!inKey &&
            (caret > (value?.end ?? start + 64) || caret - start > 128)) {
          continue;
        }
        final raw = text.substring(start, caret);
        final prefix = inKey ? raw : raw.trimLeft();
        if (!inKey && prefix != '' && prefix != '"') {
          continue;
        }
        if (inKey && (prefix.contains('"') || prefix.contains('\\'))) continue;
        if (text.length > caret &&
            text[caret] != '"' &&
            !RegExp(r'[\s,}]').hasMatch(text[caret])) {
          continue;
        }
        final name = pair.key.scalar;
        final labels = <String>[];
        if (inKey) {
          final existing =
              section.value!.properties.map((e) => e.key.scalar).toSet();
          labels.addAll((await npmLocalNames(root, path, prefix))
              .where((s) => !existing.contains(s)));
        } else if (name is String) {
          final info = await npmLocalInfo(root, path, name);
          if (info == null) continue;
          final version = info['version'] as String;
          labels.addAll([version, '^$version', '~$version']);
        }
        final quoted = inKey || prefix == '"';
        final closed = caret < text.length && text[caret] == '"';
        String escape(String text) {
          final encoded = jsonEncode(text);
          return encoded.substring(1, encoded.length - 1);
        }

        return [
          for (final label in labels)
            SuggestCandidate(
                label: label,
                source: 'npm',
                detail: '本地 node_modules',
                wordStart: (inKey ? start : caret) - doc.inputWindow.startUtf16,
                insertText: (quoted ? '' : '"') +
                    escape(label) +
                    (closed ? '' : '"') +
                    (inKey && !closed && pair.colonEnd == null ? ': "*"' : '')),
        ];
      }
    }
    return const [];
  }

  Future<EditorHoverPart?> _npmHover(_EditorHoverSession hover) async {
    final doc = hover.editor;
    final text = _npmText(doc);
    if (text == null) return null;
    final path = doc.path!;
    final root = containingWorkspaceRoot(_workspaceRoots, path);
    final entry = NpmManifest.parse(text)?.at(hover.offset);
    if (entry == null || root == null) return null;
    final actions = <String, VoidCallback>{};
    var message = '${entry.name}  ${entry.value}';
    if (entry.group == 'scripts') {
      if (hover.offset > entry.nameEnd ||
          _languageEditingSetting(doc, 'npm.scriptHover') == false) {
        return null;
      }
      void preview(String command) {
        if (!_editorHoverIsCurrent(hover)) return;
        _dismissEditorHover();
        unawaited(_commands.execute(command,
            arguments: {'documentUri': Uri.file(path), 'script': entry.name}));
      }

      actions['运行脚本'] = () => preview('npm.runScriptFromHover');
      actions['调试脚本'] = () => preview('npm.debugScriptFromHover');
    } else {
      final info = await npmLocalInfo(root, path, entry.name);
      if (!_editorHoverIsCurrent(hover)) return null;
      if (info != null) {
        message += '\n本地版本 ${info["version"]}';
        if (info['description'] case final String description) {
          message += '\n$description';
        }
      }
      if (_languageServicesTrusted &&
          _languageEditingSetting(doc, 'npm.fetchOnlinePackageInfo') == true) {
        actions['在 registry.npmjs.org 查询版本'] = () async {
          if (!_editorHoverIsCurrent(hover) || !_languageServicesTrusted) {
            return;
          }
          final version = await npmRegistryVersion(entry.name);
          if (!_editorHoverIsCurrent(hover)) return;
          _diagnosticStatus('${entry.name}  ${version ?? "无法获取在线版本"}');
        };
      }
    }
    return EditorHoverPart((
      start: entry.start,
      end: entry.end
    ), [
      HoverContent(
          HoverFormat.plaintext, String.fromCharCodes(message.runes.take(2048)))
    ], label: 'npm · ${entry.group}', actions: actions);
  }
}
