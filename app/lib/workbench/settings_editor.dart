import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../configuration/configuration_defaults.dart';
import '../configuration/configuration_layers.dart';
import '../configuration/settings_metadata.dart';
import '../workspace/local_file_uri.dart';
import 'jsonc_edit.dart';
import 'profile_settings.dart';
import 'settings_categories.dart';
import 'settings_collection_control.dart';
import 'settings_json.dart';
import 'settings_search.dart';
import 'settings_filters.dart';
import 'settings_search_field.dart';
import 'settings_scalar_control.dart';
import 'workspace_configuration.dart';

const settingsEditorUri = 'alula-settings:/settings';
const settingsEditorName = '设置';

enum _SettingsRowAction { reset, copyId, copyJson, shareAcrossProfiles }

typedef SettingsEditorPosition = ({
  ConfigurationLayer target,
  String? folder,
  String category,
  String setting,
  Set<String> expanded,
  double scrollOffset,
  String query,
  String? languageId,
});

class SettingsEditor extends StatefulWidget {
  const SettingsEditor({
    super.key,
    required this.configuration,
    required this.focusNode,
    required this.workspaceWritable,
    required this.write,
    required this.restorePosition,
    required this.openJson,
    this.fileProblem,
    this.sharedProfileKeys = const {},
    this.setSharedProfileKey,
  });

  final WorkspaceConfiguration configuration;
  final FocusNode focusNode;
  final bool workspaceWritable;
  final Set<String> sharedProfileKeys;
  final Future<String?> Function(String key, bool shared)? setSharedProfileKey;
  final Future<String?> Function(SettingsJsonWrite request) write;
  final SettingsEditorPosition? Function() restorePosition;
  final ({String message, VoidCallback? open})? Function(
      ConfigurationLayer target, String? folder)? fileProblem;
  final Future<void> Function(
      SettingsJsonScope scope, SettingsEditorPosition position) openJson;

  @override
  State<SettingsEditor> createState() => _SettingsEditorState();
}

class _SettingsEditorState extends State<SettingsEditor> {
  final _catalog = ConfigurationDefaults.current;
  final _categoryFocus = <String, FocusNode>{};
  final _folderFocus = FocusNode(debugLabel: 'Settings folder target');
  final _listFocus = FocusNode(debugLabel: 'Settings list');
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'Settings search');
  final _selectedMenuAnchor = GlobalKey();
  final _resetRevisions = <String, int>{};
  late final ScrollController _scroll;
  final _expanded = <String>{};
  late final _categories = settingsCategoryKeys(_catalog);
  ConfigurationLayer _target = ConfigurationLayer.user;
  String? _folder;
  String _category = 'common';
  String? _setting;
  var _query = SettingsFilterQuery('');
  String? _categoryBeforeSearch;
  String? _settingBeforeSearch;

  @override
  void initState() {
    super.initState();
    final position = widget.restorePosition();
    final roots = widget.configuration.roots;
    final valid = position != null &&
        switch (position.target) {
          ConfigurationLayer.folder =>
            roots.isUntitled && roots.paths.contains(position.folder),
          ConfigurationLayer.workspace =>
            roots.isUntitled || roots.primary != null,
          _ => true,
        };
    if (valid) {
      _target = position.target;
      _folder = position.folder;
      _category = position.category;
      _setting = position.setting;
      _expanded.addAll(position.expanded);
      _searchController.text = position.query;
      _query = SettingsFilterQuery(position.query);
      if (_query.isActive) _categoryBeforeSearch = _category;
    }
    _scroll = ScrollController(
        initialScrollOffset: valid ? position.scrollOffset : 0);
  }

  @override
  void didUpdateWidget(covariant SettingsEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final roots = widget.configuration.roots;
    if ((_target == ConfigurationLayer.folder &&
            (!roots.isUntitled || !roots.paths.contains(_folder))) ||
        (_target == ConfigurationLayer.workspace &&
            !roots.isUntitled &&
            roots.primary == null)) {
      _target = ConfigurationLayer.user;
      _folder = null;
    }
  }

  @override
  void dispose() {
    for (final node in _categoryFocus.values) {
      node.dispose();
    }
    _folderFocus.dispose();
    _listFocus.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _chooseTarget(ConfigurationLayer target, {String? folder}) {
    if (_target == target && _folder == folder) return;
    setState(() {
      _target = target;
      _folder = folder;
      _setting = null;
    });
  }

  void _chooseCategory(SettingsCategory category) {
    if (_category == category.id) return;
    if (_query.isActive) {
      _categoryBeforeSearch = category.id;
      _settingBeforeSearch = null;
    }
    setState(() {
      _category = category.id;
      _setting = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  String? _firstAvailableCategory(ConfigurationLayer target) {
    for (final category in settingsCategories) {
      if (_categories[category.id]
              ?.any((key) => ConfigurationLayers.appliesTo(key, target)) ??
          false) {
        return category.id;
      }
    }
    return null;
  }

  void _handleSearchChanged(String value) {
    final query = SettingsFilterQuery(value);
    final wasSearching = _query.isActive;
    if (!wasSearching && query.isActive) {
      _categoryBeforeSearch = _category;
      _settingBeforeSearch = _setting;
    }
    setState(() {
      _query = query;
      if (!query.isActive) {
        if (wasSearching) {
          final restore = _categoryBeforeSearch;
          _category = restore != null &&
                  _categories[restore]?.any((key) =>
                          ConfigurationLayers.appliesTo(key, _target)) ==
                      true
              ? restore
              : _firstAvailableCategory(_target) ?? _category;
          _setting = _settingBeforeSearch;
        }
        _categoryBeforeSearch = null;
        _settingBeforeSearch = null;
      } else {
        _setting = null;
      }
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _focusCategory(String category) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final node = _categoryFocus[category];
      node?.requestFocus();
      if (node?.context case final rowContext?) {
        Scrollable.ensureVisible(rowContext);
      }
    });
  }

  void _clearSearch() {
    if (_searchController.text.isEmpty) return;
    _searchController.clear();
    _handleSearchChanged('');
    _focusCategory(_categoryBeforeSearch ?? _category);
  }

  @override
  Widget build(BuildContext context) {
    final configuration = widget.configuration;
    final layers = switch (_target) {
      ConfigurationLayer.user => configuration.forUser(),
      ConfigurationLayer.folder =>
        configuration.forResource(localFileUri(_folder!)),
      _ => configuration.forResource(),
    };
    final scoped = {
      for (final entry in _categories.entries)
        entry.key: entry.value
            .where((key) => ConfigurationLayers.appliesTo(key, _target))
            .toList(growable: false),
    };
    final categories = [
      for (final category in settingsCategories)
        if (scoped[category.id]!.isNotEmpty) category,
    ];
    final matchingKeys = _query.isActive
        ? {
            for (final match in searchSettings(
              _query.matchingKeys(
                _catalog.keys.where((key) =>
                    !key.startsWith('[') &&
                    ConfigurationLayers.appliesTo(key, _target)),
                layers,
                _target,
              ),
              _query.text,
            ))
              match.key,
          }
        : const <String>{};
    final searchCounts = {
      for (final entry in scoped.entries)
        entry.key: entry.value.where(matchingKeys.contains).toSet().length,
    };
    final directoryCategories = _query.isActive
        ? categories
            .where((category) => searchCounts[category.id]! > 0)
            .toList()
        : categories;
    final category = [
      for (final group in categories) ...[group, ...group.children],
    ].firstWhere(
      (item) =>
          item.id == _category &&
          scoped[item.id]!.isNotEmpty &&
          (!_query.isActive || searchCounts[item.id]! > 0),
      orElse: () => directoryCategories.firstOrNull ?? categories.first,
    );
    final categoryKeys = scoped[category.id]!;
    final keys = _query.isActive
        ? searchSettings(categoryKeys.where(matchingKeys.contains), _query.text)
            .map((match) => match.key)
            .toList(growable: false)
        : categoryKeys;
    final visibleTree = [
      for (final group in directoryCategories) ...[
        (category: group, parent: null as SettingsCategory?),
        if (_expanded.contains(group.id))
          for (final child in group.children)
            if (scoped[child.id]!.isNotEmpty &&
                (!_query.isActive || searchCounts[child.id]! > 0))
              (category: child, parent: group),
      ],
    ];

    final problem = widget.fileProblem?.call(_target, _folder);
    return Focus(
      focusNode: widget.focusNode,
      skipTraversal: true,
      child: FocusTraversalGroup(
        policy: WidgetOrderTraversalPolicy(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _targets(),
              if (problem != null)
                Row(
                  key: const ValueKey('settings-file-problem'),
                  children: [
                    Expanded(
                      child: Text(problem.message,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                    ),
                    if (problem.open != null)
                      TextButton(
                        onPressed: problem.open,
                        child: const Text('打开设置 JSON'),
                      ),
                  ],
                ),
              const SizedBox(height: 8),
              SettingsSearchField(
                controller: _searchController,
                focusNode: _searchFocus,
                query: _query,
                onChanged: _handleSearchChanged,
                onClear: _clearSearch,
              ),
              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 6),
              Expanded(
                child: LayoutBuilder(builder: (context, constraints) {
                  final narrow = constraints.maxWidth < 560;
                  final directory = _directory(
                    visibleTree,
                    category,
                    scoped,
                    searchCounts,
                    searchActive: _query.isActive,
                  );
                  final settings =
                      _settingList(category, keys, layers, stacked: narrow);
                  if (narrow) {
                    return Column(
                      children: [
                        Expanded(flex: 2, child: directory),
                        const Divider(height: 1),
                        Expanded(flex: 3, child: settings),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 186, child: directory),
                      const VerticalDivider(width: 20),
                      Expanded(child: settings),
                    ],
                  );
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _targets() {
    final roots = widget.configuration.roots;

    String rootLabel(String root) => [
          roots.label(root),
          if (roots.duplicateLabelDescription(root) case final path?) path,
        ].join(' · ');

    Widget scope(ConfigurationLayer target) => ChoiceChip(
          key: ValueKey('settings-target-${target.name}'),
          label: Text(_layerLabel(target)),
          selected: _target == target,
          onSelected: (_) => _chooseTarget(target),
        );

    return Semantics(
      label: '设置作用域',
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          scope(ConfigurationLayer.user),
          if (roots.isUntitled || roots.primary != null)
            scope(ConfigurationLayer.workspace),
          if (roots.isUntitled && roots.paths.isNotEmpty)
            MenuAnchor(
              childFocusNode: _folderFocus,
              menuChildren: [
                for (final root in roots.paths)
                  MenuItemButton(
                    key: ValueKey('settings-root-$root'),
                    leadingIcon: Icon(
                      root == _folder ? Icons.check : Icons.folder_outlined,
                      size: 16,
                    ),
                    onPressed: () {
                      _chooseTarget(ConfigurationLayer.folder, folder: root);
                      _folderFocus.requestFocus();
                    },
                    child: Text(rootLabel(root)),
                  ),
              ],
              builder: (context, controller, _) => OutlinedButton(
                key: const ValueKey('settings-target-folder'),
                focusNode: _folderFocus,
                style: _target == ConfigurationLayer.folder
                    ? OutlinedButton.styleFrom(
                        backgroundColor:
                            Theme.of(context).colorScheme.secondaryContainer)
                    : null,
                onPressed: () =>
                    controller.isOpen ? controller.close() : controller.open(),
                child: Semantics(
                  selected: _target == ConfigurationLayer.folder,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                            _target == ConfigurationLayer.folder
                                ? '文件夹 · ${rootLabel(_folder!)}'
                                : '文件夹',
                            overflow: TextOverflow.ellipsis),
                      ),
                      const Icon(Icons.arrow_drop_down, size: 18),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _directory(
    List<({SettingsCategory category, SettingsCategory? parent})> rows,
    SettingsCategory selected,
    Map<String, List<String>> scoped,
    Map<String, int> searchCounts, {
    required bool searchActive,
  }) {
    FocusNode node(SettingsCategory category) => _categoryFocus.putIfAbsent(
          category.id,
          () => FocusNode(debugLabel: 'Settings category ${category.id}'),
        );
    final selectedIndex = rows.indexWhere((row) => row.category == selected);

    void focus(SettingsCategory category) {
      _chooseCategory(category);
      final target = node(category);
      target.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (target.context case final rowContext?) {
          Scrollable.ensureVisible(rowContext);
        }
      });
    }

    void move(int delta) {
      if (rows.isEmpty) return;
      final focused = rows.indexWhere((row) => node(row.category).hasFocus);
      focus(rows[(focused + delta).clamp(0, rows.length - 1)].category);
    }

    bool hasChildren(SettingsCategory category) => category.children.any(
          (child) => searchActive
              ? searchCounts[child.id]! > 0
              : scoped[child.id]!.isNotEmpty,
        );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => move(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => move(1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          if (hasChildren(selected)) {
            setState(() => _expanded.add(selected.id));
          }
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          if (selectedIndex < 0) return;
          if (rows[selectedIndex].parent case final parent?) {
            focus(parent);
          } else {
            setState(() => _expanded.remove(selected.id));
          }
        },
      },
      child: Semantics(
        label: '设置目录',
        container: true,
        child: SingleChildScrollView(
          primary: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (category: category, :parent) in rows)
                ExcludeFocusTraversal(
                  excluding: category != selected,
                  child: Semantics(
                    selected: category == selected,
                    child: TextButton(
                      key: ValueKey('settings-category-${category.id}'),
                      focusNode: node(category),
                      style: TextButton.styleFrom(
                        alignment: AlignmentDirectional.centerStart,
                        padding: EdgeInsetsDirectional.only(
                          start: parent == null ? 8 : 27,
                          end: 8,
                        ),
                        backgroundColor: category == selected
                            ? Theme.of(context).colorScheme.secondaryContainer
                            : null,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      onPressed: () {
                        _chooseCategory(category);
                        if (hasChildren(category)) {
                          setState(() {
                            if (!_expanded.remove(category.id)) {
                              _expanded.add(category.id);
                            }
                          });
                        }
                      },
                      child: Row(
                        children: [
                          Expanded(child: Text(category.label)),
                          if (searchActive)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 4),
                              child: Text(
                                '${searchCounts[category.id] ?? 0}',
                                key: ValueKey(
                                    'settings-category-count-${category.id}'),
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ),
                          if (hasChildren(category))
                            Icon(
                                _expanded.contains(category.id)
                                    ? Icons.expand_more
                                    : Icons.chevron_right,
                                size: 16),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settingList(
    SettingsCategory category,
    List<String> keys,
    ConfigurationLayers layers, {
    required bool stacked,
  }) {
    final selected = keys.indexOf(_setting ?? '');
    final textScale = MediaQuery.textScalerOf(context);
    final summaryHeight = textScale.scale(16) + textScale.scale(14) * 2 + 26;
    final controlHeight = 64 + textScale.scale(14) * 2;
    final rowHeight = stacked
        ? summaryHeight + controlHeight
        : summaryHeight < controlHeight
            ? controlHeight
            : summaryHeight;
    final presentations = [
      for (final key in keys)
        (
          type: _catalog.lookup(key)?.type,
          schema: settingSchema(key),
          collection: SettingsCollectionKind.fromSchema(
              key, _catalog.lookup(key)?.type, settingSchema(key)),
        )
    ];
    final language = _query.language;
    double extent(int index) =>
        language == null && presentations[index].collection != null
            ? rowHeight + 104
            : rowHeight;
    final target = _target;
    final folder = _folder;
    final configured = language == null
        ? null
        : layers.configuredKeys(target, languageId: language);
    final roots = widget.configuration.roots;
    final scope = switch (target) {
      ConfigurationLayer.workspace => SettingsJsonScope.workspace,
      ConfigurationLayer.folder => SettingsJsonScope.folder,
      _ => SettingsJsonScope.user,
    };
    final write = widget.write;
    final colors = Theme.of(context).colorScheme;

    Future<void> openRowMenu(String key, BuildContext anchorContext,
        {Offset? pointer}) async {
      final overlay = Navigator.of(anchorContext)
          .overlay!
          .context
          .findRenderObject()! as RenderBox;
      final Offset point;
      if (pointer != null) {
        point = pointer;
      } else {
        final anchor = anchorContext.findRenderObject()! as RenderBox;
        point = anchor.localToGlobal(Offset(0, anchor.size.height));
      }
      final inspection = layers.inspect(key, languageId: language);
      final values = inspection.layerValues;
      final share = widget.setSharedProfileKey;
      final isShared = widget.sharedProfileKeys.contains(key);
      final copyValue = language != null || inspection.lockReason != null
          ? inspection.value
          : values.containsKey(target)
              ? values[target]
              : values[ConfigurationLayer.defaults];

      setState(() => _setting = key);
      _listFocus.requestFocus();
      final action = await showMenu<_SettingsRowAction>(
        context: anchorContext,
        requestFocus: true,
        position: RelativeRect.fromSize(
          overlay.globalToLocal(point) & Size.zero,
          overlay.size,
        ),
        items: [
          PopupMenuItem(
            key: const ValueKey('settings-action-reset'),
            value: _SettingsRowAction.reset,
            enabled: language == null &&
                (scope != SettingsJsonScope.workspace ||
                    widget.workspaceWritable),
            child: const Text('重置设置'),
          ),
          const PopupMenuDivider(),
          const PopupMenuItem(
            key: ValueKey('settings-action-copy-id'),
            value: _SettingsRowAction.copyId,
            child: Text('复制设置 ID'),
          ),
          const PopupMenuItem(
            key: ValueKey('settings-action-copy-json'),
            value: _SettingsRowAction.copyJson,
            child: Text('将设置复制为 JSON'),
          ),
          if (scope == SettingsJsonScope.user &&
              share != null && canShareProfileSetting(key)) ...[
            const PopupMenuDivider(),
            CheckedPopupMenuItem(
              key: const ValueKey('settings-action-share-profiles'),
              value: _SettingsRowAction.shareAcrossProfiles,
              checked: isShared,
              enabled: inspection.lockReason == null,
              child: const Text('将此设置应用于所有配置档案'),
            ),
          ],
        ],
      );
      if (!mounted || _setting != key) return;
      _listFocus.requestFocus();
      if (action == null) return;

      if (action == _SettingsRowAction.shareAcrossProfiles && share != null) {
        if (_target != target ||
            widget.sharedProfileKeys.contains(key) != isShared) {
          return;
        }
        setState(() => _resetRevisions.update(key, (value) => value + 1,
            ifAbsent: () => 1));
        final error = await share(key, !isShared);
        if (error != null && mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error)));
        }
        return;
      }

      if (action == _SettingsRowAction.reset) {
        if (_target != target ||
            _folder != folder ||
            _query.language != null ||
            widget.configuration.roots != roots) {
          return;
        }
        // Invalidate queued text edits even when the effective value is
        // unchanged, such as when removing a value equal to its default.
        setState(() => _resetRevisions.update(key, (value) => value + 1,
            ifAbsent: () => 1));
        final error = await write(SettingsJsonWrite(
          scope,
          JsoncPropertyEdit.remove([key]),
          folder: folder,
        ));
        if (error != null && mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error)));
        }
        return;
      }

      final text = action == _SettingsRowAction.copyId
          ? key
          : '${jsonEncode(key)}: ${const JsonEncoder.withIndent('  ').convert(copyValue)}';
      try {
        await Clipboard.setData(ClipboardData(text: text));
      } on PlatformException catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('无法复制设置：${error.message ?? error.code}')),
          );
        }
      }
    }

    return Focus(
      focusNode: _listFocus,
      onFocusChange: (_) => setState(() {}),
      onKeyEvent: (_, event) {
        if (!_listFocus.hasPrimaryFocus ||
            event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.tab &&
            HardwareKeyboard.instance.isShiftPressed) {
          _categoryFocus[category.id]?.requestFocus();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.contextMenu ||
            event.logicalKey == LogicalKeyboardKey.f9 &&
                HardwareKeyboard.instance.isShiftPressed) {
          if (event is KeyDownEvent && keys.isNotEmpty) {
            final anchor = _selectedMenuAnchor.currentContext;
            if (anchor != null) {
              openRowMenu(keys[selected < 0 ? 0 : selected], anchor);
            }
          }
          return KeyEventResult.handled;
        }
        if (keys.isEmpty) return KeyEventResult.ignored;
        final index = switch (event.logicalKey) {
          LogicalKeyboardKey.arrowDown => selected + 1,
          LogicalKeyboardKey.arrowUp => selected - 1,
          LogicalKeyboardKey.home => 0,
          LogicalKeyboardKey.end => keys.length - 1,
          LogicalKeyboardKey.enter ||
          LogicalKeyboardKey.space =>
            selected < 0 ? 0 : selected,
          _ => null,
        };
        if (index == null) return KeyEventResult.ignored;
        final next = index.clamp(0, keys.length - 1);
        setState(() => _setting = keys[next]);
        final position = _scroll.position;
        var top = 0.0;
        for (var index = 0; index < next; index++) {
          top += extent(index);
        }
        final bottom = top + extent(next);
        if (top < position.pixels) {
          _scroll.jumpTo(top);
        } else if (bottom > position.pixels + position.viewportDimension) {
          _scroll.jumpTo((bottom - position.viewportDimension)
              .clamp(0.0, position.maxScrollExtent));
        }
        return KeyEventResult.handled;
      },
      child: Semantics(
        label: !_query.isActive
            ? '设置列表 · ${category.label}'
            : '设置搜索结果 · ${category.label} · ${keys.length}',
        container: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(
              color: _listFocus.hasFocus ? colors.primary : Colors.transparent,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: ListView.builder(
            controller: _scroll,
            itemExtentBuilder: (index, dimensions) =>
                _query.isActive && keys.isEmpty
                    ? dimensions.viewportMainAxisExtent
                    : extent(index),
            itemCount: _query.isActive && keys.isEmpty ? 1 : keys.length,
            itemBuilder: (context, index) {
              if (_query.isActive && keys.isEmpty) {
                return Center(
                  key: const ValueKey('settings-search-empty'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.search_off_outlined),
                      const SizedBox(height: 8),
                      const Text('未找到匹配的设置'),
                      const SizedBox(height: 4),
                      Text(
                        '尝试其他搜索词',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                );
              }
              final key = keys[index];
              final inspection = layers.inspect(key, languageId: language);
              final value = jsonEncode(inspection.value);
              final source = inspection.source == ConfigurationLayer.user &&
                      widget.sharedProfileKeys.contains(key)
                  ? '默认档案（所有配置档案）'
                  : _layerLabel(inspection.source);
              final isSelected = index == selected;
              final isTabStop = index == (selected < 0 ? 0 : selected);
              final (:type, :schema, :collection) = presentations[index];
              final kind = SettingsScalarKind.fromSchema(type, schema);
              final readOnlyReason = inspection.lockReason ??
                  (scope == SettingsJsonScope.workspace &&
                          !widget.workspaceWritable
                      ? '请先将工作区保存为 .code-workspace 文件'
                      : null);
              final defaults =
                  inspection.layerValues[ConfigurationLayer.defaults];
              final isConfigured = configured?.contains(key) ??
                  inspection.layerValues.containsKey(target);
              final status = switch (inspection.source) {
                ConfigurationLayer.policy => '已锁定',
                _ when isConfigured => '已修改',
                ConfigurationLayer.defaults || null => '默认值',
                _ => '继承',
              };
              final resetRevision = _resetRevisions[key];
              Future<String?> save(Object? value) {
                if (resetRevision != _resetRevisions[key]) {
                  return Future<String?>.value();
                }
                final isUserDefault = scope == SettingsJsonScope.user &&
                    (value == defaults ||
                        value is List &&
                            defaults is List &&
                            listEquals(value, defaults));
                return write(SettingsJsonWrite(
                  scope,
                  isUserDefault || value is Map && value.isEmpty
                      ? JsoncPropertyEdit.remove([key])
                      : JsoncPropertyEdit.set([key], value),
                  folder: folder,
                ));
              }

              final control = ExcludeFocusTraversal(
                excluding: !isTabStop,
                child: Focus(
                  canRequestFocus: false,
                  onFocusChange: (focused) {
                    if (focused && _setting != key) {
                      setState(() => _setting = key);
                    }
                  },
                  child: language == null && kind != null
                      ? SettingsScalarControl(
                          key: ValueKey(
                              (roots, target, folder, key, resetRevision)),
                          setting: key,
                          kind: kind,
                          type: type,
                          schema: schema,
                          value: inspection.value,
                          readOnlyReason: readOnlyReason,
                          write: save,
                        )
                      : language == null && collection != null
                          ? SettingsCollectionControl(
                              key: ValueKey((roots, target, folder, key)),
                              setting: key,
                              kind: collection,
                              schema: schema,
                              value: inspection.lockReason != null
                                  ? inspection.value
                                  : collection == SettingsCollectionKind.list &&
                                          !inspection.layerValues
                                              .containsKey(target)
                                      ? defaults
                                      : inspection.layerValues[target],
                              defaults: inspection.lockReason == null
                                  ? defaults
                                  : null,
                              readOnlyReason: readOnlyReason,
                              write: save,
                            )
                          : Align(
                              alignment: Alignment.centerLeft,
                              child: Tooltip(
                                message:
                                    readOnlyReason ?? '在 settings.json 中编辑',
                                child: OutlinedButton(
                                  key: ValueKey('settings-json-$key'),
                                  onPressed: readOnlyReason != null
                                      ? null
                                      : () async {
                                          setState(() => _setting = key);
                                          await widget.openJson(scope, (
                                            target: target,
                                            folder: folder,
                                            category: category.id,
                                            setting: key,
                                            expanded: Set.of(_expanded),
                                            scrollOffset: _scroll.offset,
                                            query: _searchController.text,
                                            languageId: language,
                                          ));
                                          if (mounted && _setting == key) {
                                            _listFocus.requestFocus();
                                          }
                                        },
                                  child: const Text('在 settings.json 中编辑'),
                                ),
                              ),
                            ),
                ),
              );
                    final summary = Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w600)),
                        Text('有效值 · $value',
                            key: ValueKey('settings-value-$key'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14)),
                        Row(
                          children: [
                            Flexible(
                              child: Tooltip(
                                message: inspection.lockReason ?? source,
                                child: Text('来源 · $source',
                                    key: ValueKey('settings-source-$key'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 14,
                                        color: colors.onSurfaceVariant)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(status,
                                  key: ValueKey('settings-status-$key'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 14,
                                      color: status == '已修改'
                                          ? colors.primary
                                          : colors.onSurfaceVariant)),
                            ),
                          ],
                        ),
                      ],
                    );
                    final menu = ExcludeFocusTraversal(
                      child: Builder(
                        key: isTabStop ? _selectedMenuAnchor : null,
                        builder: (anchorContext) => IconButton(
                          key: ValueKey('settings-menu-$key'),
                          tooltip: '设置操作 (Shift+F9)',
                          constraints:
                              const BoxConstraints.tightFor(width: 32, height: 32),
                          padding: EdgeInsets.zero,
                          onPressed: () => openRowMenu(key, anchorContext),
                          icon: const Icon(Icons.more_horiz, size: 18),
                        ),
                      ),
                    );
                    final summaryWithMenu = Row(
                      children: [Expanded(child: summary), menu],
                    );
                    return Semantics(
                      selected: isSelected,
                      child: InkWell(
                        key: ValueKey('settings-row-$key'),
                        canRequestFocus: false,
                        onTap: () {
                          setState(() => _setting = key);
                          _listFocus.requestFocus();
                        },
                        onSecondaryTapUp: (event) =>
                            openRowMenu(key, context, pointer: event.globalPosition),
                        child: ColoredBox(
                          color: isSelected
                              ? colors.secondaryContainer
                              : Colors.transparent,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            child: stacked
                                ? Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      summaryWithMenu,
                                      if (collection == null)
                                        control
                                      else
                                        Expanded(child: control),
                                    ],
                                  )
                                : Row(
                                    children: [
                                      Expanded(child: summaryWithMenu),
                                      const SizedBox(width: 12),
                                      Expanded(child: control),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

String _layerLabel(ConfigurationLayer? layer) => switch (layer) {
      ConfigurationLayer.defaults => '默认',
      ConfigurationLayer.user => '用户',
      ConfigurationLayer.workspace => '工作区',
      ConfigurationLayer.folder => '文件夹',
      ConfigurationLayer.policy => '受管理策略',
      null => '未配置',
    };
