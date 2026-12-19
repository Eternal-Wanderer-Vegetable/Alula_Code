import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/editor_clipboard.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _detect = 'editor.detectLanguage';
const _changeMode = 'workbench.action.editor.changeLanguageMode';
const _warning = '无法检测当前编辑器的语言';
final _modeItem = find.byKey(const ValueKey('status-language'));
final _hintItem = find.byKey(const ValueKey('status-detected-language'));
final _quickInput = find.byKey(const ValueKey('quick-input'));
const _rust = 'use std::collections::HashMap;\nfn main() {\n'
    '    let mut map = HashMap::<String, usize>::new();\n'
    '    map.insert(String::from("answer"), 42);\n'
    '    println!("{:?}", map);\n}\n';
final _python = 'from pathlib import Path\n\ndef walk(root: Path):\n'
        '    for child in root.iterdir():\n'
        '        if child.is_file():\n'
        '            yield child.read_text()\n' *
    4;

class _ModelBundle extends CachingAssetBundle {
  bool missing = false;
  int modelLoads = 0;

  @override
  Future<ByteData> load(String key) {
    if (key == 'assets/language_detection/group1-shard1of1.bin') {
      modelLoads++;
      if (missing) throw FlutterError('Fixture weights are missing');
    }
    return rootBundle.load(key);
  }
}

class _Harness {
  _Harness(this.tester) {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(home));
    });
  }

  final WidgetTester tester;
  final home = Directory.systemTemp.createTempSync('alula-lng04-ui');
  final bundle = _ModelBundle();
  late CommandService commands;

  File file(String path) {
    final result = File(p.joinAll([home.path, ...path.split('/')]));
    result.parent.createSync(recursive: true);
    return result;
  }

  Future<void> mount({String? workspace}) async {
    await tester.pumpWidget(DefaultAssetBundle(
      bundle: bundle,
      child: MaterialApp(
          home: WorkbenchPage(
        autoFolder: workspace ?? file('work/root').parent.path,
        layoutStore: LayoutStore(path: file('layout.json').path),
        sessionStore: SessionStore(path: file('session.json').path),
        keybindingsStore: KeybindingsStore(path: file('keys.json').path),
        recentHistoryPath: file('recent.json').path,
        onCommandServiceReady: (service) => commands = service,
      )),
    ));
    await tester.pumpAndSettle();
  }

  Finder get _editors => find.byType(RustTextInputField);
  Finder get _input =>
      find.descendant(of: _editors.last, matching: find.byType(TextField));
  RustTextInputField get editor =>
      tester.widget<RustTextInputField>(_editors.last);
  AlulaDoc get doc => editor.inputWindow.document;
  String? get mode =>
      tester.widget<AlulaStatusBar>(find.byType(AlulaStatusBar)).languageLabel;

  Future<void> newUntitled() async {
    await commands.execute('workbench.action.files.newUntitledFile');
    await tester.pumpAndSettle();
  }

  Future<void> paste(String content) async {
    await tester.tap(_input);
    await tester.pumpAndSettle();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final previousFallback =
        EditorClipboard.forceFlutterClipboardFallbackForTesting;
    EditorClipboard.forceFlutterClipboardFallbackForTesting = true;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return call.method == 'Clipboard.getData' ? {'text': content} : null;
    });
    try {
      expect(await commands.execute('editor.action.selectAll'),
          CommandExecutionStatus.executed);
      expect(await commands.execute('editor.action.clipboardPasteAction'),
          CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    } finally {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      EditorClipboard.forceFlutterClipboardFallbackForTesting =
          previousFallback;
    }
  }

  Future<void> background([Duration wait = const Duration(seconds: 1)]) async {
    await tester.pump(wait);
    for (var index = 0; index < 18; index++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> detectWithKeys() async {
    editor.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await background(Duration.zero);
  }

  Future<void> open(String path) async {
    final operation = commands.execute('workbench.action.files.openFile');
    await tester.pumpAndSettle();
    final dialogInput = find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(TextField));
    await tester.enterText(dialogInput, file(path).path);
    await tester.tap(find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
    expect(await operation, CommandExecutionStatus.executed);
  }
}

void main() {
  testWidgets(
      'untitled hints can be ignored or accepted by keyboard without editing',
      (tester) async {
    final h = _Harness(tester);
    h.file('work/.vscode/settings.json').writeAsStringSync(jsonEncode({
          'workbench.editor.languageDetection': false,
        }));
    await h.mount();
    await h.newUntitled();
    await tester.tap(_modeItem);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('qi-自动识别语言')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await h.paste(_rust);
    final doc = h.doc;
    final version = doc.version;
    await h.background();
    expect(h.mode, 'Plain Text');
    expect(_hintItem, findsOneWidget);
    expect(find.byMaterialTooltip(RegExp('接受检测到的语言.*Rust')), findsOneWidget);

    final language = tester.widget<InkWell>(_modeItem).focusNode!;
    language.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(
        tester.widget<InkWell>(_hintItem).focusNode!.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(h.mode, 'Rust');
    expect(_hintItem, findsNothing);
    expect(h.editor.focusNode!.hasPrimaryFocus, isTrue);
    expect(doc.version, version);
    expect(doc.isDirty, isTrue);
    expect(doc.resync().content, _rust);

    await h.paste(_python);
    await h.background();
    expect(h.mode, 'Rust');
    expect(_hintItem, findsOneWidget);
    await h.detectWithKeys();
    expect(h.mode, 'Python');
    expect(doc.isDirty, isTrue);
    expect(doc.resync().content, _python);

    expect(await h.commands.execute(_changeMode, arguments: 'plaintext'),
        CommandExecutionStatus.executed);
    await h.background();
    expect(h.mode, 'Plain Text');
    expect(_hintItem, findsOneWidget);
    expect(doc.resync().content, _python);

    expect(await h.commands.execute(_changeMode, arguments: 'jsonc'),
        CommandExecutionStatus.executed);
    const json = '{\n'
        '  "version": "1.0.0",\n'
        '  "description": "sample deployment",\n'
        '  "private": true,\n'
        '  "scripts": { "start": "node index.js" }\n}';
    final beforeJson = h.bundle.modelLoads;
    await h.paste(json);
    await h.background();
    expect(h.bundle.modelLoads, greaterThan(beforeJson));
    expect(h.mode, 'JSON with Comments');
    expect(_hintItem, findsNothing);
    expect(doc.isDirty, isTrue);
    expect(doc.resync().content, json);
  });

  testWidgets(
      'disabled background and unavailable model preserve the menu focus and text',
      (tester) async {
    final h = _Harness(tester);
    h.bundle.missing = true;
    h.file('work/.vscode/settings.json').writeAsStringSync(jsonEncode({
          'workbench.editor.languageDetection': false,
          'workbench.editor.languageDetectionHints': {'untitledEditors': false},
          'workbench.editor.preferHistoryBasedLanguageDetection': true,
        }));
    await h.mount();
    await h.newUntitled();
    await h.paste(_rust);
    final doc = h.doc;
    final version = doc.version;
    await h.background();
    expect(h.bundle.modelLoads, 0);
    expect(_hintItem, findsNothing);
    expect(h.mode, 'Plain Text');

    await tester.tap(_modeItem);
    await tester.pumpAndSettle();
    final pickerField =
        find.descendant(of: _quickInput, matching: find.byType(TextField));
    await tester.enterText(pickerField, '自动识别语言');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await h.background(Duration.zero);
    expect(_quickInput, findsNothing);
    expect(find.text(_warning), findsOneWidget);
    expect(h.bundle.modelLoads, 1);
    expect(h.mode, 'Plain Text');
    expect(h.editor.focusNode!.hasPrimaryFocus, isTrue);
    expect(doc.version, version);
    expect(doc.isDirty, isTrue);
    expect(doc.resync().content, _rust);
  });

  testWidgets(
      'content command defers to workspace associations across folder preferences',
      (tester) async {
    final h = _Harness(tester);
    final workspace = h.file('roots.code-workspace')
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': 'left'},
          {'path': 'right'}
        ],
        'settings': {
          'files.associations': {'**/right/explicit': 'markdown'},
          'workbench.editor.historyBasedLanguageDetection': false,
        },
      }));
    for (final root in ['left', 'right']) {
      h.file('$root/.vscode/settings.json').writeAsStringSync(jsonEncode({
            '[plaintext]': {
              'workbench.editor.languageDetection': root == 'left'
            },
          }));
      h.file('$root/sample').writeAsStringSync(_rust);
    }
    h.file('right/explicit').writeAsStringSync(_rust);
    await h.mount(workspace: workspace.path);
    expect(h.commands.byId(_detect), isNotNull);
    await h.open('left/sample');
    await h.background();
    expect(h.mode, 'Rust');

    await h.open('right/sample');
    await h.background();
    expect(h.mode, 'Plain Text');
    await h.detectWithKeys();
    expect(h.mode, 'Rust');
    expect(h.doc.isDirty, isFalse);

    await h.open('right/explicit');
    await h.background();
    expect(h.mode, 'Markdown');
    final before = h.bundle.modelLoads;
    await h.detectWithKeys();
    expect(h.mode, 'Markdown');
    expect(h.bundle.modelLoads, before);
    expect(h.doc.isDirty, isFalse);
  });
}
