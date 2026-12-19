import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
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

  testWidgets('F2 previews semantic rename and undoes all affected files once',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-08-rename');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    const sourceText = '// 😀 note\n'
        'use crate::base as alias;\n'
        'fn caller() { /* 😀 */ alias(); }\n'
        'fn shadow() { let alias = || {}; alias(); }\n'
        '// alias()\n';
    const usage = 'fn second() { /* 😀 */ alias(); }\r\n';
    final source = File(p.join(workspace.path, 'source.rs'))
      ..writeAsStringSync(sourceText);
    final target = File(p.join(workspace.path, 'usage.rs'))
      ..writeAsStringSync('\uFEFF$usage');
    final targetBytes = target.readAsBytesSync();
    final trace = File(p.join(scratch.path, 'rename.log'));
    final release = File(p.join(scratch.path, 'rename.rename-release'));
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
              {'id': 12, 'path': source.path},
            ],
          }
        ],
      });

    tester.view.physicalSize = const Size(1500, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.windows),
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: true,
        languageServerCommand: [server.path, trace.path, '0', 'rename-list'],
        workspaceTrustStore: trust,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));

    final quick = find.byKey(const ValueKey('quick-input'));
    final field = find.descendant(of: quick, matching: find.byType(TextField));
    final dialog =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-dialog'));
    final apply =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-apply'));
    final active = find.byType(RustTextInputField);
    EditableText editable() => tester.widget(find.descendant(
          of: active,
          matching: find.byType(EditableText),
        ));
    String buffer() => tester
        .widget<RustTextInputField>(active)
        .inputWindow
        .document
        .resync()
        .content;
    List<String> events() => trace.existsSync() ? trace.readAsLinesSync() : [];
    Future<void> until(bool Function() condition) async {
      for (var i = 0; i < 180 && !condition(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 26));
      }
      expect(condition(), isTrue, reason: events().join('\n'));
    }

    Future<void> caret(int position) async {
      editable().focusNode.requestFocus();
      editable().controller.selection =
          TextSelection.collapsed(offset: position);
      await tester.pumpAndSettle();
    }

    Future<void> f2() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pump();
    }

    Future<void> showRename(int position) async {
      await caret(position);
      await f2();
      await until(() => field.evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      final name = tester.widget<TextField>(field).controller!;
      expect(name.text, 'alias');
      expect(
          name.selection, const TextSelection(baseOffset: 0, extentOffset: 5));
    }

    Future<void> accept(String name) async {
      await tester.enterText(field, name);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await until(() => quick.evaluate().isEmpty);
    }

    Future<void> undo() async {
      editable().focusNode.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await until(() =>
        active.evaluate().isNotEmpty &&
        events().contains('textDocument/didOpen'));
    await caret(sourceText.indexOf('note') + 1);
    await f2();
    await until(() => find.textContaining('注释不能改名').evaluate().isNotEmpty);
    expect(quick, findsNothing);
    expect(editable().focusNode.hasFocus, isTrue);

    final alias = sourceText.indexOf('alias();') + 1;
    final shadow = sourceText.indexOf('alias();', alias) + 1;
    await showRename(sourceText.indexOf('alias;') + 1); // Identifier fallback.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await until(
        () => quick.evaluate().isEmpty && editable().focusNode.hasFocus);

    await showRename(alias);
    await tester.enterText(field, 'needs space');
    await tester.pumpAndSettle();
    expect(find.text('请输入有效的非空符号名。'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(quick, findsOneWidget);
    expect(events().where((line) => line.startsWith('textDocument/rename ')),
        isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await until(
        () => quick.evaluate().isEmpty && editable().focusNode.hasFocus);
    expect(source.readAsStringSync(), sourceText);

    await showRename(alias);
    await accept('拒绝');
    await until(() => find.textContaining('目标名称冲突').evaluate().isNotEmpty);
    expect(dialog, findsNothing);

    await showRename(alias);
    await accept('空结果');
    await until(() => find.textContaining('未返回改名变更').evaluate().isNotEmpty);
    expect(dialog, findsNothing);
    expect(editable().focusNode.hasFocus, isTrue);

    await showRename(alias);
    await accept('坐标不明');
    await until(() => find
        .textContaining('cannot decode rename text ranges')
        .evaluate()
        .isNotEmpty);
    expect(dialog, findsNothing);

    await showRename(alias);
    final cancelCount =
        events().where((line) => line == r'$/cancelRequest').length;
    await accept('等待');
    await until(() => events().any((line) =>
        line.startsWith('textDocument/rename ') && line.contains('等待')));
    await until(() => editable().focusNode.hasFocus);
    const dirty = '$sourceText// user draft\n';
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: dirty,
      selection: TextSelection.collapsed(offset: 0),
    ));
    await tester.pumpAndSettle();
    await until(() =>
        events().where((line) => line == r'$/cancelRequest').length >
        cancelCount);
    release.createSync();
    await until(() => events().contains('rename delayed reply'));
    expect(dialog, findsNothing);
    expect(buffer(), dirty);

    await showRename(shadow);
    await accept('局部名');
    await until(() => dialog.evaluate().isNotEmpty);
    expect(find.text('已选择 2 / 2 项'), findsOneWidget);
    await tester.tap(apply);
    await until(() => dialog.evaluate().isEmpty);
    expect(buffer(), contains('let 局部名 = || {}; 局部名();'));
    expect(buffer(), contains('/* 😀 */ alias();'));
    await undo();
    expect(buffer(), dirty);

    await showRename(alias);
    await accept('新名字');
    await until(() => dialog.evaluate().isNotEmpty);
    expect(find.text('已选择 3 / 3 项'), findsOneWidget);
    final wire =
        events().lastWhere((line) => line.startsWith('textDocument/rename '));
    expect(
        wire, contains('"character":${'fn caller() { /* 😀 */ '.length + 3}'));
    await tester.tap(apply);
    await until(() => dialog.evaluate().isEmpty);
    expect(buffer(), contains('base as 新名字;'));
    expect(buffer(), contains('/* 😀 */ 新名字();'));
    expect(buffer(), contains('let alias = || {}; alias();'));
    expect(buffer(), endsWith('// user draft\n'));
    expect(editable().focusNode.hasFocus, isTrue);
    await tester.tap(find.text('usage.rs •'));
    await tester.pumpAndSettle();
    expect(buffer(), 'fn second() { /* 😀 */ 新名字(); }\n');
    await undo();
    expect(buffer(), usage.replaceAll('\r\n', '\n'));
    await tester.tap(find.text('source.rs •'));
    await tester.pumpAndSettle();
    expect(buffer(), dirty);
    expect(source.readAsStringSync(), sourceText);
    expect(target.readAsBytesSync(), targetBytes);
  });
}
