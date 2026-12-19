import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl4x/collation.dart';

import 'commands.dart';
import 'context_keys.dart';
import 'keybinding_editing.dart';
import 'keybinding_recording.dart';
import 'keybindings.dart';
import 'keyboard_layout_settings.dart';

const keybindingsTableCommandId = 'workbench.action.openGlobalKeybindings';
const keybindingsTableName = '键盘快捷方式';
const keybindingsTableUri = 'alula-keybindings:/shortcuts';

typedef KeybindingTableRow = ({
  String command,
  String label,
  String? keybinding,
  String? when,
  bool user,
});

final _keybindingTableCollation = Collation();

List<KeybindingTableRow> keybindingTableRows(
  KeybindingSet keys,
  Iterable<Command> commands, {
  bool sortByPrecedence = false,
}) {
  final descriptions = {for (final command in commands) command.id: command};
  final rows = <KeybindingTableRow>{};
  final bound = <String>{};
  final bindings = sortByPrecedence ? keys.bindingsByPrecedence : keys.bindings;
  for (final (:binding, :label) in bindings) {
    rows.add((
      command: binding.commandId,
      label: descriptions[binding.commandId]?.label ?? '',
      keybinding: label,
      when: binding.when,
      user: binding.isUserDefined,
    ));
    bound.add(binding.commandId);
  }
  final defaultBound = keys.defaultBoundCommands;
  for (final command in descriptions.values) {
    if (bound.contains(command.id) ||
        command.id.startsWith('_') ||
        command.id.startsWith('vscode.') ||
        (!command.showInPalette && command.runWithArguments != null)) {
      continue;
    }
    rows.add((
      command: command.id,
      label: command.label,
      keybinding: null,
      when: null,
      user: defaultBound.contains(command.id),
    ));
  }
  if (sortByPrecedence) return rows.toList();
  final sorted = rows.indexed.toList();
  sorted.sort((a, b) {
    final (leftOrder, left) = a;
    final (rightOrder, right) = b;
    final boundOrder =
        (left.keybinding == null ? 1 : 0) - (right.keybinding == null ? 1 : 0);
    if (boundOrder != 0) return boundOrder;
    final labelOrder =
        (left.label.isEmpty ? 1 : 0) - (right.label.isEmpty ? 1 : 0);
    if (labelOrder != 0) return labelOrder;
    final label = _keybindingTableCollation.compare(left.label, right.label);
    if (label != 0) return label;
    final id = _keybindingTableCollation.compare(left.command, right.command);
    if (id != 0) return id;
    if (left.user != right.user) return left.user ? -1 : 1;
    return leftOrder - rightOrder;
  });
  return [for (final (_, row) in sorted) row];
}

final _commandQuery = RegExp(r'@command:\s*([^+]+)', caseSensitive: false);
final _whenQuery = RegExp(r'\+when:\s*(.+)', caseSensitive: false);
final _sourceQuery =
    RegExp(r'@source:\s*(user|default|system|extension)', caseSensitive: false);
final _extensionQuery = RegExp(r'@ext:\s*(".+"|\S+)', caseSensitive: false);
final _keyQuery = RegExp(r'@keybinding:\s*(".+"|\S+)', caseSensitive: false);
final _whitespace = RegExp(r'\s+');
final _shortcutSeparators = RegExp(r'[+\s]+');
final _wordBreak = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _camelBreak = RegExp(r'([a-z0-9])([A-Z])');

List<KeybindingTableRow> filterKeybindingTableRows(
    List<KeybindingTableRow> rows, String query) {
  if (_commandQuery.firstMatch(query) case final command?) {
    final matches =
        rows.where((row) => row.command == command[1]!.trim()).toList();
    final when = _whenQuery.firstMatch(query)?[1]?.trim();
    if (when == null || matches.isEmpty) return matches;
    final conditions = matches.where((row) => row.when == when).toList();
    if (conditions.isNotEmpty) return conditions;
    final first = matches.first;
    return [
      (
        command: first.command,
        label: first.label,
        keybinding: null,
        when: ContextKeyService.validationError(when) == null ? when : null,
        user: true,
      ),
    ];
  }
  if (_sourceQuery.firstMatch(query) case final source?) {
    final name = source[1]!.toLowerCase();
    if (name == 'extension') return [];
    rows = rows.where((row) => row.user == (name == 'user')).toList();
    query = query.replaceFirst(_sourceQuery, '');
  } else if (_extensionQuery.hasMatch(query)) {
    // The current registry contains system and user rules.
    return [];
  } else if (_keyQuery.firstMatch(query) case final key?) {
    final value = key[1]!;
    query = value.startsWith('"') ? value : '"$value"';
  }
  query = query.trim().toLowerCase();
  if (query.isEmpty) return rows;
  final exactKey = query.startsWith('"') && query.endsWith('"');
  final text = query
      .replaceFirst(RegExp(r'^"'), '')
      .replaceFirst(RegExp(r'"$'), '')
      .trim();
  if (text.isEmpty) return [];
  final words = text.split(_whitespace);
  final keyWords = text.split(_shortcutSeparators).map(_keySearchWord).toList();
  return [
    for (final row in rows)
      if (row.keybinding != null &&
              _matchesShortcut(row.keybinding!, text, keyWords, exactKey) ||
          !exactKey &&
              [
                row.command,
                row.label,
                row.when ?? '',
                row.user ? 'User 用户' : 'System 系统',
              ].any((field) => _matchesTableText(field, text, words)))
        row,
  ];
}

bool _matchesTableText(String field, String query, List<String> words) {
  if (field.toLowerCase().contains(query)) return true;
  final terms = field
      .replaceAllMapped(_camelBreak, (m) => '${m[1]} ${m[2]}')
      .toLowerCase()
      .split(_wordBreak)
      .where((word) => word.isNotEmpty)
      .toList();
  if (terms.isEmpty) return false;
  return words.every((word) => terms.any((term) => term.startsWith(word))) ||
      (words.length == 1 &&
          terms.length > 1 &&
          terms.map((term) => term[0]).join().startsWith(query));
}

String _keySearchWord(String word) => switch (word) {
      'control' => 'ctrl',
      'cmd' || 'command' || 'win' || 'windows' || 'super' => 'meta',
      'option' => 'alt',
      'escape' => 'esc',
      'left' || 'right' || 'up' || 'down' => 'arrow$word',
      _ => word,
    };

const _searchModifiers = {'ctrl', 'shift', 'alt', 'meta'};

bool _matchesShortcut(String key, String text, List<String> words, bool exact) {
  final label = key.toLowerCase();
  if (label == text) return true;
  final strokes = label
      .replaceAllMapped(RegExp(r'\b(arrow|page) (up|down|left|right)\b'),
          (match) => '${match[1]}${match[2]}')
      .split(_whitespace);
  var index = 0;
  for (final stroke in strokes) {
    final parts = stroke.split('+').map(_keySearchWord).toSet();
    final matched = <String>{};
    while (index < words.length) {
      final term = words[index];
      final part = parts
          .where((part) =>
              part == term ||
              !exact &&
                  part.length > 1 &&
                  term.length > 1 &&
                  !_searchModifiers.contains(part) &&
                  part.contains(term))
          .firstOrNull;
      if (part == null || !matched.add(part)) break;
      index++;
      if (!_searchModifiers.contains(part)) break;
    }
    if (exact && matched.length != parts.length) return false;
    if (index == words.length) return true;
  }
  return false;
}

class KeybindingsTablePosition {
  KeybindingTableRow? selection;
  double scrollOffset = 0;
  String query = '';
  bool sortByPrecedence = false;
}

class KeybindingsTable extends StatefulWidget {
  const KeybindingsTable({
    super.key,
    required this.keybindings,
    required this.commands,
    required this.revision,
    required this.position,
    required this.onOpenJson,
    required this.onEdit,
    this.focusNode,
  });

  final KeybindingSet keybindings;
  final CommandRegistry commands;
  final int revision;
  final KeybindingsTablePosition position;
  final VoidCallback onOpenJson;
  final String? Function(KeybindingEdit edit) onEdit;
  final FocusNode? focusNode;

  @override
  State<KeybindingsTable> createState() => _KeybindingsTableState();
}

class _KeybindingsTableState extends State<KeybindingsTable> {
  static const _rowHeight = 50.0;
  final _ownedFocus = FocusNode(debugLabel: 'keyboard shortcuts table');
  final _searchFocus = FocusNode(debugLabel: 'keyboard shortcuts search');
  final _selectedRow = GlobalKey();
  final _searchRecording = KeybindingRecording();
  final _layoutSettings = keyboardSettingsCommands();
  late final TextEditingController _query;
  late final ScrollController _scroll;
  late List<KeybindingTableRow> _allRows;
  late List<KeybindingTableRow> _rows;
  int _selected = 0;
  bool _recordingSearch = false;
  String? _editError;
  FocusNode get _focus => widget.focusNode ?? _ownedFocus;

  @override
  void initState() {
    super.initState();
    _query = TextEditingController(text: widget.position.query);
    _scroll =
        ScrollController(initialScrollOffset: widget.position.scrollOffset)
          ..addListener(_rememberScroll);
    _refreshRows();
  }

  @override
  void didUpdateWidget(covariant KeybindingsTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision ||
        oldWidget.keybindings != widget.keybindings ||
        oldWidget.commands != widget.commands) {
      _refreshRows();
    }
  }

  void _refreshRows() {
    _allRows = keybindingTableRows(widget.keybindings, widget.commands.all,
        sortByPrecedence: widget.position.sortByPrecedence);
    _filterRows();
  }

  void _filterRows() {
    _rows = filterKeybindingTableRows(_allRows, _query.text);
    if (_rows.isEmpty) return;
    final previous = widget.position.selection;
    var selected = previous == null ? -1 : _rows.indexOf(previous);
    if (selected < 0 && previous != null) {
      selected = _rows.indexWhere((row) => row.command == previous.command);
    }
    _selected = selected < 0 ? _selected.clamp(0, _rows.length - 1) : selected;
    widget.position.selection = _rows[_selected];
  }

  void _applyQuery(String value) {
    if (value != _query.text) {
      _query.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    }
    setState(() {
      widget.position.query = value;
      _filterRows();
    });
    _revealSelection();
  }

  void _toggleSort() {
    setState(() {
      widget.position.sortByPrecedence = !widget.position.sortByPrecedence;
      _refreshRows();
    });
    _revealSelection();
  }

  void _toggleRecording() {
    setState(() {
      _recordingSearch = !_recordingSearch;
      _searchRecording.clear();
    });
    _searchFocus.requestFocus();
  }

  void _rememberScroll() {
    widget.position.scrollOffset = _scroll.offset;
  }

  void _select(int target) {
    if (_rows.isEmpty) return;
    setState(() {
      _selected = target.clamp(0, _rows.length - 1);
      widget.position.selection = _rows[_selected];
    });
    _revealSelection();
  }

  void _revealSelection() {
    if (_rows.isEmpty || !_scroll.hasClients) return;
    final top = _selected * _rowHeight;
    final bottom = top + _rowHeight;
    final position = _scroll.position;
    final offset = position.pixels;
    final viewport = position.viewportDimension;
    if (top < offset || bottom > offset + viewport) {
      _scroll.jumpTo((top < offset ? top : bottom - viewport)
          .clamp(0.0, position.maxScrollExtent));
    }
  }

  KeyEventResult _navigate(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.contextMenu ||
        event.logicalKey == LogicalKeyboardKey.f10 && keyboard.isShiftPressed) {
      if (event is KeyDownEvent && _rows.isNotEmpty) {
        final box =
            _selectedRow.currentContext?.findRenderObject() as RenderBox?;
        if (box != null) {
          _showRowMenu(
              _selected, box.localToGlobal(box.size.center(Offset.zero)));
        }
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.f2 && _rows.isNotEmpty) {
      if (event is KeyDownEvent) {
        _editRow(_rows[_selected], KeybindingEditKind.replace, widget.onEdit);
      }
      return KeyEventResult.handled;
    }
    final page = _scroll.hasClients
        ? (_scroll.position.viewportDimension / _rowHeight)
            .floor()
            .clamp(1, 100)
        : 1;
    final target = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => _selected - 1,
      LogicalKeyboardKey.arrowDown => _selected + 1,
      LogicalKeyboardKey.pageUp => _selected - page,
      LogicalKeyboardKey.pageDown => _selected + page,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => _rows.length - 1,
      _ => null,
    };
    if (target == null) return KeyEventResult.ignored;
    _select(target);
    return KeyEventResult.handled;
  }

  Future<void> _showRowMenu(int index, Offset origin) async {
    final row = _rows[index];
    final key = row.keybinding;
    final apply = widget.onEdit;
    _focus.requestFocus();
    _select(index);
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final point = overlay.globalToLocal(origin);
    final selected = await showMenu<Object>(
      context: context,
      position: RelativeRect.fromSize(point & Size.zero, overlay.size),
      items: [
        PopupMenuItem(
          value: KeybindingEditKind.replace,
          child: Text(key == null ? '定义快捷键' : '更改快捷键'),
        ),
        if (key != null) ...const [
          PopupMenuItem(
            value: KeybindingEditKind.add,
            child: Text('添加快捷键'),
          ),
          PopupMenuItem(
            value: KeybindingEditKind.condition,
            child: Text('编辑 When 条件'),
          ),
          PopupMenuItem(
            value: KeybindingEditKind.remove,
            child: Text('移除快捷键'),
          ),
          PopupMenuItem(value: 'similar', child: Text('显示相同键位')),
        ],
        if (row.user)
          const PopupMenuItem(
            value: KeybindingEditKind.reset,
            child: Text('重置快捷键'),
          ),
      ],
    );
    if (!mounted) return;
    if (selected is KeybindingEditKind) {
      await _editRow(row, selected, apply);
    } else if (selected == 'similar') {
      _applyQuery('"$key"');
    }
  }

  Future<void> _editRow(KeybindingTableRow row, KeybindingEditKind kind,
      String? Function(KeybindingEdit) apply) async {
    final display = row.keybinding;
    final target = display == null
        ? null
        : widget.keybindings
            .editTarget(row.command, display, row.when, row.user);
    if (display != null && target == null) {
      setState(() => _editError = '该键位规则已更改，请刷新后重试');
      return;
    }
    String? newKey;
    var when = row.when;
    try {
      switch (kind) {
        case KeybindingEditKind.add || KeybindingEditKind.replace:
          newKey = await recordKeybindingDefinition(
            context,
            command: row.label.isEmpty ? row.command : row.label,
            keybindings: () => widget.keybindings,
            sameKeyCount: (display) =>
                filterKeybindingTableRows(_allRows, '"$display"').length,
          );
          if (newKey == null) return;
        case KeybindingEditKind.condition:
          final condition = await _editCondition(row);
          if (condition == null) return;
          when = condition.isEmpty ? null : condition;
        case KeybindingEditKind.remove || KeybindingEditKind.reset:
          break;
      }
    } finally {
      if (mounted) _focus.requestFocus();
    }
    if (!mounted) return;
    final error = apply(KeybindingEdit(
      kind: kind,
      command: row.command,
      oldKey: target?.key,
      oldWhen: row.when,
      userIndex: target?.userIndex,
      newKey: newKey,
      newWhen: when,
    ));
    setState(() => _editError = error);
    if (error != null ||
        kind == KeybindingEditKind.remove ||
        kind == KeybindingEditKind.reset) {
      return;
    }
    final chords = newKey == null
        ? null
        : parseChordSequence(newKey)?.chords ?? [parseChord(newKey)!];
    widget.position.selection = (
      command: row.command,
      label: row.label,
      keybinding:
          chords?.map(widget.keybindings.labelForChord).join(' ') ?? display,
      when: when,
      user: true,
    );
  }

  Future<String?> _editCondition(KeybindingTableRow row) {
    final form = GlobalKey<FormState>();
    var condition = row.when ?? '';
    return showDialog<String>(
      context: context,
      builder: (context) {
        void save() {
          if (form.currentState!.validate()) {
            Navigator.of(context).pop(condition.trim());
          }
        }

        return AlertDialog(
          title: const Text('编辑 When 条件'),
          content: SizedBox(
            width: 390,
            child: Form(
              key: form,
              child: TextFormField(
                key: const ValueKey('keybinding-when-input'),
                autofocus: true,
                initialValue: condition,
                onChanged: (text) => condition = text,
                onFieldSubmitted: (_) => save(),
                validator: (text) =>
                    ContextKeyService.validationError(text ?? '')?.message,
                decoration: const InputDecoration(labelText: 'When'),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(onPressed: save, child: const Text('保存条件')),
          ],
        );
      },
    );
  }

  KeyEventResult _navigateSearch(FocusNode _, KeyEvent event) {
    if (_recordingSearch) {
      if (event is KeyDownEvent) {
        if (event.logicalKey == LogicalKeyboardKey.escape &&
            !HardwareKeyboard.instance.isControlPressed &&
            !HardwareKeyboard.instance.isShiftPressed &&
            !HardwareKeyboard.instance.isAltPressed &&
            !HardwareKeyboard.instance.isMetaPressed) {
          _toggleRecording();
        } else if (_searchRecording.record(widget.keybindings, event)) {
          _applyQuery('"${_searchRecording.display}"');
        }
      }
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent ||
        _rows.isEmpty ||
        event.logicalKey != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    _focus.requestFocus();
    _revealSelection();
    return KeyEventResult.handled;
  }

  void _onSearchFocusChange(bool focused) {
    if (focused || !_recordingSearch) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _searchFocus.hasFocus || !_recordingSearch) return;
      setState(() {
        _recordingSearch = false;
        _searchRecording.clear();
      });
    });
  }

  Future<void> _showLayoutSettings() async {
    if (await openKeyboardSettings(_layoutSettings) || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        content: const Text('无法打开系统键盘设置。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strong =
        theme.textTheme.labelMedium?.copyWith(color: colors.onSurface);
    return Material(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Focus(
                    canRequestFocus: false,
                    onKeyEvent: _navigateSearch,
                    onFocusChange: _onSearchFocusChange,
                    child: TextField(
                      key: const ValueKey('keybindings-table-search'),
                      focusNode: _searchFocus,
                      controller: _query,
                      readOnly: _recordingSearch,
                      onChanged: _applyQuery,
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.search, size: 18),
                        hintText: _recordingSearch ? '按下要搜索的快捷键' : '搜索快捷方式',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('keybindings-table-record-search'),
                  tooltip: _recordingSearch ? '停止录制' : '录制按键',
                  isSelected: _recordingSearch,
                  onPressed: _toggleRecording,
                  icon: const Icon(Icons.keyboard_alt_outlined, size: 18),
                  selectedIcon:
                      Icon(Icons.keyboard_alt, size: 18, color: colors.primary),
                ),
                IconButton(
                  key: const ValueKey('keybindings-table-clear-search'),
                  tooltip: '清除搜索',
                  onPressed: _query.text.isEmpty
                      ? null
                      : () {
                          _applyQuery('');
                          _searchFocus.requestFocus();
                        },
                  icon: const Icon(Icons.clear, size: 18),
                ),
                IconButton(
                  key: const ValueKey('keybindings-table-sort'),
                  tooltip: '按优先级排序（最高优先）',
                  isSelected: widget.position.sortByPrecedence,
                  onPressed: _toggleSort,
                  icon: const Icon(Icons.sort, size: 18),
                  selectedIcon:
                      Icon(Icons.sort, size: 18, color: colors.primary),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('keybindings-table-open-json'),
                  onPressed: widget.onOpenJson,
                  icon: const Icon(Icons.data_object, size: 16),
                  label: const Text('打开键位 JSON'),
                ),
                if (_layoutSettings.isNotEmpty)
                  IconButton(
                    key: const ValueKey('keybindings-table-layout-settings'),
                    tooltip: '打开系统键盘设置',
                    onPressed: _showLayoutSettings,
                    icon: const Icon(Icons.language, size: 18),
                  ),
              ],
            ),
          ),
          if (_recordingSearch && !_searchRecording.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: RecordedKeybindingPreview(recording: _searchRecording),
            ),
          if (_editError case final message?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                      child: Semantics(
                    liveRegion: true,
                    child: Text(message,
                        key: const ValueKey('keybinding-edit-error'),
                        style: TextStyle(color: colors.error)),
                  )),
                  IconButton(
                    tooltip: '关闭错误提示',
                    onPressed: () => setState(() => _editError = null),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
            ),
          ColoredBox(
            color: colors.surfaceContainer,
            child: SizedBox(
              height: 34,
              child: _columns([
                for (final title in ['命令', '键位', 'When', '来源'])
                  Text(title, style: strong),
              ]),
            ),
          ),
          Expanded(
            child: Focus(
              key: const ValueKey('keybindings-table-navigation'),
              focusNode: _focus,
              autofocus: true,
              onKeyEvent: _navigate,
              onFocusChange: (_) {
                if (mounted) setState(() {});
              },
              child: _rows.isEmpty
                  ? Center(
                      child: Semantics(
                        liveRegion: true,
                        child: const Text('没有匹配的快捷方式'),
                      ),
                    )
                  : Scrollbar(
                      controller: _scroll,
                      child: ListView.builder(
                        key: const ValueKey('keybindings-table-list'),
                        controller: _scroll,
                        itemCount: _rows.length,
                        itemExtent: _rowHeight,
                        itemBuilder: (context, index) {
                          final row = _rows[index];
                          final selected = index == _selected;
                          return Semantics(
                            key: ValueKey(row),
                            selected: selected,
                            child: InkWell(
                              key: selected ? _selectedRow : null,
                              canRequestFocus: false,
                              onSecondaryTapUp: (event) =>
                                  _showRowMenu(index, event.globalPosition),
                              onTap: () {
                                _focus.requestFocus();
                                _select(index);
                              },
                              child: Ink(
                                color: selected
                                    ? colors.primary
                                        .withAlpha(_focus.hasFocus ? 54 : 27)
                                    : index.isEven
                                        ? colors.surfaceContainerLow
                                        : colors.surface,
                                child: _columns([
                                  Tooltip(
                                    message: row.command,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        _text(row.label.isNotEmpty
                                            ? row.label
                                            : row.command),
                                        if (row.label.isNotEmpty)
                                          _text(row.command,
                                              style: theme.textTheme.bodySmall),
                                      ],
                                    ),
                                  ),
                                  if (row.keybinding case final key?)
                                    Tooltip(message: key, child: _text(key))
                                  else
                                    _text('未绑定'),
                                  if (row.when case final condition?)
                                    Tooltip(
                                        message: condition,
                                        child: _text(condition))
                                  else
                                    const SizedBox.shrink(),
                                  _text(row.user ? '用户' : '系统'),
                                ]),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _columns(List<Widget> cells) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          for (final (index, flex) in [38, 22, 27, 13].indexed)
            Expanded(
              flex: flex,
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: cells[index],
              ),
            ),
        ]),
      );

  Widget _text(String text, {TextStyle? style}) =>
      Text(text, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);

  @override
  void dispose() {
    _query.dispose();
    _searchFocus.dispose();
    _ownedFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }
}
