import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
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
  final workspaceSdk =
      Directory(p.join('native', 'tsserver-test-sdk', 'lib')).absolute;
  final staged = File(p.join(workspaceSdk.path, 'tsserver.js')).existsSync() &&
      File(p.join(
              'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'))
          .existsSync();

  testWidgets(
      'TypeScript SDK selection persists and failed SDKs release their process',
      (
    tester,
  ) async {
    final scratch = Directory.systemTemp.createTempSync('alula-tsversion-');
    final left = Directory(p.join(scratch.path, '项目😀'))..createSync();
    final right = Directory(p.join(scratch.path, 'second'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final defective = Directory(p.join(right.path, 'broken', 'lib'))
      ..createSync(recursive: true);
    File(p.join(p.dirname(defective.path), 'package.json'))
        .writeAsStringSync('{"version":"5.3.3"}');
    File(p.join(defective.path, 'tsserver.js'))
        .writeAsStringSync('process.exit(17);');
    for (final root in [left, right]) {
      File(p.join(root.path, 'main.ts'))
          .writeAsStringSync('export const value = 1;\n');
    }
    void configure(Directory root, String path, {bool prompt = false}) {
      Directory(p.join(root.path, '.vscode')).createSync(recursive: true);
      File(p.join(root.path, '.vscode', 'settings.json')).writeAsStringSync(
        jsonEncode({
          'js/ts.tsdk.path': path,
          'js/ts.tsdk.promptToUseWorkspaceVersion': prompt,
        }),
      );
    }

    configure(left, workspaceSdk.path);
    configure(right, './does-not-exist/lib');
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(left.path, trusted: true));
    final layoutStore = LayoutStore(path: p.join(profile.path, 'layout.json'));
    final native = AlulaCore.load();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late CommandService commands;
    late NotificationCenter notifications;
    Future<void> until(bool Function() check, {required String reason}) async {
      for (var step = 0; step < 580; step++) {
        if (check()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(check(), isTrue, reason: reason);
    }

    Future<void> mount(Directory root) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      notifications = NotificationCenter();
      final session = SessionStore(path: p.join(profile.path, 'session.json'))
        ..save({
          'v': 1,
          'workspace': root.path,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 12,
              'docs': [
                {'id': 12, 'path': p.join(root.path, 'main.ts')},
              ],
            },
          ],
        });
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          useDesktopStartupEditor: true,
          notifications: notifications,
          workspaceTrustStore: trust,
          layoutStore: layoutStore,
          sessionStore: session,
          keybindingsStore:
              KeybindingsStore(path: p.join(profile.path, 'keys.json')),
          recentHistoryPath: p.join(profile.path, 'recent.json'),
          onCommandServiceReady: (value) => commands = value,
        ),
      ));
    }

    Map<String, Object?>? status() => native.typescript.status(12);
    String? statusVersion() => tester
        .widget<AlulaStatusBar>(find.byType(AlulaStatusBar))
        .typeScriptVersion;
    Future<void> version(String expected) => until(
          () =>
              status()?['alive'] == true &&
              status()?['version'] == expected &&
              statusVersion() == expected,
          reason: 'native and status bar version $expected',
        );
    List<int> processes(Directory root) => native.runtime
        .processSnapshot()
        .where((row) => row.label == 'tsserver' && row.workspace == root.path)
        .map((row) => row.rootPid)
        .toSet()
        .toList();
    Finder getWorkspaceChoice() => find.text('使用工作区版本');
    Future<void> escapePicker() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await until(() => getWorkspaceChoice().evaluate().isEmpty,
          reason: 'picker closes');
    }

    await mount(left);
    await version('6.0.3');
    final originalPid = status()!['pid'];
    expect(
      notifications.items
          .any((notice) => notice.message.contains('配置了专用 TypeScript SDK')),
      isFalse,
    );
    configure(left, workspaceSdk.path, prompt: true);
    await until(
      () => notifications.items
          .any((notice) => notice.message.contains('配置了专用 TypeScript SDK')),
      reason: 'configured workspace SDK prompt',
    );
    final offer = notifications.items.singleWhere(
        (notice) => notice.message.contains('配置了专用 TypeScript SDK'));
    await notifications.runPrimaryAction(
        offer, offer.actions.singleWhere((action) => action.label == '取消'));
    expect(status()!['pid'], originalPid);
    await tester.tap(find.byKey(const ValueKey('status-typescript-version')));
    await until(() => getWorkspaceChoice().evaluate().isNotEmpty,
        reason: 'status bar opens SDK picker');
    await escapePicker();
    expect(status()!['pid'], originalPid);

    await tester.tap(find.byKey(const ValueKey('status-typescript-version')));
    await until(() => getWorkspaceChoice().evaluate().isNotEmpty,
        reason: 'SDK picker opens again');
    await tester.tap(getWorkspaceChoice().first);
    await version('5.3.3');
    expect(status()!['serverPath'], p.join(workspaceSdk.path, 'tsserver.js'));
    expect(status()!['pid'], isNot(originalPid));
    expect(processes(left), [status()!['pid']]);
    CommandExecutionStatus? reloadStatus;
    final reload = commands
        .execute('typescript.reloadProjects')
        .then((result) => reloadStatus = result);
    await until(() => reloadStatus != null,
        reason: 'the historical SDK reloads its projects');
    expect(await reload, CommandExecutionStatus.executed);
    final trace = native.typescript.trace(12)['trace'] as List;
    expect(trace.whereType<Map>().map((item) => item['command']),
        contains('reloadProjects'));
    await version('5.3.3');

    await mount(left);
    await version('5.3.3');
    expect(status()!['serverPath'], p.join(workspaceSdk.path, 'tsserver.js'));

    await mount(right);
    await until(() => find.byType(AlulaStatusBar).evaluate().isNotEmpty,
        reason: 'untrusted workbench renders');
    expect(status(), isNull);
    expect(processes(left), isEmpty);
    expect(processes(right), isEmpty);
    expect(await commands.execute('typescript.selectTypeScriptVersion'),
        CommandExecutionStatus.executed);
    expect(
        notifications.items.any((notice) => notice.message.contains('信任此工作区后')),
        isTrue);
    expect(processes(right), isEmpty);

    await tester.runAsync(() => trust.setTrust(right.path, trusted: true));
    await mount(right);
    await version('6.0.3');
    await tester.tap(find.byKey(const ValueKey('status-typescript-version')));
    await until(() => find.text('无法读取 SDK').evaluate().isNotEmpty,
        reason: 'an invalid workspace path is reported in the picker');
    await escapePicker();
    expect(processes(right).length, 1);

    configure(right, defective.path);
    await mount(right);
    await version('6.0.3');
    final beforeFailure = status()!['pid'];
    await tester.tap(find.byKey(const ValueKey('status-typescript-version')));
    await until(() => getWorkspaceChoice().evaluate().isNotEmpty,
        reason: 'the broken SDK has metadata');
    await tester.tap(getWorkspaceChoice().first);
    await until(
      () =>
          status()?['version'] == '6.0.3' &&
          status()?['pid'] != beforeFailure &&
          notifications.items
              .any((notice) => notice.message.contains('无法运行 TypeScript SDK')),
      reason: 'failed workspace SDK falls back to the bundled server',
    );
    expect(processes(right), [status()!['pid']]);
    await tester.pumpWidget(const SizedBox.shrink());
    await until(() => processes(right).isEmpty,
        reason: 'window close reaps the fallback process');
  }, skip: !staged);
}
