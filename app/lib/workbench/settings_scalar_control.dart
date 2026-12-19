import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'settings_json_schema.dart';

enum SettingsScalarKind {
  checkbox,
  text,
  number,
  dropdown;

  static SettingsScalarKind? fromSchema(
    Object? type,
    Map<String, Object?> schema,
  ) {
    if (schema['enum'] case final List<Object?> values
        when values.isNotEmpty &&
            values.every((value) =>
                value == null ||
                value is String ||
                value is bool ||
                value is num)) {
      return dropdown;
    }
    final types = type is List ? type.where((item) => item != 'null') : [type];
    return switch (types.singleOrNull) {
      'boolean' => checkbox,
      'integer' || 'number' => number,
      'string' => text,
      _ => null,
    };
  }
}

class SettingsScalarControl extends StatefulWidget {
  const SettingsScalarControl({
    super.key,
    required this.setting,
    required this.kind,
    required this.type,
    required this.schema,
    required this.value,
    required this.readOnlyReason,
    required this.write,
  });

  final String setting;
  final SettingsScalarKind kind;
  final Object? type;
  final Map<String, Object?> schema;
  final Object? value;
  final String? readOnlyReason;
  final Future<String?> Function(Object? value) write;

  @override
  State<SettingsScalarControl> createState() => _SettingsScalarControlState();
}

class _SettingsScalarControlState extends State<SettingsScalarControl> {
  static final _decimal =
      RegExp(r'^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$');

  final _focus = FocusNode();
  TextEditingController? _input;
  Timer? _saveTimer;
  bool _editing = false;
  String? _writeError;
  int _writeRevision = 0;
  String? _lastText;
  bool _composing = false;

  bool get _editable => widget.readOnlyReason == null;

  @override
  void initState() {
    super.initState();
    if (widget.kind == SettingsScalarKind.text ||
        widget.kind == SettingsScalarKind.number) {
      final text = _displayText(widget.value);
      _lastText = text;
      _input = TextEditingController(text: text)..addListener(_textChanged);
    }
  }

  @override
  void didUpdateWidget(covariant SettingsScalarControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editable) _saveTimer?.cancel();
    if (oldWidget.value == widget.value || _input == null) return;
    if (_editing && _focus.hasFocus) {
      final draft = _draft();
      if (draft.error == null && draft.value == widget.value) _editing = false;
      return;
    }
    _saveTimer?.cancel();
    _editing = false;
    _composing = false;
    _writeError = null;
    _lastText = _displayText(widget.value);
    _input!.text = _lastText!;
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _input?.dispose();
    _focus.dispose();
    super.dispose();
  }

  String _displayText(Object? value) => switch (value) {
        final String text => text,
        final num number => number.toString(),
        _ => '',
      };

  String? _validate(Object? value) =>
      settingsValueError(widget.type, widget.schema, value);

  ({Object? value, String? error}) _draft() {
    final text = _input!.text;
    if (widget.kind == SettingsScalarKind.text) {
      return (value: text, error: _validate(text));
    }
    final trimmed = text.trim();
    if (widget.type case final List types
        when trimmed.isEmpty && types.contains('null')) {
      return (value: null, error: _validate(null));
    }
    final value = _decimal.hasMatch(trimmed) ? num.tryParse(trimmed) : null;
    if (value == null || !value.isFinite) {
      return (value: null, error: '请输入有效数值。');
    }
    return (value: value, error: _validate(value));
  }

  void _textChanged() {
    final input = _input!.value;
    final composing =
        input.isComposingRangeValid && !input.composing.isCollapsed;
    if (input.text == _lastText && composing == _composing) return;
    _lastText = input.text;
    _composing = composing;
    _saveTimer?.cancel();
    _writeRevision++;
    setState(() {
      _editing = true;
      _writeError = null;
    });
    if (!_composing && _editable && _draft().error == null) {
      _saveTimer = Timer(const Duration(milliseconds: 500), _submitText);
    }
  }

  void _submitText() {
    _saveTimer?.cancel();
    if (!_editable || _composing) return;
    final draft = _draft();
    if (draft.error == null) {
      unawaited(_save(draft.value));
    }
  }

  Future<void> _save(Object? value) async {
    if (!_editable || value == widget.value) return;
    final revision = ++_writeRevision;
    final error = _validate(value) ?? await widget.write(value);
    if (!mounted || _writeRevision != revision) return;
    if (_writeError != error) setState(() => _writeError = error);
  }

  @override
  Widget build(BuildContext context) {
    final error = _writeError ??
        (_editing && !_composing ? _draft().error : _validate(widget.value));
    final message = widget.readOnlyReason ?? error;
    final colors = Theme.of(context).colorScheme;
    final controlKey = ValueKey('settings-control-${widget.setting}');
    final Widget control;
    switch (widget.kind) {
      case SettingsScalarKind.checkbox:
        control = Checkbox(
          key: controlKey,
          focusNode: _focus,
          value: widget.value == true,
          onChanged: _editable ? _save : null,
        );
      case SettingsScalarKind.dropdown:
        final values = widget.schema['enum']! as List<Object?>;
        final index = values.indexOf(widget.value);
        control = DropdownButton<int>(
          key: controlKey,
          focusNode: _focus,
          isExpanded: true,
          value: index < 0 ? null : index,
          hint: const Text('选择值'),
          items: [
            for (final (index, value) in values.indexed)
              DropdownMenuItem(
                value: index,
                child: Text(
                    value is String && value.isNotEmpty
                        ? value
                        : jsonEncode(value),
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: _editable
              ? (index) {
                  if (index != null) unawaited(_save(values[index]));
                }
              : null,
        );
      case SettingsScalarKind.text:
      case SettingsScalarKind.number:
        control = TextField(
          key: controlKey,
          controller: _input,
          focusNode: _focus,
          enabled: _editable,
          keyboardType: widget.kind == SettingsScalarKind.number
              ? const TextInputType.numberWithOptions(
                  decimal: true, signed: true)
              : TextInputType.text,
          textInputAction: TextInputAction.done,
          onEditingComplete: _submitText,
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            error: error == null ? null : const SizedBox.shrink(),
          ),
        );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(label: widget.setting, child: control),
        if (message != null)
          Tooltip(
            message: message,
            child: Semantics(
              liveRegion: error != null,
              child: Text(
                message,
                key: ValueKey('settings-validation-${widget.setting}'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1,
                  color: error == null ? colors.onSurfaceVariant : colors.error,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
