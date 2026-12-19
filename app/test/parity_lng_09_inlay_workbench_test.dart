import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  Finder hint(String text) => find.text(text, findRichText: true);

  testWidgets('inlays keep the original positions and accept undoable edits',
      (tester) async {
    const raw =
        '\uFEFFfn main() {\r\n    let value = 1; // 😀\r\n    let result = add(41);\r\n}\r\nfn add(a: i32) -> i32 { a }\r\n';
    final source = raw.substring(1).replaceAll('\r\n', '\n');
    final fixture = await _InlayFixture.mount(tester, raw);
    await fixture.until(() =>
        hint(': i32').evaluate().isNotEmpty &&
        hint('argument').evaluate().isNotEmpty);
    expect(fixture.text(), source);
    final anchor = source.indexOf('value') + 5;
    await fixture.input(source, caret: anchor);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(fixture.editable().controller.selection.extentOffset, anchor - 1);

    Map<String, Object?>? clipboard;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map).cast<String, Object?>();
      } else if (call.method == 'Clipboard.getData') {
        return clipboard;
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await fixture.input(source,
        selection: TextSelection(baseOffset: 0, extentOffset: source.length));
    await fixture.commands.execute('editor.action.clipboardCopyAction');
    expect(clipboard?['text'], source);
    await fixture.input(source, caret: anchor);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(hint(': i32')));
    await mouse.moveTo(tester.getCenter(hint(': i32')));
    await fixture.until(() =>
        fixture.requests('inlayHint/resolve').isNotEmpty &&
        hint('推断为 i32').evaluate().isNotEmpty);
    await mouse.removePointer();

    await tester.tap(hint(': i32'));
    await tester.pump(const Duration(milliseconds: 45));
    await tester.tap(hint(': i32'));
    await fixture.until(() => fixture.text().contains('let value: i32 = 1;'));
    expect(fixture.source.readAsBytesSync(), utf8.encode(raw));
    await fixture.commands.execute('editor.undo');
    await tester.pump();
    expect(fixture.text(), source);

    await fixture.until(() => hint('argument').evaluate().isNotEmpty);
    await tester.tap(hint('argument'));
    await tester.pumpAndSettle();
    expect(fixture.editable().controller.selection.textInside(source),
        isNot('add'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.tap(hint(':'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await fixture
        .until(() => fixture.requests('workspace/executeCommand').isNotEmpty);
    final command = fixture.requests('workspace/executeCommand').single;
    expect(command['command'], 'alula.fixture.inlayCommand');
    expect(command['arguments'], [41]);
    await tester.pump(const Duration(milliseconds: 100));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.tap(hint('argument'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await fixture.until(() =>
        fixture.editable().controller.selection.textInside(source) == 'add');
    expect(fixture.text(), source);
  });

  testWidgets('modifier visibility and wrapping follow the scaled editor',
      (tester) async {
    final source = 'fn main() {\n    /* ${'x' * 115} */ let value = 1;\n}\n';
    final fixture = await _InlayFixture.mount(tester, source, {
      'editor.inlayHints.enabled': 'offUnlessPressed',
      'editor.wordWrap': 'on',
      'editor.inlayHints.fontSize': 13,
    });
    tester.view.physicalSize = const Size(1900, 1350);
    tester.view.devicePixelRatio = 2;
    await tester.pumpAndSettle();
    await fixture
        .until(() => fixture.requests('textDocument/inlayHint').isNotEmpty);
    expect(hint(': i32'), findsNothing);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await fixture.until(() => hint(': i32').evaluate().isNotEmpty);
    final editable = tester
        .state<EditableTextState>(find.descendant(
          of: find.byType(RustTextInputField),
          matching: find.byType(EditableText),
        ))
        .renderEditable;
    final initial = editable
        .localToGlobal(
          editable
              .getLocalRectForCaret(TextPosition(offset: source.indexOf('/*')))
              .topLeft,
        )
        .dy;
    expect(tester.getTopLeft(hint(': i32')).dy, greaterThan(initial));
    expect(fixture.text(), source);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(hint(': i32'), findsNothing);
  });

  testWidgets('scroll discards a late viewport and closes pending requests',
      (tester) async {
    final source =
        '// hold initial hints\n${List.generate(1000, (line) => '// hint_row $line').join('\n')}';
    final fixture = await _InlayFixture.mount(tester, source);
    await fixture
        .until(() => fixture.requests('textDocument/inlayHint').isNotEmpty);
    fixture.editor().scrollController!.jumpTo(2100);
    await tester.pump();
    await fixture.until(() => fixture.requests('textDocument/inlayHint').any(
        (request) =>
            ((((request['range'] as Map)['start'] as Map)['line']) as int) >=
            24));
    fixture.release.writeAsStringSync('release');
    await fixture.until(() => fixture.events().contains('late inlay list'));
    expect(hint('Row 1'), findsNothing);
    expect(fixture.events(), contains(r'$/cancelRequest'));
    final beforeClose = fixture.requests('textDocument/inlayHint').length;
    final closingKey = fixture.editor().key!;
    unawaited(fixture.commands.execute('workbench.action.closeActiveEditor'));
    await fixture.until(() =>
        fixture.requests('textDocument/didClose').isNotEmpty &&
        find.byKey(closingKey).evaluate().isEmpty);
    await tester.pump(const Duration(milliseconds: 250));
    expect(fixture.requests('textDocument/inlayHint').length, beforeClose);
  });

  testWidgets('refresh replaces hints and unsafe edits stay inert',
      (tester) async {
    const source = 'fn main() { let value = 1; } // invalid\n';
    final fixture = await _InlayFixture.mount(tester, source);
    await fixture.until(() => hint(': i32').evaluate().isNotEmpty);
    await tester.tap(hint(': i32'));
    await tester.pump(const Duration(milliseconds: 45));
    await tester.tap(hint(': i32'));
    await fixture.until(() => fixture.requests('inlayHint/resolve').isNotEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    expect(fixture.text(), source);
    final replaced = '$source// refresh hints\n';
    await fixture.input(replaced);
    await fixture.until(() =>
        fixture.events().contains('inlayHint.refreshAck') &&
        hint(': number').evaluate().isNotEmpty);
    expect(hint(': i32'), findsNothing);
    expect(fixture.text(), replaced);
  });
}

class _InlayFixture {
  _InlayFixture(this.tester, this.workspace, this.source, this.trace,
      this.release, this.settingsFile);
  final WidgetTester tester;
  final Directory workspace;
  final File source;
  final File trace;
  final File release;
  final File settingsFile;
  late CommandService commands;

  static Future<_InlayFixture> mount(WidgetTester tester, String text,
      [Map<String, Object?> settings = const {}]) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-09-inlay');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final source = File(p.join(workspace.path, 'source.rs'))
      ..writeAsStringSync(text);
    final trace = File(p.join(scratch.path, 'inlay.log'));
    final release = File(p.join(scratch.path, 'inlay.inlay-release'));
    final settingsFile = File(p.join(profile.path, 'settings.json'))
      ..writeAsStringSync(jsonEncode(settings));
    final fixture =
        _InlayFixture(tester, workspace, source, trace, release, settingsFile);
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final server = File.fromUri(
      Directory.current.parent.uri.resolve('target/debug/$binary'),
    );
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 12,
            'docs': [
              {'id': 12, 'path': source.path}
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.windows),
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: true,
        languageServerCommand: [server.path, trace.path, '0', 'inlay-hints'],
        onCommandServiceReady: (commands) => fixture.commands = commands,
        workspaceTrustStore: trust,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));
    await fixture
        .until(() => fixture.requests('textDocument/didOpen').isNotEmpty);
    fixture.editable().focusNode.requestFocus();
    await tester.pumpAndSettle();
    return fixture;
  }

  RustTextInputField editor() => tester.widget(find.byType(RustTextInputField));
  EditableText editable() => tester.widget(find.descendant(
      of: find.byType(RustTextInputField),
      matching: find.byType(EditableText)));
  String text() => editor().inputWindow.document.resync().content;
  List<String> events() => trace.existsSync() ? trace.readAsLinesSync() : [];

  List<Map<String, Object?>> requests(String method) => [
        for (final line in events())
          if (line.startsWith('$method '))
            jsonDecode(line.substring(method.length + 1))
                as Map<String, Object?>,
      ];

  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 240 && !condition(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await tester.pump(const Duration(milliseconds: 12));
    }
    expect(condition(), isTrue,
        reason: events()
            .take(25)
            .map((line) => line.length > 180 ? line.substring(0, 180) : line)
            .join('\n'));
  }

  Future<void> input(String text,
      {int? caret, TextSelection? selection}) async {
    editable().focusNode.requestFocus();
    await tester.pump();
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection:
          selection ?? TextSelection.collapsed(offset: caret ?? text.length),
    ));
    await tester.pump();
  }
}
