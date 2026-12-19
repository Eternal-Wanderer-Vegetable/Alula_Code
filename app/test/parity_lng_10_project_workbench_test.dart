import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final hasRuntime = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();

  testWidgets(
      'project commands open the owning config and locate reload errors', (
    tester,
  ) async {
    final scratch =
        Directory.systemTemp.createTempSync('alula-lng-10-project-');
    final left = Directory(p.join(scratch.path, '左边😀'))..createSync();
    final project = Directory(p.join(left.path, 'package'))..createSync();
    final right = Directory(p.join(scratch.path, 'right'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final workspace = File(p.join(scratch.path, 'both.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': p.basename(left.path)},
          {'path': p.basename(right.path)},
        ],
        'settings': {'js/ts.implicitProjectConfig.checkJs': true},
      }));
    final leftScript = File(p.join(project.path, '入口.ts'))
      ..writeAsStringSync('export const value = 42;\n');
    final rightScript = File(p.join(right.path, 'loose.js'))
      ..writeAsStringSync('const loose = 1;\nloose.missing;\n');
    final config = File(p.join(project.path, 'tsconfig.json'))
      ..writeAsStringSync('{"include":["*.ts"]}');
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(scratch.path, trusted: true));
    final notifications = NotificationCenter();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'workspaceFile': workspace.path,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 12,
            'docs': [
              {'id': 12, 'path': leftScript.path},
              {'id': 13, 'path': rightScript.path},
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        notifications: notifications,
        onCommandServiceReady: (service) => commands = service,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));

    Future<void> until(bool Function() check, {String? reason}) async {
      for (var step = 0; step < 500; step++) {
        if (check()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(check(), isTrue, reason: reason);
    }

    Future<void> execute(String id) async {
      CommandExecutionStatus? result;
      final future = commands.execute(id).then((value) => result = value);
      await until(() => result != null, reason: id);
      expect(await future, CommandExecutionStatus.executed);
    }

    RustTextInputField editor() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first);
    AlulaDoc active() => editor().inputWindow.document;
    String activeText() => active().readRange(0, maxLenUtf16: 4096).text;
    WorkbenchNotification? noticeContaining(String text) => notifications.items
        .where((notice) => notice.message.contains(text))
        .firstOrNull;

    final native = AlulaCore.load();
    await until(
      () =>
          native.typescript.status(12)?['alive'] == true &&
          native.typescript.status(13)?['alive'] == true,
      reason: 'both native project processes start',
    );
    expect(native.typescript.status(12)?['pid'],
        isNot(native.typescript.status(13)?['pid']));
    await tester.tap(find.byKey(const ValueKey('editor-tab-label-editor-13')));
    await until(() => active().id == 13);
    final checkJs = native.typescript.request(
      13,
      'semanticDiagnosticsSync',
      version: active().version,
    );
    Map<String, Object?>? jsResult;
    await until(() {
      jsResult = native.typescript.poll(13, checkJs);
      return jsResult?['status'] != 'pending';
    }, reason: 'inferred JavaScript takes workspace checkJs');
    final response = jsResult?['response'] as Map;
    expect(
        (response['body'] as List).whereType<Map>().map((item) => item['code']),
        contains(2339));

    await tester.tap(find.byKey(const ValueKey('editor-tab-label-editor-12')));
    await until(() => active().id == 12);
    await execute('typescript.goToProjectConfig');
    await until(() => activeText() == '{"include":["*.ts"]}',
        reason: 'opens the nested project configuration');
    const broken =
        '// 😀\n{\n  "compilerOptions": { "madeUpOption": true }\n}\n';
    config.writeAsStringSync(broken);
    await until(() => activeText() == broken,
        reason: 'opens the latest on-disk text');
    await execute('typescript.reloadProjects');
    await until(() => noticeContaining('Unknown compiler option') != null,
        reason: 'TypeScript publishes its config error');
    final notice = noticeContaining('Unknown compiler option')!;
    expect(notice.message, contains('tsconfig.json:3'));
    expect(notice.actions.single.label, '转到配置错误');
    var opened = false;
    final action = notifications
        .runPrimaryAction(notice, notice.actions.single)
        .then((_) => opened = true);
    await until(() => opened);
    await action;
    final input = tester.widget<EditableText>(find.byType(EditableText).first);
    final absolute =
        editor().inputWindow.startUtf16 + input.controller.selection.baseOffset;
    expect(
        absolute,
        inInclusiveRange(
            broken.indexOf('"madeUpOption"'), broken.indexOf('madeUpOption')));
    final rightTrace = native.typescript.trace(13)['trace'] as List;
    expect(rightTrace.whereType<Map>().map((event) => event['command']),
        isNot(contains('reloadProjects')));

    await tester.tap(find.byKey(const ValueKey('editor-tab-label-editor-13')));
    await until(() => active().id == 13);
    await execute('javascript.goToProjectConfig');
    final inferred = noticeContaining('推断项目')!;
    expect(inferred.actions.single.label, '配置 jsconfig.json');
    opened = false;
    final template = notifications
        .runPrimaryAction(inferred, inferred.actions.single)
        .then((_) => opened = true);
    await until(() => opened && active().id != 13);
    await template;
    expect(activeText(), contains('compilerOptions'));
    expect(File(p.join(right.path, 'jsconfig.json')).existsSync(), isFalse);
  }, skip: !hasRuntime);
}
