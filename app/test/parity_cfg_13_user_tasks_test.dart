import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_task_templates.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';
import 'helpers/save_chord.dart';

const _command = 'workbench.action.tasks.openUserTasks';

void main() {
  test('parity-cfg-13: first-open task choices emit valid JSONC', () {
    expect(UserTaskTemplate.values.map((template) => template.label),
        ['MSBuild', 'maven', '.NET Core', 'Others']);
    for (final template in UserTaskTemplate.values) {
      final data = decodeJsonc(template.jsonc) as Map<String, Object?>;
      expect(template.jsonc, contains('// Tasks reference'));
      expect(data['version'], '2.0.0');
      expect(data['tasks'], template.tasks);
    }
  });

  testWidgets(
      'parity-cfg-13: user tasks cancel, create, edit and reopen across workspaces',
      (tester) async {
    mockNativeDragDrop();
    final temp = Directory.systemTemp.createTempSync('alula-user-tasks');
    final user = p.join(temp.path, 'profile');
    final userTasks = File(p.join(user, 'tasks.json'));
    File(p.join(user, 'settings.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync('{"workbench.localHistory.enabled":false}');
    final first = p.join(temp.path, 'local');
    final second = p.join(temp.path, 'other');
    File folderTasks(String folder, String body) =>
        File(p.join(folder, '.vscode', 'tasks.json'))
          ..createSync(recursive: true)
          ..writeAsStringSync(body);
    const resident = '{"version":"2.0.0","tasks":[{"label":"folder only"}]}';
    const secondContent =
        '{"version":"2.0.0","tasks":[{"label":"second only"}]}';
    final localTasks = folderTasks(first, resident);
    final otherTasks = folderTasks(second, secondContent);
    final workspace = File(p.join(temp.path, 'pair.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': 'local', 'name': 'First Root'},
          {'path': 'other', 'name': 'Second Root'},
        ],
        'tasks': {
          'version': '2.0.0',
          'tasks': [
            {'label': 'saved workspace only'},
          ],
        },
      }));
    final workspaceBytes = workspace.readAsBytesSync();
    late NotificationCenter notifications;
    late CommandService commands;
    var mountNumber = 0;
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> setReadOnly(bool readOnly) async {
      final result = await tester.runAsync(() => Platform.isWindows
          ? Process.run('attrib', [readOnly ? '+R' : '-R', userTasks.path])
          : Process.run('chmod', [readOnly ? 'a-w' : 'u+w', userTasks.path]));
      expect(result?.exitCode, 0, reason: result?.stderr.toString());
    }

    Future<void> unmount() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }

    var readOnly = false;
    addTearDown(() async {
      await unmount();
      if (readOnly) {
        final reset = Platform.isWindows
            ? Process.runSync('attrib', ['-R', userTasks.path])
            : Process.runSync('chmod', ['u+w', userTasks.path]);
        expect(reset.exitCode, 0);
      }
      for (var attempt = 0; ; attempt++) {
        try {
          if (await temp.exists()) await temp.delete(recursive: true);
          break;
        } on FileSystemException {
          if (!Platform.isWindows || attempt == 9) rethrow;
          await tester.pump(const Duration(milliseconds: 50));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
    });

    Future<void> mount([String? folder, String? profile]) async {
      final id = ++mountNumber;
      notifications = NotificationCenter();
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: folder,
          layoutStore: LayoutStore(path: p.join(temp.path, 'layout-$id.json')),
          sessionStore:
              SessionStore(path: p.join(temp.path, 'session-$id.json')),
          keybindingsStore: KeybindingsStore(
              path: p.join(profile ?? user, 'keybindings.json')),
          notifications: notifications,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await tester.pumpAndSettle();
    }

    final palette = find.byKey(const ValueKey('quick-input'));
    final input =
        find.descendant(of: palette, matching: find.byType(TextField));
    final editor = find.byKey(const ValueKey('rust-bounded-text-input'));
    RustTextInputField field() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first);
    String text() => field().inputWindow.document.resync().content;

    Future<void> waitFor(bool Function() ready) async {
      for (var i = 0; i < 75; i++) {
        await tester.pumpAndSettle();
        if (ready()) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      fail('User Tasks did not complete through the workbench.');
    }

    Future<void> runFromPalette() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      await tester.enterText(input, 'Open User Tasks');
      await tester.pumpAndSettle();
      expect(find.text('任务: 打开用户任务 (Open User Tasks)'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    await mount();
    await runFromPalette();
    await waitFor(() => find.text('选择任务模板').evaluate().isNotEmpty);
    expect(find.text('MSBuild'), findsOneWidget);
    expect(find.text('.NET Core'), findsOneWidget);
    expect(find.text('maven'), findsOneWidget);
    expect(userTasks.existsSync(), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(palette, findsNothing);
    expect(userTasks.existsSync(), isFalse);

    await tester.tap(find.text('文件(F)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('任务'));
    await waitFor(() => find.text('选择任务模板').evaluate().isNotEmpty);
    await tester.tap(find.byKey(const ValueKey('qi-Others')));
    await waitFor(() =>
        userTasks.existsSync() &&
        editor.evaluate().isNotEmpty &&
        text() == UserTaskTemplate.other.jsonc);
    final original = userTasks.readAsStringSync();
    expect(original, UserTaskTemplate.other.jsonc);
    expect(text(), original);

    const saved = '''{
  // user only 😀
  "version": "2.0.0",
  "tasks": [
    {"label": "personal", "type": "shell", "command": "echo personal",},
  ],
}
''';
    final firstId = field().inputWindow.document.id;
    await tester.enterText(editor, saved);
    await tester.pumpAndSettle();
    await runFromPalette();
    await waitFor(
        () => editor.evaluate().isNotEmpty && palette.evaluate().isEmpty);
    expect(field().inputWindow.document.id, firstId);
    expect(text(), saved);
    expect(userTasks.readAsStringSync(), original);
    await tester.showKeyboard(editor);
    await sendDefaultSaveChord(tester);
    await waitFor(() => userTasks.readAsStringSync() == saved);
    expect((decodeJsonc(userTasks.readAsStringSync()) as Map)['tasks'],
        hasLength(1));

    await unmount();
    await mount(first);
    unawaited(commands.execute(_command));
    await waitFor(() => editor.evaluate().isNotEmpty && text() == saved);
    expect(localTasks.readAsStringSync(), resident);

    await unmount();
    await mount(workspace.path);
    expect(find.text('First Root'), findsOneWidget);
    expect(find.text('Second Root'), findsOneWidget);
    await runFromPalette();
    await waitFor(() => editor.evaluate().isNotEmpty && text() == saved);
    expect(otherTasks.readAsStringSync(), secondContent);
    expect(workspace.readAsBytesSync(), workspaceBytes);

    await setReadOnly(true);
    readOnly = true;
    final attempted = saved.replaceFirst('echo personal', 'echo changed');
    await tester.enterText(editor, attempted);
    await tester.pumpAndSettle();
    await sendDefaultSaveChord(tester);
    await waitFor(() => notifications.items.any(
        (notice) => notice.source == '文件' && notice.message.contains('保存')));
    expect(userTasks.readAsStringSync(), saved);
    expect(text(), attempted);
    expect(localTasks.readAsStringSync(), resident);
    expect(otherTasks.readAsStringSync(), secondContent);
    expect(workspace.readAsBytesSync(), workspaceBytes);
    await setReadOnly(false);
    readOnly = false;

    await unmount();
    final concurrentProfile = p.join(temp.path, 'other-profile');
    await mount(null, concurrentProfile);
    await runFromPalette();
    await waitFor(() => find.text('选择任务模板').evaluate().isNotEmpty);
    final concurrentTasks = File(p.join(concurrentProfile, 'tasks.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(saved);
    await tester.tap(find.byKey(const ValueKey('qi-Others')));
    await waitFor(() => editor.evaluate().isNotEmpty && text() == saved);
    expect(concurrentTasks.readAsStringSync(), saved);
    expect(userTasks.readAsStringSync(), saved);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
