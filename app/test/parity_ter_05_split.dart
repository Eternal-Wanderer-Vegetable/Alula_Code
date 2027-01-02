part of 'parity_ter_04_panel_test.dart';

void _splitTests() {
  if (!Platform.isWindows) return;
  const prefix = 'workbench.action.terminal.';
  Finder pane(PanelTerminal item) => find.byWidgetPredicate((widget) =>
      widget is TerminalViewport &&
      widget.controller == item.controller &&
      widget.visible);
  Finder sash(PanelTerminal item) =>
      find.byKey(ValueKey('terminal-sash-${item.id}'));

  Future<PanelTerminal> launch(_Host host, {bool split = false}) async {
    await host.invoke(split ? '${prefix}split' : newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'START-ONE');
    expect(item.focus.hasFocus, isTrue);
    return item;
  }

  Future<void> click(WidgetTester tester, PanelTerminal item) async {
    await tester.tap(pane(item), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(item.focus.hasFocus, isTrue);
  }

  // Wait for the frame returned by the resize request. The expected dimensions
  // come from the actual laid-out widget, independently of the process report.
  Future<void> checkSize(_Host host, PanelTerminal item) async {
    final target = pane(item);
    final tester = host.tester;
    final metrics = tester.widget<TerminalViewport>(target).metrics;
    final expected = metrics.fit(_terminalGridRect(tester, target).size);
    final screen = item.controller.screen;
    await tester.runAsync(() => until(
        () => screen.cols == expected.cols && screen.height == expected.rows,
        () =>
            'pane ${item.id}: ${screen.cols} x ${screen.height}, expected $expected'));
    expect(item.controller.send('size\r'), isTrue);
    await host.see(item, 'SIZE=${expected.cols}x${expected.rows}');
  }

  testWidgets(
      'parity-ter-05-split-three panes resize, drag, clamp, equalize and rotate with the panel',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final a = await launch(host);
    final b = await launch(host, split: true);
    final c = await launch(host, split: true);
    final model = host.model;
    expect(model.groupCount, 1);
    expect(model.activePanes, [a, b, c]);
    expect(model.active, same(c));
    expect(find.byType(TerminalViewport), findsNWidgets(3));

    List<double> lengths(Axis axis) => [
          for (final item in [a, b, c])
            axis == Axis.horizontal
                ? tester.getSize(pane(item)).width
                : tester.getSize(pane(item)).height
        ];
    void equal(Axis axis) {
      final sizes = lengths(axis);
      for (final size in sizes) {
        expect(size, greaterThanOrEqualTo(80));
        expect(size, closeTo(sizes.first, 1));
      }
      final points = [
        for (final item in [a, b, c]) tester.getCenter(pane(item))
      ];
      for (var i = 1; i < points.length; i++) {
        if (axis == Axis.horizontal) {
          expect(points[i].dx, greaterThan(points[i - 1].dx));
          expect(points[i].dy, closeTo(points.first.dy, 1));
        } else {
          expect(points[i].dy, greaterThan(points[i - 1].dy));
          expect(points[i].dx, closeTo(points.first.dx, 1));
        }
      }
    }

    Future<void> exercise(Axis axis) async {
      final horizontal = axis == Axis.horizontal;
      equal(axis);
      await click(tester, b);
      final initial = lengths(axis);
      await host.invoke(
          horizontal ? '${prefix}resizePaneRight' : '${prefix}resizePaneDown');
      final moved = lengths(axis);
      expect(moved[0], closeTo(initial[0], .01));
      final cell = tester.widget<TerminalViewport>(pane(b)).metrics;
      final step = 4 * (horizontal ? cell.width : cell.height);
      expect(moved[1] - initial[1], closeTo(step, .1));
      expect(initial[2] - moved[2], closeTo(step, .1));
      await checkSize(host, b);
      await host.invoke(
          horizontal ? '${prefix}resizePaneLeft' : '${prefix}resizePaneUp');
      expect(lengths(axis), isNot(equals(moved)));
      await host.invoke('${prefix}equalizePanes');
      equal(axis);
      await tester.drag(sash(a),
          horizontal ? const Offset(-2000, 0) : const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(lengths(axis).first, closeTo(80, 1));
      expect(lengths(axis), everyElement(greaterThanOrEqualTo(79.99)));
      await tester.tap(sash(a), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(sash(a), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      equal(axis);
      for (final item in [a, b, c]) {
        await checkSize(host, item);
      }
    }

    await exercise(Axis.horizontal);
    await host.invoke('workbench.action.positionPanelRight');
    await exercise(Axis.vertical);
    await host.invoke('workbench.action.positionPanelLeft');
    equal(Axis.vertical);
    await host.invoke('workbench.action.positionPanelTop');
    equal(Axis.horizontal);
    final height = tester.getSize(pane(a)).height;
    await host.invoke('${prefix}resizePaneDown');
    expect(tester.getSize(pane(a)).height, greaterThan(height));
    expect(host.model, same(model));
    expect(model.activePanes, [a, b, c]);
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-split-keys stay local and closing the middle pane preserves both neighbors',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final a = await launch(host);
    final b = await launch(host, split: true);
    final c = await launch(host, split: true);
    final model = host.model;
    expect({a.pid, b.pid, c.pid}, hasLength(3));
    await click(tester, a);
    expect(model.active, same(a));
    await host.type(LogicalKeyboardKey.keyA, 'a');
    await host.see(a, 'ONE=a');
    await host.invoke('${prefix}focusNextPane');
    expect(model.active, same(b));
    expect(b.focus.hasFocus, isTrue);
    await host.type(LogicalKeyboardKey.keyB, 'b');
    await host.see(b, 'ONE=b');
    await click(tester, c);
    await host.type(LogicalKeyboardKey.keyC, 'c');
    await host.see(c, 'ONE=c');
    for (final (item, own) in [(a, 'a'), (b, 'b'), (c, 'c')]) {
      for (final other in ['a', 'b', 'c'].where((letter) => letter != own)) {
        expect(
            item.controller.screen.visibleText, isNot(contains('ONE=$other')));
      }
    }
    await host.invoke('${prefix}focusPreviousPane');
    expect(model.active, same(b));
    // Put A immediately behind B in Flutter's focus history. C should win
    // by pane order even though it is not the most recently focused sibling.
    await click(tester, a);
    await click(tester, b);
    final previous = tester.getSize(pane(a)).width;
    await host.invoke(closeTerminalCommand);
    expect(model.items, [a, c]);
    expect(model.activePanes, [a, c]);
    expect(model.groupCount, 1);
    expect(model.active, same(c));
    expect(model.active!.focus.hasFocus, isTrue);
    expect(pane(b), findsNothing);
    expect(sash(b), findsNothing);
    expect(sash(a), findsOneWidget);
    expect(tester.getSize(pane(a)).width, greaterThan(previous));
    expect(await tester.runAsync(() => alive(b.pid)), isFalse);
    await checkSize(host, a);
    await checkSize(host, c);
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-split-unsplit moves a live process and each group remembers its pane',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final a = await launch(host);
    final b = await launch(host, split: true);
    final c = await launch(host, split: true);
    final model = host.model;
    c.controller.send('before\r');
    await host.see(c, 'ONE=before');
    await host.invoke('${prefix}unsplit');
    expect(model.groupCount, 2);
    expect(model.items, [a, b, c]);
    expect(model.activePanes, [a, b]);
    expect(model.active, same(b));
    expect(b.focus.hasFocus, isTrue);
    expect(pane(c), findsNothing);
    expect(await tester.runAsync(() => alive(c.pid)), isTrue);
    await host.invoke('${prefix}focusPreviousPane');
    expect(model.active, same(a));
    await host.invoke('${prefix}focusNext');
    expect(model.activePanes, [c]);
    expect(model.active, same(c));
    expect(c.focus.hasFocus, isTrue);
    expect(c.controller.screen.visibleText, contains('ONE=before'));
    c.controller.send('after\r');
    await host.see(c, 'ONE=after');
    await host.invoke('${prefix}focusPrevious');
    expect(model.activePanes, [a, b]);
    expect(model.active, same(a));
    expect(a.focus.hasFocus, isTrue);
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-split-boundary relaunch keeps pane size and order after an error',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final a = await launch(host);
    final b = await launch(host, split: true);
    final c = await launch(host, split: true);
    final model = host.model;
    await click(tester, b);
    await host.invoke('${prefix}resizePaneRight');
    final before = tester.getSize(pane(b));
    expect(before.width, greaterThan(tester.getSize(pane(c)).width));
    await checkSize(host, b);
    await host.invoke(relaunchTerminalCommand);
    final fresh = model.active!;
    expect(fresh.id, b.id,
        reason: 'active ${fresh.id}, panes ${model.activePanes.map((t) => (
              t.id,
              t.pid,
              t.focus.hasFocus
            ))}, previous ${b.pid}, ${model.problem}');
    expect(model.activePanes, [a, fresh, c]);
    expect(fresh.focus.hasFocus, isTrue);
    expect(fresh.pid, isNot(b.pid));
    expect(tester.getSize(pane(fresh)), before);
    await checkSize(host, fresh);

    await click(tester, a);
    final file = File(p.join(host.dir.path, 'settings.json'));
    final missing = p.join(host.dir.path, 'new-directory');
    final settings = jsonDecode(file.readAsStringSync()) as Map;
    settings['terminal.integrated.cwd'] = missing;
    file.writeAsStringSync(jsonEncode(settings));
    await host.invoke(relaunchTerminalCommand);
    expect(model.failed?.replace, same(a));
    expect(model.activePanes, [a, fresh, c]);
    expect(a.controller.closed, isFalse);
    Directory(missing).createSync();
    await host.invoke(relaunchTerminalCommand);
    final retry = model.active!;
    expect(model.failed, isNull);
    expect(model.groupCount, 1);
    expect(model.activePanes, [retry, fresh, c]);
    expect(retry.id, a.id);
    expect(a.controller.closed, isTrue);
    expect(tester.getSize(pane(fresh)), before);
    await host.see(retry, 'DIR=new-directory');
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-split-picker restores the previewed pane unless focus transfers',
      (tester) async {
    final host = _Host(tester);
    final file = File(p.join(host.dir.path, 'focus.txt'))
      ..writeAsStringSync('saved');
    await host.mount(startupFile: file.path);
    final a = await launch(host);
    final b = await launch(host, split: true);
    final model = host.model;
    for (final (next, barrier) in [(a, true), (b, false)]) {
      await host.commands.execute(quickOpenTerminalCommand);
      await tester.pumpAndSettle();
      await host.commands.execute(barrier
          ? 'workbench.action.quickOpenNavigatePreviousInTerminalPicker'
          : 'workbench.action.quickOpenNavigateNextInTerminalPicker');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(model.active, same(next));
      expect(next.focus.hasFocus, isFalse);
      if (barrier) {
        await tester.tapAt(const Offset(12, 900));
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }
      await tester.pumpAndSettle();
      expect(model.active, same(next));
      expect(next.focus.hasFocus, isTrue);
    }
    await host.commands.execute(quickOpenTerminalCommand);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick-input')), findsNothing);
    expect(model.focus.hasFocus, isFalse);
    expect(host.commands.context['terminalFocus'], isFalse);
    expect(file.readAsStringSync(), 'saved');
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-split-kill group confirms once and never affects the other group',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {'terminal.integrated.confirmOnKill': 'panel'});
    final outside = await launch(host);
    final busy = await launch(host);
    final idle = await launch(host, split: true);
    final model = host.model;
    expect(model.groupCount, 2);
    expect(model.activePanes, [busy, idle]);
    busy.controller.send('child\r');
    await tester.runAsync(() async {
      final timer = Stopwatch()..start();
      while (!await busy.controller.hasChildProcesses()) {
        if (timer.elapsed > const Duration(seconds: 10)) fail('cmd job');
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    final dialog = find.byKey(const ValueKey('terminal-confirm'));
    Future<void> wait(bool Function() ready, String reason) async {
      for (var i = 0; i < 400 && !ready(); i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
      }
      expect(ready(), isTrue, reason: reason);
      await tester.pumpAndSettle();
    }

    Future<void> confirm(bool accept) async {
      var done = false;
      final call = host.commands
          .execute('${prefix}killGroup')
          .whenComplete(() => done = true);
      await wait(() => dialog.evaluate().isNotEmpty, 'group confirmation');
      expect(dialog, findsOneWidget);
      expect(find.textContaining('将终止 2 个终端'), findsOneWidget);
      await tester.tap(accept
          ? find.byKey(const ValueKey('terminal-confirm-accept'))
          : find.text('取消').last);
      await wait(() => done, 'complete group action');
      expect(await call, CommandExecutionStatus.executed);
      expect(dialog, findsNothing);
    }

    await confirm(false);
    expect(model.items, [outside, busy, idle]);
    expect(model.activePanes, [busy, idle]);
    expect(model.active, same(idle));
    expect(idle.focus.hasFocus, isTrue);
    expect(await tester.runAsync(() => busy.controller.hasChildProcesses()),
        isTrue);
    idle.controller.send('kept\r');
    await host.see(idle, 'ONE=kept');
    await confirm(true);
    expect(model.items, [outside]);
    expect(model.active, same(outside));
    expect(model.groupCount, 1);
    expect(outside.focus.hasFocus, isTrue);
    for (final item in [busy, idle]) {
      expect(item.controller.closed, isTrue);
      expect(await tester.runAsync(() => alive(item.pid)), isFalse);
    }
    await host.type(LogicalKeyboardKey.keyX, 'x');
    await host.see(outside, 'ONE=x');
    await host.invoke(closeTerminalCommand);
  });
}
