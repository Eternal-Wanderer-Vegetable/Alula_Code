import 'dart:async';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/github_account_dialog.dart';
import 'package:alula_app/git/github_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const marker = 'SYNTHETIC-answer';
  late List<List<String>> calls;
  late List<GitHubAuthFailure> failures;
  late List<String?> choices;
  late bool allowed;
  late GitHubCliAccounts provider;
  late GitHubGitAuth auth;
  late int manual;
  String? account;
  Object? reject;
  Completer<void>? wait;

  GitAskpassPrompt request(String kind,
          {Object? command,
          String host = 'github.com',
          bool https = true,
          bool terminal = false,
          Completer<void>? closed}) =>
      GitAskpassPrompt(
          root: 'repo',
          pid: 123,
          kind: kind,
          host: host,
          closed: (closed ?? Completer<void>()).future,
          https: https,
          terminal: terminal,
          operation: command ?? Object());
  setUp(() {
    allowed = true;
    calls = [];
    manual = 0;
    account = null;
    reject = null;
    wait = null;
    choices = ['alice'];
    failures = [];
    provider = GitHubCliAccounts(run: (args) async {
      calls.add(args);
      if (reject != null) throw reject!;
      if (args[1] == 'status') return '["alice","bad:name","bob","alice"]';
      return '$marker-${args.last}';
    }, identity: (session) async {
      await wait?.future;
      return {'login': account ?? session.login, 'id': 11};
    });
    auth = GitHubGitAuth(
        provider: provider,
        allowed: (_) => allowed,
        choose: (_) async => choices.removeAt(0),
        manual: (_) async {
          manual++;
          return 'manual';
        },
        failure: failures.add);
  });

  test(
      'window settings ignore the deprecated key and format generated URLs only',
      () {
    final values = <String, Object?>{'git.githubAuthentication': false};
    GitHubGitSettings settings() => GitHubGitSettings((k) => values[k]);
    expect(settings().authentication, isTrue);
    expect(settings().remote('team/repo'), 'https://github.com/team/repo.git');
    values['github.gitAuthentication'] = false;
    values['github.gitProtocol'] = 'ssh';
    expect(settings().authentication, isFalse);
    expect(settings().remote('team/repo'), 'git@github.com:team/repo.git');
    expect(() => settings().remote('team/..'), throwsFormatException);
  });

  test('only explicit, host-bound HTTPS challenges can request an account',
      () async {
    for (final r in [
      request('password', terminal: true),
      request('password', https: false),
      request('username', host: 'api.github.com'),
      request('password', host: 'github.com:8443'),
      request('password', host: 'github.com.example'),
      request('passphrase'),
      request('confirm')
    ]) {
      expect(await auth.prompt(r), 'manual');
    }
    allowed = false;
    expect(await auth.prompt(request('password')), 'manual');
    expect(calls, isEmpty);
    expect(choices, ['alice']);
    expect(manual, 8);
  });

  test(
      'two overlapping commands with the same PID never share accounts or cache credentials',
      () async {
    final a = Object(), b = Object();
    choices = ['alice', 'bob', 'alice'];
    expect(await auth.prompt(request('username', command: a)), 'alice');
    expect(await auth.prompt(request('username', command: b)), 'bob');
    expect(calls, isEmpty);
    expect(await auth.prompt(request('password', command: b)), '$marker-bob');
    expect(await auth.prompt(request('password', command: a)), '$marker-alice');
    expect(await auth.prompt(request('password', host: 'GITHUB.COM:443')),
        '$marker-alice');
    expect(calls.map((args) => args.last), ['bob', 'alice', 'alice']);
    for (final args in calls) {
      expect(args.take(5),
          ['auth', 'token', '--hostname', 'github.com', '--user']);
    }
    expect(manual, 0);
  });

  test(
      'cancel, manual input and revocation before password never invoke the CLI',
      () async {
    final a = Object(), b = Object();
    choices = [null, '', 'bob'];
    expect(await auth.prompt(request('username')), isNull);
    expect(await auth.prompt(request('username', command: a)), 'manual');
    expect(await auth.prompt(request('password', command: a)), 'manual');
    expect(await auth.prompt(request('username', command: b)), 'bob');
    allowed = false;
    expect(await auth.prompt(request('password', command: b)), isNull);
    expect(calls, isEmpty);
    expect(manual, 2);
  });

  test(
      'changed, denied and malformed sessions fail closed without relaying output',
      () async {
    account = 'other';
    choices = ['alice', 'alice', 'alice'];
    expect(await auth.prompt(request('password')), isNull);
    reject = GitHubAuthFailure.denied;
    expect(await auth.prompt(request('password')), isNull);
    reject = StateError(marker);
    expect(await auth.prompt(request('password')), isNull);
    expect(failures, [
      GitHubAuthFailure.expired,
      GitHubAuthFailure.denied,
      GitHubAuthFailure.unavailable
    ]);
    expect(failures.join(), isNot(contains(marker)));
    expect(manual, 0);
  });

  test('a cancelled operation cannot consume a late verified session',
      () async {
    final closed = Completer<void>();
    wait = Completer<void>();
    final reply = auth.prompt(request('password', closed: closed));
    await Future<void>.delayed(Duration.zero);
    expect(calls, hasLength(1));
    closed.complete();
    wait!.complete();
    expect(await reply, isNull);
    expect(failures, isEmpty);
  });

  test(
      'account discovery filters malformed and duplicate names and never requests scopes',
      () async {
    expect(await provider.accounts(), ['alice', 'bob']);
    expect(calls.single.take(6),
        ['auth', 'status', '--hostname', 'github.com', '--json', 'hosts']);
    final session = await provider.authorize('bob');
    expect(session.toString(), isNot(contains(marker)));
    session.close();
    await expectLater(
        session.read('/user'), throwsA(GitHubAuthFailure.expired));
  });

  testWidgets(
      'consent precedes discovery, missing provider can retry, selection and close are explicit',
      (tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    })));
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    Future<String?> open({Future<void>? closed}) =>
        GitHubAccountDialog.pick(context, provider, 'HTTPS Git',
            manual: true, closed: closed);
    final cancelled = open();
    await tester.pumpAndSettle();
    await tap('取消');
    expect(await cancelled, isNull);
    expect(calls, isEmpty);
    reject = GitHubAuthFailure.missing;
    final picked = open();
    await tester.pumpAndSettle();
    await tap('读取 GitHub CLI 账户');
    expect(find.textContaining('未找到 GitHub CLI'), findsOneWidget);
    reject = null;
    await tap('重试');
    await tap('@bob');
    expect(await picked, 'bob');
    expect(calls.every((args) => args[1] == 'status'), isTrue);
    final closed = Completer<void>();
    final abandoned = open(closed: closed.future);
    await tester.pumpAndSettle();
    closed.complete();
    await tester.pumpAndSettle();
    expect(await abandoned, isNull);
    expect(find.byType(GitHubAccountDialog), findsNothing);
  });
}
