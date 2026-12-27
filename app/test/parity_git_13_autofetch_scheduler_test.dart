import 'dart:async';

import 'package:alula_app/git/git_autofetch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ok = GitAutoFetchOutcome.success;
  const denied = GitAutoFetchOutcome.authenticationFailed;
  const second = Duration(seconds: 1);
  late GitAutoFetchScheduler scheduler;
  late List<(String, bool)> calls;
  late List<String> cancelled;
  late Set<String> busy;
  late Future<GitAutoFetchOutcome> Function(String, bool Function()) run;

  setUp(() {
    calls = [];
    cancelled = [];
    busy = {};
    run = (_, __) async => ok;
    scheduler = GitAutoFetchScheduler(
      busy: busy.contains,
      cancel: cancelled.add,
      fetch: (root, all, current) {
        calls.add((root, all));
        return run(root, current);
      },
    );
  });

  testWidgets('delay starts on completion and reconfiguration keeps one timer',
      (tester) async {
    for (final disabled in [null, false, 'true', 'invalid', 1]) {
      scheduler.configure('a', mode: disabled, period: 1);
      await tester.pump();
    }
    expect(calls, isEmpty);
    final first = Completer<GitAutoFetchOutcome>();
    run = (_, __) => first.future;
    scheduler.configure('a', mode: true, period: null);
    await tester.pump();
    expect(calls, [('a', false)]);
    expect(scheduler.running('a'), isTrue);
    await tester.pump(const Duration(minutes: 10));
    expect(calls, hasLength(1));
    first.complete(ok);
    await tester.pump();
    expect(scheduler.running('a'), isFalse);
    for (var i = 0; i < 3; i++) {
      scheduler.configure('a', mode: 'all', period: 1.5);
      scheduler.idle();
    }
    await tester.pump(const Duration(seconds: 179));
    expect(calls, hasLength(1));
    await tester.pump(second);
    expect(calls, [('a', false), ('a', true)]);
    await tester.pump(const Duration(milliseconds: 1499));
    expect(calls, hasLength(2));
    await tester.pump(const Duration(milliseconds: 1));
    expect(calls, hasLength(3));
    scheduler.dispose();
  });

  testWidgets('busy and unfocused roots sleep until an explicit wakeup',
      (tester) async {
    busy.add('a');
    scheduler.setFocused(false);
    scheduler.configure('a', mode: true, period: 2);
    scheduler.configure('b', mode: 'all', period: 3);
    await tester.pump();
    expect(calls, isEmpty);
    scheduler.setFocused(true);
    await tester.pump();
    expect(calls, [('b', true)]);
    scheduler.setFocused(false);
    await tester.pump(const Duration(days: 1));
    expect(calls, hasLength(1));
    scheduler.setFocused(true);
    scheduler.idle();
    scheduler.idle();
    await tester.pump();
    expect(calls, [('b', true), ('b', true)]);
    busy.clear();
    await tester.pump(second);
    expect(calls, hasLength(2));
    scheduler.idle();
    await tester.pump();
    expect(calls.last, ('a', false));
    scheduler.retain(['a']);
    await tester.pump(const Duration(seconds: 2));
    expect(calls, [('b', true), ('b', true), ('a', false), ('a', false)]);
    scheduler.dispose();
  });

  testWidgets('only explicit mode changes reset an authentication stop',
      (tester) async {
    run = (_, __) async => denied;
    scheduler.configure('a', mode: true, period: 1);
    await tester.pump();
    scheduler.configure('a', mode: true, period: 1);
    scheduler.configure('a', mode: true, period: 5);
    scheduler.setMetered(true);
    scheduler.setMetered(false);
    scheduler.setFocused(false);
    scheduler.setFocused(true);
    scheduler.idle();
    await tester.pump(const Duration(hours: 1));
    expect(calls, [('a', false)]);
    scheduler.configure('a', mode: 'all', period: 5);
    await tester.pump();
    expect(calls.last, ('a', true));
    scheduler.configure('a', mode: false, period: 5);
    scheduler.configure('a', mode: true, period: 5);
    await tester.pump();
    expect(calls, [('a', false), ('a', true), ('a', false)]);
    scheduler.dispose();
  });

  testWidgets('failures and cancellation wait a full period without spinning',
      (tester) async {
    run = (_, __) async => switch (calls.length) {
          1 => GitAutoFetchOutcome.failed,
          2 => throw StateError('offline'),
          _ => GitAutoFetchOutcome.cancelled,
        };
    scheduler.configure('a', mode: true, period: 0);
    await tester.pump();
    for (var i = 1; i <= 3; i++) {
      scheduler.idle();
      await tester.pump(const Duration(seconds: 179));
      expect(calls, hasLength(i));
      await tester.pump(second);
      expect(calls, hasLength(i + 1));
    }
    scheduler.dispose();
  });

  testWidgets('manual preemption waits for actual release and cancels once',
      (tester) async {
    final gate = Completer<GitAutoFetchOutcome>();
    late bool Function() live;
    run = (_, current) {
      live = current;
      return gate.future;
    };
    scheduler.configure('a', mode: true, period: 1);
    await tester.pump();
    expect(live(), isTrue);
    busy.add('a');
    var released = false;
    final done = scheduler.interrupt('a').then((_) => released = true);
    final again = scheduler.interrupt('a');
    await tester.pump(second);
    expect(released, isFalse);
    expect(cancelled, ['a']);
    expect(live(), isFalse);
    expect(scheduler.running('a'), isTrue);
    gate.complete(denied);
    await tester.pump();
    await done;
    await again;
    expect(released, isTrue);
    expect(scheduler.running('a'), isFalse);
    busy.clear();
    scheduler.idle();
    await tester.pump();
    expect(calls, hasLength(1));
    await tester.pump(second);
    expect(calls, hasLength(2));
    scheduler.dispose();
  });

  testWidgets('closing and reopening roots never overlaps a retiring job',
      (tester) async {
    final gate = Completer<GitAutoFetchOutcome>();
    final live = <String, bool Function()>{};
    run = (root, current) {
      live[root] = current;
      return gate.future;
    };
    for (final root in ['a', 'b', 'c']) {
      scheduler.configure(root, mode: true, period: 1);
    }
    await tester.pump();
    expect(calls, [('a', false), ('b', false)]);
    scheduler.retain(['b', 'c']);
    scheduler.configure('a', mode: 'all', period: 1);
    scheduler.configure('b', mode: false, period: 1);
    await tester.pump();
    expect(cancelled, ['a', 'b']);
    expect(live['a']!(), isFalse);
    expect(live['b']!(), isFalse);
    expect(calls, hasLength(2));
    run = (_, __) async => ok;
    gate.complete(denied);
    await tester.pump();
    expect(calls.skip(2), [('c', false), ('a', true)]);
    scheduler.dispose();
    scheduler.idle();
    scheduler.configure('a', mode: true, period: 1);
    await tester.pump(const Duration(minutes: 5));
    expect(calls, hasLength(4));
  });

  testWidgets('metered changes stop work, disposal cancels pending and active',
      (tester) async {
    var gate = Completer<GitAutoFetchOutcome>();
    run = (root, _) => root == 'a' ? gate.future : Future.value(ok);
    scheduler.configure('a', mode: true, period: 1);
    scheduler.configure('b', mode: true, period: 1);
    await tester.pump();
    scheduler.setMetered(true);
    scheduler.setMetered(true);
    await tester.pump(const Duration(hours: 1));
    expect(cancelled, ['a']);
    expect(calls, hasLength(2));
    scheduler.setMetered(false);
    await tester.pump();
    expect(calls.last, ('b', false));
    final old = gate;
    gate = Completer();
    old.complete(denied);
    await tester.pump();
    expect(calls, [('a', false), ('b', false), ('b', false), ('a', false)]);
    scheduler.dispose();
    scheduler.dispose();
    gate.complete(ok);
    await tester.pump(const Duration(hours: 1));
    expect(cancelled, ['a', 'a']);
    expect(scheduler.running('a'), isFalse);
    expect(calls, hasLength(4));
  });
}
