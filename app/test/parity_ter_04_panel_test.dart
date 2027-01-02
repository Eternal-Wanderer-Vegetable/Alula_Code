import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/terminal/terminal_panel.dart';
import 'package:alula_app/terminal/terminal_history.dart';
import 'package:alula_app/terminal/terminal_links.dart';
import 'package:alula_app/terminal/terminal_suggest.dart';
import 'package:alula_app/terminal/terminal_run.dart';
import 'package:alula_app/terminal/terminal_keys.dart';
import 'package:alula_app/terminal/terminal_window.dart';
import 'package:alula_app/workbench/terminal_window_process.dart';
import 'package:alula_app/workbench/auxiliary_window.dart'
    show AuxiliaryWindowPayload;
import 'package:alula_app/terminal/external_terminal.dart';
import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/terminal/terminal_identity.dart';
import 'package:alula_app/terminal/terminal_changes.dart';
import 'package:alula_app/workbench/product_icon_theme.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:alula_app/workbench/workbench_color_customizations.dart';
import 'package:alula_app/terminal/terminal_profile_menu.dart';
import 'package:alula_app/terminal/terminal_profile_probe.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart'
    show TerminalScreen;
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/desktop_window.dart' show WindowListener;
import 'package:alula_app/workbench/window_chrome_configuration.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

part 'parity_ter_04_lifecycle.dart';
part 'parity_ter_05_tabs.dart';
part 'parity_ter_05_drag.dart';
part 'parity_ter_06_editor.dart';
part 'parity_ter_06_window.dart';
part 'parity_ter_09_font.dart';
part 'parity_ter_09_colors.dart';
part 'parity_ter_09_gpu.dart';
part 'parity_ter_03_echo.dart';
part 'parity_ter_12_keys.dart';
part 'parity_ter_12_pointer.dart';
part 'parity_ter_11_selection.dart';
part 'parity_ter_10_find.dart';
part 'parity_ter_15_marks.dart';
part 'parity_ter_15_decorations.dart';
part 'parity_ter_25_guide.dart';
part 'parity_ter_16_history.dart';
part 'parity_ter_16_picker.dart';
part 'parity_ter_16_sticky.dart';
part 'parity_ter_13_detectlinks.dart';
part 'parity_ter_13_openlinks.dart';
part 'parity_ter_17_providers.dart';
part 'parity_ter_14_integration.dart';
part 'parity_ter_11_copy.dart';
part 'parity_ter_11_paste.dart';
part 'parity_ter_12_runtext.dart';
part 'parity_ter_05_split.dart';
part 'parity_ter_05_dimensions.dart';
part 'parity_ter_05_content.dart';
part 'parity_ter_05_split_cwd.dart';
part 'parity_ter_04_identity.dart';
part 'parity_ter_04_entry.dart';
part 'parity_ter_08_explorer.dart';
part 'parity_ter_08_changes.dart';
part 'parity_ter_22_external.dart';
part 'parity_ter_22_routes.dart';
part 'parity_ter_22_scm_routes.dart';

final _ps = Platform.environment['SystemRoot']! +
    r'\System32\WindowsPowerShell\v1.0\powershell.exe';

class _Probe implements TerminalProfileProbe {
  _Probe(this.home);
  final String home;
  @override
  Map<String, String> get environment =>
      {...Platform.environment, 'USERPROFILE': home};
  @override
  Future<bool> executable(String path) async => path == _ps;
  @override
  Future<List<String>> children(String path) async => [];
  @override
  Future<List<String>> distributions(Future<void> cancelled) async => [];
  @override
  Future<List<String>> unixShells() async => [];
}

Map<String, Object?> _profile(String label, {String? cwd}) {
  final script = r'''
[Console]::WriteLine("START-TAG")
[Console]::WriteLine("ENV="+$env:ALULA_CHANGE_TEST+";")
[Console]::WriteLine("DIR="+[IO.Path]::GetFileName([Environment]::CurrentDirectory))
while (($value=[Console]::ReadLine()) -ne $null) {
  if($value -eq 'manual'){
    [Console]::Write("$([char]27)]633;A$([char]7)$([char]27)]633;P;Cwd=/fixture$([char]7)")
    [Console]::WriteLine("REPORTED")
    continue
  }
  if($value -eq 'wide'){ [Console]::WriteLine(('W' * 310) + 'WIDE'); continue }
  if($value -eq 'huge'){ [Console]::WriteLine(('H' * 2700) + 'HUGE'); continue }
  if($value -eq 'pwd'){ [Console]::WriteLine('CWD64='+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes([Environment]::CurrentDirectory))); continue }
  if($value -eq 'env'){ [Console]::WriteLine('STILL='+$env:ALULA_CHANGE_TEST+';'); continue }
  if($value -eq 'q'){ exit 17 }
  if($value -eq 'ok'){ exit 0 }
  if($value.StartsWith('title=')){ [Console]::Title=$value.Substring(6); [Console]::WriteLine('OSC_SENT'); continue }
  if($value -eq 'child'){ & "$env:SystemRoot\System32\cmd.exe" /d /q /k; continue }
  if($value -eq 'size'){ [Console]::WriteLine("SIZE="+[Console]::WindowWidth+"x"+[Console]::WindowHeight); continue }
  [Console]::WriteLine("TAG="+$value)
}
'''
      .replaceAll('TAG', label);
  return {
    'path': _ps,
    if (cwd != null) 'cwd': cwd,
    'args': [
      '-NoProfile',
      '-NonInteractive',
      '-NoLogo',
      '-EncodedCommand',
      base64Encode(Uint16List.fromList(script.codeUnits).buffer.asUint8List())
    ]
  };
}

Future<void> until(bool Function() ready, String Function() description) async {
  final clock = Stopwatch()..start();
  while (!ready()) {
    if (clock.elapsed > const Duration(seconds: 15)) fail(description());
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<bool> alive(int pid) async {
  final result = await Process.run(
      p.join(Platform.environment['SystemRoot']!, 'System32', 'tasklist.exe'),
      ['/FI', 'PID eq $pid', '/FO', 'CSV', '/NH'],
      stdoutEncoding: latin1,
      stderrEncoding: latin1);
  expect(result.exitCode, 0);
  return (result.stdout as String).contains(',"$pid",');
}

class _Host {
  _Host(this.tester);
  final WidgetTester tester;
  final dir = Directory.systemTemp.createTempSync('alula-ter04-');
  late CommandService commands;
  WorkspaceTrustStore? trustStore;
  TerminalPanelModel get model =>
      tester.widget<TerminalPanel>(find.byType(TerminalPanel)).model;
  Future<void> mount(
      {bool project = false,
      bool nativeMenu = false,
      OpenTerminalWindow? openTerminalWindow,
      TerminalLinkServices links = const TerminalLinkServices(),
      List<TerminalCompletionProvider> providers = const [],
      Future<void> Function(ExternalTerminalLaunch)? external,
      String? autoFolder,
      String? startupFile,
      TerminalProfileProbe? probe,
      Map<String, Object?> settings = const {}}) async {
    tester.view.physicalSize = const Size(1420, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await unmount();
      await deleteWatchedFixture(dir, tester: tester);
    });
    final root = Directory(p.join(dir.path, 'project'))..createSync();
    final home = Directory(p.join(dir.path, 'home'))..createSync();
    final session = SessionStore(path: p.join(dir.path, 'session.json'));
    if (project) {
      expect(
          session.save({
            'v': 1,
            'workspace': root.path,
            'groups': [
              {'region': 'editor', 'docs': []}
            ]
          }),
          isTrue);
    }
    if (Platform.isWindows) {
      File(p.join(dir.path, 'settings.json')).writeAsStringSync(jsonEncode({
        'terminal.integrated.profiles.windows': {
          'Alpha': {..._profile('ONE'), 'overrideName': true},
          'Beta': _profile('TWO'),
          'Bad': _profile('BAD', cwd: p.join(dir.path, 'absent'))
        },
        'terminal.integrated.defaultProfile.windows': 'Alpha',
        'terminal.integrated.useWslProfiles': false,
        ...settings
      }));
    }
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData(extensions: [
          WorkbenchColors.forTheme(settings['workbench.colorTheme'] as String?)
        ]),
        home: WindowChromeConfigurationScope(
            configuration: WindowChromeConfiguration.forPlatform(
                nativeMenu ? TargetPlatform.macOS : defaultTargetPlatform),
            child: WorkbenchPage(
                sessionStore: session,
                autoFolder: autoFolder,
                startupFile: startupFile,
                workspaceTrustStore: trustStore ??
                    WorkspaceTrustStore(applicationDataDirectory: dir.path),
                layoutStore: LayoutStore(path: p.join(dir.path, 'layout.json')),
                keybindingsStore:
                    KeybindingsStore(path: p.join(dir.path, 'keys.json')),
                recentHistoryPath: p.join(dir.path, 'recent.json'),
                terminalProfileProbe: probe ?? _Probe(home.path),
                externalTerminalLauncher: external,
                terminalLinkServices: links,
                terminalCompletionProviders: providers,
                openTerminalWindow: openTerminalWindow,
                onCommandServiceReady: (service) => commands = service))));
    await tester.pumpAndSettle();
  }

  Future<void> unmount() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Future<void> invoke(String command, {Object? arguments}) async {
    final status = await tester
        .runAsync(() => commands.execute(command, arguments: arguments));
    expect(status, CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
  }

  Future<void> shortcut({bool create = false}) async {
    await tester.runAsync(() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (create) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.backquote);
      if (create) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });
    await tester.pumpAndSettle();
  }

  Future<void> see(PanelTerminal item, String value) async {
    final owner = item.controller;
    await tester.runAsync(() => until(
        () => owner.screen.visibleText.contains(value),
        () =>
            '${item.label} missing $value ${owner.error} ${owner.screen.visibleText}'));
    await tester.pumpAndSettle();
  }

  Future<void> type(LogicalKeyboardKey key, String character) async {
    await tester.sendKeyEvent(key, character: character);
    tester.testTextInput.enterText(character);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
  }
}

// Character coordinates exclude the command gutter and overview ruler.
// Check both margins independently of the production layout constants.
Rect _terminalGridRect(WidgetTester tester, Finder viewport) {
  final outer = tester.getRect(viewport);
  final grid = tester.getRect(find.descendant(
      of: viewport,
      matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is TerminalGridPainter)));
  expect(grid.left - outer.left, closeTo(20, 0.001));
  expect(outer.right - grid.right, closeTo(6, 0.001));
  expect(grid.height, closeTo(outer.height, 0.001));
  return grid;
}

void main() {
  setUp(mockNativeDragDrop);
  testWidgets('parity-ter-04-panel empty commands and unsupported platform',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    expect(host.commands.context['terminalCount'], 0);
    expect(host.commands.isEnabled(closeTerminalCommand), isFalse);
    expect(host.commands.isEnabled(newTerminalCommand), Platform.isWindows);
    expect(host.commands.byId(toggleTerminalCommand)!.shortcut, isNotNull);
    if (!Platform.isWindows) {
      await host.invoke(toggleTerminalCommand);
      expect(find.text('当前平台尚不支持集成终端'), findsOneWidget);
      expect(host.commands.context['terminalViewShowing'], isTrue);
      await host.invoke(toggleTerminalCommand);
      expect(host.commands.context['terminalViewShowing'], isFalse);
    }
  });

  registerTabTests();
  _dragTests();
  _terminalEditorTests();
  _terminalWindowTests();
  _terminalFontTests();
  _terminalColorTests();
  _terminalGpuTests();
  _terminalEchoTests();
  _terminalKeyTests();
  _terminalPointerTests();
  _terminalSelectionTests();
  _terminalFindTests();
  _terminalMarkTests();
  _terminalDecorationTests();
  _terminalGuideTests();
  _terminalHistoryTests();
  _terminalPickerTests();
  _terminalStickyTests();
  _terminalDetectLinksTests();
  _terminalOpenLinksTests();
  _terminalProviderTests();
  _terminalCopyTests();
  _terminalPasteTests();
  _terminalRunTests();
  _splitTests();
  _dimensionTests();
  _contentTests();
  _splitCwdTests();
  registerIdentityTests();
  registerEntryTests();
  registerExternalTests();
  if (!Platform.isWindows) return;
  registerRouteTests();
  registerScmRouteTests();
  registerChangeTests();
  registerExplorerTests();
  registerLifecycleTests();
  _integrationTests();
  testWidgets(
      'parity-ter-03-ime session changes preserve editor selection and undo',
      (tester) async {
    final host = _Host(tester);
    final file = File(p.join(host.dir.path, 'notes.txt'))
      ..writeAsStringSync('saved');
    await host
        .mount(startupFile: file.path, settings: {'files.autoSave': 'off'});
    final field = find.byType(RustTextInputField);
    final state = tester.state<RustTextInputFieldState>(field);
    final doc = tester.widget<RustTextInputField>(field).inputWindow.document;
    state.requestFocus();
    await tester.pump();
    const draft = 'draft 😀 edited';
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: draft, selection: TextSelection(baseOffset: 6, extentOffset: 8)));
    await tester.pumpAndSettle();
    final before = state.editingValue;
    final version = doc.version;
    expect(before.text, draft);
    expect(before.selection.textInside(before.text), '😀');
    await host.invoke(newTerminalCommand);
    final first = host.model.active!;
    await host.see(first, 'START-ONE');
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: 'pending',
        composing: TextRange(start: 0, end: 7),
        selection: TextSelection.collapsed(offset: 7)));
    await tester.pump();
    await host.invoke(newTerminalCommand);
    final second = host.model.active!;
    await host.see(second, 'START-ONE');
    await host.type(LogicalKeyboardKey.keyB, 'b');
    await host.see(second, 'ONE=b');
    await host.invoke(previousTerminalCommand);
    await host.type(LogicalKeyboardKey.keyA, 'a');
    await host.see(first, 'ONE=a');
    for (final item in [first, second]) {
      expect(item.controller.screen.visibleText, isNot(contains('pending')));
    }
    expect(doc.version, version);
    expect(state.editingValue, before);
    state.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(state.editingValue.text, 'saved');
    expect(file.readAsStringSync(), 'saved');
  });
  testWidgets('parity-ter-04-panel keyboard, switch, move, hide and dispose',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final context = host.commands.context;
    await host.shortcut(create: true);
    await tester.runAsync(() => until(
        () => context['terminalCount'] == 1,
        () =>
            '${context["terminalViewShowing"]} ${context["terminalStarting"]}'));
    await tester.pumpAndSettle();
    final model = host.model;
    final one = model.active!;
    await host.see(one, 'DIR=home');
    expect(context['terminalFocus'], isTrue);
    await host.type(LogicalKeyboardKey.keyA, 'a');
    await host.see(one, 'ONE=a');
    await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('terminal-profiles'))));
    await tester.pumpAndSettle();
    final beta = find.byKey(const ValueKey('qi-Beta'));
    for (var i = 0; i < 100 && beta.evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
    await tester.tap(beta);
    await tester.pumpAndSettle();
    await tester.runAsync(() =>
        until(() => context['terminalCount'] == 2, () => 'Beta launch failed'));
    await tester.pumpAndSettle();
    final two = model.active!;
    expect(two.pid, isNot(one.pid));
    await host.see(two, 'START-TWO');
    expect(context['terminalCount'], 2);
    await host.type(LogicalKeyboardKey.keyB, 'b');
    await host.see(two, 'TWO=b');
    expect(one.controller.screen.visibleText, isNot(contains('ONE=b')));
    await tester.tap(find.byKey(const ValueKey('terminal-switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1: Alpha').last);
    await tester.pumpAndSettle();
    expect(model.active, same(one));
    await host.invoke(nextTerminalCommand);
    await host.invoke(previousTerminalCommand);
    expect(model.active, same(one));
    await host.invoke('workbench.action.positionPanelRight');
    expect(host.model, same(model));
    expect(context['terminalFocus'], isTrue);
    await host.shortcut();
    expect(context['terminalViewShowing'], isFalse);
    expect(context['terminalFocus'], isFalse);
    expect(one.controller.closed, isFalse);
    expect(two.controller.closed, isFalse);
    expect(await tester.runAsync(() => alive(one.pid)), isTrue);
    expect(await tester.runAsync(() => alive(two.pid)), isTrue);
    await host.shortcut();
    expect(context['terminalFocus'], isTrue);
    await host.invoke(nextTerminalCommand);
    expect(host.model.active, same(two));
    await host.type(LogicalKeyboardKey.keyQ, 'q');
    await tester.runAsync(
        () => two.controller.done.timeout(const Duration(seconds: 10)));
    await tester.pumpAndSettle();
    expect(two.controller.exit?['code'], 17);
    expect(find.textContaining('终端进程已退出，状态为 17'), findsWidgets);
    expect(model.active, same(one));
    expect(context['terminalCount'], 1);
    await host.unmount();
    await tester.runAsync(
        () => one.controller.done.timeout(const Duration(seconds: 10)));
    expect(one.controller.closed, isTrue);
    expect(await tester.runAsync(() => alive(one.pid)), isFalse);
    expect(model.items, isEmpty);
    expect(await tester.runAsync(() => alive(two.pid)), isFalse);
  });

  testWidgets(
      'parity-ter-04-panel project cwd, failed launch, recovery and close',
      (tester) async {
    final host = _Host(tester);
    await host.mount(project: true);
    await host
        .invoke(newTerminalWithProfile, arguments: {'profileName': 'Bad'});
    expect(host.model.problem, contains('missingDirectory'));
    expect(host.model.active, isNull);
    expect(host.model.focus.hasFocus, isTrue);
    await host.invoke(focusTerminalCommand);
    final one = host.model.active!;
    await host.see(one, 'DIR=project');
    expect(host.model.problem, isNull);
    expect(host.commands.context['terminalFocus'], isTrue);
    await host.invoke('workbench.action.closePanel');
    expect(one.controller.closed, isFalse);
    await host.invoke(focusTerminalCommand);
    expect(host.model.active, same(one));
    await host.invoke(newTerminalWithProfile,
        arguments: {'profileName': 'Beta', 'location': 'view'});
    final two = host.model.active!;
    await host.see(two, 'START-TWO');
    await host.invoke(closeTerminalCommand);
    expect(host.model.active, same(one));
    expect(await tester.runAsync(() => alive(two.pid)), isFalse);
    expect(await tester.runAsync(() => alive(one.pid)), isTrue);
    await host.invoke(closeTerminalCommand);
    expect(one.controller.closed, isTrue);
    expect(await tester.runAsync(() => alive(one.pid)), isFalse);
    expect(host.commands.context['terminalIsOpen'], isFalse);
    expect(find.byType(TerminalViewport), findsNothing);
  });
}
