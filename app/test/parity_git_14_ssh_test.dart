import 'dart:async';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_askpass.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_installation.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  const host = '127.0.0.1:23333';
  const url = 'ssh://git@$host/repo.git';
  const answer = 'fixture-private';
  final fingerprint = 'SHA256:${'A' * 43}';
  final sha = 'b' * 40;
  final core = AlulaCore.load();
  late Directory scratch;
  late String launcher;
  late GitOutput output;

  GitCli client(Future<String?> Function(GitAskpassPrompt) prompt) {
    final runner = AlulaGitRunner(core,
        askpass: GitAskpass(enabled: (_) => true, prompt: prompt));
    addTearDown(runner.close);
    return GitCli(
        root: scratch.path,
        output: output,
        commands: runner,
        resolveInstallation: () async =>
            GitInstallation('available', path: launcher));
  }

  void safe(String value) {
    for (final marker in [
      url,
      host,
      answer,
      'hidden-key',
      'SSH_ASKPASS',
      'git@',
      scratch.path,
      fingerprint
    ]) {
      expect(value.contains(marker), isFalse, reason: 'private SSH data');
    }
  }

  setUpAll(() async {
    scratch = Directory.systemTemp.createTempSync('alula-ssh-');
    launcher = p.join(
        scratch.path, Platform.isWindows ? 'ssh-probe.exe' : 'ssh-probe');
    final build = await Process.run('rustc', [
      '--edition',
      '2021',
      '../tools/vscode-parity/fixtures/git-14/ssh_probe.rs',
      '-o',
      launcher
    ]);
    expect(build.exitCode, 0, reason: build.stderr.toString());
  });
  tearDownAll(() => scratch.delete(recursive: true));
  setUp(() => output = GitOutput()..configure(['ls-remote']));
  tearDown(() {
    expect(output.running, isEmpty);
    safe(output.exportDiagnostics());
    expect(output.rows.every((row) => row.stdout == null), isTrue);
    expect(
        core.runtime
            .processSnapshot()
            .any((r) => r.kind == 'git' && r.workspace == scratch.path),
        isFalse);
    output.dispose();
  });

  Future<void> fails(Future<String?> read, String category) async {
    try {
      await read;
      fail('rejected SSH read must not return a result');
    } on GitError catch (e) {
      safe(e.toString());
      expect(e.diagnostic, category);
      expect(output.rows.last.state, '失败');
      expect(output.rows.last.message, gitDiagnostic(category));
    }
  }

  test('first host and key prompt share one owner, existing agent is silent',
      () async {
    final requests = <GitAskpassPrompt>[];
    final git = client((r) async {
      requests.add(r);
      return r.kind == 'confirm' ? 'yes' : answer;
    });
    Future<String?> read(String name, {bool manual = true}) =>
        git.readSshBranch(url, name, interactive: manual);
    expect(await read('first'), sha);
    expect(requests.map((r) => r.kind), ['confirm', 'passphrase']);
    expect(requests.map((r) => r.pid).toSet(), hasLength(1));
    expect(requests.first.fingerprint, fingerprint);
    expect(requests.last.fingerprint, isEmpty);
    for (final r in requests) {
      expect(r.host, host);
      expect(r.root, scratch.path);
      await r.closed;
    }
    requests.clear();
    expect(await read('known'), sha);
    expect(requests.single.kind, 'passphrase');
    requests.clear();
    expect(await read('agent'), sha);
    expect(await read('agent', manual: false), sha);
    expect(await read('missing'), isNull);
    expect(requests, isEmpty);
  });

  test(
      'decline, changed host, access denial and network failures stay distinct',
      () async {
    final prompts = <String>[];
    final git = client((r) async {
      prompts.add(r.kind);
      return 'no';
    });
    for (final e in {
      'first': 'hostKeyRejected',
      'mismatch': 'hostKeyMismatch',
      'denied': 'authentication',
      'offline': 'cannotConnect'
    }.entries) {
      await fails(git.readSshBranch(url, e.key, interactive: true), e.value);
    }
    expect(prompts, ['confirm']);
    expect(gitDiagnostic('hostKeyMismatch'), contains('主机密钥'));
    expect(gitDiagnostic('hostKeyRejected'), contains('未获确认'));
  });

  test('cancel the passphrase, block repeated prompts, then read with an agent',
      () async {
    final prompts = <String>[];
    final git = client((r) async {
      prompts.add(r.kind);
      return prompts.length == 1 ? null : answer;
    });
    await expectLater(
        git.readSshBranch(url, 'known', interactive: true),
        throwsA(isA<GitRunFailure>()
            .having((e) => e.status, 'status', 'cancelled')));
    expect(output.rows.last.state, '已取消');
    await fails(
        git.readSshBranch(url, 'repeat', interactive: true), 'authentication');
    expect(await git.readSshBranch(url, 'agent', interactive: false), sha);
    expect(prompts, ['passphrase', 'passphrase']);
  });

  test('reject credentials, URL options and ref patterns before dispatch',
      () async {
    final git = client((_) async => null);
    for (final target in [
      'ssh://git:$answer@$host/repo.git',
      'ssh://-F@$host/repo.git',
      'ssh://@$host/repo.git',
      'git@$host:repo.git',
      'file:///repo.git',
      'ssh://git@$host/../repo.git',
      'ssh://git@$host/a%2fb',
      'ssh://git@127.0.0.1:0/repo.git',
      'ssh://git@127.0.0.1:65536/repo.git',
      '$url?key=$answer',
      '$url#main',
      '$url\r\n'
    ]) {
      await expectLater(git.readSshBranch(target, 'main', interactive: true),
          throwsA(isA<GitError>()));
    }
    for (final ref in ['-v', 'a/../b', '*', 'bad\nref']) {
      await expectLater(git.readSshBranch(url, ref, interactive: true),
          throwsA(isA<GitError>()));
    }
    expect(output.rows, isEmpty);
  });

  testWidgets('only an identified host with a fingerprint can be confirmed',
      (tester) async {
    final owner = GitAskpassController();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Stack(children: [GitAskpassPanel(controller: owner)]))));
    addTearDown(owner.dispose);
    Future<String?> show(String target, String hash) =>
        owner.prompt(GitAskpassPrompt(
            root: scratch.path,
            kind: 'confirm',
            pid: 100,
            host: target,
            fingerprint: hash,
            closed: Completer<void>().future));
    final yes = find.byKey(const ValueKey('git-askpass-yes'));
    for (final (target, hash) in [
      (host, 'Are'),
      ('git@$host', fingerprint),
      (host, '')
    ]) {
      final result = show(target, hash);
      await tester.pump();
      expect(tester.widget<FilledButton>(yes).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('git-askpass-no')));
      await tester.pump();
      expect(await result, 'no');
    }
    final confirm = show(host, fingerprint);
    await tester.pump();
    expect(find.text('确认 SSH 主机身份'), findsOneWidget);
    expect(find.text('目标 $host'), findsOneWidget);
    expect(find.textContaining(fingerprint), findsOneWidget);
    expect(tester.widget<FilledButton>(yes).onPressed, isNotNull);
    tester
        .widget<TextButton>(find.byKey(const ValueKey('git-askpass-cancel')))
        .focusNode!
        .requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(await confirm, isNull);
    expect(owner.pendingCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
