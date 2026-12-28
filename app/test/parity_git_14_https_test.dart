import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_askpass.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_installation.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:alula_app/git/github_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  final core = AlulaCore.load();
  const fixtures = '../tools/vscode-parity/fixtures/git-14';
  late Directory scratch;
  late Process endpoint;
  late StreamIterator<String> replies;
  late Map data;
  late String launcher;
  late GitOutput output;

  Future<Map> receive() async {
    if (!await replies.moveNext().timeout(const Duration(seconds: 30))) {
      throw StateError('HTTPS fixture stopped');
    }
    return jsonDecode(replies.current) as Map;
  }

  String root(String id) => data[id]['root'] as String;
  String url(String id) => data[id]['url'] as String;
  String sha(String id) => data[id]['sha'] as String;
  String host(String id) => Uri.parse(url(id)).authority;

  Future<void> configure(String id, String helper,
      {bool reject = false, bool badCA = false}) async {
    endpoint.stdin.writeln(jsonEncode(
        {'repo': id, 'helper': helper, 'reject': reject, 'badCA': badCA}));
    expect((await receive())['ok'], isTrue);
  }

  List<String> events(String id) => File(data['events'] as String)
      .readAsLinesSync()
      .map((line) => jsonDecode(line) as Map)
      .where((entry) => entry['repo'] == id)
      .map((entry) => entry['event'] as String)
      .toList();

  void safe(String value) {
    for (final marker in [
      'fixture-',
      'https://',
      'Authorization:',
      'GIT_ASKPASS',
      'credential.helper',
      scratch.path
    ]) {
      expect(value.contains(marker), isFalse, reason: 'sensitive diagnostic');
    }
  }

  GitCli client(String id, Future<String?> Function(GitAskpassPrompt) prompt) {
    final owner = AlulaGitRunner(core,
        askpass: GitAskpass(enabled: (_) => true, prompt: prompt));
    addTearDown(owner.close);
    return GitCli(
        root: root(id),
        commands: owner,
        output: output,
        resolveInstallation: () async =>
            GitInstallation('available', path: launcher));
  }

  Future<void> fails(Future<String?> attempt, String category) async {
    try {
      await attempt;
      fail('A failed read returned a branch result');
    } on GitError catch (e) {
      safe(e.toString());
      expect(e.diagnostic, category);
      expect(output.rows.last.message, gitDiagnostic(category));
      expect(output.rows.last.state, '失败');
    }
  }

  setUpAll(() async {
    scratch = Directory.systemTemp.createTempSync('alula-https-');
    launcher = p.join(
        scratch.path, Platform.isWindows ? 'git-isolated.exe' : 'git-isolated');
    final build = await Process.run('rustc',
        ['--edition', '2021', '$fixtures/https_git.rs', '-o', launcher]);
    expect(build.exitCode, 0, reason: build.stderr.toString());
    final folder = Directory(p.join(scratch.path, '测试 👨‍💻'))..createSync();
    // On Unix, Dart's waitpid(-1) for a long-lived child can reap the
    // supervisor's Git process first. Own the fixture via its pipes instead.
    endpoint = await Process.start(Platform.isWindows ? 'python' : 'python3',
        ['-I', '-S', '-B', '$fixtures/https_server.py', folder.path],
        mode: Platform.isWindows
            ? ProcessStartMode.normal
            : ProcessStartMode.detachedWithStdio);
    unawaited(endpoint.stderr.drain<void>());
    replies = StreamIterator(endpoint.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter()));
    data = await receive();
    expect(sha('a'), isNot(sha('b')));
    expect(File(p.join(folder.path, 'private.key')).existsSync(), isFalse);
  });

  tearDownAll(() async {
    endpoint.stdin.writeln('stop');
    await endpoint.stdin.close();
    expect(await receive(), {'stopped': true});
    const timeout = Duration(seconds: 10);
    expect(await replies.moveNext().timeout(timeout), isFalse);
    await replies.cancel();
    if (Platform.isWindows) {
      expect(await endpoint.exitCode.timeout(timeout), 0);
    }
    for (final pem in ['local.pem', 'wrong.pem']) {
      expect(File(p.join(p.dirname(root('a')), pem)).existsSync(), isFalse);
    }
    await scratch.delete(recursive: true);
  });

  setUp(() {
    output = GitOutput()..configure(['ls-remote']);
  });
  tearDown(() {
    expect(output.running, isEmpty);
    safe(output.exportDiagnostics());
    expect(
        output.rows.every((r) => r.command == 'ls-remote' && r.stdout == null),
        isTrue);
    expect(
        core.runtime.processSnapshot().any((r) =>
            r.kind == 'git' && [root('a'), root('b')].contains(r.workspace)),
        isFalse);
    output.dispose();
  });

  test(
      'credential helper precedes prompts in manual and silent reads; empty is a real missing branch',
      () async {
    expect(core.abiVersion, expectedAbiVersion);
    expect(() => AlulaCore.validateAbiVersion(125), throwsStateError);
    expect(() => AlulaCore.validateAbiVersion(127), throwsStateError);
    final prompts = <String>[];
    final git = client('a', (r) async {
      prompts.add(r.kind);
      return null;
    });
    await configure('a', 'valid');
    for (final interactive in [true, false]) {
      final start = events('a').length;
      expect(
          await git.readHttpsBranch(url('a'), 'main', interactive: interactive),
          sha('a'));
      expect(events('a').skip(start),
          containsAllInOrder(['challenge', 'get', 'accepted', 'store']));
    }
    expect(await git.readHttpsBranch(url('a'), 'missing', interactive: true),
        isNull);
    expect(prompts, isEmpty);
  });

  test(
      'expired credential is erased once, a new explicit read obtains fresh credentials',
      () async {
    final prompts = <String>[];
    final operations = <Object?>[];
    final git = client('a', (r) async {
      expect(r.https, isTrue);
      operations.add(r.operation);
      prompts.add(r.kind);
      return r.kind == 'username' ? 'fixture-user-a' : 'fixture-pass-a';
    });
    await configure('a', 'expired');
    final start = events('a').length;
    await fails(git.readHttpsBranch(url('a'), 'main', interactive: true),
        'authentication');
    expect(events('a').skip(start), ['challenge', 'get', 'rejected', 'erase']);
    expect(prompts, isEmpty);
    await configure('a', 'empty');
    expect(await git.readHttpsBranch(url('a'), 'main', interactive: true),
        sha('a'));
    expect(prompts, ['username', 'password']);
    expect(operations.first, isNotNull);
    expect(operations.last, same(operations.first));
    expect(events('a').skip(start + 4),
        containsAllInOrder(['challenge', 'get', 'accepted', 'store']));
    prompts.clear();
    await configure('a', 'username', reject: true);
    final before = events('a').length;
    await fails(git.readHttpsBranch(url('a'), 'main', interactive: true),
        'authentication');
    expect(prompts, ['password']);
    expect(events('a').skip(before), ['challenge', 'get', 'rejected', 'erase']);
    await configure('a', 'username');
    expect(await git.readHttpsBranch(url('a'), 'main', interactive: true),
        sha('a'));
    expect(prompts, ['password', 'password']);
  });

  test(
      'silent read, cancellation and certificate failure never fall back to another prompt',
      () async {
    final prompts = <String>[];
    final git = client('b', (r) async {
      prompts.add(r.kind);
      return null;
    });
    await configure('b', 'empty');
    final start = events('b').length;
    await fails(git.readHttpsBranch(url('b'), 'main', interactive: false),
        'interactionRequired');
    expect(events('b').skip(start), ['challenge', 'get']);
    expect(prompts, isEmpty);
    await expectLater(
        git.readHttpsBranch(url('b'), 'main', interactive: true),
        throwsA(isA<GitRunFailure>()
            .having((e) => e.status, 'status', 'cancelled')));
    expect(prompts, ['username']);
    expect(events('b').skip(start + 2), ['challenge', 'get']);
    expect(output.rows.last.state, '已取消');
    final before = events('b').length;
    await configure('b', 'valid', badCA: true);
    await fails(git.readHttpsBranch(url('b'), 'main', interactive: true),
        'certificate');
    expect(events('b'), hasLength(before));
    await configure('b', 'valid');
    expect(await git.readHttpsBranch(url('b'), 'main', interactive: true),
        sha('b'));
    expect(prompts, ['username']);
  });

  test(
      'two hosts and roots keep concurrent challenges, PIDs and results separate',
      () async {
    final pending = <String, Completer<String?>>{};
    final requests = <String, GitAskpassPrompt>{};
    final both = Completer<void>();
    final jobs = <String, Future<String?>>{};
    for (final id in ['a', 'b']) {
      await configure(id, 'username');
      final git = client(id, (r) {
        if (pending.containsKey(id)) return Future.value();
        requests[id] = r;
        final reply = pending[id] = Completer<String?>();
        if (pending.length == 2) both.complete();
        return reply.future;
      });
      jobs[id] = git.readHttpsBranch(url(id), 'main', interactive: true);
    }
    await both.future.timeout(const Duration(seconds: 12));
    expect(requests.values.map((r) => r.pid).toSet(), hasLength(2));
    expect(output.running, hasLength(2));
    for (final id in ['b', 'a']) {
      final r = requests[id]!;
      expect(r.root, root(id));
      expect(r.host, host(id));
      expect(r.kind, 'password');
      pending[id]!.complete('fixture-pass-$id');
      expect(await jobs[id], sha(id));
      await r.closed;
      if (id == 'b') expect(output.running.single.cancellable, isTrue);
    }
    expect(output.rows.map((r) => output.rootFor(r.repository)),
        [root('b'), root('a')]);
  });

  test(
      'synthetic GitHub account, cancellation, rejection and expiry over a real local Git challenge',
      () async {
    var mode = 'allow';
    final failures = <GitHubAuthFailure>[];
    final auth = GitHubGitAuth(
      provider: GitHubCliAccounts(
        run: (_) async => mode == 'reject' ? 'wrong' : 'fixture-pass-a',
        identity: (_) async {
          if (mode == 'expired') throw GitHubAuthFailure.expired;
          return {'login': 'fixture-user-a', 'id': 1};
        },
      ),
      allowed: (_) => true,
      choose: (_) async => mode == 'cancel' ? null : 'fixture-user-a',
      manual: (_) async => fail('unexpected manual prompt'),
      failure: failures.add,
    );
    // Only the synthetic provider sees the stand-in hostname. Network,
    // certificate verification and Git remain bound to the local fixture.
    final git = client('a', (r) {
      expect(r.host, host('a'));
      return auth.prompt(GitAskpassPrompt(
          root: r.root,
          pid: r.pid,
          kind: r.kind,
          closed: r.closed,
          https: r.https,
          operation: r.operation,
          host: 'github.com'));
    });
    Future<String?> read() =>
        git.readHttpsBranch(url('a'), 'main', interactive: true);
    await configure('a', 'empty');
    expect(await read(), sha('a'));
    mode = 'reject';
    await configure('a', 'empty');
    await fails(read(), 'authentication');
    for (final decision in ['expired', 'cancel']) {
      mode = decision;
      await configure('a', 'empty');
      final start = events('a').length;
      await expectLater(
          read(),
          throwsA(isA<GitRunFailure>()
              .having((e) => e.status, 'status', 'cancelled')));
      expect(events('a').skip(start), ['challenge', 'get']);
    }
    expect(failures, [GitHubAuthFailure.expired]);
    expect(
        Process.runSync('git', ['-C', root('a'), 'status', '--porcelain'])
            .exitCode,
        0);
  });

  test('a local URL rewrite must not send a read to the other host', () async {
    await configure('a', 'valid');
    final git = client('a', (_) async => null);
    final cfg = File(p.join(root('a'), '.git', 'config'));
    final original = cfg.readAsBytesSync();
    final start = events('b').length;
    try {
      cfg.writeAsStringSync(
          '\n[url "${url('b')}"]\n\tinsteadOf = ${url('a')}\n',
          mode: FileMode.append);
      // A Git version may prefer the explicit command-scoped exact match.
      // Otherwise its local --get-url preflight must refuse the changed URL.
      try {
        expect(await git.readHttpsBranch(url('a'), 'main', interactive: true),
            sha('a'));
      } on GitRunFailure catch (e) {
        expect(e.status, 'unavailable');
      }
      expect(events('b'), hasLength(start));
    } finally {
      cfg.writeAsBytesSync(original);
    }
    expect(await git.readHttpsBranch(url('a'), 'main', interactive: true),
        sha('a'));
  });

  test(
      'reject ambiguous targets, inline credentials and patterns before dispatch',
      () async {
    final git = client('a', (_) async => null);
    final start = events('a').length;
    for (final target in [
      url('a').replaceFirst('https://', 'https://fixture-user:fixture-pass@'),
      url('a').replaceFirst('https://', 'http://'),
      url('a').replaceFirst('https://', 'https://@'),
      '${url('a')}?access_token=fixture-pass',
      '${url('a')}#fixture-password',
      '${url('a')}/../a.git',
      'file:///fixture.git',
      '--upload-pack=invalid',
    ]) {
      await expectLater(git.readHttpsBranch(target, 'main', interactive: true),
          throwsA(isA<GitError>()));
    }
    for (final branch in [
      '-x',
      'm*',
      '..',
      'bad\r\nname',
      'a/.hidden',
      'bad@{x}',
      'bad\\x'
    ]) {
      await expectLater(
          git.readHttpsBranch(url('a'), branch, interactive: true),
          throwsA(isA<GitError>()));
    }
    expect(events('a'), hasLength(start));
    expect(output.rows, isEmpty);
  });

  testWidgets(
      'HTTPS read displays the precise host and port, never the supplied username',
      (tester) async {
    await tester.runAsync(() => configure('a', 'username'));
    final controller = GitAskpassController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Stack(children: [GitAskpassPanel(controller: controller)]))));
    final git = client('a', controller.prompt);
    final read = git.readHttpsBranch(url('a'), 'main', interactive: true);
    Future<void> until(bool Function() condition) async {
      for (var i = 0; i < 180; i++) {
        if (condition()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 45)));
        await tester.pump(const Duration(milliseconds: 110));
      }
      fail('Timed out waiting for HTTPS UI');
    }

    final input = find.byKey(const ValueKey('git-askpass-input'));
    await until(() => input.evaluate().isNotEmpty);
    expect(find.text('目标 ${host('a')}'), findsOneWidget);
    expect(find.textContaining('fixture-'), findsNothing);
    await tester.enterText(input, 'fixture-pass-a');
    await tester.tap(find.byKey(const ValueKey('git-askpass-submit')));
    await until(() => output.running.isEmpty);
    expect(await read, sha('a'));
    expect(controller.pendingCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
