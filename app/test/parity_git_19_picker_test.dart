import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:path/path.dart' as p;
import 'helpers/native_drag_drop.dart';
import 'helpers/local_history.dart';
import 'helpers/file_paths.dart';

import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/github_auth.dart';
import 'package:alula_app/git/github_picker.dart';
import 'package:alula_app/git/github_repositories.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class Fixture implements GitHubAccountProvider, GitHubGitSession {
  final requests = <String>[];
  final results = <String, Future<Object?> Function()>{};
  bool closed = false;
  @override
  String get login => 'fixture';
  @override
  Future<List<String>> accounts() async => [login];
  @override
  Future<GitHubGitSession> authorize(String name) async {
    expect(name, login);
    return this;
  }

  @override
  void close() => closed = true;
  @override
  Future<Object?> read(String path, {Map<String, String>? query}) async {
    final key = query?['q'] ?? path;
    requests.add(key);
    if (path == '/user/repos') {
      expect(query, {'sort': 'updated', 'per_page': '100'});
    }
    if (path == '/search/repositories') expect(query?['sort'], 'stars');
    return await results[key]!();
  }
}

void main() {
  setUpAll(mockNativeDragDrop);
  const alpha = {
    'id': 1,
    'full_name': 'alpha/sample',
    'private': true,
    'clone_url': 'https://wrong.invalid/other',
    'stargazers_count': 3,
    'description': 'private fixture'
  };
  const beta = {'id': 2, 'full_name': 'beta/sample', 'private': false};
  late Fixture fixture;
  late GitHubRepositorySearch search;
  GitHubGitSettings settings(bool ssh) =>
      GitHubGitSettings((k) => k == 'github.gitProtocol' && ssh ? 'ssh' : null);
  setUp(() {
    fixture = Fixture();
    fixture.results.addAll({
      '/user/repos': () async => [alpha],
      'user:beta sample fork:true': () async => {
            'items': [beta, alpha]
          },
      '/repos/alpha/sample': () async => alpha,
      '/repos/beta/sample': () async => beta,
    });
    search = GitHubRepositorySearch(fixture);
  });

  test(
      'query, deduplication by owner/name and canonical URLs ignore untrusted response targets',
      () async {
    expect((await search.find('')).single.private, isTrue);
    final items = await search.find('beta/sample');
    expect(items.map((r) => r.name), ['beta/sample', 'alpha/sample']);
    expect(await search.verify(items.first, settings(false)),
        'https://github.com/beta/sample.git');
    expect(await search.verify(items.last, settings(true)),
        'git@github.com:alpha/sample.git');
    for (final url in [
      'git@github.com:alpha/sample.git',
      'https://github.com/alpha/sample.git'
    ]) {
      expect((await search.find(url)).single.id, 1);
    }
    final count = fixture.requests.length;
    await expectLater(search.find('https://me:secret@github.com/alpha/sample'),
        throwsA(GitHubAuthFailure.notFound));
    expect(fixture.requests, hasLength(count));
  });

  test('a transferred repository or changed visibility cannot reach clone',
      () async {
    final selected = (await search.find('')).single;
    for (final changed in [
      {'id': 8},
      {'private': false},
      {'full_name': 'beta/sample'}
    ]) {
      fixture.results['/repos/alpha/sample'] =
          () async => {...alpha, ...changed};
      await expectLater(search.verify(selected, settings(false)),
          throwsA(GitHubAuthFailure.notFound));
    }
  });

  test('a late initial request cannot overwrite a newer account page',
      () async {
    final old = Completer<Object?>();
    fixture.results['/user/repos'] = () => old.future;
    final first = search.find('');
    fixture.results['/user/repos'] = () async => [beta];
    await search.find('');
    old.complete([alpha]);
    await first;
    fixture.results['query fork:true'] = () async => {'items': []};
    expect((await search.find('query')).single.id, 2);
  });

  for (final recursive in [false, true]) {
    testWidgets(
        'GitHub picker hands off to the existing parent dialog, recursive=$recursive',
        (owner) async {
      final temp = Directory.systemTemp.createTempSync('picker-workbench-');
      final dir = Directory(temp.resolveSymbolicLinksSync());
      String path(String name) => p.join(dir.path, name);
      final parent = Directory(path('目标'))..createSync();
      owner.view.physicalSize = const Size(1440, 900);
      owner.view.devicePixelRatio = 1;
      addTearDown(owner.view.resetPhysicalSize);
      addTearDown(owner.view.resetDevicePixelRatio);
      addTearDown(() async {
        await owner.pumpWidget(const SizedBox.shrink());
        await owner.pump(const Duration(milliseconds: 200));
        await flushLocalHistory(owner, dir);
        await deleteWatchedFixture(temp, tester: owner);
      });
      File(path('settings.json')).writeAsStringSync(jsonEncode({
        'security.workspace.trust.enabled': false,
        'git.autoRepositoryDetection': false,
        'git.autorefresh': false,
        'git.defaultCloneDirectory': parent.path,
        'github.gitProtocol': recursive ? 'ssh' : 'https',
      }));
      late CommandService commands;
      await owner.pumpWidget(MaterialApp(
          home: WorkbenchPage(
              autoLsp: false,
              gitHubAccounts: fixture,
              layoutStore: LayoutStore(path: path('layout.json')),
              sessionStore: SessionStore(path: path('session.json')),
              keybindingsStore: KeybindingsStore(path: path('keys.json')),
              recentHistoryPath: path('recent.json'),
              onCommandServiceReady: (c) => commands = c)));
      await owner.pumpAndSettle();
      final action =
          commands.execute(recursive ? 'git.cloneRecursive' : 'git.clone');
      await owner.pumpAndSettle();
      Future<void> tap(String label) async {
        await owner.tap(find.text(label));
        await owner.pumpAndSettle();
      }

      await tap('从 GitHub 克隆');
      await tap('读取 GitHub CLI 账户');
      await tap('@fixture');
      expect(find.text('从 GitHub 克隆 · ${recursive ? 'SSH' : 'HTTPS'}'),
          findsOneWidget);
      await tap('alpha/sample');
      expect(fixture.requests.last, '/repos/alpha/sample');
      expect(fixture.closed, isTrue);
      expect(
          owner.widget<TextFormField>(find.byType(TextFormField)).initialValue,
          parent.path);
      expect(find.widgetWithText(FilledButton, recursive ? '递归克隆' : '克隆'),
          findsOneWidget);
      await tap('取消');
      expect(await action, CommandExecutionStatus.executed);
      expect(parent.listSync(), isEmpty);
    });
  }
  late WidgetTester tester;
  GitCloneSource? picked;
  Future<void> open(WidgetTester t, {bool ssh = false}) async {
    tester = t;
    picked = null;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () async {
                      picked = await showDialog<GitCloneSource>(
                          context: context,
                          builder: (_) => GitHubRepositoryPicker(
                              provider: fixture,
                              login: fixture.login,
                              settings: settings(ssh),
                              current: () => true));
                    },
                    child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
  }

  Future<void> type(String q) async {
    await tester.enterText(find.byKey(const ValueKey('github-search')), q);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
  }

  for (final ssh in [false, true]) {
    testWidgets('select a same-name repository with ssh=$ssh', (t) async {
      await open(t, ssh: ssh);
      await type('beta/sample');
      expect(find.textContaining('私有'), findsOneWidget);
      expect(find.textContaining('公开'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('github-repo-beta/sample')));
      await tester.pumpAndSettle();
      expect(
          picked?.address,
          ssh
              ? 'git@github.com:beta/sample.git'
              : 'https://github.com/beta/sample.git');
      expect(picked?.name, 'sample');
      expect(fixture.closed, isTrue);
    });
  }

  testWidgets('discard stale search and block late verification after cancel',
      (t) async {
    final slow = Completer<Object?>(), confirm = Completer<Object?>();
    fixture.results['slow fork:true'] = () => slow.future;
    fixture.results['/repos/beta/sample'] = () => confirm.future;
    fixture.results['/user/repos'] = () async => [];
    await open(t);
    expect(find.text('未找到远程仓库。'), findsOneWidget);
    await type('slow');
    await type('beta/sample');
    slow.complete({
      'items': [alpha]
    });
    await tester.pump();
    expect(find.text('beta/sample'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('github-repo-beta/sample')));
    await tester.pump();
    expect(fixture.requests.last, '/repos/beta/sample');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    confirm.complete(beta);
    await tester.pump();
    expect(fixture.closed, isTrue);
    expect(picked, isNull);
  });
  for (final error in [
    GitHubAuthFailure.rateLimited,
    GitHubAuthFailure.expired,
    GitHubAuthFailure.denied
  ]) {
    testWidgets('$error clears old results without starting a clone',
        (t) async {
      fixture.results['denied fork:true'] = () async => throw error;
      await open(t);
      await type('denied');
      expect(find.text(error.message), findsOneWidget);
      expect(find.text('alpha/sample'), findsNothing);
      expect(picked, isNull);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(fixture.closed, isTrue);
    });
  }
}
