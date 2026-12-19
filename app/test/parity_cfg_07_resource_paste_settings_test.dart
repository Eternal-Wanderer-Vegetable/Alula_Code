import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/editor_clipboard.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;
import 'package:super_clipboard/super_clipboard.dart';

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';
import 'helpers/save_chord.dart';

void main() => resourcePasteSettingsTests();

void resourcePasteSettingsTests({bool native = false}) {
  if (!native) setUp(mockNativeDragDrop);

  testWidgets(
      'CFG-07 routes the same clipboard through resource paste settings',
      (tester) async {
    tester.view.physicalSize = const Size(1220, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = Directory.systemTemp.createTempSync('alula-cfg07-paste-');
    final savedOverride = EditorClipboard.readForPasteAsOverrideForTesting;
    final savedFallback =
        EditorClipboard.forceFlutterClipboardFallbackForTesting;
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() async {
      EditorClipboard.readForPasteAsOverrideForTesting = savedOverride;
      EditorClipboard.forceFlutterClipboardFallbackForTesting = savedFallback;
      if (!native) {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(home));
    });

    File file(String name) => File(p.join(home.path, name));
    void write(String name, String contents) {
      file(name)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(contents);
    }

    const original = '😀abcdef\nend\n';
    const plainText = 'PL';
    List<int> diskBytes(String value) =>
        [0xef, 0xbb, 0xbf, ...utf8.encode(value.replaceAll('\n', '\r\n'))];
    for (final name in [
      'left/main.rs',
      'right/other.rs',
      'right/script.py',
      'right/insert.txt'
    ]) {
      write(name, '\uFEFF${original.replaceAll('\n', '\r\n')}');
    }
    write('right/src/shared.txt', 'clipboard target');
    final clipboardUri = Uri.file(file('right/src/shared.txt').path,
        windows: Platform.isWindows);
    final absolutePath = clipboardUri.toFilePath(windows: Platform.isWindows);
    final payload = EditorPasteAsPayload(
      text: plainText,
      html: '<b>Markup</b>',
      uriList: clipboardUri.toString(),
    );
    if (native) {
      final item = DataWriterItem()
        ..add(Formats.plainText(plainText))
        ..add(Formats.htmlText(payload.html!))
        ..add(EditorClipboard.uriListFormat(payload.uriList!));
      await SystemClipboard.instance!.write([item]);
      final actual = await EditorClipboard.readForPasteAs();
      expect(actual?.text, plainText);
      expect(actual?.html, contains(payload.html!));
      expect(actual?.uriList?.trim(), payload.uriList);
    } else {
      EditorClipboard.forceFlutterClipboardFallbackForTesting = true;
      EditorClipboard.readForPasteAsOverrideForTesting = () async => payload;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        return call.method == 'Clipboard.getData' ? {'text': plainText} : null;
      });
    }

    const leftSettings = 'left/.vscode/settings.json';
    Map<String, Object?> leftConfig(String selector) => {
          '[rust]': {
            'editor.pasteAs.preferences': ['missing.kind', 'uri.path.relative'],
            'editor.pasteAs.showPasteSelector': selector,
            'editor.overtypeOnPaste': false,
          },
        };
    write(leftSettings, jsonEncode(leftConfig('afterPaste')));
    write(
      'right/.vscode/settings.json',
      jsonEncode({
        'editor.pasteAs.preferences': ['missing.kind', 'html'],
        'editor.pasteAs.showPasteSelector': 'never',
        '[python]': {
          'editor.pasteAs.enabled': false,
          'editor.overtypeOnPaste': true,
        },
        '[plaintext]': {
          'editor.pasteAs.enabled': false,
          'editor.overtypeOnPaste': false,
        },
      }),
    );
    write(
      'roots.code-workspace',
      jsonEncode({
        'folders': [
          {'path': 'left'},
          {'path': 'right'},
        ],
      }),
    );
    late CommandService commands;
    final session = SessionStore(path: file('session.json').path)
      ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: file('roots.code-workspace').path,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: file('layout.json').path),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: file('profile/keys.json').path),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();

    final editors = find.byType(RustTextInputField);
    final postPaste = find.byKey(const ValueKey('paste-as-widget'));
    Finder input(int view) => find.descendant(
          of: editors.at(view),
          matching: find.byType(TextField),
        );
    TextEditingController controller(int view) =>
        tester.widget<TextField>(input(view)).controller!;
    Future<void> open(String name) async {
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    Future<void> focus(int view, {int? offset}) async {
      await tester.tapAt(tester.getTopLeft(input(view)) + const Offset(24, 24));
      await tester.showKeyboard(input(view));
      if (offset != null) {
        controller(view).selection = TextSelection.collapsed(offset: offset);
      }
      await tester.pump();
    }

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    Future<void> paste(int view) async {
      await focus(view, offset: '😀'.length);
      await press(LogicalKeyboardKey.keyV);
    }

    Future<void> changeSelector(String setting, {required bool visible}) async {
      await tester.runAsync(() =>
          file(leftSettings).writeAsString(jsonEncode(leftConfig(setting))));
      for (var i = 0;
          i < 75 && postPaste.evaluate().isNotEmpty != visible;
          i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(postPaste, visible ? findsOneWidget : findsNothing);
    }

    String inserted(String text) => '😀${text}abcdef\nend\n';
    await open('main.rs');
    await paste(0);
    expect(controller(0).text, inserted('src/shared.txt'));
    expect(postPaste, findsOneWidget);
    await changeSelector('never', visible: false);
    await changeSelector('afterPaste', visible: true);
    await tester.tap(postPaste);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('qi-Insert Path')));
    await tester.pumpAndSettle();
    expect(controller(0).text, inserted(absolutePath));
    await focus(0);
    await press(LogicalKeyboardKey.keyZ);
    expect(controller(0).text, original);

    await open('other.rs');
    await paste(0);
    expect(controller(0).text, inserted(absolutePath));
    expect(postPaste, findsNothing);
    await press(LogicalKeyboardKey.keyZ);

    await open('script.py');
    await paste(0);
    expect(controller(0).text, inserted(plainText));
    expect(postPaste, findsNothing);
    await press(LogicalKeyboardKey.keyZ);
    expect(controller(0).text, original);
    expect(
      await commands.execute('editor.action.toggleOvertypeInsertMode'),
      CommandExecutionStatus.executed,
    );
    await tester.pumpAndSettle();
    await paste(0);
    expect(controller(0).text, '😀PLcdef\nend\n');
    await press(LogicalKeyboardKey.keyZ);
    expect(controller(0).text, original);

    await open('insert.txt');
    await paste(0);
    expect(controller(0).text, inserted(plainText));
    await press(LogicalKeyboardKey.keyZ);
    await open('other.rs');
    await paste(0);
    expect(controller(0).text, inserted(absolutePath));
    expect(postPaste, findsNothing);
    await press(LogicalKeyboardKey.keyZ);

    await open('main.rs');
    await tester.tap(find.byMaterialTooltip('拆分编辑器').first);
    await tester.pumpAndSettle();
    await open('main.rs');
    expect(editors, findsNWidgets(2));
    await paste(1);
    final saved = inserted('src/shared.txt');
    expect(controller(0).text, saved);
    expect(controller(1).text, saved);
    expect(controller(1).selection.extentOffset, '😀src/shared.txt'.length);

    await focus(1);
    await sendDefaultSaveChord(tester);
    await tester.pumpAndSettle();
    expect(file('left/main.rs').readAsBytesSync(), diskBytes(saved));
    expect(controller(0).text, saved);
    expect(controller(1).text, saved);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
