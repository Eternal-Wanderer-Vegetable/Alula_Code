import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'workbench_colors.dart';
import 'package:flutter/services.dart';

@immutable
class TimelineItem {
  const TimelineItem({
    required this.id,
    required this.timestamp,
    required this.label,
    this.description,
    this.icon,
    this.revision,
    this.sequence = 0,
  });

  final String id;
  final DateTime timestamp;
  final String label;
  final String? description;
  final IconData? icon;
  final String? revision;
  final int sequence;

  int compareAtSameTime(TimelineItem other) {
    final bySequence = sequence.compareTo(other.sequence);
    return bySequence == 0 ? id.compareTo(other.id) : bySequence;
  }
}

@immutable
class TimelinePage {
  const TimelinePage({required this.items, this.cursor, this.emptyMessage});

  final List<TimelineItem> items;
  final String? cursor;
  final String? emptyMessage;
}

abstract interface class TimelineProvider {
  String get id;
  String get label;

  Future<TimelinePage> provideTimeline(
    String resource, {
    required String? cursor,
    required int limit,
  });
}

@immutable
class TimelineEntry {
  const TimelineEntry({required this.providerId, required this.item});

  final String providerId;
  final TimelineItem item;

  String get identity => '$providerId\u0000${item.id}';
}

class TimelineSourceState {
  TimelineSourceState._(this.provider, {required this.enabled});

  final TimelineProvider provider;
  bool enabled;
  final List<TimelineItem> items = [];
  String? cursor;
  bool loading = false;
  bool loaded = false;
  bool reachedLimit = false;
  Object? error;
  String? emptyMessage;

  String get id => provider.id;
  String get label => provider.label;
  bool get hasMore => cursor != null && !reachedLimit;
}

/// Coordinates independent Timeline providers and rejects replies from stale
/// resources or refresh generations.
class TimelineController extends ChangeNotifier {
  TimelineController({
    required List<TimelineProvider> providers,
    required String? resource,
    this.pageSize = 50,
    this.maxItemsPerSource = 500,
  })  : _resource = resource,
        _sources = _createSources(providers);

  final int pageSize;
  final int maxItemsPerSource;
  String? _resource;
  int _generation = 0;
  String? _selectedIdentity;
  Map<String, TimelineSourceState> _sources;

  static Map<String, TimelineSourceState> _createSources(
    List<TimelineProvider> providers,
  ) {
    final sources = <String, TimelineSourceState>{};
    for (final provider in providers) {
      if (provider.id.isEmpty || sources.containsKey(provider.id)) {
        throw ArgumentError.value(provider.id, 'provider.id', 'must be unique');
      }
      sources[provider.id] = TimelineSourceState._(provider, enabled: true);
    }
    return sources;
  }

  String? get resource => _resource;
  List<TimelineSourceState> get sources =>
      List<TimelineSourceState>.unmodifiable(_sources.values);
  String? get selectedIdentity => _selectedIdentity;

  List<TimelineEntry> get visibleItems {
    final entries = [
      for (final source in _sources.values)
        if (source.enabled)
          for (final item in source.items)
            TimelineEntry(providerId: source.id, item: item),
    ];
    final providerOrder = <String, int>{};
    var index = 0;
    for (final id in _sources.keys) {
      providerOrder[id] = index++;
    }
    entries.sort((left, right) {
      final byTime = right.item.timestamp.compareTo(left.item.timestamp);
      if (byTime != 0) return byTime;
      final byProvider = providerOrder[left.providerId]!
          .compareTo(providerOrder[right.providerId]!);
      return byProvider != 0
          ? byProvider
          : left.item.compareAtSameTime(right.item);
    });
    return List<TimelineEntry>.unmodifiable(entries);
  }

  void select(TimelineEntry entry) {
    if (_selectedIdentity == entry.identity) return;
    _selectedIdentity = entry.identity;
    notifyListeners();
  }

  Future<void> setResource(String? resource, {bool load = false}) async {
    if (_resource == resource) return;
    _resource = resource;
    _generation++;
    _selectedIdentity = null;
    for (final source in _sources.values) {
      _reset(source);
    }
    notifyListeners();
    if (load) await ensureLoaded();
  }

  Future<void> replaceProviders(
    List<TimelineProvider> providers, {
    bool load = false,
  }) async {
    _generation++;
    _sources = _createSources(providers);
    _selectedIdentity = null;
    notifyListeners();
    if (load) await ensureLoaded();
  }

  Future<void> ensureLoaded() async {
    if (_resource == null) return;
    final generation = _generation;
    await Future.wait([
      for (final source in _sources.values)
        if (source.enabled && !source.loaded && !source.loading)
          _fetch(source, generation, cursor: null, replace: true),
    ]);
  }

  Future<void> refresh() async {
    if (_resource == null) return;
    final generation = ++_generation;
    for (final source in _sources.values) {
      _reset(source);
    }
    notifyListeners();
    await Future.wait([
      for (final source in _sources.values)
        if (source.enabled)
          _fetch(source, generation, cursor: null, replace: true),
    ]);
  }

  Future<void> setSourceEnabled(String id, bool enabled) async {
    final source = _sources[id];
    if (source == null || source.enabled == enabled) return;
    source.enabled = enabled;
    notifyListeners();
    if (enabled && !source.loaded) await ensureLoaded();
  }

  Future<void> invalidateSource(String id, {required bool load}) async {
    final previous = _sources[id];
    if (previous == null) return;
    final source =
        TimelineSourceState._(previous.provider, enabled: previous.enabled);
    _sources[id] = source;
    notifyListeners();
    if (load && source.enabled) {
      await _fetch(source, _generation, cursor: null, replace: true);
    }
  }

  Future<void> loadMore(String id) async {
    final source = _sources[id];
    final cursor = source?.cursor;
    if (source == null ||
        !source.enabled ||
        cursor == null ||
        source.loading ||
        _resource == null) {
      return;
    }
    await _fetch(source, _generation, cursor: cursor, replace: false);
  }

  Future<void> retry(String id) async {
    final source = _sources[id];
    if (source == null || !source.enabled || source.loading) return;
    final cursor = source.loaded ? source.cursor : null;
    await _fetch(source, _generation, cursor: cursor, replace: !source.loaded);
  }

  Future<void> _fetch(
    TimelineSourceState source,
    int generation, {
    required String? cursor,
    required bool replace,
  }) async {
    final resource = _resource;
    if (resource == null || source.loading) return;
    source.loading = true;
    source.error = null;
    notifyListeners();
    try {
      final page = await source.provider.provideTimeline(
        resource,
        cursor: cursor,
        limit: pageSize,
      );
      if (!_isCurrent(source, generation, resource)) return;
      if (replace) source.items.clear();
      final existing = source.items.map((item) => item.id).toSet();
      source.items.addAll(page.items.where((item) => existing.add(item.id)));
      source.items.sort((left, right) {
        final byTime = right.timestamp.compareTo(left.timestamp);
        return byTime == 0 ? left.compareAtSameTime(right) : byTime;
      });
      if (source.items.length > maxItemsPerSource) {
        source.items.removeRange(maxItemsPerSource, source.items.length);
      }
      source.reachedLimit =
          source.items.length >= maxItemsPerSource && page.cursor != null;
      source.cursor = source.reachedLimit ? null : page.cursor;
      source.loaded = true;
      source.emptyMessage = page.emptyMessage;
    } catch (error) {
      if (!_isCurrent(source, generation, resource)) return;
      source.error = error;
    } finally {
      if (_isCurrent(source, generation, resource)) {
        source.loading = false;
        notifyListeners();
      }
    }
  }

  bool _isCurrent(
          TimelineSourceState source, int generation, String resource) =>
      generation == _generation &&
      resource == _resource &&
      identical(_sources[source.id], source);

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  void _reset(TimelineSourceState source) {
    source.items.clear();
    source.cursor = null;
    source.loading = false;
    source.loaded = false;
    source.reachedLimit = false;
    source.error = null;
    source.emptyMessage = null;
  }
}

typedef TimelineItemAction = ({String label, VoidCallback run});
typedef TimelineInlineEdit = ({String identity, ValueChanged<String?> finish});

class TimelineView extends StatefulWidget {
  const TimelineView({
    super.key,
    required this.resource,
    this.providers = const [],
    this.changedProvider,
    this.secondaryChange,
    this.actionsFor,
    this.inlineActionFor,
    this.onSourcesChanged,
    this.onOpen,
    this.inlineEdit,
    this.onFindHistory,
  });

  final String? resource;
  final List<TimelineProvider> providers;
  final ({String id, int revision})? changedProvider;
  final ({String id, Object revision})? secondaryChange;
  final List<TimelineItemAction> Function(TimelineEntry)? actionsFor;
  final Widget? Function(TimelineEntry)? inlineActionFor;
  final ValueChanged<TimelineController?>? onSourcesChanged;
  final ValueChanged<TimelineEntry>? onOpen;
  final TimelineInlineEdit? inlineEdit;
  final VoidCallback? onFindHistory;

  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> {
  late final TimelineController _controller;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _controller = TimelineController(
      providers: widget.providers,
      resource: widget.resource,
    )..addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant TimelineView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final providersChanged = !identical(oldWidget.providers, widget.providers);
    final resourceChanged = oldWidget.resource != widget.resource;
    if (resourceChanged) {
      unawaited(_controller.setResource(widget.resource,
          load: _expanded && !providersChanged));
    }
    if (providersChanged) {
      oldWidget.onSourcesChanged?.call(null);
      unawaited(
        _controller.replaceProviders(widget.providers, load: _expanded),
      );
    } else {
      final change = widget.changedProvider;
      if (!resourceChanged &&
          change != null &&
          oldWidget.changedProvider != change) {
        unawaited(_controller.invalidateSource(change.id, load: _expanded));
      }
      final secondary = widget.secondaryChange;
      if (!resourceChanged &&
          secondary != null &&
          oldWidget.secondaryChange != secondary) {
        unawaited(_controller.invalidateSource(secondary.id, load: _expanded));
      }
    }
  }

  void _onChanged() {
    widget.onSourcesChanged?.call(_controller);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.onSourcesChanged?.call(null);
    _controller
      ..removeListener(_onChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = WorkbenchColors.of(context);
    final foreground =
        colors['sideBarSectionHeader.foreground'] ?? colors.foreground;
    final background = colors['sideBarSectionHeader.background'];
    return Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        key: const ValueKey('timeline-section'),
        tilePadding: const EdgeInsetsDirectional.only(start: 13, end: 8),
        backgroundColor: background,
        collapsedBackgroundColor: background,
        textColor: foreground,
        collapsedTextColor: foreground,
        iconColor: foreground,
        collapsedIconColor: foreground,
        title: const Text('时间线'),
        onExpansionChanged: (expanded) {
          setState(() => _expanded = expanded);
          if (expanded) unawaited(_controller.ensureLoaded());
        },
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: _buildContent(),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    final sources = _controller.sources;
    final enabledSources = sources.where((source) => source.enabled);
    final items = _controller.visibleItems;
    return SizedBox(
      height: 240,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 12, end: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.resource == null ? '当前没有活动资源' : widget.resource!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                if (widget.onFindHistory case final findHistory?)
                  IconButton(
                    key: const ValueKey('timeline-find-history'),
                    tooltip: '本地历史记录：查找要恢复的条目',
                    visualDensity: VisualDensity.compact,
                    onPressed: findHistory,
                    icon: const Icon(Icons.history, size: 16),
                  ),
                IconButton(
                  key: const ValueKey('timeline-refresh'),
                  tooltip: '刷新时间线',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.resource == null
                      ? null
                      : () => unawaited(_controller.refresh()),
                  icon: const Icon(Icons.refresh, size: 16),
                ),
              ],
            ),
          ),
          if (sources.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final source in sources)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 8),
                      child: FilterChip(
                        key: ValueKey('timeline-source-${source.id}'),
                        label: Text(source.label),
                        selected: source.enabled,
                        onSelected: (enabled) => unawaited(
                          _controller.setSourceEnabled(source.id, enabled),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: sources.isEmpty
                ? const Center(child: Text('没有可用的时间线提供程序'))
                : ListView(
                    key: const ValueKey('timeline-items'),
                    padding: EdgeInsets.zero,
                    children: [
                      if (widget.resource == null)
                        const ListTile(
                          dense: true,
                          title: Text('打开文件后查看时间线'),
                        ),
                      for (final entry in items)
                        _TimelineItemTile(
                          key: ValueKey(entry.identity),
                          entry: entry,
                          selected:
                              _controller.selectedIdentity == entry.identity,
                          onTap: () {
                            _controller.select(entry);
                            widget.onOpen?.call(entry);
                          },
                          actions: widget.actionsFor?.call(entry) ?? const [],
                          inlineAction: widget.inlineActionFor?.call(entry),
                          finishEdit:
                              widget.inlineEdit?.identity == entry.identity
                                  ? widget.inlineEdit?.finish
                                  : null,
                          providerLabel: sources
                              .firstWhere(
                                  (source) => source.id == entry.providerId)
                              .label,
                        ),
                      if (widget.resource != null &&
                          items.isEmpty &&
                          enabledSources.every(
                            (source) =>
                                !source.loading &&
                                source.error == null &&
                                source.emptyMessage == null,
                          ))
                        const ListTile(
                          dense: true,
                          title: Text('没有时间线条目'),
                        ),
                      for (final source in enabledSources)
                        if (source.reachedLimit)
                          ListTile(
                            key: ValueKey('timeline-limit-${source.id}'),
                            dense: true,
                            title: Text(
                              '${source.label} 已达到显示上限 '
                              '(${_controller.maxItemsPerSource} 项)',
                            ),
                          )
                        else if (source.error != null)
                          ListTile(
                            key: ValueKey('timeline-error-${source.id}'),
                            dense: true,
                            title: Text('${source.label} 加载失败'),
                            subtitle: Text('${source.error}'),
                            trailing: IconButton(
                              key: ValueKey('timeline-retry-${source.id}'),
                              tooltip: '重试 ${source.label}',
                              onPressed: () =>
                                  unawaited(_controller.retry(source.id)),
                              icon: const Icon(Icons.refresh, size: 16),
                            ),
                          )
                        else if (source.loading && source.items.isEmpty)
                          ListTile(
                            key: ValueKey('timeline-loading-${source.id}'),
                            dense: true,
                            title: Text('${source.label} 加载中…'),
                          )
                        else if (source.emptyMessage case final message?)
                          ListTile(
                            key: ValueKey('timeline-empty-${source.id}'),
                            dense: true,
                            title: Text(message),
                          )
                        else if (source.hasMore)
                          ListTile(
                            key: ValueKey('timeline-more-${source.id}'),
                            dense: true,
                            title: Text(source.loading
                                ? '${source.label} 加载中…'
                                : '加载更多 · ${source.label}'),
                            trailing: source.loading
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Icon(Icons.more_horiz, size: 16),
                            onTap: source.loading
                                ? null
                                : () =>
                                    unawaited(_controller.loadMore(source.id)),
                          ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _TimelineItemTile extends StatefulWidget {
  const _TimelineItemTile({
    super.key,
    required this.entry,
    required this.selected,
    required this.onTap,
    required this.providerLabel,
    required this.actions,
    this.inlineAction,
    this.finishEdit,
  });

  final TimelineEntry entry;
  final bool selected;
  final VoidCallback onTap;
  final String providerLabel;
  final List<TimelineItemAction> actions;
  final Widget? inlineAction;
  final ValueChanged<String?>? finishEdit;

  @override
  State<_TimelineItemTile> createState() => _TimelineItemTileState();
}

class _TimelineItemTileState extends State<_TimelineItemTile> {
  final _menuKey = GlobalKey<PopupMenuButtonState<VoidCallback>>();

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final item = entry.item;
    final timestamp = item.timestamp.toLocal().toIso8601String();
    final finish = widget.finishEdit;
    final actions = widget.actions;
    final menu = PopupMenuButton<VoidCallback>(
      key: _menuKey,
      tooltip: '时间线条目操作',
      iconSize: 16,
      padding: EdgeInsets.zero,
      onSelected: (action) => action(),
      itemBuilder: (context) => [
        for (final action in actions)
          PopupMenuItem(value: action.run, child: Text(action.label)),
      ],
    );
    final tile = ListTile(
      key: ValueKey('timeline-item-${entry.providerId}-${item.id}'),
      dense: true,
      selected: widget.selected,
      leading: item.icon == null ? null : Icon(item.icon, size: 16),
      minLeadingWidth: item.icon == null ? null : 16,
      horizontalTitleGap: item.icon == null ? null : 6,
      title: finish == null
          ? Text(item.label, maxLines: 1, overflow: TextOverflow.ellipsis)
          : CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    finish(null),
              },
              child: TextFormField(
                key: const ValueKey('timeline-rename-input'),
                autofocus: true,
                initialValue: item.label,
                decoration: const InputDecoration(isDense: true),
                inputFormatters: [LengthLimitingTextInputFormatter(256)],
                onFieldSubmitted: finish,
                onTapOutside: (_) => finish(null),
              ),
            ),
      subtitle: Text(
        [widget.providerLabel, item.description, timestamp.substring(0, 16)]
            .whereType<String>()
            .where((value) => value.isNotEmpty)
            .join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: finish == null ? widget.onTap : null,
      trailing: actions.isEmpty || finish != null
          ? null
          : widget.inlineAction == null
              ? menu
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [widget.inlineAction!, menu],
                ),
    );
    if (actions.isEmpty || finish != null) return tile;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTap: () => _menuKey.currentState?.showButtonMenu(),
      child: tile,
    );
  }
}
