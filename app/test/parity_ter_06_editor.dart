part of 'parity_ter_04_panel_test.dart';

void _terminalEditorTests() {
  if (!Platform.isWindows) return;
  const create = 'workbench.action.createTerminalEditor';
  const toEditor = 'workbench.action.terminal.moveToEditor';
  const toPanel = 'workbench.action.terminal.moveToTerminalPanel';
  const kill = 'workbench.action.terminal.killEditor';
  const close = 'workbench.action.closeActiveEditor';
  Finder key(String value) => find.byKey(ValueKey(value));
  Finder tab(PanelTerminal item) => key('terminal-editor-tab-${item.id}');
  Finder view(PanelTerminal item) => key('terminal-editor-viewport-${item.id}');
  Finder inGroup(PanelTerminal item, String region) =>
      find.descendant(of: key('editor-tab-strip-$region'), matching: tab(item));
  TerminalPanelModel modelOf(WidgetTester tester) => tester
      .widget<TerminalEditorDropZone>(find.byType(TerminalEditorDropZone).first)
      .model;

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

  void focused(_Host host, PanelTerminal item) {
    expect(view(item), findsOneWidget);
    expect(item.focus.hasFocus, isTrue);
    expect(host.commands.context['terminalEditorActive'], isTrue);
    expect(host.commands.context['terminalEditorFocus'], isTrue);
  }

  Future<PanelTerminal> editor(_Host host, [String command = create]) async {
    await host.invoke(command);
    final item = modelOf(host.tester)
        .editorSessions
        .singleWhere((item) => item.focus.hasFocus);
    await host.see(item, 'START-ONE');
    focused(host, item);
    return item;
  }

  Future<PanelTerminal> panel(_Host host, {bool split = false}) async {
    await host
        .invoke(split ? 'workbench.action.terminal.split' : newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'START-ONE');
    return item;
  }

  // Compare the laid-out viewport with the dimensions reported by ConPTY.
  Future<void> checkSize(_Host host, PanelTerminal item) async {
    final tester = host.tester;
    final target = find.byWidgetPredicate((widget) =>
        widget is TerminalViewport &&
        widget.controller == item.controller &&
        widget.visible);
    final expected = tester
        .widget<TerminalViewport>(target)
        .metrics
        .fit(_terminalGridRect(tester, target).size);
    final screen = item.controller.screen;
    await tester.runAsync(() => until(
        () => screen.cols == expected.cols && screen.height == expected.rows,
        () =>
            'session ${item.id} still ${screen.cols} x ${screen.height}, expected $expected'));
    expect(item.controller.send('size\r'), isTrue);
    await host.see(item, 'SIZE=${expected.cols}x${expected.rows}');
  }

  testWidgets(
      'parity-ter-06-editor-create in same and side groups and move left without restarting',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final a = await editor(host);
    final model = modelOf(tester);
    final b = await editor(host, '${create}SameGroup');
    expect(inGroup(a, 'editor'), findsOneWidget);
    expect(inGroup(b, 'editor'), findsOneWidget);
    expect(find.descendant(of: tab(b), matching: find.textContaining('Alpha')),
        findsOneWidget);
    await tester.tap(tab(a));
    await tester.pumpAndSettle();
    focused(host, a);
    await host.type(LogicalKeyboardKey.keyA, 'a');
    await host.see(a, 'ONE=a');
    expect(b.controller.screen.visibleText, isNot(contains('ONE=a')));
    final side = await editor(host, '${create}Side');
    expect(inGroup(side, 'editor-2'), findsOneWidget);
    expect(tester.getCenter(view(side)).dx,
        greaterThan(tester.getCenter(view(a)).dx));
    expect(model.items, isEmpty);
    expect(model.allSessions, unorderedEquals([a, b, side]));
    expect({a.pid, b.pid, side.pid}, hasLength(3));
    await checkSize(host, side);
    await host.invoke('workbench.action.moveEditorToLeftGroup');
    expect(inGroup(side, 'editor'), findsOneWidget);
    focused(host, side);
    await checkSize(host, side);
    expect(await tester.runAsync(() => alive(side.pid)), isTrue);
    await host.invoke(kill);
    expect(tab(side), findsNothing);
    expect(model.editorSessions, unorderedEquals([a, b]));
    expect(await tester.runAsync(() => alive(side.pid)), isFalse);
    for (final remaining in [b, a]) {
      await tester.tap(tab(remaining));
      await tester.pumpAndSettle();
      await host.invoke(kill);
      expect(remaining.controller.closed, isTrue);
    }
    expect(model.allSessions, isEmpty);
  });

  testWidgets(
      'parity-ter-06-editor-last panel session returns via tab menu with title, output and PID',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final item = await panel(host);
    final model = host.model;
    await host.invoke(renameTerminalWithArg, arguments: {'name': 'Keep Me'});
    item.controller.send('panel\r');
    await host.see(item, 'ONE=panel');
    await host.invoke(toEditor);
    expect(model.items, isEmpty);
    expect(model.active, isNull);
    expect(model.editorSessions, [item]);
    expect(model.inEditor(item), isTrue);
    focused(host, item);
    expect(
        find.descendant(
            of: tab(item), matching: find.textContaining('Keep Me')),
        findsOneWidget);
    await host.see(item, 'ONE=panel');
    await checkSize(host, item);
    await host.type(LogicalKeyboardKey.keyX, 'x');
    await host.see(item, 'ONE=x');
    await tester.tap(tab(item),
        kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('移到面板'));
    await wait(tester, () => model.active == item, 'return from tab menu');
    expect(tab(item), findsNothing);
    expect(model.editorSessions, isEmpty);
    expect(model.allSessions, [item]);
    expect(item.focus.hasFocus, isTrue);
    expect(host.commands.context['terminalEditorFocus'], isFalse);
    expect(item.identity.title, 'Keep Me');
    expect(await tester.runAsync(() => alive(item.pid)), isTrue);
    await host.see(item, 'ONE=x');
    await checkSize(host, item);
    await host.invoke(closeTerminalCommand);
    expect(await tester.runAsync(() => alive(item.pid)), isFalse);
  });

  testWidgets(
      'parity-ter-06-editor-extract just the active split pane and return by command',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final left = await panel(host);
    final right = await panel(host, split: true);
    final model = host.model;
    expect(model.activePanes, [left, right]);
    await host.invoke(toEditor);
    focused(host, right);
    expect(model.activePanes, [left]);
    expect(model.active, same(left));
    expect(model.editorSessions, [right]);
    left.controller.send('left\r');
    await host.see(left, 'ONE=left');
    expect(right.controller.screen.visibleText, isNot(contains('ONE=left')));
    await host.invoke(toPanel);
    expect(model.items, unorderedEquals([left, right]));
    expect(model.editorSessions, isEmpty);
    expect(model.active, same(right));
    expect(right.focus.hasFocus, isTrue);
    expect(host.commands.context['terminalEditorActive'], isFalse);
    await host.type(LogicalKeyboardKey.keyR, 'r');
    await host.see(right, 'ONE=r');
    await host.invoke(killAllTerminalsCommand);
    for (final item in [left, right]) {
      expect(await tester.runAsync(() => alive(item.pid)), isFalse);
    }
  });

  testWidgets(
      'parity-ter-06-editor-busy tab veto keeps its job and confirmation reaps it',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final item = await editor(host);
    final model = modelOf(tester);
    item.controller.send('child\r');
    await tester.runAsync(() async {
      final timer = Stopwatch()..start();
      while (!await item.controller.hasChildProcesses()) {
        if (timer.elapsed > const Duration(seconds: 10)) fail('cmd job');
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    final dialog = key('terminal-confirm');
    Future<void> respond(bool accept) async {
      var done = false;
      final pending =
          host.commands.execute(close).whenComplete(() => done = true);
      await wait(tester, () => dialog.evaluate().isNotEmpty, 'busy tab prompt');
      expect(dialog, findsOneWidget);
      await tester
          .tap(accept ? key('terminal-confirm-accept') : find.text('取消').last);
      await wait(tester, () => done, 'editor close decision');
      expect(await pending, CommandExecutionStatus.executed);
      expect(dialog, findsNothing);
    }

    await respond(false);
    expect(model.editorSessions, [item]);
    focused(host, item);
    expect(await tester.runAsync(() => item.controller.hasChildProcesses()),
        isTrue);
    await respond(true);
    expect(tab(item), findsNothing);
    expect(model.allSessions, isEmpty);
    expect(item.controller.closed, isTrue);
    expect(await tester.runAsync(() => alive(item.pid)), isFalse);
  });

  testWidgets(
      'parity-ter-06-editor-closing a terminal leaves an unsaved file under normal close protection',
      (tester) async {
    final host = _Host(tester);
    final file = File(p.join(host.dir.path, 'notes.txt'))
      ..writeAsStringSync('saved');
    await host
        .mount(startupFile: file.path, settings: {'files.autoSave': 'off'});
    final field = find.byType(RustTextInputField);
    final doc = tester.widget<RustTextInputField>(field).inputWindow.document;
    tester.state<RustTextInputFieldState>(field).requestFocus();
    await tester.pump();
    const draft = 'unsaved 😀\r\ntext';
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    ));
    await tester.pump();
    await tester.pump();
    expect(doc.isDirty, isTrue);
    final item = await editor(host);
    var done = false;
    final all = host.commands
        .execute('workbench.action.closeAllEditors')
        .whenComplete(() => done = true);
    await wait(
        tester,
        () => key('editor-close-dirty-dialog').evaluate().isNotEmpty,
        'bulk dirty dialog');
    await tester.tap(key('editor-close-cancel'));
    await wait(tester, () => done, 'bulk close cancellation');
    expect(await all, CommandExecutionStatus.executed);
    expect(tab(item), findsOneWidget);
    expect(doc.isDirty, isTrue);
    expect(doc.resync().content, draft);
    expect(await tester.runAsync(() => alive(item.pid)), isTrue);
    await tester.tap(tab(item));
    await tester.pumpAndSettle();
    await host.invoke(close);
    expect(tab(item), findsNothing);
    expect(key('editor-close-dirty-dialog'), findsNothing);
    expect(tester.widget<RustTextInputField>(field).inputWindow.document,
        same(doc));
    final pending = host.commands.execute(close);
    await tester.pumpAndSettle();
    expect(key('editor-close-dirty-dialog'), findsOneWidget);
    await tester.tap(key('editor-close-cancel'));
    await tester.pumpAndSettle();
    expect(await pending, CommandExecutionStatus.executed);
    expect(doc.resync().content, draft);
    expect(doc.isDirty, isTrue);
    expect(file.readAsStringSync(), 'saved');
    expect(await tester.runAsync(() => alive(item.pid)), isFalse);
  });

  testWidgets(
      'parity-ter-06-editor-drag cancels on Escape, then moves to the editor and back to a pane',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final target = await panel(host);
    final item = await panel(host);
    final model = host.model;
    final hint = key('terminal-editor-drop-hint');
    Future<TestGesture> drag(Finder source, Finder destination) async {
      final mouse = await tester.startGesture(tester.getCenter(source),
          kind: PointerDeviceKind.mouse);
      await mouse.moveBy(const Offset(-28, 0));
      await tester.pump();
      await mouse.moveTo(tester.getCenter(destination));
      await tester.pump();
      return mouse;
    }

    final row = key('terminal-tab-${item.id}');
    final body = key('editor-body-drop-editor');
    final cancelled = await drag(row, body);
    expect(hint, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(hint, findsNothing);
    await cancelled.up();
    await tester.pumpAndSettle();
    expect(model.items, [target, item]);
    expect(model.editorSessions, isEmpty);
    final move = await drag(row, body);
    expect(hint, findsOneWidget);
    await move.up();
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    expect(model.items, [target]);
    expect(model.editorSessions, [item]);
    focused(host, item);
    final other = await editor(host, '${create}Side');
    final across = await drag(tab(item), view(other));
    expect(hint, findsOneWidget);
    await across.up();
    await tester.pumpAndSettle();
    expect(inGroup(item, 'editor-2'), findsOneWidget);
    expect(inGroup(other, 'editor-2'), findsOneWidget);
    expect(view(other), findsNothing);
    focused(host, item);
    await checkSize(host, item);
    final back = await drag(tab(item), key('terminal-drop-pane-${target.id}'));
    await back.up();
    await tester.pumpAndSettle();
    expect(model.editorSessions, [other]);
    expect(view(other), findsOneWidget);
    expect(model.items, unorderedEquals([target, item]));
    expect(model.active, same(item));
    expect(tab(item), findsNothing);
    expect(item.focus.hasFocus, isTrue);
    await host.type(LogicalKeyboardKey.keyD, 'd');
    await host.see(item, 'ONE=d');
    expect(await tester.runAsync(() => alive(item.pid)), isTrue);
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-06-editor-exit removes a finished tab unless waitOnExit keeps the last frame',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final normal = await editor(host);
    final model = modelOf(tester);
    normal.controller.send('ok\r');
    await wait(tester, () => model.allSessions.isEmpty, 'natural editor exit');
    expect(normal.controller.exit?['code'], 0);
    expect(tab(normal), findsNothing);
    expect(key('terminal-confirm'), findsNothing);
    expect(host.commands.context['terminalEditorActive'], isFalse);

    await host.invoke(newTerminalWithProfile, arguments: {
      'profileName': 'Beta',
      'location': 'editor',
      'waitOnExit': 'FINISHED',
    });
    final held = model.editorSessions.single;
    await host.see(held, 'START-TWO');
    held.controller.send('q\r');
    final prompt = key('terminal-editor-wait-${held.id}');
    await wait(tester, () => prompt.evaluate().isNotEmpty, 'wait for a key');
    expect(held.controller.exit?['code'], 17);
    expect(held.controller.send('late'), isFalse);
    expect(tester.widget<Text>(prompt).data, contains('FINISHED'));
    expect(held.controller.screen.visibleText, contains('START-TWO'));
    expect(await tester.runAsync(() => alive(held.pid)), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(model.editorSessions, [held]);
    expect(prompt, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await wait(tester, () => model.allSessions.isEmpty, 'dismiss exited tab');
    expect(tab(held), findsNothing);
    expect(prompt, findsNothing);
  });

  testWidgets(
      'parity-ter-06-editor-defaultLocation opens in editor and explicit profile view overrides it',
      (tester) async {
    final host = _Host(tester);
    await host
        .mount(settings: {'terminal.integrated.defaultLocation': 'editor'});
    final first = await editor(host, newTerminalCommand);
    final model = modelOf(tester);
    expect(model.items, isEmpty);
    expect(model.editorSessions, [first]);
    await host.invoke(newTerminalWithProfile,
        arguments: {'profileName': 'Beta', 'location': 'view'});
    final second = model.items.single;
    await host.see(second, 'START-TWO');
    expect(model.active, same(second));
    expect(second.focus.hasFocus, isTrue);
    expect(host.commands.context['terminalEditorFocus'], isFalse);
    expect(model.editorSessions, [first]);
    expect(tab(first), findsOneWidget);
    await host.type(LogicalKeyboardKey.keyV, 'v');
    await host.see(second, 'TWO=v');
    expect(first.controller.screen.visibleText, isNot(contains('TWO=v')));
    await host.invoke(killAllTerminalsCommand);
    expect(model.allSessions, isEmpty);
    expect(first.controller.closed && second.controller.closed, isTrue);
  });

  testWidgets(
      'parity-ter-06-editor-Ctrl+W and Ctrl+F4 dispatch killEditor only for the focused terminal',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final outside = await panel(host);
    final model = host.model;
    for (final shortcut in [LogicalKeyboardKey.keyW, LogicalKeyboardKey.f4]) {
      final item = await editor(host);
      final dispatched = <String>[];
      final previous = host.commands.onWillExecute;
      host.commands.onWillExecute = (id) {
        dispatched.add(id);
        previous?.call(id);
      };
      try {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(shortcut);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await wait(
            tester,
            () => !model.inEditor(item) && item.controller.closed,
            'Ctrl+${shortcut.keyLabel} should close the focused editor: $dispatched');
      } finally {
        host.commands.onWillExecute = previous;
      }
      expect(dispatched.where((id) => id == kill || id == close), [kill]);
      expect(tab(item), findsNothing);
      expect(await tester.runAsync(() => alive(item.pid)), isFalse);
      expect(model.allSessions, [outside]);
      expect(model.active, same(outside));
    }
    outside.controller.send('kept\r');
    await host.see(outside, 'ONE=kept');
    await host.invoke(closeTerminalCommand);
  });

  testWidgets(
      'parity-ter-06-editor-panel tools cannot relaunch, split or kill the focused editor',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final original = await panel(host);
    final model = host.model;
    final kept = await editor(host);
    await tester.tap(key('terminal-relaunch'));
    await wait(tester, () => model.active != original && !model.starting,
        'panel relaunch');
    final replacement = model.active!;
    expect(replacement.id, original.id);
    expect(replacement.pid, isNot(original.pid));
    await wait(
        tester,
        () => replacement.controller.screen.visibleText.contains('START-ONE'),
        'replacement output');
    expect(await tester.runAsync(() => alive(original.pid)), isFalse);
    expect(model.editorSessions, [kept]);
    await tester.tap(tab(kept));
    await tester.pumpAndSettle();
    focused(host, kept);
    await tester.tap(key('terminal-split'));
    await wait(tester, () => model.activePanes.length == 2 && !model.starting,
        'panel split');
    final split = model.active!;
    await wait(
        tester,
        () => split.controller.screen.visibleText.contains('START-ONE'),
        'split output');
    expect(model.activePanes, [replacement, split]);
    var done = false;
    final closing = host.commands
        .execute(killTerminalGroupCommand)
        .whenComplete(() => done = true);
    await wait(tester, () => done, 'close just the two panel panes');
    expect(await closing, CommandExecutionStatus.executed);
    expect(model.items, isEmpty);
    final last = await panel(host);
    await tester.tap(tab(kept));
    await tester.pumpAndSettle();
    focused(host, kept);
    await tester.tap(key('terminal-kill'));
    await wait(tester, () => model.items.isEmpty && last.controller.closed,
        'panel close');
    expect(await tester.runAsync(() => alive(last.pid)), isFalse);
    expect(model.allSessions, [kept]);
    expect(await tester.runAsync(() => alive(kept.pid)), isTrue);
    kept.controller.send('safe\r');
    await host.see(kept, 'ONE=safe');
    await host.invoke(kill);
  });
}
