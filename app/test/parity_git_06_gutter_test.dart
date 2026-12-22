import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_selected_lines.dart';
import 'package:alula_app/git/git_quick_diff.dart';
import 'package:alula_app/git/git_quick_diff_peek.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

class _Fixture {
  _Fixture(Directory profile)
      : root = Directory(p.join(profile.path, 'root'))..createSync() {
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Fixture']);
    git(['config', 'user.email', 'test@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
  }

  final Directory root;
  File file(String name) => File(p.join(root.path, name));

  List<int> git(List<String> args) {
    final r = Process.runSync('git', ['--literal-pathspecs', ...args],
        workingDirectory: root.path, stdoutEncoding: null);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    return r.stdout as List<int>;
  }

  void put(String text) => file(name).writeAsStringSync(encoded(text));
  void seed() {
    put(original.replaceFirst('索引', '基线'));
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    put(original);
    git(['add', name]);
    put(working);
  }
}

const original = '索引\n旧甲\n旧乙\n旧丙\n间隔\n旧尾\n锚点\n';
const working = '索引\n新甲\n旧乙\n中😀e\u0301\n间隔\n新尾\n锚点\n';
const name = '中文 😀.txt';
String encoded(String value) => '\uFEFF${value.replaceAll('\n', '\r\n')}';

void main() {
  setUpAll(mockNativeDragDrop);
  test('the second change is addressed by its base, not by the nearest line',
      () async {
    final profile = Directory.systemTemp.createTempSync('alula-gutter-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Fixture(profile)..seed();
    final git = GitCli(root: repo.root.path);
    final blocks = computeGitQuickDiffView((
      base: (index: original, head: original.replaceFirst('索引', '基线')),
      text: working,
      ignoreTrimWhitespace: true
    )).blocks;
    final second = blocks.where((b) => !b.secondary).elementAt(1);
    final secondary = blocks.firstWhere((b) => b.secondary);
    Future<bool> stage(GitQuickDiffBlock target, String text) =>
        applyGitSelection(git, name, text, [],
            current: () => true, peek: target);
    await expectLater(stage(secondary, working), throwsA(isA<GitError>()));
    await expectLater(stage(second, working.replaceFirst('中😀', '最新')),
        throwsA(isA<GitError>()));
    expect(await stage(second, working), isTrue);
    final bytes =
        utf8.encode(encoded(original.replaceFirst('旧丙', '中😀e\u0301')));
    expect(repo.git(['show', ':$name']), bytes);
    await expectLater(stage(blocks.firstWhere((b) => !b.secondary), working),
        throwsA(isA<GitError>()));
    expect(repo.git(['show', ':$name']), bytes);
    expect(repo.file(name).readAsBytesSync(), utf8.encode(encoded(working)));
  });
  testWidgets(
      'read-only working changes disable writes and staged source hides both actions',
      (tester) async {
    Future<void> render(bool secondary) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: GitQuickDiffPeek(
                  block: GitQuickDiffBlock(3, 3, secondary, ['old'], ['new']),
                  anchor: 0,
                  index: 0,
                  count: 1,
                  switchable: false,
                  canWrite: false,
                  onCommand: (_) => fail('disabled'),
                  onKey: (_) => KeyEventResult.ignored))));
    }

    for (final secondary in [false, true]) {
      await render(secondary);
      for (final command in ['git.stageChange', 'git.revertChange']) {
        final button = find.byKey(ValueKey(command));
        if (secondary) {
          expect(button, findsNothing);
        } else {
          expect(tester.widget<IconButton>(button).onPressed, isNull);
        }
      }
    }
  });
  for (final revert in [true, false]) {
    testWidgets(
        'gutter second block revert=$revert holds identity and restores focus',
        (tester) async {
      final profile = Directory.systemTemp.createTempSync('alula-gutter-');
      String path(String name) => p.join(profile.path, name);
      final repo = _Fixture(profile)..seed();
      final disk = repo.file(name).readAsBytesSync();
      final journal = SessionStore(path: path('session.json'))
        ..save({
          'v': 1,
          'focused': 'editor',
          'workspace': repo.root.path,
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 10,
              'docs': [
                {'id': 10, 'path': repo.file(name).path}
              ]
            }
          ]
        });
      tester.view.physicalSize = const Size(1600, 1150);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        await flushLocalHistory(tester, profile);
        await deleteWatchedFixture(profile, tester: tester);
      });
      File(path('settings.json')).writeAsStringSync(jsonEncode({
        'security.workspace.trust.enabled': false,
        'git.autorefresh': false,
      }));
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
              autoFolder: repo.root.path,
              autoLsp: false,
              layoutStore: LayoutStore(path: path('layout.json')),
              sessionStore: journal,
              keybindingsStore: KeybindingsStore(path: path('keys.json')),
              recentHistoryPath: path('recent.json'),
              onCommandServiceReady: (s) => commands = s)));
      await tester.pumpAndSettle();
      await commands.execute('workbench.view.scm');
      Finder key(String id) => find.byKey(ValueKey(id));
      bool visible(String id) => key(id).evaluate().isNotEmpty;
      Future<void> until(bool Function() done, String label) async {
        for (var i = 0; i < 300; i++) {
          if (done()) return;
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 40)));
          await tester.pump(const Duration(milliseconds: 80));
        }
        fail('timeout $label');
      }

      const next = 'editor.action.dirtydiff.next';
      final field = key('rust-bounded-text-input');
      TextEditingController ctl() =>
          tester.widget<TextField>(field).controller!;
      await until(() => commands.isEnabled(next), 'quick diff');
      await tester.showKeyboard(field);
      ctl().selection = TextSelection.collapsed(offset: working.indexOf('中'));
      await tester.pump();
      await commands.execute(next);
      await tester.pumpAndSettle();
      GitQuickDiffPeek peek() =>
          tester.widget<GitQuickDiffPeek>(find.byType(GitQuickDiffPeek));
      expect(peek().index, 1);
      expect(peek().block.start, 4);
      expect(peek().count, 3);
      final retired =
          tester.widget<IconButton>(key('git.stageChange')).onPressed!;
      if (revert) {
        await tester.tap(key('git.revertChange'));
        await tester.pumpAndSettle();
        await tester.tap(key('git-gutter-cancel'));
        await tester.pumpAndSettle();
        expect(ctl().text, working);
        expect(peek().index, 1);
        expect(repo.git(['show', ':$name']), utf8.encode(encoded(original)));
        expect(repo.file(name).readAsBytesSync(), disk);
        await tester.tap(key('git.revertChange'));
        await tester.pumpAndSettle();
        await tester.tap(key('git-gutter-confirm'));
      } else {
        await tester.tap(key('git.stageChange'));
      }
      await until(
          () => !visible('git.stageChange'), 'close after successful write');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      expect(ctl().text,
          revert ? working.replaceFirst('中😀e\u0301', '旧丙') : working);
      final expected = utf8.encode(encoded(
          revert ? original : original.replaceFirst('旧丙', '中😀e\u0301')));
      expect(repo.git(['show', ':$name']), expected);
      if (revert) {
        await commands.execute('editor.undo');
        await tester.pumpAndSettle();
        expect(ctl().text, working);
        // A rebuilt preview can have the same position and content. A button
        // from before the undo must not dispatch to the new block.
        final inline = find.byType(GitQuickDiffPeek);
        for (var i = 0; i < 100 && inline.evaluate().isEmpty; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 40)));
          await tester.pump(const Duration(milliseconds: 100));
          await commands.execute(next);
          await tester.pumpAndSettle();
        }
        expect(inline, findsOneWidget,
            reason: 'next enabled=${commands.isEnabled(next)}');
        if (peek().block.secondary) {
          await commands.execute('quickDiff.base.switch');
          await tester.pumpAndSettle();
        }
        expect(visible('git.stageChange'), isTrue);
        final current = peek().block;
        retired();
        await tester.pumpAndSettle();
        expect(peek().block, same(current));
        expect(repo.git(['show', ':$name']), expected);
      }
      expect(repo.file(name).readAsBytesSync(), disk);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}
