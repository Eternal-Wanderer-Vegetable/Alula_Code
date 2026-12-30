part of 'parity_ter_04_panel_test.dart';

void registerLifecycleTests() {
  Future<void> startJob(_Host host) async {
    final item = host.model.active!;
    await host.see(item, 'START-ONE');
    expect(
        await host.tester.runAsync(() => item.controller.hasChildProcesses()),
        isFalse);
    item.controller.send('child\r');
    await host.tester.runAsync(() async {
      final watch = Stopwatch()..start();
      while (!await item.controller.hasChildProcesses()) {
        if (watch.elapsed > const Duration(seconds: 10)) {
          fail('cmd job not found');
        }
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
    });
  }

  Future<void> confirm(_Host host, Future<void> Function() run,
      {required bool accept}) async {
    final tester = host.tester;
    late Future<void> pending;
    var settled = false;
    await tester.runAsync(() async {
      pending = run().whenComplete(() {
        settled = true;
      });
    });
    final dialog = find.byKey(const ValueKey('terminal-confirm'));
    for (var i = 0; i < 120 && dialog.evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 25));
    }
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    await tester.tap(accept
        ? find.byKey(const ValueKey('terminal-confirm-accept'))
        : find.text('取消').last);
    await tester.pumpAndSettle();
    // Window close awaits workbench futures created in the widget test zone
    // as well as real isolate / ConPTY futures. Allow both to advance.
    for (var i = 0; i < 400 && !settled; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect(settled, isTrue, reason: 'close did not finish');
    await tester.runAsync(() => pending);
    await tester.pumpAndSettle();
  }

  testWidgets('parity-ter-04-lifecycle panel kill waits only for a busy job',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {'terminal.integrated.confirmOnKill': 'panel'});
    await host.invoke(newTerminalCommand);
    final first = host.model.active!;
    await startJob(host);
    Future<void> kill() async {
      await host.commands.execute(closeTerminalCommand);
    }

    await confirm(host, kill, accept: false);
    expect(host.model.active, same(first));
    expect(host.model.focus.hasFocus, isTrue);
    expect(await tester.runAsync(() => alive(first.pid)), isTrue);
    await confirm(host, kill, accept: true);
    expect(await tester.runAsync(() => alive(first.pid)), isFalse);
    expect(host.commands.context['terminalViewShowing'], isFalse);
    await host.invoke(newTerminalCommand);
    await host.see(host.model.active!, 'START-ONE');
    await host.invoke(closeTerminalCommand);
    expect(find.byKey(const ValueKey('terminal-confirm')), findsNothing);
    expect(host.commands.context['terminalCount'], 0);
  });

  testWidgets(
      'parity-ter-04-lifecycle window veto and drain before native close',
      (tester) async {
    final host = _Host(tester);
    await host.mount(
        settings: {'terminal.integrated.confirmOnExit': 'hasChildProcesses'});
    await host.invoke(newTerminalCommand);
    final first = host.model.active!;
    await startJob(host);
    await host
        .invoke(newTerminalWithProfile, arguments: {'profileName': 'Beta'});
    final second = host.model.active!;
    final close =
        tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar)).closeWindow!;
    var attempts = 0;
    Future<void> request() => close(() async {
          expect(first.controller.closed, isTrue);
          expect(second.controller.closed, isTrue);
          expect(await alive(first.pid), isFalse);
          expect(await alive(second.pid), isFalse);
          attempts++;
        });
    await confirm(host, request, accept: false);
    expect(attempts, 0);
    expect(host.model.active, same(second));
    second.controller.send('okaftercancel\r');
    await host.see(second, 'TWO=okaftercancel');
    await confirm(host, request, accept: true);
    expect(attempts, 1);
  });

  testWidgets('parity-ter-04-lifecycle always prompts for an idle window',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {'terminal.integrated.confirmOnExit': 'always'});
    await host.invoke(newTerminalCommand);
    final old = host.model.active!;
    await host.see(old, 'START-ONE');
    final close =
        tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar)).closeWindow!;
    await confirm(
        host,
        () => close(() async {
              fail('cancel must veto close');
            }),
        accept: false);
    expect(host.model.active, same(old));
    await host
        .invoke(newTerminalWithProfile, arguments: {'profileName': 'Bad'});
    await tester.tap(find.byKey(const ValueKey('terminal-dismiss-error')));
    await tester.pumpAndSettle();
    expect(host.model.problem, isNull);
    expect(host.model.active, same(old));
    expect(await tester.runAsync(() => alive(old.pid)), isTrue);
    await host.invoke(closeTerminalCommand);
  });

  testWidgets('parity-ter-04-lifecycle relaunch reuses size but no old events',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    await host.invoke(newTerminalCommand);
    final old = host.model.active!;
    old.controller.send('OLD_ONLY\r');
    await host.see(old, 'ONE=OLD_ONLY');
    final screen = old.controller.screen;
    final size = 'SIZE=${screen.cols}x${screen.height}';
    await host.invoke(relaunchTerminalCommand);
    final next = host.model.active!;
    expect(next.id, old.id);
    expect(next.pid, isNot(old.pid));
    expect(await tester.runAsync(() => alive(old.pid)), isFalse);
    expect(old.controller.send('late'), isFalse);
    expect(next.controller.send('size\r'), isTrue);
    await host.see(next, size);
    expect(next.controller.screen.visibleText, isNot(contains('OLD_ONLY')));
    expect(next.controller.closed, isFalse);
    expect(host.commands.context['terminalCount'], 1);
    await host.invoke(killAllTerminalsCommand);
    expect(host.commands.context['terminalCount'], 0);
  });

  testWidgets(
      'parity-ter-04-lifecycle wait for a key and retry a failed launch',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {'terminal.integrated.hideOnLastClosed': false});
    await host.invoke(newTerminalWithProfile,
        arguments: {'profileName': 'Bad', 'waitOnExit': 'FINISHED'});
    expect(host.model.failed?.name, 'Bad');
    Directory(p.join(host.dir.path, 'absent')).createSync();
    await host.invoke(relaunchTerminalCommand);
    final current = host.model.active!;
    await host.see(current, 'DIR=absent');
    current.controller.send('q\r');
    await tester.runAsync(
        () => current.controller.done.timeout(const Duration(seconds: 10)));
    await tester.pumpAndSettle();
    expect(current.controller.exit?['code'], 17);
    expect(current.controller.send('late'), isFalse);
    expect(find.textContaining('FINISHED'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    expect(host.model.active, same(current));
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(host.model.items, isEmpty);
    expect(host.commands.context['terminalViewShowing'], isTrue);
    expect(find.byKey(const ValueKey('terminal-wait')), findsNothing);
  });

  testWidgets(
      'parity-ter-04-lifecycle ignored child, close failure and quiet exit',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {
      'terminal.integrated.confirmOnKill': 'always',
      'terminal.integrated.ignoreProcessNames': ['cmd'],
      'terminal.integrated.showExitAlert': false,
      'terminal.integrated.hideOnLastClosed': false,
    });
    await host
        .invoke(newTerminalWithProfile, arguments: {'profileName': 'Bad'});
    await host.invoke(closeTerminalCommand);
    expect(host.model.problem, isNull);
    await host.invoke(newTerminalCommand);
    await startJob(host);
    await host.invoke(closeTerminalCommand);
    expect(host.model.items, isEmpty);
    for (final command in ['q', 'ok']) {
      await host.invoke(newTerminalCommand);
      final item = host.model.active!;
      item.controller.send('$command\r');
      await tester.runAsync(
          () => item.controller.done.timeout(const Duration(seconds: 10)));
      await tester.pumpAndSettle();
      expect(item.controller.exit?['code'], command == 'q' ? 17 : 0);
      expect(host.model.items, isEmpty);
      expect(find.textContaining('终端进程已退出'), findsNothing);
    }
  });
}
