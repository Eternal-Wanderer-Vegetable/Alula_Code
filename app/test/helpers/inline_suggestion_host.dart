import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/inline_suggestions.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'native_drag_drop.dart';

class InlineHost {
  InlineHost(this.tester);
  final WidgetTester tester;
  final scratch = Directory.systemTemp.createTempSync('alula-inline');
  late final File source;
  late final File settings;
  late CommandService commands;
  final input = find.byType(RustTextInputField);
  Finder get editable =>
      find.descendant(of: input, matching: find.byType(EditableText));
  EditableText get widget => tester.widget<EditableText>(editable);
  RustTextInputFieldState get field =>
      tester.state<RustTextInputFieldState>(input);
  RustTextInputField get view => tester.widget<RustTextInputField>(input);
  bool get visible => commands.context['inlineSuggestionVisible'] == true;
  String? get preview => (view.caretOverlay is InlineGhostText)
      ? (view.caretOverlay! as InlineGhostText).text
      : null;

  Future<void> open(String text,
      {InlineSuggestionProvider? provider,
      InlineEditProvider? editProvider,
      String mode = 'subwordSmart',
      ValueChanged<InlineAcceptance>? onAccepted,
      Map<String, Object?> config = const {},
      bool bom = false}) async {
    mockNativeDragDrop();
    final workspace = Directory(p.join(scratch.path, 'root'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    source = File(p.join(workspace.path, 'ghost.txt'))
      ..writeAsStringSync('${bom ? "\ufeff" : ""}$text');
    File(p.join(workspace.path, 'other.txt')).writeAsStringSync('other');
    settings = File(p.join(profile.path, 'settings.json'))
      ..writeAsStringSync(jsonEncode({
        'editor.quickSuggestions': false,
        'editor.tabSize': 4,
        'editor.detectIndentation': false,
        ...config
      }));
    final session = SessionStore(path: p.join(profile.path, 'session.json'));
    session.save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      scratch.deleteSync(recursive: true);
    });
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: workspace.path,
      useDesktopStartupEditor: true,
      inlineSuggestionProvider: provider,
      inlineEditProvider: editProvider,
      inlineSuggestMode: mode,
      onInlineSuggestionAccepted: onAccepted,
      layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
      sessionStore: session,
      keybindingsStore:
          KeybindingsStore(path: p.join(profile.path, 'keys.json')),
      recentHistoryPath: p.join(profile.path, 'recent.json'),
      onCommandServiceReady: (service) => commands = service,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ghost.txt').first);
    await tester.pumpAndSettle();
    await caret(widget.controller.text.length);
  }

  Future<void> caret(int offset) async {
    widget.focusNode.requestFocus();
    field.setSelection(TextSelection.collapsed(offset: offset));
    await tester.pumpAndSettle();
  }

  Future<void> trigger() async {
    await commands.execute('editor.action.inlineSuggest.trigger');
    await tester.pumpAndSettle();
  }

  Future<void> chord(LogicalKeyboardKey key,
      [LogicalKeyboardKey? modifier]) async {
    if (modifier != null) await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(key);
    if (modifier != null) await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
  }
}
