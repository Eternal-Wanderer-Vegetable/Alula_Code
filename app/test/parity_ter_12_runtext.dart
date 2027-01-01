part of 'parity_ter_04_panel_test.dart';

class _RunTrust extends WorkspaceTrustStore {
  _RunTrust(String path, this.snapshot) : super(applicationDataDirectory: path);
  final WorkspaceTrustSnapshot snapshot;
  @override
  Future<WorkspaceTrustSnapshot> load() async => snapshot;
}

class _RunProbe extends _Probe {
  _RunProbe(super.home);
  Future<void> Function()? onCheck;
  @override
  Future<bool> executable(String path) async {
    final check = onCheck;
    onCheck = null;
    if (check != null) await check();
    return super.executable(path);
  }
}

void _terminalRunTests() {
  if (!Platform.isWindows) return;
  const id = 'parity-ter-12-runtext';
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  final field = find.byType(RustTextInputField);
  Future<void> trusted(_Host host) async {
    final trust = WorkspaceTrustStore(applicationDataDirectory: host.dir.path);
    await host.tester
        .runAsync(() => trust.setTrustForPaths([host.dir.path], trusted: true));
    final snapshot = await host.tester.runAsync(trust.load);
    host.trustStore = _RunTrust(host.dir.path, snapshot!);
  }

  Future<RustTextInputFieldState> edit(
      WidgetTester t, String text, TextSelection selection) async {
    final state = t.state<RustTextInputFieldState>(field);
    state.requestFocus();
    await t.pump();
    t.testTextInput
        .updateEditingValue(TextEditingValue(text: text, selection: selection));
    await t.pumpAndSettle();
    return state;
  }

  testWidgets(
      '$id active session receives selection, current line and blank once',
      (t) async {
    final host = _Host(t);
    final file = File(p.join(host.dir.path, '中 文.txt'))
      ..writeAsStringSync('saved');
    await trusted(host);
    await host
        .mount(startupFile: file.path, settings: {'files.autoSave': 'off'});
    final doc = t.widget<RustTextInputField>(field).inputWindow.document;
    const text = '  begin  \n  中&文  \n   \nend';
    final state = await edit(t, text, const TextSelection.collapsed(offset: 4));
    await host.invoke(runTerminalSelection);
    final first = host.model.active!;
    await host.see(first, 'ONE=begin');
    expect(host.commands.context['terminalFocus'], isFalse);
    expect(t.widget<RustTextInputField>(field).focusNode!.hasFocus, isTrue);
    await host.invoke(newTerminalCommand);
    final second = host.model.active!;
    await host.see(second, 'START-ONE');
    expect(first.id, isNot(second.id));
    final start = text.indexOf('\n') + 1, end = text.indexOf('\n', start);
    await edit(t, text, TextSelection(baseOffset: end, extentOffset: start));
    final before = state.editingValue;
    final version = doc.version;
    await host.invoke(runTerminalSelection);
    await host.see(second, 'ONE=  中&文');
    expect(first.controller.screen.visibleText, isNot(contains('中&文')));
    expect(state.editingValue, before);
    expect(doc.version, version);
    expect(doc.isDirty, isTrue);
    await edit(t, text, TextSelection.collapsed(offset: end + 2));
    await host.invoke(runTerminalSelection);
    await edit(t, text, TextSelection.collapsed(offset: text.length));
    await host.invoke(runTerminalSelection);
    await host.see(second, 'ONE=end');
    expect('ONE='.allMatches(second.controller.screen.visibleText).length, 3);
    expect(file.readAsStringSync(), 'saved');
    await host.invoke(killAllTerminalsCommand);
  }, variant: windows);

  testWidgets('$id bracketed selection sends one wrapper and one final Enter',
      (t) async {
    final host = _Host(t);
    const script = _rawInputSetup +
        r'''
[Console]::Write("$([char]27)[?2004hRAW<")
while($true) {
  $b=$inputStream.ReadByte()
  if($b -lt 0){ break }
  [Console]::Write($b.ToString("X2"))
}
''';
    await host.mount(settings: {
      'terminal.integrated.profiles.windows': {
        'Alpha': {
          'path': _ps,
          'args': [
            '-NoProfile',
            '-NoLogo',
            '-EncodedCommand',
            base64Encode(
                Uint16List.fromList(script.codeUnits).buffer.asUint8List())
          ]
        }
      }
    });
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'RAW<');
    expect(item.controller.screen.modes['paste'], isTrue);
    final state = await edit(
        t, 'xA\nB\ny', const TextSelection(baseOffset: 1, extentOffset: 5));
    final before = state.editingValue;
    await host.invoke(runTerminalSelection);
    expect(item.controller.send('Z'), isTrue);
    await host.see(item, 'RAW<1B5B3230307E410D420D1B5B3230317E0D5A');
    expect(state.editingValue, before);
    await host.invoke(closeTerminalCommand);
  }, variant: windows);

  testWidgets('$id executes the quoted disk path once and keeps unsaved edits',
      (t) async {
    final host = _Host(t);
    final file = File(p.join(host.dir.path, r"中 文 & ' ($demo).cmd"))
      ..writeAsStringSync(
          '@echo off\r\n@echo RUNOK>>"%~dp0executions.txt"\r\n@echo COMPLETED\r\n');
    await trusted(host);
    final result = File(p.join(host.dir.path, 'executions.txt'));
    await host.mount(startupFile: file.path, settings: {
      'files.autoSave': 'off',
      'terminal.integrated.focusAfterRun': 'terminal',
      'terminal.integrated.profiles.windows': {
        'Alpha': {
          'path': _ps,
          'args': [
            '-NoProfile',
            '-NoLogo',
            '-NoExit',
            '-Command',
            r"Remove-Module PSReadLine -ErrorAction SilentlyContinue; [Console]::WriteLine('RUNREADY')"
          ]
        }
      }
    });
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'RUNREADY');
    final state = await edit(t, '@echo UNSAVED',
        const TextSelection(baseOffset: 6, extentOffset: 13));
    final doc = t.widget<RustTextInputField>(field).inputWindow.document;
    final before = state.editingValue;
    final version = doc.version;
    await host.invoke(runTerminalFile);
    await host.see(item, 'COMPLETED');
    expect(result.readAsLinesSync(), ['RUNOK']);
    expect(item.focus.hasPrimaryFocus, isTrue);
    expect(state.editingValue, before);
    expect(doc.version, version);
    expect(doc.isDirty, isTrue);
    expect(file.readAsStringSync(), isNot(contains('UNSAVED')));
    await host.invoke(closeTerminalCommand);
  }, variant: windows);

  testWidgets('$id read-only current line and accessible buffer deferral',
      (t) async {
    final host = _Host(t);
    final file = File(p.join(host.dir.path, 'readonly.txt'))
      ..writeAsStringSync('  read-only  \r\n');
    await trusted(host);
    expect(Process.runSync('attrib', ['+R', file.path]).exitCode, 0);
    try {
      await host.mount(
          startupFile: file.path,
          settings: {'terminal.integrated.focusAfterRun': 'accessible-buffer'});
      final state = t.state<RustTextInputFieldState>(field);
      final doc = t.widget<RustTextInputField>(field).inputWindow.document;
      state.requestFocus();
      await t.pumpAndSettle();
      final before = state.editingValue;
      await host.invoke(runTerminalSelection);
      await host.see(host.model.active!, 'ONE=read-only');
      expect(host.model.active!.focus.hasFocus, isFalse);
      expect(state.editingValue, before);
      expect(doc.isDirty, isFalse);
      expect(file.readAsStringSync(), '  read-only  \r\n');
      await host.invoke(closeTerminalCommand);
    } finally {
      Process.runSync('attrib', ['-R', file.path]);
    }
  }, variant: windows);

  testWidgets('$id no document, untitled file and text in editor terminal',
      (t) async {
    final host = _Host(t);
    await host
        .mount(settings: {'terminal.integrated.defaultLocation': 'editor'});
    await host.invoke('workbench.action.openWalkthrough');
    expect(field, findsNothing);
    await host.invoke(runTerminalSelection);
    expect(host.commands.context['terminalCount'], 0);
    await host.invoke('workbench.action.files.newUntitledFile');
    final state =
        await edit(t, 'draft', const TextSelection.collapsed(offset: 3));
    final before = state.editingValue;
    await host.invoke(runTerminalFile);
    expect(find.textContaining('只能在终端中运行磁盘上的文件'), findsWidgets);
    expect(host.commands.context['terminalCount'], 1);
    await host.invoke(runTerminalSelection);
    expect(host.commands.context['terminalCount'], 1);
    expect(state.editingValue, before);
    expect(t.widget<RustTextInputField>(field).focusNode!.hasFocus, isTrue);
    await host.invoke(runTerminalSelection);
    expect(host.commands.context['terminalCount'], 1);
    await host.invoke(toggleTerminalCommand);
    final item = host.model.editorSessions.single;
    await host.see(item, 'ONE=draft');
    expect('ONE='.allMatches(item.controller.screen.visibleText).length, 2);
    expect(
        'ONE=draft'.allMatches(item.controller.screen.visibleText).length, 2);
  }, variant: windows);

  testWidgets(
      '$id starting a new document during profile discovery cancels the run',
      (t) async {
    final host = _Host(t);
    final file = File(p.join(host.dir.path, 'cancel.txt'))
      ..writeAsStringSync('old');
    await trusted(host);
    final probe = _RunProbe(host.dir.path);
    await host.mount(startupFile: file.path, probe: probe);
    final state =
        await edit(t, 'draft', const TextSelection.collapsed(offset: 1));
    final doc = t.widget<RustTextInputField>(field).inputWindow.document;
    final version = doc.version;
    final selection = state.editingValue.selection;
    probe.onCheck = () async {
      await host.commands.execute('workbench.action.files.newUntitledFile');
    };
    await host.invoke(runTerminalSelection);
    expect(probe.onCheck, isNull);
    expect(host.commands.context['terminalCount'], 0);
    expect(t.widget<RustTextInputField>(field).inputWindow.document,
        isNot(same(doc)));
    await host.invoke('workbench.action.closeActiveEditor');
    expect(t.state<RustTextInputFieldState>(field).editingValue.selection,
        selection);
    expect(doc.isDirty, isTrue);
    expect(doc.version, version);
    expect(file.readAsStringSync(), 'old');
  }, variant: windows);

  testWidgets(
      '$id restricted workspace refuses text even with a workspace override',
      (t) async {
    final host = _Host(t);
    final root = Directory(p.join(host.dir.path, 'restricted'))..createSync();
    final file = File(p.join(root.path, 'safe.txt'))
      ..writeAsStringSync('restricted');
    File(p.join(root.path, '.vscode', 'settings.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
          jsonEncode({'terminal.integrated.allowInUntrustedWorkspace': true}));
    await host.mount(autoFolder: root.path, startupFile: file.path);
    expect(field, findsOneWidget);
    final before = t.state<RustTextInputFieldState>(field).editingValue;
    await host.invoke(runTerminalSelection);
    expect(find.textContaining('受限模式下无法在终端运行'), findsWidgets);
    expect(host.commands.context['terminalCount'], 0);
    expect(t.state<RustTextInputFieldState>(field).editingValue, before);
  }, variant: windows);
}
