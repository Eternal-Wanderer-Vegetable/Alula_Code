part of 'parity_ter_04_panel_test.dart';

void registerTabTests() {
  if (!Platform.isWindows) return;
  const focus = 'workbench.action.terminal.focusTabs';
  const kill = 'workbench.action.terminal.killActiveTab';
  final tabs = find.byKey(const ValueKey('terminal-tabs'));
  Finder row(PanelTerminal item) =>
      find.byKey(ValueKey('terminal-tab-${item.id}'));

  Future<PanelTerminal> launch(_Host host) async {
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'START-ONE');
    return item;
  }

  Future<void> select(WidgetTester tester, PanelTerminal item,
      [LogicalKeyboardKey? modifier]) async {
    if (modifier != null) await tester.sendKeyDownEvent(modifier);
    await tester.tap(row(item), kind: PointerDeviceKind.mouse);
    if (modifier != null) await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
  }

  Future<void> wait(
      WidgetTester tester, bool Function() ready, String reason) async {
    for (var i = 0; i < 400 && !ready(); i++) {
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
    }
    expect(ready(), isTrue, reason: reason);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'parity-ter-05-tabs identical names, keyboard navigation and row close',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final first = await launch(host);
    expect(tabs, findsNothing);
    final second = await launch(host);
    final model = host.model;
    expect(first.identity.title, 'Alpha');
    expect(second.identity.title, first.identity.title);
    expect(tabs, findsOneWidget);
    expect(tester.getTopLeft(row(first)).dy,
        lessThan(tester.getTopLeft(row(second)).dy));
    await select(tester, first);
    expect(model.active, same(first));
    expect(model.selectedTabs, [first]);
    expect(model.tabFocus.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(model.active, same(second));
    expect(model.focus.hasFocus, isTrue);
    await host.type(LogicalKeyboardKey.keyB, 'b');
    await host.see(second, 'ONE=b');
    expect(first.controller.screen.visibleText, isNot(contains('ONE=b')));

    await host.invoke(focus);
    expect(model.tabFocus.hasFocus, isTrue);
    for (final key in [
      LogicalKeyboardKey.home,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.enter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    expect(model.active, same(first));
    expect(model.focus.hasFocus, isTrue);
    await tester.tap(find.byKey(ValueKey('terminal-tab-close-${second.id}')));
    await wait(tester, () => model.items.length == 1, 'close inactive row');
    expect(model.active, same(first));
    expect(model.selectedTabs, [first]);
    expect(tabs, findsNothing);
    await host.invoke(closeTerminalCommand);
  });

  testWidgets('parity-ter-05-tabs range and toggle delete only selected shells',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final a = await launch(host);
    final b = await launch(host);
    final c = await launch(host);
    final model = host.model;
    await select(tester, a);
    await select(tester, c, LogicalKeyboardKey.shiftLeft);
    expect(model.selectedTabs, [a, b, c]);
    await select(tester, b, LogicalKeyboardKey.controlLeft);
    expect(model.selectedTabs, [a, c]);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await wait(tester, () => model.items.length == 1, 'delete range minus b');
    expect(model.items, [b]);
    expect(model.active, same(b));
    expect(model.selectedTabs, [b]);
    await tester.runAsync(() =>
        Future.wait([a.controller.done, c.controller.done])
            .timeout(const Duration(seconds: 10)));
    expect(a.controller.closed && c.controller.closed, isTrue);
    b.controller.send('survivor\r');
    await host.see(b, 'ONE=survivor');
    await host.invoke(closeTerminalCommand);
  });

  testWidgets(
      'parity-ter-05-tabs background exit keeps selection and veto protects only the busy shell',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {'terminal.integrated.confirmOnKill': 'panel'});
    final background = await launch(host);
    final busy = await launch(host);
    busy.controller.send('child\r');
    await tester.runAsync(() async {
      final timer = Stopwatch()..start();
      while (!await busy.controller.hasChildProcesses()) {
        if (timer.elapsed > const Duration(seconds: 10)) fail('cmd job');
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    final idle = await launch(host);
    final model = host.model;
    await select(tester, busy);
    await select(tester, idle, LogicalKeyboardKey.shiftLeft);
    final active = model.active;
    expect(model.selectedTabs, [busy, idle]);
    background.controller.send('ok\r');
    await wait(tester, () => model.items.length == 2, 'background exit');
    expect(model.active, same(active));
    expect(model.selectedTabs, [busy, idle]);
    expect(row(background), findsNothing);

    var done = false;
    final result = host.commands.execute(kill).whenComplete(() => done = true);
    final dialog = find.byKey(const ValueKey('terminal-confirm'));
    await wait(tester, () => dialog.evaluate().isNotEmpty, 'busy confirmation');
    expect(find.textContaining('将终止 1 个终端'), findsOneWidget);
    await tester.tap(find.text('取消').last);
    await wait(tester, () => done, 'finish remaining selected shells');
    expect(await result, CommandExecutionStatus.executed);
    expect(model.items, [busy]);
    expect(model.active, same(busy));
    expect(model.selectedTabs, [busy]);
    expect(await tester.runAsync(() => busy.controller.hasChildProcesses()),
        isTrue);
    expect(idle.controller.closed, isTrue);

    final close = host.commands.execute(closeTerminalCommand);
    await wait(
        tester, () => dialog.evaluate().isNotEmpty, 'cleanup confirmation');
    await tester.tap(find.byKey(const ValueKey('terminal-confirm-accept')));
    await wait(tester, () => model.items.isEmpty, 'close busy shell');
    await tester.runAsync(
        () => busy.controller.done.timeout(const Duration(seconds: 10)));
    await tester.pumpAndSettle();
    expect(await close, CommandExecutionStatus.executed);
  });

  testWidgets(
      'parity-ter-05-tabs always shown left, narrow panel and exit status',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {
      'terminal.integrated.tabs.hideCondition': 'never',
      'terminal.integrated.tabs.location': 'left',
    });
    await host.invoke(newTerminalWithProfile,
        arguments: {'profileName': 'Alpha', 'waitOnExit': 'FINISHED'});
    final model = host.model;
    final first = model.active!;
    await host.see(first, 'START-ONE');
    expect(tabs, findsOneWidget);
    expect(tester.getTopRight(tabs).dx,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(TerminalViewport)).dx));
    final wide = tester.getSize(tabs).width;
    await host.invoke('workbench.action.positionPanelRight');
    expect(host.model, same(model));
    final narrow = tester.getSize(tabs).width;
    expect(narrow, inInclusiveRange(1, 46));
    expect(narrow, lessThan(wide));
    first.controller.send('q\r');
    await wait(tester, () => first.waiting, 'wait on exit');
    expect(first.controller.exit?['code'], 17);
    expect(model.active, same(first));
    expect(row(first), findsOneWidget);
    expect(find.byKey(ValueKey('terminal-tab-status-${first.id}')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('terminal-wait')), findsOneWidget);
    await host.invoke(closeTerminalCommand);
  });

  testWidgets(
      'parity-ter-05-tabs single click, keyboard shortcut and width thresholds',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {
      'terminal.integrated.tabs.focusMode': 'singleClick',
      'terminal.integrated.tabs.showActiveTerminal': 'always',
      'terminal.integrated.tabs.showActions': 'never',
    });
    final first = await launch(host);
    await launch(host);
    final model = host.model;
    expect(tester.getSize(tabs).width, 120);
    expect(tester.getSize(row(first)).height, 22);
    expect(find.byKey(const ValueKey('terminal-kill')), findsNothing);
    await select(tester, first);
    expect(model.focus.hasFocus, isTrue);
    expect(model.active, same(first));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(model.tabFocus.hasFocus, isTrue);
    expect(host.commands.context['terminalTabsFocus'], true);
    model.resizeTabs(false, 62);
    await tester.pumpAndSettle();
    expect(tester.getSize(tabs).width, 46);
    expect(host.commands.context['isTerminalTabsNarrow'], true);
    model.resizeTabs(false, 63);
    await tester.pumpAndSettle();
    expect(tester.getSize(tabs).width, 80);
    expect(host.commands.context['isTerminalTabsNarrow'], false);
    expect(
        find.byKey(ValueKey('terminal-tab-close-${first.id}')), findsNothing);
    model.resizeTabs(false, 700);
    await tester.pumpAndSettle();
    expect(tester.getSize(tabs).width, 500);
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-tabs exiting selected row cannot redirect pending close',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {'terminal.integrated.confirmOnKill': 'panel'});
    final busy = await launch(host);
    busy.controller.send('child\r');
    await tester.runAsync(() async {
      final watch = Stopwatch()..start();
      while (!await busy.controller.hasChildProcesses()) {
        if (watch.elapsed > const Duration(seconds: 10)) fail('cmd job');
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    final exiting = await launch(host);
    final survivor = await launch(host);
    final model = host.model;
    await select(tester, busy);
    await select(tester, exiting, LogicalKeyboardKey.shiftLeft);
    var done = false;
    final result = host.commands.execute(kill).whenComplete(() => done = true);
    await wait(
        tester,
        () => find
            .byKey(const ValueKey('terminal-confirm'))
            .evaluate()
            .isNotEmpty,
        'pending prompt');
    expect(find.textContaining(busy.label), findsWidgets);
    exiting.controller.send('ok\r');
    await wait(
        tester, () => model.items.length == 2, 'selected background exit');
    await tester.tap(find.byKey(const ValueKey('terminal-confirm-accept')));
    await wait(tester, () => done, 'bulk close');
    expect(await result, CommandExecutionStatus.executed);
    expect(model.items, [survivor]);
    expect(model.active, same(survivor));
    expect(model.selectedTabs, [survivor]);
    survivor.controller.send('live\r');
    await host.see(survivor, 'ONE=live');
    await host.invoke(closeTerminalCommand);
  });

  testWidgets(
      'parity-ter-05-tabs disabled suppresses list even with two shells',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {
      'terminal.integrated.tabs.enabled': false,
      'terminal.integrated.tabs.hideCondition': 'never',
    });
    final first = await launch(host);
    await launch(host);
    expect(tabs, findsNothing);
    await host.invoke(previousTerminalCommand);
    expect(host.model.active, same(first));
    expect(tabs, findsNothing);
    await host.invoke(killAllTerminalsCommand);
  });
}
