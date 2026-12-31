part of 'parity_ter_04_panel_test.dart';

void registerEntryTests() {
  Finder key(String id) => find.byKey(ValueKey(id));
  final picker = key('quick-input');
  final field = find.descendant(of: picker, matching: find.byType(TextField));
  const next = 'workbench.action.quickOpenNavigateNextInTerminalPicker';
  const previous = 'workbench.action.quickOpenNavigatePreviousInTerminalPicker';
  Future<void> press(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await tester.pumpAndSettle();
  }

  testWidgets('parity-ter-04-entry native menu command model', (tester) async {
    final host = _Host(tester);
    await host.mount(nativeMenu: true);
    Iterable<PlatformMenuItem> actions() {
      final bar = tester.widget<PlatformMenuBar>(find.byType(PlatformMenuBar));
      final menu = bar.menus
          .whereType<PlatformMenu>()
          .singleWhere((item) => item.label == '终端');
      return menu.menus.expand(
          (item) => item is PlatformMenuItemGroup ? item.members : [item]);
    }

    PlatformMenuItem item(String label) =>
        actions().singleWhere((i) => i.label == label);
    expect(item('终止活动终端').onSelected, isNull);
    expect(item('新建终端').onSelected != null, Platform.isWindows);
    if (!Platform.isWindows) return;
    await host.invoke(newTerminalCommand);
    expect(item('终止活动终端').onSelected, isNotNull);
    item('切换活动终端…').onSelected!();
    await tester.pumpAndSettle();
    expect(key('qi-1: Alpha'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
  }, variant: const TargetPlatformVariant({TargetPlatform.macOS}));

  if (!Platform.isWindows) return;

  testWidgets(
      'parity-ter-04-entry cancel busy close and observe a natural exit',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {'terminal.integrated.confirmOnKill': 'panel'});
    await host.invoke(newTerminalCommand);
    final busy = host.model.active!;
    await host.see(busy, 'START-ONE');
    busy.controller.send('child\r');
    await tester.runAsync(() async {
      final watch = Stopwatch()..start();
      while (!await busy.controller.hasChildProcesses()) {
        if (watch.elapsed > const Duration(seconds: 10)) fail('cmd not found');
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
    });
    await host.invoke(newTerminalCommand);
    final other = host.model.active!;
    await host.see(other, 'START-ONE');
    await host.invoke(quickOpenCommandId, arguments: 'term 1:');
    await tester.runAsync(() => tester.tap(key('qi-button-1: Alpha-1')));
    for (var i = 0;
        i < 120 && key('terminal-confirm').evaluate().isEmpty;
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 25));
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    expect(host.model.active, same(other));
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    expect(await tester.runAsync(() => alive(busy.pid)), isTrue);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).focusNode!.hasPrimaryFocus, isTrue);
    await tester.enterText(field, 'term ');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, 'term ');
    expect(key('qi-2: Alpha'), findsOneWidget);
    other.controller.send('ok\r');
    await tester.runAsync(() => until(
        () => host.commands.context['terminalCount'] == 1,
        () => 'exit not seen'));
    await tester.pumpAndSettle();
    expect(key('qi-2: Alpha'), findsNothing);
    expect(key('qi-1: Alpha'), findsOneWidget);
    expect(host.model.active, same(busy));
    await press(tester, LogicalKeyboardKey.escape);
    expect(host.model.focus.hasFocus, isTrue);
  });

  testWidgets('parity-ter-04-entry classic and compact menus share enablement',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    final kill = find.ancestor(
        of: find.textContaining('终止活动终端(K)', findRichText: true),
        matching: find.byType(MenuItemButton));
    expect(tester.widget<MenuItemButton>(kill).onPressed, isNull);
    await press(tester, LogicalKeyboardKey.keyS);
    expect(key('qi-新建终端'), findsOneWidget);
    expect(key('qi-新建终端（使用配置文件）'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    await host.invoke(newTerminalCommand);
    await host.invoke(toggleMenuBarCommandId);
    await tester.tap(key('activity-application-menu'));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.keyT);
    expect(tester.widget<MenuItemButton>(kill).onPressed, isNotNull);
    await press(tester, LogicalKeyboardKey.keyS);
    expect(key('qi-1: Alpha'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(host.model.focus.hasFocus, isTrue);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('parity-ter-04-entry Welcome, walkthrough and Open View',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    await host.invoke('workbench.action.welcome');
    await tester.tap(key('welcome-action-$quickOpenTerminalCommand'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, 'term ');
    await press(tester, LogicalKeyboardKey.escape);
    expect(host.commands.context['terminalCount'], 0);
    await host.invoke('workbench.action.openWalkthrough',
        arguments: {'step': 'terminal'});
    await tester.runAsync(() async {
      await tester.tap(key('walkthrough-command-terminal'));
      await until(() => host.commands.context['terminalCount'] == 1,
          () => 'no terminal');
    });
    await tester.pumpAndSettle();
    final first = host.model.active!;
    expect(key('walkthrough-command-terminal'), findsNothing);
    await host.invoke(toggleTerminalCommand);
    await host.invoke(quickOpenCommandId, arguments: 'view 终端');
    expect(key('qi-终端'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.enter);
    expect(host.model.active, same(first));
    expect(host.model.focus.hasFocus, isTrue);
    expect(host.model.items, hasLength(1));
  });

  testWidgets(
      'parity-ter-04-entry filtered sessions, focus, background and close',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    expect(host.commands.isEnabled(next), isFalse);
    await host.invoke(newTerminalCommand);
    final first = host.model.active!;
    await host.invoke(newTerminalCommand);
    final second = host.model.active!;
    await host.invoke(quickOpenCommandId, arguments: 'view Alpha');
    expect(key('qi-1.1: Alpha'), findsOneWidget);
    expect(key('qi-2.1: Alpha'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.enter);
    expect(host.model.active, same(first));
    await host.invoke(quickOpenCommandId, arguments: 'view 2.1:');
    await press(tester, LogicalKeyboardKey.enter);
    expect(host.model.active, same(second));
    await host.invoke(quickOpenCommandId, arguments: 'term aph');
    expect(key('qi-1: Alpha'), findsOneWidget);
    expect(key('qi-2: Alpha'), findsOneWidget);
    expect(host.commands.isEnabled(previous), isTrue);
    await host.invoke(previous);
    await press(tester, LogicalKeyboardKey.enter);
    expect(host.model.active, same(first));
    expect(host.model.focus.hasFocus, isTrue);
    final window = tester.state(find.byType(WorkbenchPage)) as WindowListener;
    window.onWindowBlur();
    await tester.pumpAndSettle();
    expect(host.commands.context['terminalFocus'], isFalse);
    window.onWindowFocus();
    await tester.pumpAndSettle();
    expect(host.commands.context['terminalFocus'], isTrue);
    expect(host.model.active, same(first));

    await host.invoke(quickOpenTerminalCommand);
    await host.invoke(next);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(host.model.active, same(second));
    expect(picker, findsOneWidget);
    expect(host.model.focus.hasFocus, isFalse);
    await press(tester, LogicalKeyboardKey.escape);
    expect(host.model.active, same(second));
    expect(host.model.focus.hasFocus, isTrue);
    expect(host.commands.isEnabled(previous), isFalse);

    await host.invoke(switchTerminalCommand);
    await tester.enterText(field, 'term 1:');
    await tester.pumpAndSettle();
    expect(key('qi-2: Alpha'), findsNothing);
    await tester.tap(key('qi-button-1: Alpha-0'));
    await tester.pumpAndSettle();
    await tester.enterText(field, 'Build');
    await press(tester, LogicalKeyboardKey.enter);
    expect(first.label, '1: Build');
    expect(host.model.active, same(second));
    await host.invoke(quickOpenTerminalCommand);
    await tester.enterText(field, 'term Bld');
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(key('qi-button-1: Build-1'));
      await until(() => first.controller.closed, () => 'close timed out');
    });
    await tester.pumpAndSettle();
    expect(key('qi-1: Build'), findsNothing);
    expect(key('qi-新建终端'), findsOneWidget);
    expect(host.model.active, same(second));
    expect(host.model.items, [second]);
    await press(tester, LogicalKeyboardKey.escape);
    expect(host.model.focus.hasFocus, isTrue);
  });
}
