import 'dart:convert';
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

  testWidgets(
      'Code actions preserve context, preview edits and execute commands once',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-08-action');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    const sourceText = 'fn test() { /* 😀 */ bad(); }\nfn delayed() {}\n';
    final source = File(p.join(workspace.path, 'source.rs'))
      ..writeAsStringSync(sourceText);
    final trace = File(p.join(scratch.path, 'action.log'));
    final release = File(p.join(scratch.path, 'action.action-release'));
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
        languageServerCommand: [server.path, trace.path, '0', 'code-actions'],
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
    final cancel =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-close'));
    final lightBulb =
        find.byKey(const ValueKey('editor-code-action-lightbulb'));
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
      for (var i = 0; i < 190 && !condition(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(condition(), isTrue, reason: events().join('\n'));
    }

    Future<void> caret(int position) async {
      editable().focusNode.requestFocus();
      editable().controller.selection =
          TextSelection.collapsed(offset: position);
      await tester.pumpAndSettle();
    }

    Future<void> shortcut(LogicalKeyboardKey key, {bool shift = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    Future<void> choose(String title) async {
      await until(() => find.text(title).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.tap(find.text(title).last);
      await tester.pumpAndSettle();
    }

    List<String> requests(String method) =>
        events().where((line) => line.startsWith('$method ')).toList();
    List<String> commands(String name) => requests('workspace/executeCommand')
        .where((line) => line.contains(name))
        .toList();
    final position = sourceText.indexOf('bad') + 1;
    await until(() =>
        active.evaluate().isNotEmpty &&
        events().contains('textDocument/didOpen'));
    await caret(position);
    await until(() => lightBulb.evaluate().isNotEmpty);
    await tester.tap(lightBulb);
    await until(() => find.text('首选修复').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('首选'), findsOneWidget);
    expect(find.text('需要先导入类型'), findsOneWidget);
    await tester.tap(find.text('无法安全修复'), warnIfMissed: false);
    await tester.pump();
    expect(quick, findsOneWidget);
    expect(requests('codeAction/resolve'), isEmpty);

    final wire = requests('textDocument/codeAction').single;
    final params = jsonDecode(wire.split('textDocument/codeAction ').last)
        as Map<String, Object?>;
    final range = params['range'] as Map<String, Object?>;
    final start = range['start'] as Map<String, Object?>;
    expect(start['character'], 'fn test() { /* 😀 */ '.length + 3);
    final context = params['context'] as Map<String, Object?>;
    final diagnostic =
        (context['diagnostics'] as List).single as Map<String, Object?>;
    expect(diagnostic['code'], 'FX01');
    expect(diagnostic['data'], {'opaque': 'diagnostic-ticket'});

    await choose('首选修复');
    await until(() => dialog.evaluate().isNotEmpty);
    expect(commands('afterCodeAction'), isEmpty);
    await tester.tap(cancel);
    await until(
        () => dialog.evaluate().isEmpty && editable().focusNode.hasFocus);
    expect(buffer(), sourceText);
    expect(commands('afterCodeAction'), isEmpty);

    await shortcut(LogicalKeyboardKey.period);
    await choose('解析失败的修复');
    await until(() => find.textContaining('无法解析修复').evaluate().isNotEmpty);
    expect(dialog, findsNothing);
    expect(buffer(), sourceText);
    expect(requests('workspace/executeCommand'), isEmpty);

    await caret(position);
    await shortcut(LogicalKeyboardKey.period);
    await choose('首选修复');
    await until(() => dialog.evaluate().isNotEmpty);
    await tester.tap(apply);
    await until(() => commands('afterCodeAction').length == 1);
    expect(commands('afterCodeAction').single, contains('good();'));
    expect(buffer(), contains('good();'));
    expect(source.readAsStringSync(), sourceText);

    await caret(position);
    await shortcut(LogicalKeyboardKey.keyR, shift: true);
    await until(() => find.text('提取调用').evaluate().isNotEmpty);
    expect(find.text('首选修复'), findsNothing);
    expect(requests('textDocument/codeAction').last,
        contains('"only":["refactor"]'));
    await choose('提取调用');
    await until(() => dialog.evaluate().isNotEmpty);
    await tester.tap(apply);
    await until(() => find.textContaining('后续命令失败').evaluate().isNotEmpty);
    expect(find.textContaining('服务拒绝后续命令'), findsOneWidget);
    expect(buffer(), contains('best();'));
    expect(commands('failingAction').single, contains('best();'));

    await caret(position);
    await shortcut(LogicalKeyboardKey.keyP, shift: true);
    await until(() => field.evaluate().isNotEmpty);
    await tester.enterText(field.last, '源代码操作');
    await choose('编辑器: 源代码操作');
    await choose('整理本文件');
    await until(() => commands('sourceAction').length == 1);
    expect(requests('textDocument/codeAction').last,
        contains('"only":["source"]'));
    expect(buffer(), contains('best();'));
    expect(dialog, findsNothing);

    await caret(sourceText.indexOf('delayed') + 2);
    final before = requests('textDocument/codeAction').length;
    final cancels = events().where((line) => line == r'$/cancelRequest').length;
    await shortcut(LogicalKeyboardKey.period);
    await until(() => requests('textDocument/codeAction').length > before);
    final dirty = '${buffer()}// user draft\n';
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: dirty,
      selection: const TextSelection.collapsed(offset: 0),
    ));
    await tester.pumpAndSettle();
    await until(() =>
        events().where((line) => line == r'$/cancelRequest').length > cancels);
    release.createSync();
    await until(() => events().contains('late code actions'));
    expect(quick, findsNothing);
    expect(buffer(), dirty);
    expect(source.readAsStringSync(), sourceText);
    expect(requests('workspace/executeCommand'), hasLength(3));
  });
}
