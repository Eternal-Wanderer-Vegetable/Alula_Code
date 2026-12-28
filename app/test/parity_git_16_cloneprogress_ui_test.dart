import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);
  testWidgets(
      'ordinary and recursive clone report progress, reap nested workers and retry only on request',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-modules-ui-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String leaf) => p.join(profile.path, leaf);
    final notices = NotificationCenter();
    late CommandService commands;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    final exe = path(Platform.isWindows ? 'test-git.exe' : 'test-git');
    await tester.runAsync(() async {
      final build = await Process.run('rustc', [
        '--edition',
        '2021',
        '../tools/vscode-parity/fixtures/git-16/clone_lifecycle.rs',
        '-o',
        exe
      ]);
      expect(build.exitCode, 0, reason: build.stderr.toString());
    });
    final parent = path('target 😀');
    final src = path('main repo.git');
    final middle = path('nested');
    final leaf = path('last');
    final mode = File(path('mode'));
    final root = path('workspace');
    final dest = p.join(parent, 'main repo');
    final keep = File(p.join(dest, 'user.txt'));
    Directory(dest).createSync(recursive: true);
    keep.writeAsStringSync('\uFEFF保留😀\r\n');
    Directory(root).createSync();

    String git(String cwd, List<String> args) {
      final result = Process.runSync(
          'git',
          [
            '-c',
            'user.name=Test',
            '-c',
            'user.email=test@example.invalid',
            '-c',
            'protocol.file.allow=always',
            '-c',
            'commit.gpgSign=false',
            ...args
          ],
          workingDirectory: cwd,
          stdoutEncoding: utf8,
          environment: {
            'GIT_CONFIG_NOSYSTEM': '1',
            'GIT_CONFIG_GLOBAL': Platform.isWindows ? 'NUL' : '/dev/null',
            'GIT_ALLOW_PROTOCOL': 'file'
          });
      expect(result.exitCode, 0, reason: args.first);
      return (result.stdout as String).trimRight();
    }

    for (final (repo, child) in [(leaf, null), (middle, leaf), (src, middle)]) {
      Directory(repo).createSync();
      git(repo, ['init', '-b', 'trunk']);
      File(p.join(repo, 'data.bin')).writeAsBytesSync([0, 255, 13, 10]);
      git(repo, ['add', 'data.bin']);
      if (child != null) {
        git(repo,
            ['submodule', 'add', '--', child.replaceAll('\\', '/'), 'sub']);
      }
      git(repo, ['commit', '-m', 'seed']);
    }
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.path': exe,
      'git.autorefresh': false,
      'git.autoRepositoryDetection': false,
      'git.defaultCloneDirectory': parent,
      'git.autofetch': false,
      'git.openRepositoryInParentFolders': 'never',
    }));
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      notifications: notices,
      onCommandServiceReady: (service) => commands = service,
    )));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    await tester.pumpAndSettle();
    Future<void> until(bool Function() ready, String what) async {
      for (var i = 0; i < 500; i++) {
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 35)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('$what ${notices.items.map((n) => n.message)}');
    }

    await until(
        () => find
            .byKey(const ValueKey('git-clone-recursive'))
            .evaluate()
            .isNotEmpty,
        'recursive welcome');
    expect(commands.isEnabled('git.cloneRecursive'), isTrue);
    WorkbenchNotification? notice() => notices.items
        .where((n) => n.sourceId == 'alula.git.clone' && n.hasProgress)
        .firstOrNull;
    final pidFiles = ['parent', 'child', 'leaf']
        .map((name) => File(path('$name.pid')))
        .toList();
    Future<void> attempt(String stage, {required bool recursive}) async {
      for (final file in pidFiles) {
        if (file.existsSync()) file.deleteSync();
      }
      mode.writeAsStringSync(stage);
      CommandExecutionStatus? status;
      final result = commands
          .execute(recursive ? 'git.cloneRecursive' : 'git.clone',
              arguments: src)
          .then((s) => status = s);
      final accept =
          find.widgetWithText(FilledButton, recursive ? '递归克隆' : '克隆');
      await until(() => accept.evaluate().isNotEmpty, 'destination');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(accept);
      await tester.pump();
      if (stage == 'main' || stage == 'modules') {
        await until(
            () =>
                pidFiles.every((f) => f.existsSync() && f.lengthSync() > 0) &&
                (stage == 'main'
                    ? notice()?.progress?.percent == 40
                    : notice()?.message.contains('子模块') == true),
            'phase $stage');
        final active = notice()!;
        expect(commands.isEnabled('git.clone'), isFalse);
        expect(commands.isEnabled('git.cloneRecursive'), isFalse);
        expect(active.message, contains('主仓'));
        expect(active.progress!.cancellable, isTrue);
        final cancel =
            find.byKey(ValueKey('notification-toast-cancel-${active.id}'));
        await until(() => cancel.evaluate().isNotEmpty, 'cancel');
        await tester.pump(const Duration(milliseconds: 450));
        await tester.tap(cancel);
        await tester.pump();
      }
      if (stage.isEmpty) {
        final later = find.byKey(const ValueKey('git-clone-later'));
        await until(() => later.evaluate().isNotEmpty, 'post-clone choice');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(later);
        await tester.pump();
      }
      await until(() => status != null, 'finish $stage');
      expect(await result, CommandExecutionStatus.executed);
      expect(notice(), isNull);
      expect(commands.isEnabled('git.cloneRecursive'), isTrue);
      expect(keep.readAsBytesSync(), utf8.encode('\uFEFF保留😀\r\n'));
      expect(notices.items.any((n) => n.message.contains('SECRET_FIXTURE')),
          isFalse);
      expect(
          AlulaCore.load()
              .runtime
              .processSnapshot()
              .any((r) => r.kind == 'git' && r.workspace == parent),
          isFalse);
      if (stage.isNotEmpty) {
        expect(Directory(parent).listSync().map((f) => f.path), [dest]);
        for (final file in pidFiles) {
          final id = int.parse(file.readAsStringSync().trim());
          bool stopped() {
            if (Platform.isWindows) {
              final listing = Process.runSync(
                  'tasklist', ['/FI', 'PID eq $id', '/FO', 'CSV', '/NH'],
                  stdoutEncoding: latin1);
              expect(listing.exitCode, 0);
              return !listing.stdout.toString().contains('"$id"');
            }
            final listing = Process.runSync('ps', ['-p', '$id', '-o', 'stat=']);
            return listing.exitCode == 1 ||
                listing.stdout.toString().trimLeft().startsWith('Z');
          }

          await until(stopped, 'orphan $id');
        }
        expect(
            notices.items.any((n) => n.message.contains(switch (stage) {
                  'main' => '已取消主仓',
                  'modules' => '已取消子模块',
                  'disconnect-modules' => '子模块更新失败',
                  _ => '主仓克隆失败',
                })),
            isTrue,
            reason: notices.items.map((n) => n.message).toString());
      }
      await tester.pump(const Duration(milliseconds: 500));
    }

    await attempt('main', recursive: false);
    await attempt('modules', recursive: true);
    await attempt('disconnect-main', recursive: true);
    await attempt('disconnect-modules', recursive: true);
    await attempt('', recursive: false);
    expect(git('$dest-1', ['submodule', 'status']), startsWith('-'));
    await attempt('', recursive: true);
    for (final (folder, original) in [
      ('$dest-2', src),
      (p.join('$dest-2', 'sub'), middle),
      (p.join('$dest-2', 'sub', 'sub'), leaf)
    ]) {
      expect(git(folder, ['rev-parse', 'HEAD']),
          git(original, ['rev-parse', 'HEAD']));
      expect(
          File(p.join(folder, 'data.bin')).readAsBytesSync(), [0, 255, 13, 10]);
    }
    expect(
        git('$dest-2', ['submodule', 'status', '--recursive'])
            .split('\n')
            .length,
        2);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
