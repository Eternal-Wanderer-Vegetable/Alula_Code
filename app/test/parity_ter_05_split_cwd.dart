part of 'parity_ter_04_panel_test.dart';

void _splitCwdTests() {
  if (!Platform.isWindows) return;

  Future<void> wait(
      WidgetTester tester, bool Function() ready, String reason) async {
    for (var i = 0; i < 400 && !ready(); i++) {
      await tester.pump(const Duration(milliseconds: 25));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
    }
    expect(ready(), isTrue, reason: reason);
    await tester.pumpAndSettle();
  }

  for (final policy in ['initial', 'inherited']) {
    testWidgets(
        'parity-ter-05-split-platform $policy retains the literal Windows directory',
        (tester) async {
      final f = _ExplorerFixture(tester);
      await f.mount(settings: {'terminal.integrated.splitCwd': policy});
      await f.open(f.folder, count: 1);
      final host = f.host;
      final parent = host.model.active!;
      await f.cwd(parent, f.folder);
      await f.run(splitTerminalCommand);
      final child = host.model.active!;
      expect(child.pid, isNot(parent.pid));
      expect(host.model.activePanes, [parent, child]);
      await f.cwd(child, f.folder);
      await f.run(killAllTerminalsCommand);
    });
  }

  testWidgets(
      'parity-ter-05-split-failure workspaceRoot cancellation and explicit second root',
      (tester) async {
    final f = _ExplorerFixture(tester);
    await f.mount(settings: {'terminal.integrated.splitCwd': 'workspaceRoot'});
    await f.open(f.folder, count: 1);
    final host = f.host;
    final parent = host.model.active!;
    await f.cwd(parent, f.folder);
    Future<void> pick(bool cancel) async {
      var done = false;
      final pending = host.commands
          .execute(splitTerminalCommand)
          .whenComplete(() => done = true);
      await tester.pumpAndSettle();
      expect(find.text('选择拆分终端的工作区文件夹'), findsOneWidget);
      if (!cancel) await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(
          cancel ? LogicalKeyboardKey.escape : LogicalKeyboardKey.enter);
      await wait(tester, () => done, 'folder picker');
      expect(await pending, CommandExecutionStatus.executed);
    }

    await pick(true);
    expect(host.model.items, [parent]);
    expect(host.model.active, same(parent));
    await pick(false);
    expect(host.model.activePanes, hasLength(2));
    await f.cwd(host.model.active!, f.right);
    final child = host.model.active!;
    var complete = false;
    final split = host.commands
        .execute(splitTerminalCommand)
        .whenComplete(() => complete = true);
    await tester.pumpAndSettle();
    expect(find.text('选择拆分终端的工作区文件夹'), findsOneWidget);
    child.controller.send('ok\r');
    await wait(tester, () => host.model.items.length == 1,
        'exit during folder picker');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await wait(tester, () => complete, 'obsolete split');
    await split;
    expect(host.model.items, [parent]);
    await f.run(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-split-normal physical keys, hidden single group, parent insertion',
      (tester) async {
    final f = _ExplorerFixture(tester);
    final host = f.host;
    await host.mount(
        settings: {'terminal.integrated.tabs.hideCondition': 'singleGroup'});
    expect(host.commands.isVisible(splitTerminalCommand), isFalse);
    await host.invoke(newTerminalCommand);
    expect(host.commands.isVisible(splitTerminalCommand), isTrue);
    expect(host.commands.isVisible(unsplitTerminalCommand), isFalse);
    final model = host.model;
    final a = model.active!;
    await host.see(a, 'START-ONE');
    Future<void> key(LogicalKeyboardKey modifier, LogicalKeyboardKey key,
        {bool shift = false}) async {
      await tester.sendKeyDownEvent(modifier);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
    }

    final tabs = find.byKey(const ValueKey('terminal-tabs'));
    await key(LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.digit5,
        shift: true);
    await wait(tester, () => model.items.length == 2 && !model.starting,
        'split chord');
    final b = model.active!;
    expect(host.commands.isVisible(unsplitTerminalCommand), isTrue);
    expect(tabs, findsNothing);
    expect(host.commands.context['terminalGroupCount'], 1);
    expect(host.commands.context['terminalSplitPaneActive'], true);
    await key(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.arrowLeft);
    expect(model.active, same(a));
    await tester.tap(find.byKey(const ValueKey('terminal-split')));
    await wait(tester, () => model.items.length == 3 && !model.starting,
        'split toolbar');
    final c = model.active!;
    expect(model.activePanes, [a, c, b]);
    await host.invoke(quickOpenCommandId, arguments: 'view Alpha');
    for (final name in ['1.1', '1.2', '1.3']) {
      expect(find.byKey(ValueKey('qi-$name: Alpha')), findsOneWidget);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(model.focus.hasFocus, isTrue);
    await key(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.arrowDown);
    expect(model.active, same(b));
    await f.run(newTerminalCommand);
    final d = model.active!;
    expect(tabs, findsOneWidget);
    expect(host.commands.context['terminalGroupCount'], 2);
    await key(LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.pageUp);
    expect(model.active, same(b));
    await key(LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.pageDown);
    expect(model.active, same(d));
    await f.run(focusTerminalTabsCommand);
    await key(LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.digit5,
        shift: true);
    await wait(tester, () => model.items.length == 5 && !model.starting,
        'split tab chord');
    expect(model.activePanes.first, same(d));
    expect(model.activePanes, hasLength(2));
    await f.run(killAllTerminalsCommand);
  });
}
