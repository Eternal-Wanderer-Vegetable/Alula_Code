part of 'parity_ter_04_panel_test.dart';

// The child process is simulated. The workbench owns a real PowerShell
// session and handles requests through the callback supplied at launch.
class _TerminalWindowFixture implements TerminalWindowProcess {
  _TerminalWindowFixture(this.tester) : host = _Host(tester);
  final WidgetTester tester;
  final _Host host;
  static const windows = MethodChannel('mixin.one/desktop_multi_window');
  static const messages =
      MethodChannel('mixin.one/desktop_multi_window/channels');
  static const manager = MethodChannel('window_manager');
  late TerminalPanelModel model;
  late PanelTerminal item;
  @override
  String get windowId => 'terminal-view-$processId';
  @override
  final int processId = 987654;
  @override
  late final String arguments;
  late final Future<Object?> Function(String, Object?) _request;
  Completer<int>? _exit;
  bool _exitBeforeReady = false;
  bool get live => _exit?.isCompleted == false;
  @override
  Future<int> get exitCode => _exit!.future;
  final updates = <String>[];
  Map<String, Object?>? lastFrame;
  Finder get tab => find.byKey(ValueKey('terminal-editor-tab-${item.id}'));
  AuxiliaryWindowPayload get payload =>
      AuxiliaryWindowPayload.fromArguments(arguments);

  @override
  bool kill() {
    if (!live) return false;
    _exit!.complete(-1);
    return true;
  }

  @override
  Future<Object?> invoke(String method, Object? arguments) async {
    if (!live ||
        method != terminalWindowUpdateMethod ||
        arguments is! Map ||
        arguments['token'] != payload.terminalToken) {
      return false;
    }
    final op = arguments['op'] as String;
    updates.add(op);
    if (op == 'ready' && _exitBeforeReady) {
      _exit!.complete(17);
      return false;
    }
    if (op == 'frame') {
      lastFrame =
          jsonDecode(arguments['data'] as String) as Map<String, Object?>;
    } else if (op == 'dispose') {
      _exit!.complete(0);
    }
    return true;
  }

  Future<Object?> request(String op,
      [Map<String, Object?> data = const {}]) async {
    // Deliver even late messages to verify the owner rejects stale requests.
    final accepted = await _request(terminalWindowRequestMethod, {
      'windowId': windowId,
      'token': payload.terminalToken,
      'op': op,
      ...data,
    });
    if (accepted == true &&
        live &&
        const {'restore', 'drop', 'kill', 'close', 'panel'}.contains(op)) {
      _exit!.complete(0);
    }
    return accepted;
  }

  Future<void> mount(
      {bool failCreate = false,
      bool exitBeforeReady = false,
      bool confirmExit = false,
      String? draft}) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(windows, (call) async {
      const main = {'windowId': 'main', 'windowArgument': ''};
      switch (call.method) {
        case 'getWindowDefinition':
          return main;
        case 'getAllWindows':
          return [main];
      }
      return null;
    });
    messenger.setMockMethodCallHandler(messages, (call) async => null);
    messenger.setMockMethodCallHandler(manager, (call) async {
      if (call.method == 'getBounds') {
        return {'x': 0.0, 'y': 0.0, 'width': 1420.0, 'height': 960.0};
      }
      if (call.method == 'getCursorScreenPoint') {
        return {'dx': 1550.0, 'dy': 380.0};
      }
      if (call.method == 'isVisible' || call.method == 'isFocused') {
        return true;
      }
      return null;
    });
    addTearDown(() {
      for (final channel in [windows, messages, manager]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });
    final file = File(p.join(host.dir.path, 'draft.txt'));
    if (draft != null) file.writeAsStringSync('original');
    await host.mount(
      startupFile: draft == null ? null : file.path,
      openTerminalWindow: (arguments, request) async {
        this.arguments = arguments;
        if (failCreate) {
          throw const ProcessException('terminal', [], 'launch failed');
        }
        _request = request;
        _exit = Completer<int>();
        _exitBeforeReady = exitBeforeReady;
        return this;
      },
      settings: {
        'files.autoSave': 'off',
        if (confirmExit) 'terminal.integrated.confirmOnExit': 'always',
      },
    );
    if (draft != null) {
      final field = find.byType(RustTextInputField);
      tester.state<RustTextInputFieldState>(field).requestFocus();
      await tester.pump();
      tester.testTextInput.updateEditingValue(TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      ));
      await tester.pump();
      await tester.pump();
      expect(
          tester.widget<RustTextInputField>(field).inputWindow.document.isDirty,
          isTrue);
    }
    await host.invoke('workbench.action.createTerminalEditor');
    model = tester
        .widget<TerminalEditorDropZone>(
            find.byType(TerminalEditorDropZone).first)
        .model;
    item = model.editorSessions.single;
    await host.see(item, 'START-ONE');
    expect(tab, findsOneWidget);
    expect(item.focus.hasFocus, isTrue);
  }

  Future<void> wait(bool Function() ready, String label) async {
    for (var i = 0; i < 400 && !ready(); i++) {
      await tester.pump(const Duration(milliseconds: 25));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect(ready(), isTrue, reason: '$label; updates: $updates');
    await tester.pumpAndSettle();
  }

  Future<T> settle<T>(Future<T> future,
      {bool? confirm, Future<void> Function()? duringPrompt}) async {
    var done = false;
    final result = future.whenComplete(() => done = true);
    if (confirm != null) {
      final dialog = find.byKey(const ValueKey('terminal-confirm'));
      await wait(() => dialog.evaluate().isNotEmpty, 'close confirmation');
      await duringPrompt?.call();
      await tester.tap(confirm
          ? find.byKey(const ValueKey('terminal-confirm-accept'))
          : find.text('取消').last);
      await tester.pumpAndSettle();
    }
    await wait(() => done, 'window action completed');
    return result;
  }

  Future<void> move() async {
    expect(
        await settle(
            host.commands.execute('workbench.action.moveEditorToNewWindow')),
        CommandExecutionStatus.executed);
    expect(live, isTrue);
    expect(payload.mainWindowId, 'main');
    expect(payload.terminalToken, isNotEmpty);
    expect(payload.documentId, isNull);
    expect(payload.text, isEmpty);
    await wait(() => lastFrame != null, 'initial frame');
    expect(updates, containsAllInOrder(['ready', 'frame']));
    expect(lastFrame!['pid'], item.pid);
    expect(lastFrame!['id'], item.id);
    expect(lastFrame!['title'], 'Alpha');
    expect((lastFrame!['frame'] as Map)['full'], isTrue);
    expect(tab, findsNothing);
    expect(model.editorSessions, [item]);
    expect(model.allSessions, [item]);
    expect(await request('focus', {'focused': true}), isTrue);
    await tester.pumpAndSettle();
    expect(host.commands.context['terminalFocusInAny'], isTrue);
    expect(host.commands.context['terminalFocus'], isFalse);
  }
}

void _terminalWindowTests() {
  if (!Platform.isWindows) return;
  const killEditor = 'workbench.action.terminal.killEditor';
  testWidgets(
      'parity-ter-06-window-create failure keeps the only tab and its focused shell',
      (tester) async {
    final f = _TerminalWindowFixture(tester);
    await f.mount(failCreate: true);
    await f.host.invoke('workbench.action.moveEditorToNewWindow');
    expect(f.payload.terminalToken, isNotEmpty);
    expect(f.live, isFalse);
    expect(f.updates, isEmpty);
    expect(f.model.allSessions, [f.item]);
    expect(f.model.editorSessions, [f.item]);
    expect(f.tab, findsOneWidget);
    expect(f.item.focus.hasFocus, isTrue);
    await f.host.type(LogicalKeyboardKey.keyF, 'f');
    await f.host.see(f.item, 'ONE=f');
    expect(await tester.runAsync(() => alive(f.item.pid)), isTrue);
    await f.host.invoke(killEditor);
  });

  testWidgets(
      'parity-ter-06-window-child exit before ready keeps the original editor and shell',
      (tester) async {
    final f = _TerminalWindowFixture(tester);
    await f.mount(exitBeforeReady: true);
    expect(
        await f.settle(
            f.host.commands.execute('workbench.action.moveEditorToNewWindow')),
        CommandExecutionStatus.executed);
    expect(await f.exitCode, 17);
    expect(f.updates, ['ready']);
    expect(f.lastFrame, isNull);
    expect(f.host.commands.context['terminalHasAuxiliaryWindow'], isFalse);
    expect(f.tab, findsOneWidget);
    expect(f.model.allSessions, [f.item]);
    expect(f.model.editorSessions, [f.item]);
    expect(f.item.focus.hasFocus, isTrue);
    expect(await f.request('focus', {'focused': true}), isFalse);
    expect(await f.request('input', {'text': 'stale\r'}), isFalse);
    await f.host.type(LogicalKeyboardKey.keyR, 'r');
    await f.host.see(f.item, 'ONE=r');
    expect(f.item.controller.screen.visibleText, isNot(contains('ONE=stale')));
    await f.host.invoke(killEditor);
  });

  testWidgets(
      'parity-ter-06-window-focus, input, real size and stale messages after restore',
      (tester) async {
    final f = _TerminalWindowFixture(tester);
    await f.mount();
    await f.move();
    for (final invalid in [
      {'token': 'stale'},
      {'windowId': 'another'}
    ]) {
      expect(
          await f.request('input', {...invalid, 'text': 'wrong\r'}), isFalse);
    }
    expect(await f.request('focus', {'focused': false}), isTrue);
    expect(await f.request('input', {'text': 'blurred\r'}), isFalse);
    expect(await f.request('focus', {'focused': true}), isTrue);
    expect(await f.request('resize', {'cols': 72, 'rows': 18}), isTrue);
    final screen = f.item.controller.screen;
    await f.wait(
        () => screen.cols == 72 && screen.height == 18, 'ConPTY resize');
    expect(await f.request('input', {'text': 'size\r'}), isTrue);
    await f.host.see(f.item, 'SIZE=72x18');
    expect(screen.visibleText, isNot(contains('ONE=wrong')));
    expect(screen.visibleText, isNot(contains('ONE=blurred')));
    await f.wait(
        () => (f.lastFrame!['frame'] as Map)['revision'] == screen.revision,
        'latest owner frame');
    final grid = f.lastFrame!['frame'] as Map;
    expect(grid['cols'], 72);
    expect(grid['height'], 18);
    expect(
        (grid['rows'] as List)
            .any((row) => (row['text'] as String).contains('SIZE=72x18')),
        isTrue);
    expect(await f.settle(f.request('restore')), isTrue);
    expect(await f.exitCode, 0);
    expect(f.tab, findsOneWidget);
    expect(f.model.allSessions, [f.item]);
    expect(f.item.focus.hasFocus, isTrue);
    expect(await f.request('input', {'text': 'late\r'}), isFalse);
    expect(await f.request('close'), isFalse);
    await f.host.type(LogicalKeyboardKey.keyM, 'm');
    await f.host.see(f.item, 'ONE=m');
    expect(screen.visibleText, isNot(contains('ONE=late')));
    await f.host.invoke(killEditor);
    expect(await tester.runAsync(() => alive(f.item.pid)), isFalse);
  });

  testWidgets(
      'parity-ter-06-window-busy tab veto and window close return a live job to the editor',
      (tester) async {
    final f = _TerminalWindowFixture(tester);
    await f.mount();
    final controller = f.item.controller;
    controller.send('child\r');
    await tester.runAsync(() async {
      final clock = Stopwatch()..start();
      while (!await controller.hasChildProcesses()) {
        if (clock.elapsed > const Duration(seconds: 10)) fail('cmd job');
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    await f.move();
    expect(await f.settle(f.request('kill'), confirm: false), isFalse);
    expect(f.tab, findsNothing);
    expect(f.live, isTrue);
    expect(await tester.runAsync(() => controller.hasChildProcesses()), isTrue);
    expect(await f.settle(f.request('close')), isTrue);
    expect(f.tab, findsOneWidget);
    expect(f.model.editorSessions, [f.item]);
    expect(await tester.runAsync(() => controller.hasChildProcesses()), isTrue);
    expect(await f.settle(f.host.commands.execute(killEditor), confirm: true),
        CommandExecutionStatus.executed);
    expect(await tester.runAsync(() => alive(f.item.pid)), isFalse);
  });

  testWidgets(
      'parity-ter-06-window-owner close veto leaves the floating shell interactive',
      (tester) async {
    final f = _TerminalWindowFixture(tester);
    const draft = 'keep me 😀\r\n未保存';
    await f.mount(confirmExit: true, draft: draft);
    await f.move();
    final close =
        tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar)).closeWindow!;
    var closed = false;
    await f.settle(
        close(() async {
          closed = true;
        }),
        confirm: false,
        duringPrompt: () async {
          expect(await f.request('input', {'text': 'blocked\r'}), isFalse);
          expect(await f.request('resize', {'cols': 74, 'rows': 19}), isTrue);
        });
    expect(closed, isFalse);
    final screen = f.item.controller.screen;
    await f.wait(() => screen.cols == 74 && screen.height == 19,
        'resize during confirmation');
    expect(screen.visibleText, isNot(contains('ONE=blocked')));
    expect(f.live, isTrue);
    expect(f.updates, isNot(contains('dispose')));
    final owner = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField))
        .inputWindow
        .document;
    expect(owner.isDirty, isTrue);
    expect(owner.resync().content, draft);
    expect(File(p.join(f.host.dir.path, 'draft.txt')).readAsStringSync(),
        'original');
    expect(await f.request('focus', {'focused': true}), isTrue);
    expect(await f.request('input', {'text': 'kept\r'}), isTrue);
    await f.host.see(f.item, 'ONE=kept');
    expect(
        await f.settle(f.host.commands
            .execute('workbench.action.restoreEditorsToMainWindow')),
        CommandExecutionStatus.executed);
    expect(f.updates, contains('dispose'));
    expect(f.tab, findsOneWidget);
    expect(f.model.allSessions, [f.item]);
    await f.host.invoke(killEditor);
  });

  testWidgets(
      'parity-ter-06-window-drag aborts on escape and lost window returns the only owner',
      (tester) async {
    final f = _TerminalWindowFixture(tester);
    await f.mount();
    Future<TestGesture> outside() async {
      final gesture = await tester.startGesture(tester.getCenter(f.tab),
          kind: PointerDeviceKind.mouse);
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.moveTo(const Offset(1550, 380));
      await tester.pump();
      return gesture;
    }

    final cancelled = await outside();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await cancelled.up();
    await tester.pumpAndSettle();
    expect(f.live, isFalse);
    expect(f.tab, findsOneWidget);
    final interrupted = await outside();
    await interrupted.cancel();
    await tester.pumpAndSettle();
    expect(f.live, isFalse);
    expect(f.model.allSessions, [f.item]);
    final completed = await outside();
    await completed.up();
    await f.wait(() => f.lastFrame != null, 'drag beyond window');
    expect(f.live, isTrue);
    expect(f.tab, findsNothing);
    expect(await f.request('focus', {'focused': true}), isTrue);
    expect(f.host.commands.context['terminalAuxiliaryId'], f.item.id);
    expect(f.kill(), isTrue);
    expect(await f.exitCode, -1);
    await f.wait(
        () => f.tab.evaluate().isNotEmpty, 'lost window recovers editor');
    expect(f.model.allSessions, [f.item]);
    expect(f.item.focus.hasFocus, isTrue);
    expect(await f.request('input', {'text': 'orphan\r'}), isFalse);
    await f.host.type(LogicalKeyboardKey.keyZ, 'z');
    await f.host.see(f.item, 'ONE=z');
    await f.host.invoke(killEditor);
  });

  testWidgets(
      'parity-ter-06-window-owner exit drains child before closing the process',
      (tester) async {
    final f = _TerminalWindowFixture(tester);
    await f.mount(confirmExit: true);
    await f.move();
    final close =
        tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar)).closeWindow!;
    // The native close callback may run during pump. Snapshot at that
    // instant, then use Flutter's guarded assertions once pump completes.
    final atClose = <(int, bool)>[];
    await f.settle(close(() async {
      atClose.add((f.model.allSessions.length, f.live));
    }), confirm: true);
    expect(atClose, [(0, false)]);
    expect(f.updates.where((op) => op == 'dispose'), hasLength(1));
    expect(await tester.runAsync(() => alive(f.item.pid)), isFalse);
  });

  testWidgets(
      'parity-ter-06-window-new compact terminal is independent and can return to the panel',
      (tester) async {
    final f = _TerminalWindowFixture(tester);
    await f.mount();
    expect(
        await f.settle(f.host.commands
            .execute('workbench.action.terminal.newInNewWindow')),
        CommandExecutionStatus.executed);
    await f.wait(() => f.lastFrame != null, 'compact first frame');
    expect(f.payload.terminalCompact, isTrue);
    expect(f.tab, findsOneWidget);
    final second = f.model.editorSessions.singleWhere((item) => item != f.item);
    expect(second.pid, isNot(f.item.pid));
    expect(f.lastFrame!['pid'], second.pid);
    await f.wait(
        () => second.controller.screen.visibleText.contains('START-ONE'),
        'second startup');
    expect(await f.request('focus', {'focused': true}), isTrue);
    expect(await f.request('input', {'text': 'win\r'}), isTrue);
    await f.wait(() => second.controller.screen.visibleText.contains('ONE=win'),
        'second echo');
    expect(f.item.controller.screen.visibleText, isNot(contains('ONE=win')));
    expect(await f.settle(f.request('panel')), isTrue);
    expect(f.model.items, [second]);
    expect(f.model.editorSessions, [f.item]);
    expect(second.focus.hasFocus, isTrue);
    expect(await f.request('input', {'text': 'late\r'}), isFalse);
    expect(await f.settle(f.host.commands.execute(killAllTerminalsCommand)),
        CommandExecutionStatus.executed);
    expect(f.model.allSessions, isEmpty);
  });

  testWidgets(
      'parity-ter-06-window-panel move rejects out-of-bounds drop and returns on a main-window hit',
      (tester) async {
    final f = _TerminalWindowFixture(tester);
    await f.mount();
    await f.host.invoke('workbench.action.terminal.moveToTerminalPanel');
    expect(f.model.items, [f.item]);
    expect(
        await f.settle(f.host.commands
            .execute('workbench.action.terminal.moveIntoNewWindow')),
        CommandExecutionStatus.executed);
    await f.wait(() => f.lastFrame != null, 'panel to floating');
    expect(f.payload.terminalCompact, isFalse);
    expect(f.model.items, isEmpty);
    expect(f.model.allSessions, [f.item]);
    expect(await f.request('drop', {'x': -2.0, 'y': 100.0}), isFalse);
    expect(f.tab, findsNothing);
    expect(await f.settle(f.request('drop', {'x': 420.0, 'y': 361.0})), isTrue);
    expect(f.tab, findsOneWidget);
    expect(f.item.focus.hasFocus, isTrue);
    expect(f.model.allSessions, [f.item]);
    await f.host.invoke(killEditor);
  });
}
