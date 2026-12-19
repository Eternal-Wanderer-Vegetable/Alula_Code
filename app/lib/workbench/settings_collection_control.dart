import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'settings_json_schema.dart';
import 'settings_scalar_control.dart' show SettingsScalarKind;

typedef _Schema = Map<String, Object?>;

enum SettingsCollectionKind {
  list,
  object,
  patterns;

  static SettingsCollectionKind? fromSchema(
      String setting, Object? type, Map<String, Object?> schema) {
    if (schema['items'] case final _Schema items when type == 'array') {
      final itemKind = _entryKind(items);
      if (itemKind != null && itemKind != SettingsScalarKind.checkbox) {
        return list;
      }
    }
    if (type != 'object') return null;
    if (const {
      'files.exclude',
      'search.exclude',
      'workbench.localHistory.exclude',
      'explorer.autoRevealExclude',
      'files.readonlyExclude',
      'files.readonlyInclude',
      'files.watcherExclude',
    }.contains(setting)) {
      return patterns;
    }
    final additional = schema['additionalProperties'];
    final properties = schema['properties'];
    if (additional is _Schema &&
        _entryKind(additional) != null &&
        (properties is! _Schema ||
            properties.values.every(
                (value) => value is _Schema && _entryKind(value) != null))) {
      return object;
    }
    return null;
  }
}

SettingsScalarKind? _entryKind(_Schema schema) =>
    SettingsScalarKind.fromSchema(schema['type'], schema);

typedef _Entry = ({Object key, Object? value});

Map<String, Object?> _object(Object? value) =>
    value is Map<String, Object?> ? value : const {};

class SettingsCollectionControl extends StatefulWidget {
  const SettingsCollectionControl({
    super.key,
    required this.setting,
    required this.kind,
    required this.schema,
    required this.value,
    required this.defaults,
    required this.readOnlyReason,
    required this.write,
  });

  final String setting;
  final SettingsCollectionKind kind;
  final Map<String, Object?> schema;
  final Object? value;
  final Object? defaults;
  final String? readOnlyReason;
  final Future<String?> Function(Object value) write;

  @override
  State<SettingsCollectionControl> createState() =>
      _SettingsCollectionControlState();
}

class _SettingsCollectionControlState extends State<SettingsCollectionControl> {
  bool _busy = false;
  String? _error;

  bool get _isList => widget.kind == SettingsCollectionKind.list;
  bool get _patterns => widget.kind == SettingsCollectionKind.patterns;
  bool get _editable => !_busy && widget.readOnlyReason == null;
  bool get _supportsNullMask =>
      widget.setting == 'workbench.editor.customLabels.patterns';

  List<Object?> get _items =>
      widget.value is List<Object?> ? widget.value as List<Object?> : const [];

  Map<String, Object?> get _properties =>
      {..._object(widget.defaults), ..._object(widget.value)};

  Iterable<MapEntry<String, Object?>> get _visibleProperties =>
      _properties.entries.where((entry) =>
          (!_patterns || entry.value != false) &&
          (!_supportsNullMask || entry.value != null));

  bool get _supportsWhen {
    final branches = _object(widget.schema['additionalProperties'])['anyOf'];
    return branches is List &&
        branches
            .whereType<_Schema>()
            .any((branch) => _object(branch['properties']).containsKey('when'));
  }

  _Schema _entrySchema(String name) => _isList
      ? _object(widget.schema['items'])
      : _object(_object(widget.schema['properties'])[name] ??
          widget.schema['additionalProperties']);

  Future<void> _change({_Entry? before, required _Entry? after}) async {
    if (!_editable) return;
    final Object value;
    if (_isList) {
      final items = [..._items];
      if (before == null) {
        items.add(after!.value);
      } else {
        final index = before.key as int;
        if (after == null) {
          items.removeAt(index);
        } else {
          items[index] = after.value;
        }
      }
      value = items;
    } else {
      final defaults = _object(widget.defaults);
      final scoped = {..._object(widget.value)};
      if (before != null && before.key != after?.key) {
        final name = before.key as String;
        scoped.remove(name);
        if (defaults.containsKey(name)) {
          if (_patterns) scoped[name] = false;
          if (_supportsNullMask && before.value == defaults[name]) {
            scoped[name] = null;
          }
        }
      }
      if (after != null) {
        final name = after.key as String;
        if (defaults.containsKey(name) && defaults[name] == after.value) {
          scoped.remove(name);
        } else {
          scoped[name] = after.value;
        }
      }
      value = scoped;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.write(value);
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Future<void> _edit([_Entry? before]) async {
    final source = widget.value;
    final occupied = _visibleProperties.map((entry) => entry.key).toSet();
    final after = await showDialog<_Entry>(
      context: context,
      builder: (context) => _CollectionEntryForm(
        before: before,
        index: _items.length,
        isList: _isList,
        patterns: _patterns,
        supportsWhen: _supportsWhen,
        occupied: occupied,
        schemaFor: _entrySchema,
      ),
    );
    if (!mounted || after == null || !_editable) return;
    if (!identical(widget.value, source) &&
        jsonEncode(widget.value) != jsonEncode(source)) {
      setState(() => _error = '设置已变化，请重新编辑此项。');
      return;
    }
    await _change(before: before, after: after);
  }

  @override
  Widget build(BuildContext context) {
    final entries = _isList
        ? [
            for (final (index, value) in _items.indexed)
              (key: index, value: value),
          ]
        : [
            for (final MapEntry(key: key, value: value) in _visibleProperties)
              (key: key, value: value),
          ];
    final validation = widget.value == null
        ? null
        : settingsValueError(
            _isList ? 'array' : 'object', widget.schema, widget.value);
    final message = widget.readOnlyReason ?? _error ?? validation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: entries.isEmpty
              ? const Align(alignment: Alignment.centerLeft, child: Text('无项目'))
              : ListView.builder(
                  primary: false,
                  itemCount: entries.length,
                  itemExtent: 40,
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    final label = _isList
                        ? jsonEncode(entry.value)
                        : _patterns && entry.value == true
                            ? entry.key.toString()
                            : '${entry.key} · ${jsonEncode(entry.value)}';
                    return Row(
                      children: [
                        Expanded(
                          child: Tooltip(
                            message: label,
                            child: Text(label,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                        IconButton(
                          key: ValueKey(
                              'settings-edit-${widget.setting}-${entry.key}'),
                          tooltip: '修改项',
                          onPressed: _editable ? () => _edit(entry) : null,
                          icon: const Icon(Icons.edit_outlined, size: 16),
                        ),
                        IconButton(
                          key: ValueKey(
                              'settings-remove-${widget.setting}-${entry.key}'),
                          tooltip: '删除项',
                          onPressed: _editable &&
                                  (_isList ||
                                      _patterns ||
                                      _supportsNullMask ||
                                      !_object(widget.defaults)
                                          .containsKey(entry.key) ||
                                      _object(widget.value)
                                          .containsKey(entry.key))
                              ? () => _change(before: entry, after: null)
                              : null,
                          icon:
                              const Icon(Icons.remove_circle_outline, size: 16),
                        ),
                      ],
                    );
                  },
                ),
        ),
        if (message != null)
          Tooltip(
            message: message,
            child: Text(
              message,
              key: ValueKey('settings-collection-error-${widget.setting}'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        TextButton.icon(
          key: ValueKey('settings-add-${widget.setting}'),
          onPressed: _editable ? _edit : null,
          icon: const Icon(Icons.add, size: 16),
          label: const Text('添加项'),
        ),
      ],
    );
  }
}

class _CollectionEntryForm extends StatefulWidget {
  const _CollectionEntryForm({
    required this.before,
    required this.index,
    required this.isList,
    required this.patterns,
    required this.supportsWhen,
    required this.occupied,
    required this.schemaFor,
  });

  final _Entry? before;
  final int index;
  final bool isList;
  final bool patterns;
  final bool supportsWhen;
  final Set<String> occupied;
  final _Schema Function(String name) schemaFor;

  @override
  State<_CollectionEntryForm> createState() => _CollectionEntryFormState();
}

class _CollectionEntryFormState extends State<_CollectionEntryForm> {
  late final _name = TextEditingController(
      text: widget.isList ? '' : widget.before?.key as String?);
  late final _value = TextEditingController(
      text: switch (widget.before?.value) {
    final Map<String, Object?> value when widget.patterns =>
      value['when'] is String ? value['when'] as String : '',
    final String value => value,
    final num value => value.toString(),
    _ => '',
  });
  late Object? _choice = widget.before?.value;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text;
    if (!widget.isList &&
        (name.trim().isEmpty ||
            name != widget.before?.key && widget.occupied.contains(name))) {
      setState(() => _error = '请输入非空且未使用的属性名。');
      return;
    }
    final schema = widget.schemaFor(name);
    final kind = _entryKind(schema);
    final Object? value;
    if (widget.patterns) {
      value = widget.supportsWhen && _value.text.isNotEmpty
          ? {'when': _value.text}
          : true;
    } else if (kind == null) {
      setState(() => _error = '此属性没有可编辑的注册类型。');
      return;
    } else {
      value = switch (kind) {
        SettingsScalarKind.text => _value.text,
        SettingsScalarKind.number => num.tryParse(_value.text.trim()),
        SettingsScalarKind.checkbox => _choice == true,
        SettingsScalarKind.dropdown => _choice,
      };
    }
    if (kind == SettingsScalarKind.number &&
        (value is! num || !value.isFinite)) {
      setState(() => _error = '请输入有效数值。');
      return;
    }
    if (!widget.patterns) {
      final error = settingsValueError(schema['type'], schema, value);
      if (error != null) {
        setState(() => _error = error);
        return;
      }
    }
    Navigator.pop<_Entry>(
        context, (key: widget.isList ? widget.index : name, value: value));
  }

  @override
  Widget build(BuildContext context) {
    final schema = widget.schemaFor(_name.text);
    final kind = _entryKind(schema);
    final choices = kind == SettingsScalarKind.dropdown
        ? schema['enum'] as List<Object?>
        : const <Object?>[];
    final selected = choices.indexOf(_choice);
    return AlertDialog(
      title: Text(widget.before == null ? '添加项' : '修改项'),
      scrollable: true,
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.isList)
              TextField(
                key: const ValueKey('settings-entry-name'),
                controller: _name,
                autofocus: true,
                decoration:
                    InputDecoration(labelText: widget.patterns ? '模式' : '属性名'),
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _submit(),
              ),
            if (widget.patterns
                ? widget.supportsWhen
                : kind == SettingsScalarKind.text ||
                    kind == SettingsScalarKind.number)
              TextField(
                key: const ValueKey('settings-entry-value'),
                controller: _value,
                autofocus: widget.isList,
                decoration: InputDecoration(
                    labelText: widget.patterns ? '同级文件条件（可选）' : '值'),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _submit(),
              ),
            if (!widget.patterns && kind == SettingsScalarKind.checkbox)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('值'),
                value: _choice == true,
                onChanged: (value) => setState(() {
                  _choice = value;
                  _error = null;
                }),
              ),
            if (!widget.patterns && kind == SettingsScalarKind.dropdown)
              DropdownButton<int>(
                key: const ValueKey('settings-entry-choice'),
                isExpanded: true,
                hint: const Text('值'),
                value: selected < 0 ? null : selected,
                items: [
                  for (final (index, choice) in choices.indexed)
                    DropdownMenuItem(
                        value: index, child: Text(jsonEncode(choice))),
                ],
                onChanged: (index) => setState(() {
                  _choice = choices[index!];
                  _error = null;
                }),
              ),
            if (_error case final error?)
              Text(error,
                  key: const ValueKey('settings-entry-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          key: const ValueKey('settings-entry-apply'),
          onPressed: _submit,
          child: const Text('确定'),
        ),
      ],
    );
  }
}
