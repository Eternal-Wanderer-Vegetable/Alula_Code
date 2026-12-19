import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'jsonc.dart';
import 'keybindings.dart';
import 'settings_jsonc_tree.dart';

class KeybindingRecording {
  final _strokes = <RecordedKeybindingStroke>[];
  Object? _layout;

  bool get isEmpty => _strokes.isEmpty;
  String get display => _strokes.map((stroke) => stroke.display).join(' ');
  String get settings => _strokes.map((stroke) => stroke.settings).join(' ');
  String get physical =>
      _strokes.map((stroke) => stroke.physical ?? '—').join(' → ');

  bool record(KeybindingSet keys, KeyEvent event) {
    final stroke = keys.recordStroke(event);
    if (stroke == null) return false;
    if (_strokes.length == 2 || !identical(_layout, keys.keyboardLayout)) {
      _strokes.clear();
    }
    _layout = keys.keyboardLayout;
    _strokes.add(stroke);
    return true;
  }

  void clear() => _strokes.clear();
}

Future<String?> recordKeybindingDefinition(
  BuildContext context, {
  required String command,
  required KeybindingSet Function() keybindings,
  required int Function(String display) sameKeyCount,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _DefineKeybindingDialog(
        command: command,
        keybindings: keybindings,
        sameKeyCount: sameKeyCount,
      ),
    );

class _DefineKeybindingDialog extends StatefulWidget {
  const _DefineKeybindingDialog({
    required this.command,
    required this.keybindings,
    required this.sameKeyCount,
  });

  final String command;
  final KeybindingSet Function() keybindings;
  final int Function(String display) sameKeyCount;

  @override
  State<_DefineKeybindingDialog> createState() =>
      _DefineKeybindingDialogState();
}

class _DefineKeybindingDialogState extends State<_DefineKeybindingDialog> {
  final _recording = KeybindingRecording();

  void _confirm() {
    if (!_recording.isEmpty) Navigator.of(context).pop(_recording.settings);
  }

  KeyEventResult _capture(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final keyboard = HardwareKeyboard.instance;
    final plain = !keyboard.isControlPressed &&
        !keyboard.isMetaPressed &&
        !keyboard.isShiftPressed &&
        !keyboard.isAltPressed;
    if (plain && event.logicalKey == LogicalKeyboardKey.escape) {
      if (_recording.isEmpty) {
        Navigator.of(context).pop();
      } else {
        setState(_recording.clear);
      }
    } else if (plain && event.logicalKey == LogicalKeyboardKey.enter) {
      _confirm();
    } else if (_recording.record(widget.keybindings(), event)) {
      setState(() {});
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
        key: const ValueKey('define-keybinding-capture'),
        autofocus: true,
        onKeyEvent: _capture,
        child: AlertDialog(
          title: Text(widget.command),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('按下快捷键，然后按 Enter 保存。'),
                if (!_recording.isEmpty) ...[
                  const SizedBox(height: 12),
                  RecordedKeybindingPreview(recording: _recording),
                  if (widget.sameKeyCount(_recording.display) case final count
                      when count > 0)
                    Text('已有 $count 条规则使用此键位',
                        key: const ValueKey('recorded-keybinding-conflicts')),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: _recording.isEmpty ? null : _confirm,
              child: const Text('保存键位'),
            ),
          ],
        ),
      );
}

class RecordedKeybindingPreview extends StatelessWidget {
  const RecordedKeybindingPreview({super.key, required this.recording});

  final KeybindingRecording recording;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Text(
          '${recording.display}\n物理键 ${recording.physical}\nJSON ${recording.settings}',
          key: const ValueKey('recorded-keybinding-preview'),
        ),
      );
}

/// Appends only the recorded rule. Retains comments, BOM, and line endings
/// and rejects invalid input so the user can repair it in the JSON editor.
String? appendRecordedKeybinding(
    String text, String command, String key, String? when) {
  final rule = {'key': key, 'command': command, if (when != null) 'when': when};
  final newline = text.contains('\r\n') ? '\r\n' : '\n';
  if (text.trim().isEmpty) {
    final bom = text.startsWith('\uFEFF') ? '\uFEFF' : '';
    return '$bom[$newline  ${jsonEncode(rule)}$newline]$newline';
  }
  final rules = decodeJsonc(text);
  if (rules is! List) throw const FormatException('键位 JSON 必须是数组');
  if (rules.any((entry) =>
      entry is Map &&
      entry.length == rule.length &&
      rule.entries
          .every((property) => entry[property.key] == property.value))) {
    return null;
  }
  final array = SettingsJsonTree(text).root!;
  final close = array.end - 1;
  final last = array.items.lastOrNull;
  final hasTrailingComma =
      last != null && maskJsonc(text.substring(last.end, close)).contains(',');
  final closingLine = text.lastIndexOf('\n', close - 1) + 1;
  final closingIndent = text.substring(closingLine, close);
  final ownLine = closingIndent.trim().isEmpty;
  final insertAt = ownLine ? closingLine : close;
  final indent = ownLine ? closingIndent : '';
  var prefix = text.substring(0, insertAt);
  if (last != null && !hasTrailingComma) {
    prefix = prefix.replaceRange(last.end, last.end, ',');
  }
  final before = prefix.endsWith('\n') ? '' : newline;
  return '$prefix$before$indent  ${jsonEncode(rule)}'
      '${hasTrailingComma ? ',' : ''}$newline${text.substring(insertAt)}';
}
