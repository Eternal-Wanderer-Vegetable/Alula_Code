part of 'parity_ter_04_panel_test.dart';

void _dimensionTests() {
  if (!Platform.isWindows) return;
  const command = 'workbench.action.terminal.setDimensions';
  const split = 'workbench.action.terminal.split';
  final field = find.descendant(
      of: find.byKey(const ValueKey('quick-input')),
      matching: find.byType(TextField));
  Finder pane(PanelTerminal item) => find.byWidgetPredicate((widget) =>
      widget is TerminalViewport &&
      widget.visible &&
      widget.controller == item.controller);
  Finder hint(PanelTerminal item) =>
      find.byKey(ValueKey('terminal-dimensions-${item.id}'));

  Future<PanelTerminal> open(_Host host, {bool second = false}) async {
    await host.invoke(second ? split : newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'START-ONE');
    return item;
  }

  ({int cols, int rows}) fitted(WidgetTester tester, PanelTerminal item) {
    final target = pane(item);
    return tester
        .widget<TerminalViewport>(target)
        .metrics
        .fit(_terminalGridRect(tester, target).size);
  }

  Future<void> resized(
      WidgetTester tester, PanelTerminal item, int cols, int rows) async {
    final screen = item.controller.screen;
    await tester.pump();
    await tester.runAsync(() => until(
        () => screen.cols == cols && screen.height == rows,
        () =>
            'pane ${item.id} reported ${screen.cols}x${screen.height}, expected ${cols}x$rows'));
    await tester.pump();
  }

  Future<void> actual(
      _Host host, PanelTerminal item, int cols, int rows) async {
    await resized(host.tester, item, cols, rows);
    expect(item.controller.send('size\r'), isTrue);
    await host.see(item, 'SIZE=${cols}x$rows');
  }

  Future<void> enter(WidgetTester tester, String text) async {
    expect(field, findsOneWidget);
    await tester.enterText(field, text);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
  }

  Future<void> edit(_Host host, String cols, String rows) async {
    final pending = host.commands.execute(command);
    await host.tester.pumpAndSettle();
    await enter(host.tester, cols);
    await enter(host.tester, rows);
    expect(field, findsNothing);
    expect(await pending, CommandExecutionStatus.executed);
  }

  testWidgets(
      'parity-ter-05-dimensions-fixed grid survives a small window and blank values restore automatic sizing',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final item = await open(host);
    await edit(host, '160', '12');
    expect((item.fixedCols, item.fixedRows), (160, 12));
    final cell = tester.widget<TerminalViewport>(pane(item)).metrics;
    final fixedSize = Size(cell.width * 160, cell.height * 12);
    expect(_terminalGridRect(tester, pane(item)).size, fixedSize);
    await actual(host, item, 160, 12);
    tester.view.physicalSize = const Size(940, 800);
    await tester.pumpAndSettle();
    expect(_terminalGridRect(tester, pane(item)).size, fixedSize);
    expect(tester.getSize(find.byType(TerminalPanel)).width,
        lessThan(fixedSize.width));
    await edit(host, '', '');
    expect(item.fixedCols, isNull);
    expect(item.fixedRows, isNull);
    final auto = fitted(tester, item);
    expect(auto.cols, lessThan(160));
    await actual(host, item, auto.cols, auto.rows);
    expect(item.focus.hasFocus, isTrue);
    await host.invoke(closeTerminalCommand);
  });

  testWidgets(
      'parity-ter-05-dimensions-invalid input and cancel at second step preserve both axes',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final item = await open(host);
    await host.invoke(command, arguments: {'cols': 88, 'rows': 12});
    await actual(host, item, 88, 12);
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pumpAndSettle();
    final count = item.controller.resizeCount;
    void unchanged() {
      expect((item.fixedCols, item.fixedRows), (88, 12));
      expect(item.controller.resizeCount, count);
      expect(hint(item), findsNothing);
    }

    for (final (cols, rows) in [
      (0, 10),
      (513, 10),
      (90, 0),
      (90, 257),
      (512, 65)
    ]) {
      await host.invoke(command, arguments: {'cols': cols, 'rows': rows});
      unchanged();
    }
    final cancel = host.commands.execute(command);
    await tester.pumpAndSettle();
    await enter(tester, '121');
    unchanged();
    expect(field, findsOneWidget);
    await tester.enterText(field, '17');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(await cancel, CommandExecutionStatus.executed);
    unchanged();

    final rejected = host.commands.execute(command);
    await tester.pumpAndSettle();
    await enter(tester, '512');
    await enter(tester, '65');
    unchanged();
    if (field.evaluate().isNotEmpty) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
    expect(field, findsNothing);
    expect(await rejected, CommandExecutionStatus.executed);
    unchanged();
    await host.invoke(closeTerminalCommand);
  });

  testWidgets(
      'parity-ter-05-dimensions-independent split axes and resets leave the other PTY untouched',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final left = await open(host);
    final right = await open(host, second: true);
    final neighbor = fitted(tester, left);
    final original = fitted(tester, right);
    await actual(host, left, neighbor.cols, neighbor.rows);
    await resized(tester, right, original.cols, original.rows);
    final resizes = left.controller.resizeCount;
    await host.invoke(command, arguments: {'cols': 110});
    expect((right.fixedCols, right.fixedRows), (110, null));
    await actual(host, right, 110, original.rows);
    await host.invoke(command, arguments: {'rows': 19});
    expect((right.fixedCols, right.fixedRows), (null, 19));
    await actual(host, right, original.cols, 19);
    await host.invoke(command, arguments: {'cols': null, 'rows': null});
    expect(right.fixedCols, isNull);
    expect(right.fixedRows, isNull);
    await actual(host, right, original.cols, original.rows);
    expect(host.model.active, same(right));
    expect(left.fixedCols, isNull);
    expect(left.fixedRows, isNull);
    expect(fitted(tester, left), neighbor);
    expect(left.controller.resizeCount, resizes);
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-dimensions-drag refreshes the hint deadline and closing the group clears pending hints',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final left = await open(host);
    final right = await open(host, second: true);
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pumpAndSettle();
    final sash = find.byKey(ValueKey('terminal-sash-${left.id}'));
    Future<String> drag(double dx) async {
      final before = fitted(tester, right);
      await tester.drag(sash, Offset(dx, 0));
      await tester.pump();
      final size = fitted(tester, right);
      expect(size.cols, isNot(before.cols));
      await resized(tester, right, size.cols, size.rows);
      await tester.pump(const Duration(milliseconds: 100));
      final text = '${size.cols} x ${size.rows}';
      expect(hint(right), findsOneWidget);
      expect(find.text(text), findsOneWidget);
      return text;
    }

    final first = await drag(72);
    await tester.pump(const Duration(milliseconds: 230));
    final last = await drag(63);
    expect(last, isNot(first));
    expect(find.text(first), findsNothing);
    // This is beyond the first 500 ms deadline but inside the renewed one.
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(last), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(find.text(last), findsNothing);
    expect(hint(right), findsNothing);
    final pending = await drag(-72);
    await host.invoke('workbench.action.terminal.killGroup');
    expect(host.commands.context['terminalCount'], 0);
    expect(hint(left), findsNothing);
    expect(hint(right), findsNothing);
    expect(find.text(pending), findsNothing);
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
