import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_actions.dart';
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
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late File settings, informed;
  late String left, right, origin, backup, base, first, alternate;

  String git(String root, List<String> args) {
    final result = Process.runSync(
      'git',
      [
        '-c',
        'user.name=Test',
        '-c',
        'user.email=test@example.invalid',
        '-c',
        'commit.gpgsign=false',
        '-c',
        'core.autocrlf=false',
        ...args,
      ],
      workingDirectory: root,
      stdoutEncoding: utf8,
      environment: {
        'GIT_CONFIG_NOSYSTEM': '1',
        'GIT_CONFIG_GLOBAL': Platform.isWindows ? 'NUL' : '/dev/null',
        'GIT_ALLOW_PROTOCOL': 'file',
        'GIT_TERMINAL_PROMPT': '0',
      },
    );
    expect(result.exitCode, 0, reason: args.first);
    return (result.stdout as String).trimRight();
  }

  String ref(String root, [String name = 'origin']) =>
      git(root, ['rev-parse', 'refs/remotes/$name/main']);

  String advance(String bare, String message) {
    final oid =
        git(bare, ['commit-tree', 'HEAD^{tree}', '-p', 'HEAD', '-m', message]);
    git(bare, ['update-ref', 'refs/heads/main', oid]);
    return oid;
  }

  Iterable<WorkbenchNotification> prompts() =>
      notices.items.where((n) => n.sourceId == 'git.autoFetch');

  Future<void> wait(bool Function() ready, String label) async {
    for (var i = 0; i < 400; i++) {
      if (ready()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)));
      await tester.pump(const Duration(milliseconds: 60));
    }
    fail(
        'Timed out waiting for $label, open=${commands.context["gitOpenRepositoryCount"]} '
        'pending=${commands.context["git.statusPending"]}');
  }

  Future<void> run(String id, [String? root]) async {
    CommandExecutionStatus? status;
    final done =
        commands.execute(id, arguments: root).then((value) => status = value);
    await wait(() => status != null, id);
    expect(await done, CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> behind(int n) async {
    final status = find.byType(GitStatusItems);
    await wait(
      () =>
          commands.context['git.statusPending'] != true &&
          status.evaluate().isNotEmpty &&
          tester
                  .widget<GitStatusItems>(status)
                  .actions
                  .status
                  .tracking
                  .behind ==
              n,
      '$n incoming commits',
    );
  }

  Future<void> choose(String key) async {
    await wait(() => prompts().isNotEmpty, 'autofetch suggestion');
    final prompt = prompts().single;
    expect(prompt.severity, WorkbenchNotificationSeverity.info);
    expect(prompt.actions.map((a) => a.key), [
      'git-autofetch-yes',
      'git-autofetch-no',
      'git-autofetch-later',
    ]);
    expect(find.byType(SimpleDialog), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    // Exercise the real button even if a toast has expired during a slow fetch.
    notices.setCenterVisible(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final index =
        prompt.actions.indexWhere((a) => a.key == 'git-autofetch-$key');
    final button =
        find.byKey(ValueKey('notification-action-${prompt.id}-$index'));
    expect(button, findsOneWidget);
    await tester.ensureVisible(button);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(button);
    await tester.pump();
    await wait(() => prompts().isEmpty, 'dismissed suggestion');
    notices.setCenterVisible(false);
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> mount(WidgetTester owner, {bool multiple = false}) async {
    tester = owner;
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final scratch = Directory.systemTemp.createTempSync('alula-autofetch-');
    final profile = Directory(scratch.resolveSymbolicLinksSync());
    String path(String leaf) => p.join(profile.path, leaf);
    settings = File(path('settings.json'));
    informed = File(path('git-autofetch-informed'));
    notices = NotificationCenter();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(scratch, tester: tester);
    });

    left = path('left');
    right = path('right');
    origin = path('上游 😀.git');
    backup = path('backup.git');
    Directory(left).createSync();
    git(left, ['init', '-q', '-b', 'main']);
    final file = File(p.join(left, '中文 😀.txt'))..writeAsStringSync('base\n');
    git(left, ['add', '--all']);
    git(left, ['commit', '-qm', 'base']);
    base = git(left, ['rev-parse', 'HEAD']);
    git(left, ['clone', '-q', '--bare', '--no-hardlinks', left, origin]);
    git(left, ['remote', 'add', 'origin', origin]);
    git(left, ['fetch', '-q', 'origin']);
    git(left, ['branch', '--set-upstream-to=origin/main', 'main']);
    var folder = left;
    if (multiple) {
      git(left, ['clone', '-q', '--no-hardlinks', origin, right]);
      git(left, ['clone', '-q', '--bare', '--no-hardlinks', left, backup]);
      for (final root in [left, right]) {
        git(root, ['remote', 'add', 'backup', backup]);
        git(root, ['fetch', '-q', 'backup']);
        final local = File(p.join(root, '.vscode', 'settings.json'));
        local.parent.createSync();
        local.writeAsStringSync(
            jsonEncode({'git.autofetch': root == left ? true : 'all'}));
      }
      alternate = advance(backup, 'backup only');
      folder = path('both.code-workspace');
      File(folder).writeAsStringSync(jsonEncode({
        'folders': [
          {'path': left},
          {'path': right}
        ],
      }));
    }
    first = advance(origin, 'incoming');
    file.writeAsStringSync('\uFEFFedited 😀\r\n');
    settings.writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'files.autoSave': 'off',
    }));
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: folder,
        autoLsp: false,
        notifications: notices,
        layoutStore: LayoutStore(path: path('layout.json')),
        sessionStore: SessionStore(path: path('session.json')),
        keybindingsStore: KeybindingsStore(path: path('keys.json')),
        recentHistoryPath: path('recent.json'),
        onCommandServiceReady: (value) => commands = value,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    await run('workbench.view.scm');
    await wait(
      () =>
          commands.context['gitOpenRepositoryCount'] == (multiple ? 2 : 1) &&
          commands.context['git.head'] == base &&
          commands.context['git.statusPending'] != true &&
          commands.isEnabled('git.fetch'),
      'active Git repository',
    );
  }

  testWidgets(
      'default is off, Yes persists globally and starts a silent fetch immediately',
      (owner) async {
    await mount(owner);
    await tester.pump(const Duration(seconds: 181));
    await behind(0);
    expect(ref(left), base);
    expect(prompts(), isEmpty);
    expect(informed.existsSync(), isFalse);
    await run('git.fetch', left);
    await behind(1);
    expect(ref(left), first);
    final next = advance(origin, 'after consent');
    await choose('yes');
    // Waiting advances the fake clock by at most 24s, below the 180s period.
    await behind(2);
    expect(ref(left), next);
    await wait(informed.existsSync, 'profile marker');
    final saved = jsonDecode(settings.readAsStringSync()) as Map;
    expect(saved['git.autofetch'], isTrue);
    expect(saved['git.autorefresh'], isFalse);
    expect(
        File(p.join(left, '.vscode', 'settings.json')).existsSync(), isFalse);
    expect(prompts(), isEmpty);
    expect(git(left, ['rev-parse', 'HEAD']), base);
    expect(File(p.join(left, '中文 😀.txt')).readAsBytesSync(),
        utf8.encode('\uFEFFedited 😀\r\n'));
  });

  for (final answer in ['later', 'no']) {
    testWidgets(
        '$answer does not repeat in the same root or enable automatic fetch',
        (owner) async {
      await mount(owner);
      await run('git.fetch', left);
      await choose(answer);
      if (answer == 'no') await wait(informed.existsSync, 'profile marker');
      final next = advance(origin, 'second incoming');
      await tester.pump(const Duration(seconds: 181));
      await behind(1);
      expect(ref(left), first);
      await run('git.fetch', left);
      await behind(2);
      expect(ref(left), next);
      expect(prompts(), isEmpty);
      expect(informed.existsSync(), answer == 'no');
      expect(jsonDecode(settings.readAsStringSync())['git.autofetch'],
          isNot(true));
    });
  }

  testWidgets(
      'resource true versus all, closing one repository stops its next fetch',
      (owner) async {
    await mount(owner, multiple: true);
    await behind(1);
    await wait(() => ref(right, 'backup') == alternate && ref(right) == first,
        'both remotes of the second root');
    expect(ref(left), first);
    expect(ref(left, 'backup'), base);
    expect(prompts(), isEmpty);
    await run('git.close', right);
    await wait(() => commands.context['gitOpenRepositoryCount'] == 1,
        'closed repository');
    final next = advance(origin, 'second cycle');
    await tester.pump(const Duration(seconds: 181));
    await behind(2);
    expect(ref(left), next);
    expect(ref(left, 'backup'), base);
    expect(ref(right), first);
    expect(ref(right, 'backup'), alternate);
    expect(prompts(), isEmpty);
  });
}
