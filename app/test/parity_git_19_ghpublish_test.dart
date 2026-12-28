import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/github_auth.dart';
import 'package:alula_app/git/github_publish.dart';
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

// No sockets, CLI accounts, or GitHub writes. The HTTP fixture and the Git
// transport have independent observations of the resulting branch.
class _Transport extends GitHubGitSettings {
  _Transport(this.path) : super((_) => null);
  final String path;
  @override
  String remote(String name) {
    expect(name, 'fixture/demo');
    return path;
  }
}

class _Reply extends Fake implements HttpClientResponse {
  _Reply(this.statusCode, this.data);
  @override
  final int statusCode;
  @override
  final headers = _Headers();
  final Object data;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream<List<int>>.value(utf8.encode(jsonEncode(data))).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
}

class _Headers extends Fake implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  ContentType? contentType;
  @override
  String? value(String name) => null;
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.respond);
  final HttpClientResponse Function(List<int>) respond;
  final bytes = <int>[];
  @override
  bool followRedirects = true;
  @override
  final headers = _Headers();
  @override
  void add(List<int> data) => bytes.addAll(data);
  @override
  Future<HttpClientResponse> close() async {
    expect(followRedirects, isFalse);
    return respond(bytes);
  }
}

class _Api extends Fake implements HttpClient {
  final paths = <String>[];
  final creations = <Object?>[];
  int status = 201;
  bool created = false, private = true;
  int id = 42;
  String Function() readHead = () => throw StateError('unexpected ref lookup');
  Map<String, Object> get repo => {
        'id': id,
        'full_name': 'fixture/demo',
        'private': private,
        'default_branch': 'trunk',
        'html_url': 'https://invalid.example/wrong'
      };
  @override
  Duration? connectionTimeout;
  @override
  void close({bool force = false}) {}
  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    paths.add('POST $url');
    return _Request((bytes) {
      creations.add(jsonDecode(utf8.decode(bytes)));
      created = status == 201;
      return _Reply(status, repo);
    });
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    paths.add('GET $url');
    return _Request((bytes) {
      if (!created) return _Reply(404, {});
      if (url.path == '/repos/fixture/demo') return _Reply(200, repo);
      final branch = url.path.split('/git/ref/heads/').last;
      return _Reply(200, {
        'ref': 'refs/heads/$branch',
        'object': {'type': 'commit', 'sha': readHead()}
      });
    });
  }
}

void main() {
  mockNativeDragDrop();
  late Directory temp;
  late String root, bare;
  late _Api http;
  late GitCli git;
  late GitHubCliAccounts provider;
  late GitHubPublishApi api;
  late GitHubGitSession session;
  String path(String name) => p.join(temp.path, name);
  String run(List<String> args, {bool remote = false}) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Fixture',
          '-c',
          'user.email=fixture@example.invalid',
          '-c',
          'commit.gpgsign=false',
          ...args
        ],
        workingDirectory: remote ? bare : root,
        stdoutEncoding: utf8,
        environment: {
          'GIT_CONFIG_NOSYSTEM': '1',
          'GIT_CONFIG_GLOBAL': Platform.isWindows ? 'NUL' : '/dev/null',
          'GIT_ALLOW_PROTOCOL': 'file',
          'GIT_TERMINAL_PROMPT': '0'
        });
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return (result.stdout as String).trim();
  }

  setUp(() async {
    final original = Directory.systemTemp.createTempSync('ghpub-');
    temp = Directory(original.resolveSymbolicLinksSync());
    addTearDown(() => deleteWatchedFixture(original));
    root = path('demo');
    Directory(root).createSync();
    File(p.join(root, 'keep.txt')).writeAsStringSync('\uFEFF中文 😀\r\n');
    File(p.join(root, 'omit [1].txt')).writeAsStringSync('local');
    git = GitCli(root: root);
    bare = path('remote.git');
    run(['init', '--bare', '-q', '-b', 'trunk', bare]);
    http = _Api()
      ..readHead = () => run(['rev-parse', 'refs/heads/trunk'], remote: true);
    provider = GitHubCliAccounts(
        run: (args) async => args.contains('status') ? '["fixture"]' : 'fake',
        identity: (_) async => {'login': 'fixture', 'id': 1});
    session = await provider.authorize('fixture');
    addTearDown(session.close);
    api = GitHubPublishApi(session);
  });
  Future<GitHubPublication> operation({Set<String>? selected}) async {
    final source = await GitHubPublishSource.inspect(git);
    return GitHubPublication(source, api, _Transport(bare),
        name: 'demo',
        private: http.private,
        selected: selected ?? {'keep.txt'});
  }

  void configure(String progress) {
    if (progress == '创建首个提交') {
      run(['config', 'user.name', 'Fixture']);
      run(['config', 'user.email', 'fixture@example.invalid']);
      run(['config', 'commit.gpgsign', 'false']);
    }
  }

  Future<Uri> publish(GitHubPublication op, {bool Function()? current}) =>
      HttpOverrides.runZoned(
          () => op.run(current: current ?? () => true, progress: configure),
          createHttpClient: (_) => http);

  test(
      'private creation, first commit selection, retry after rejection and readback',
      () async {
    final op = await operation();
    final hook = File(p.join(bare, 'hooks', 'pre-receive'))
      ..writeAsStringSync('#!/bin/sh\nexit 1\n');
    if (!Platform.isWindows) {
      expect(Process.runSync('chmod', ['+x', hook.path]).exitCode, 0);
    }
    await expectLater(
        publish(op),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'rejection', 'hookRejected')));
    expect(http.paths.take(2), [
      'GET https://api.github.com/repos/fixture/demo',
      'POST https://api.github.com/user/repos'
    ]);
    expect(http.creations.single,
        {'name': 'demo', 'private': true, 'auto_init': false});
    expect(op.canRetry, isTrue);
    expect(op.residue, contains('已创建私有仓库 fixture/demo'));
    expect(op.residue, contains('本地提交'));
    expect(run(['remote', 'get-url', 'origin']), bare);
    final head = run(['rev-parse', 'HEAD']);
    expect(run(['for-each-ref', 'refs/heads'], remote: true), isEmpty);
    expect((await git.readStatus()).tracking.upstream, isNull);
    expect(
        run(['ls-tree', '-r', '--name-only', 'HEAD']), '.gitignore\nkeep.txt');
    expect(File(p.join(root, 'omit [1].txt')).readAsStringSync(), 'local');
    expect(run(['status', '--porcelain']), isEmpty);
    http.id = 43;
    await expectLater(publish(op), throwsA(isA<GitError>()));
    http.id = 42;
    http.private = false;
    await expectLater(publish(op), throwsA(isA<GitError>()));
    http.private = true;
    final other = path('other.git');
    run(['init', '--bare', '-q', other]);
    run(['remote', 'set-url', '--push', 'origin', other]);
    await expectLater(
        publish(op),
        throwsA(isA<GitError>().having(
            (e) => e.message, 'changed origin', contains('origin 地址不匹配'))));
    expect(run(['remote', 'get-url', '--push', 'origin']), other);
    run(['config', '--unset', 'remote.origin.pushurl']);
    hook.deleteSync();
    final url = await publish(op);
    expect(url.toString(), 'https://github.com/fixture/demo');
    expect(http.creations.length, 1);
    expect(http.paths.last,
        'GET https://api.github.com/repos/fixture/demo/git/ref/heads/trunk');
    expect(http.readHead(), head);
    expect(run(['rev-parse', 'HEAD']), head);
    expect(run(['ls-tree', '-r', '--name-only', 'HEAD'], remote: true),
        '.gitignore\nkeep.txt');
    expect((await git.readStatus()).tracking.upstream, 'origin/trunk');
  });

  test(
      'existing branch publishes committed history only, preserves dirty files',
      () async {
    run(['init', '-q', '-b', 'feat/topic']);
    run(['add', 'keep.txt']);
    run(['commit', '-qm', 'original']);
    final head = run(['rev-parse', 'HEAD']);
    File(p.join(root, 'keep.txt')).writeAsStringSync('not committed');
    http.private = false;
    http.readHead =
        () => run(['rev-parse', 'refs/heads/feat/topic'], remote: true);
    final op = await operation(selected: {});
    await publish(op);
    expect(http.creations.single,
        {'name': 'demo', 'private': false, 'auto_init': false});
    expect(http.readHead(), head);
    expect(File(p.join(root, 'keep.txt')).readAsStringSync(), 'not committed');
    expect((await git.readStatus()).tracking.upstream, 'origin/feat/topic');
    await expectLater(operation(), throwsA(isA<GitError>()));
  });

  test('existing ignore is honored and stale remote head is never success',
      () async {
    final ignore = File(p.join(root, '.gitignore'))
      ..writeAsStringSync('omit*\n');
    final op =
        await operation(selected: {'.gitignore', 'keep.txt', 'omit [1].txt'});
    http.readHead = () => 'b' * 40;
    await expectLater(
        publish(op),
        throwsA(isA<GitError>()
            .having((e) => e.message, 'sha', contains('GitHub'))));
    expect(ignore.readAsStringSync(), 'omit*\n');
    expect(run(['ls-tree', '-r', '--name-only', 'HEAD'], remote: true),
        '.gitignore\nkeep.txt');
    http.readHead = () => run(['rev-parse', 'HEAD'], remote: true);
    await publish(op);
    expect(http.creations.length, 1);
  });

  test(
      'pre-existing origin blocks creation and retains the existing destination',
      () async {
    run(['init', '-q', '-b', 'trunk']);
    run(['add', 'keep.txt']);
    run(['commit', '-qm', 'local']);
    run(['remote', 'add', 'origin', bare]);
    await expectLater(
        operation(),
        throwsA(isA<GitError>()
            .having((e) => e.message, 'origin', contains('已存在 origin'))));
    expect(http.creations, isEmpty);
    expect(run(['remote', 'get-url', 'origin']), bare);
    expect(run(['for-each-ref', 'refs/heads'], remote: true), isEmpty);
  });

  for (final status in [403, 422, 503]) {
    test(
        'creation $status leaves local source untouched and never repeats POST',
        () async {
      http.status = status;
      final op = await operation();
      await expectLater(
          publish(op),
          throwsA(status == 422
              ? isA<GitHubCreationRejected>()
              : equals(status == 403
                  ? GitHubAuthFailure.denied
                  : GitHubAuthFailure.unavailable)));
      expect(op.canRetry, isFalse);
      await expectLater(publish(op), throwsA(isA<GitError>()));
      expect(http.creations.length, 1);
      expect(Directory(root).listSync().length, 2);
    });
  }
  test('duplicate, cancelled and stale selections trigger no creation',
      () async {
    final op = await operation();
    http.created = true;
    await expectLater(
        publish(op),
        throwsA(isA<GitError>()
            .having((e) => e.message, 'duplicate', contains('已存在'))));
    http.created = false;
    await expectLater(
        publish(op, current: () => false), throwsA(isA<GitError>()));
    File(p.join(root, 'new')).writeAsStringSync('late');
    await expectLater(publish(op), throwsA(isA<GitError>()));
    expect(http.creations, isEmpty);
    expect(Directory(p.join(root, '.git')).existsSync(), isFalse);
  });

  testWidgets(
      'palette, owner, name, visibility and file picker cancel without writes',
      (t) async {
    late CommandService commands;
    t.view.physicalSize = const Size(1440, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(() async {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(t, temp);
    });
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autoRepositoryDetection': false,
      'git.autorefresh': false,
      'git.autofetch': false,
      'github.gitProtocol': 'ssh'
    }));
    await t.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: root,
            autoLsp: false,
            gitHubAccounts: provider,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: SessionStore(path: path('session.json')),
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            onCommandServiceReady: (value) => commands = value)));
    await t.pumpAndSettle();
    Future<void> wait(bool Function() done, String reason) async {
      for (int i = 0; i < 350 && !done(); i++) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 60));
      }
      expect(done(), isTrue, reason: reason);
      await t.pumpAndSettle();
    }

    Future<void> tap(String text) async {
      await wait(() => find.text(text).evaluate().isNotEmpty, text);
      await t.tap(find.text(text).last);
      await t.pumpAndSettle();
    }

    await wait(
        () => commands.byId('github.publish') != null, 'published command');
    expect(commands.byId('github.publish')?.showInPalette, isTrue);
    var finished = false;
    final action =
        commands.execute('github.publish').whenComplete(() => finished = true);
    await tap('读取 GitHub CLI 账户');
    await tap('@fixture');
    expect(find.text('fixture/demo · SSH'), findsOneWidget);
    expect(find.text('创建私有仓库并推送'), findsOneWidget);
    await t.enterText(
        find.byKey(const ValueKey('github-publish-name')), ' New Name! ');
    await t.pumpAndSettle();
    expect(find.text('fixture/New-Name- · SSH'), findsOneWidget);
    await tap('私有仓库');
    await tap('omit [1].txt');
    await tap('keep.txt');
    expect(
        t
            .widget<FilledButton>(
                find.byKey(const ValueKey('github-publish-confirm')))
            .onPressed,
        isNull);
    await tap('取消');
    await wait(() => finished, 'cancelled publication');
    expect(await action, CommandExecutionStatus.executed);
    expect(Directory(root).listSync().length, 2);
    expect(http.creations, isEmpty);
  });
}
