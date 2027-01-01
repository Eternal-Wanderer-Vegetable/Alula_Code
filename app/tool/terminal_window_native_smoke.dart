import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:alula_app/terminal/terminal_panel.dart';
import 'package:alula_app/terminal/terminal_window.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/desktop_window.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/terminal_window_process.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

// Run this additional negative case only on a non-interactive desktop.
// The default scenario requires real native activation and a child echo.
final _inactive = Platform.environment['ALULA_TERMINAL_SMOKE_INACTIVE'] == '1';
const _profile = 'ConPTY Smoke';
const _shell = r'''
[Console]::WriteLine("READY-$PID")
while (($s = [Console]::ReadLine()) -ne $null) {
  if ($s -eq 'x' -or $s -eq 'm' -or $s -eq 'c' -or $s -eq 'b') {
    [Console]::WriteLine("ECHO-$s-$PID-" + [Console]::WindowWidth + "x" + [Console]::WindowHeight)
  }
}
''';

Future<int> _handle() async => (await const MethodChannel('alula/window_host')
    .invokeMethod<int>('getHandle'))!;

// Only this smoke target registers fixed diagnostic actions on the child pipe.
Future<Object?> _probe(String method, Object? arguments) async {
  switch (method) {
    case 'handle':
      return _handle();
    case 'processId':
      return pid;
    case 'resize':
      final old = await windowManager.getBounds();
      await windowManager.setSize(
          Size(old.width > 750 ? 560 : 860, old.height > 490 ? 380 : 590));
      return true;
    case 'echo':
      if (await windowManager.isFocused() == _inactive) return false;
      // Deliver both halves of the Windows key protocol to this engine:
      // physical key data, then the platform message that routes to Focus.
      final binding = WidgetsBinding.instance;
      final channel = SystemChannels.keyEvent;
      for (final (physical, logical, keyCode, scanCode, character) in [
        (PhysicalKeyboardKey.keyX, LogicalKeyboardKey.keyX, 0x58, 0x2d, 'x'),
        (PhysicalKeyboardKey.enter, LogicalKeyboardKey.enter, 0x0d, 0x1c, null),
      ]) {
        var handled = false;
        for (final down in [true, false]) {
          final onKey = binding.platformDispatcher.onKeyData;
          if (onKey == null) return false;
          final direct = onKey(ui.KeyData(
            type: down ? ui.KeyEventType.down : ui.KeyEventType.up,
            physical: physical.usbHidUsage,
            logical: logical.keyId,
            character: down ? character : null,
            timeStamp: Duration.zero,
            synthesized: false,
          ));
          final reply = Completer<ByteData?>();
          binding.channelBuffers.push(
              channel.name,
              channel.codec.encodeMessage({
                'type': down ? 'keydown' : 'keyup',
                'keymap': 'windows',
                'keyCode': keyCode,
                'scanCode': scanCode,
                'characterCodePoint': character?.codeUnitAt(0) ?? 0,
                'modifiers': 0,
              }),
              reply.complete);
          final result = channel.codec.decodeMessage(
              await reply.future.timeout(const Duration(seconds: 2)));
          if (down) {
            handled = direct || result is Map && result['handled'] == true;
          }
        }
        if (character != null) {
          if (handled) return false;
          // Emulate the Windows text hook for an unhandled printable key.
          TextInput.updateEditingValue(TextEditingValue(
              text: character,
              selection: TextSelection.collapsed(offset: character.length)));
        } else if (handled == _inactive) {
          return false;
        }
      }
      return true;
    case 'close':
      // Acknowledge first, since native close destroys this engine.
      unawaited(Future<void>.delayed(
          const Duration(milliseconds: 100), windowManager.close));
      return true;
    default:
      throw MissingPluginException();
  }
}

/// Build with --target tool/terminal_window_native_smoke.dart on Windows.
/// Supply an isolated ALULA_TERMINAL_WINDOW_SMOKE_DIR for settings and result.json.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (args.length == 1 && args.single == terminalWindowProcessFlag) {
    await runTerminalWindowProcess(probe: _probe);
    return;
  }
  final owner = await WindowController.fromCurrentEngine();
  if (AuxiliaryWindowPayload.fromArguments(owner.arguments).isAuxiliary) {
    await runAlulaAuxiliaryEngine(owner.arguments);
    return;
  }
  final directory = Platform.environment['ALULA_TERMINAL_WINDOW_SMOKE_DIR'];
  if (!Platform.isWindows || directory == null || directory.isEmpty) {
    stderr.writeln('Requires Windows and ALULA_TERMINAL_WINDOW_SMOKE_DIR');
    exit(2);
  }
  final output = Directory(directory)..createSync(recursive: true);
  final smoke = _Smoke(owner, output.createTempSync('profile-').path,
      File('${output.path}/result.json'));
  smoke.stage = 'main engine startup';
  FlutterError.onError = (details) {
    smoke.fail(details.exception, details.stack ?? StackTrace.current);
    FlutterError.presentError(details);
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    smoke.fail(error, stack);
    return false;
  };
  try {
    await smoke.run().timeout(const Duration(seconds: 90));
  } on Object catch (error, stack) {
    smoke.fail(error, stack);
  }
  try {
    await smoke.closeMain().timeout(const Duration(seconds: 20));
  } on Object catch (error, stack) {
    smoke.fail(error, stack);
    smoke.report['cleanupError'] = '$error';
    smoke.stage = 'emergency session drain';
    try {
      await smoke.model?.shutdown().timeout(const Duration(seconds: 4));
    } on Object catch (cleanup) {
      smoke.report['drainError'] = '$cleanup';
    }
  }
  // The Windows runner exits its message loop on WM_DESTROY. The caller must
  // check that exit code as well as the final report from the Dart engine.
  smoke.report['passed'] = smoke.report['mainCloseApproved'] == true &&
      !smoke.report.containsKey('error');
  smoke.stage = 'native main close requested';
  Timer(const Duration(seconds: 10), () {
    smoke.fail(
        TimeoutException('Main window did not close'), StackTrace.current);
    exit(1);
  });
  try {
    await windowManager.destroy();
  } on Object catch (error, stack) {
    smoke.fail(error, stack);
    exit(1);
  }
}

class _Smoke {
  _Smoke(this.owner, this.directory, this.result);
  final WindowController owner;
  final String directory;
  final File result;
  final workbench = GlobalKey();
  final steps = <Map<String, Object?>>[];
  final children = <TerminalWindowProcess>[];
  final processes = <Map<String, Object?>>[];
  TerminalWindowProcess? ownerExitChild;
  String role = 'unexpected';
  final report = <String, Object?>{
    'passed': false,
    'runnerPid': pid,
    'inactiveDesktop': _inactive
  };
  TerminalPanelModel? model;
  Map<String, Object?>? lastStatus;
  late final CommandService commands;
  late PanelTerminal item;

  set stage(String label) {
    report['stage'] = label;
    _save();
  }

  void _save() {
    result.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          ...report,
          'steps': steps,
          'processes': processes,
          'lastStatus': lastStatus,
        }),
        flush: true);
  }

  void fail(Object error, StackTrace stack) {
    report['passed'] = false;
    if (!report.containsKey('error')) {
      report.addAll({
        'failedAt': report['stage'],
        'error': '$error',
        'stack': '$stack',
        'problem': model?.problem,
      });
    }
    _save();
  }

  Future<void> closeMain() async {
    stage = 'workbench window close';
    AlulaTitleBar? bar;
    void findTitleBar(Element element) {
      if (element.widget case final AlulaTitleBar title) {
        bar = title;
      } else {
        element.visitChildren(findTitleBar);
      }
    }

    workbench.currentContext?.visitChildElements(findTitleBar);
    final close = bar?.closeWindow;
    if (close == null) throw StateError('Missing workbench close hook');
    var approved = false;
    await close(() async {
      bar?.onCloseRequested?.call();
      approved = true;
    });
    if (!approved) throw StateError('Workbench refused main close');
    final last = ownerExitChild;
    if (last != null) {
      await checkChildExit(last);
      await verifyShellGone();
    }
    final windows = await WindowController.getAll();
    if (windows.length != 1 ||
        windows.single.windowId != owner.windowId ||
        model?.allSessions.isEmpty != true) {
      throw StateError('Expected only the owner and no remaining terminals');
    }
    if (last == null ||
        processes.length != 4 ||
        processes.any((p) => p['exitCode'] == null)) {
      throw StateError('Missing terminal window process exit evidence');
    }
    report['mainCloseApproved'] = true;
    stage = 'workbench drained';
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> until(String label, FutureOr<bool> Function() ready) async {
    stage = label;
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 10)) {
      if (await ready()) return;
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    throw TimeoutException(label);
  }

  Future<void> command(String id) async {
    stage = id;
    final status =
        await commands.execute(id).timeout(const Duration(seconds: 16));
    if (status != CommandExecutionStatus.executed) {
      throw StateError('$id: $status');
    }
  }

  Future<void> start() async {
    const ps = r'\System32\WindowsPowerShell\v1.0\powershell.exe';
    File('$directory/settings.json').writeAsStringSync(jsonEncode({
      'terminal.integrated.profiles.windows': {
        _profile: {
          'path': '${Platform.environment['SystemRoot']}$ps',
          'overrideName': true,
          'cwd': directory,
          'args': [
            '-NoProfile',
            '-NonInteractive',
            '-NoLogo',
            '-EncodedCommand',
            base64Encode(
                Uint16List.fromList(_shell.codeUnits).buffer.asUint8List())
          ],
        },
      },
      'terminal.integrated.useWslProfiles': false,
      'terminal.integrated.defaultProfile.windows': _profile,
    }));
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
        const WindowOptions(
            title: 'Alula terminal smoke', size: Size(1040, 720)), () async {
      await windowManager.show();
      await windowManager.focus();
    });
    final ready = Completer<void>();
    runApp(MaterialApp(
        home: WorkbenchPage(
      key: workbench,
      windowControls: true,
      autoLsp: false,
      sessionStore: SessionStore(path: '$directory/session.json'),
      keybindingsStore: KeybindingsStore(path: '$directory/keybindings.json'),
      layoutStore: LayoutStore(path: '$directory/layout.json'),
      recentHistoryPath: '$directory/recent.json',
      workspaceTrustStore:
          WorkspaceTrustStore(applicationDataDirectory: directory),
      onCommandServiceReady: (value) => commands = value,
      onTerminalPanelReady: (value) => model = value,
      openTerminalWindow: (arguments, request) async {
        final process = await TerminalWindowProcess.start(arguments, request);
        children.add(process);
        final record = <String, Object?>{
          'role': role,
          'windowId': process.windowId,
          'flutterPid': process.processId,
          'shellPid': item.pid,
        };
        processes.add(record);
        _save();
        unawaited(process.exitCode.then((code) {
          record['exitCode'] = code;
          _save();
        }));
        return process;
      },
      onAuxiliaryFocusContextChanged: (_) {
        if (!ready.isCompleted) ready.complete();
      },
    )));
    await ready.future.timeout(const Duration(seconds: 12));
    await WidgetsBinding.instance.endOfFrame;
    await launchShell();
  }

  Future<void> launchShell() async {
    await command('workbench.action.createTerminalEditor');
    item = model!.editorSessions.single;
    await until('PowerShell startup',
        () => item.controller.screen.visibleText.contains('READY-${item.pid}'));
    steps.add({
      'main': owner.windowId,
      'hwnd': await _handle(),
      'id': item.id,
      'pid': item.pid
    });
  }

  Future<Map<String, Object?>> status(TerminalWindowProcess window) async {
    final payload = AuxiliaryWindowPayload.fromArguments(window.arguments);
    final value = await window.invoke(terminalWindowUpdateMethod, {
      'token': payload.terminalToken,
      'op': 'status'
    }).timeout(const Duration(seconds: 3));
    final state =
        value is Map ? Map<String, Object?>.from(value) : <String, Object?>{};
    lastStatus = state;
    return state;
  }

  Future<TerminalWindowProcess> move(String purpose) async {
    role = purpose;
    lastStatus = null;
    final count = children.length;
    await command('workbench.action.moveEditorToNewWindow');
    stage = 'check isolated window for $purpose';
    if (children.length != count + 1) {
      throw StateError('Expected one child process');
    }
    final child = children.last;
    final hwnd =
        await child.invoke('handle', null).timeout(const Duration(seconds: 3));
    final childPid = await child
        .invoke('processId', null)
        .timeout(const Duration(seconds: 3));
    if (hwnd is! int ||
        hwnd == 0 ||
        hwnd == await _handle() ||
        childPid != child.processId ||
        childPid == pid ||
        childPid == item.pid ||
        child.processId <= 0 ||
        child.windowId == owner.windowId) {
      throw StateError(
          'Expected distinct native handles and Flutter process IDs');
    }
    processes.last['hwnd'] = hwnd;
    final token =
        AuxiliaryWindowPayload.fromArguments(child.arguments).terminalToken;
    if (token == null || token.isEmpty) {
      throw StateError('Missing window token');
    }
    await until('attach $purpose shell',
        () async => (await status(child))['pid'] == item.pid);
    stage = 'focus native terminal window';
    if (await child.invoke(terminalWindowUpdateMethod, {
          'token': token,
          'op': 'focus'
        }).timeout(const Duration(seconds: 3)) !=
        true) {
      throw StateError('Window rejected focus');
    }
    await until('same terminal and expected native focus', () async {
      final state = await status(child);
      return state['pid'] == item.pid &&
          state['id'] == item.id &&
          state['closed'] == false &&
          state['focused'] == !_inactive &&
          state['terminalEditorFocus'] == !_inactive &&
          state['revision'] is int &&
          (state['title'] as String? ?? '').contains(_profile) &&
          (state['dpr'] as num? ?? 0) > 0 &&
          state['cols'] == item.controller.screen.cols &&
          state['rows'] == item.controller.screen.height &&
          model!.allSessions.single == item;
    });
    steps.add({
      'role': purpose,
      'auxiliary': child.windowId,
      'hwnd': hwnd,
      'flutterPid': childPid,
      ...lastStatus!
    });
    return child;
  }

  Future<void> resizeAndRefocus(TerminalWindowProcess child) async {
    final before = lastStatus!;
    stage = 'resize native window';
    if (await child
            .invoke('resize', null)
            .timeout(const Duration(seconds: 3)) !=
        true) {
      throw StateError('Native resize request was rejected');
    }
    final screen = item.controller.screen;
    final token =
        AuxiliaryWindowPayload.fromArguments(child.arguments).terminalToken;
    Future<void> focus() async {
      if (await child.invoke(terminalWindowUpdateMethod, {
            'token': token,
            'op': 'focus'
          }).timeout(const Duration(seconds: 3)) !=
          true) {
        throw StateError('Window rejected focus');
      }
    }

    // A native resize may deliver more than one layout and a blur event.
    // Require consecutive matching owner / child measurements, then verify
    // focus before sending either key. Never retry or bypass rejected input.
    (int, int)? previous;
    var matches = 0;
    var refocuses = 0;
    for (final needFocus in [false, true]) {
      matches = 0;
      if (needFocus) {
        stage = 'restore native focus after resize';
        await focus();
      }
      await until(needFocus ? 'stable focused grid' : 'stable resized grid',
          () async {
        final state = await status(child);
        final size = (screen.cols, screen.height);
        final geometry = state['cols'] != before['cols'] &&
            state['rows'] != before['rows'] &&
            state['cols'] == screen.cols &&
            state['rows'] == screen.height &&
            (state['revision'] as int? ?? -1) > (before['revision'] as int);
        final asExpected = state['focused'] == !_inactive &&
            state['terminalEditorFocus'] == !_inactive;
        if (!geometry || (needFocus && !asExpected)) {
          matches = 0;
          if (needFocus && !asExpected && refocuses++ == 5) await focus();
          return false;
        }
        matches = size == previous ? matches + 1 : 1;
        previous = size;
        return matches >= 4;
      });
      steps.add(
          {'afterResize': needFocus ? 'refocused' : 'settled', ...lastStatus!});
    }
  }

  Future<void> checkChildExit(TerminalWindowProcess child,
      {bool forced = false}) async {
    stage = 'wait for Flutter PID ${child.processId}';
    final code = await child.exitCode.timeout(const Duration(seconds: 8));
    if (forced ? code == 0 : code != 0) {
      throw StateError(
          'Unexpected exit code $code for Flutter PID ${child.processId} (forced=$forced)');
    }
    steps.add(
        {'windowExit': child.windowId, 'exitCode': code, 'forced': forced});
  }

  Future<void> restored(String marker, String echo) async {
    final screen = item.controller.screen;
    await until(
        'same terminal restored in main editor',
        () =>
            model!.editorSessions.contains(item) &&
            model!.allSessions.single == item &&
            item.focus.hasFocus &&
            !item.controller.closed);
    if (!screen.visibleText.contains(echo)) {
      throw StateError('Lost terminal output on return');
    }
    if (!item.controller.send('$marker\r')) {
      throw StateError('Restored session rejected input');
    }
    final reply = 'ECHO-$marker-${item.pid}-';
    await until('restored shell accepts input',
        () => screen.visibleText.contains(reply));
    steps.add({
      'restored': owner.windowId,
      'pid': item.pid,
      'retainedEcho': echo,
      'reply': reply
    });
  }

  Future<void> run() async {
    await start();
    final child = await move('restore');
    await resizeAndRefocus(child);
    final screen = item.controller.screen;
    final marker = _inactive ? 'b' : 'x';
    final echo = 'ECHO-$marker-${item.pid}-${screen.cols}x${screen.height}';
    stage = 'send child X and Enter';
    if (await child.invoke('echo', null).timeout(const Duration(seconds: 9)) !=
        true) {
      await status(child);
      throw StateError('Unexpected child handling of X and Enter');
    }
    if (_inactive) {
      // A distinct fixture marker from the owner checks that a background
      // key was neither retained in the console line nor submitted.
      if (!item.controller.send('b\r')) throw StateError('Owner marker failed');
    }
    await until('resized shell returns the expected marker', () async {
      final state = await status(child);
      return screen.visibleText.contains(echo) &&
          state['pid'] == item.pid &&
          state['revision'] == screen.revision;
    });
    if (_inactive && screen.visibleText.contains('ECHO-x-')) {
      throw StateError('An inactive terminal accepted input');
    }
    steps.add({(_inactive ? 'ownerEcho' : 'childEcho'): echo, ...lastStatus!});

    await command('workbench.action.restoreEditorsToMainWindow');
    await checkChildExit(child);
    await restored('m', echo);

    // Kill only the isolated Flutter process just launched and identified by
    // this smoke. Its shell must still accept fresh input after pipe loss.
    final crash = await move('pipe loss');
    stage = 'terminate isolated test window';
    if (!crash.kill()) throw StateError('Test child did not accept kill');
    await checkChildExit(crash, forced: true);
    await restored('c', echo);

    final second = await move('native close');
    stage = 'close native terminal window';
    if (await second
            .invoke('close', null)
            .timeout(const Duration(seconds: 3)) !=
        true) {
      throw StateError('Native close request was rejected');
    }
    await checkChildExit(second);
    await until('native close removes idle terminal',
        () => item.controller.closed && model!.allSessions.isEmpty);
    await verifyShellGone();

    // Leave a different live shell floated while the real workbench closes.
    final old = item;
    await launchShell();
    if (item == old || item.pid == old.pid) {
      throw StateError(
          'Expected a fresh PowerShell session for owner shutdown');
    }
    ownerExitChild = await move('owner shutdown');
    if (item.controller.closed || processes.last.containsKey('exitCode')) {
      throw StateError('Window exited before its owner began shutdown');
    }
    stage = 'live terminal awaiting owner shutdown';
  }

  Future<void> verifyShellGone() async {
    stage = 'check PowerShell exit for PID ${item.pid}';
    if (!item.controller.closed) {
      throw StateError('ConPTY controller is still open');
    }
    final processes = await Process.run(
            '${Platform.environment['SystemRoot']}/System32/tasklist.exe',
            ['/FI', 'PID eq ${item.pid}', '/FO', 'CSV', '/NH'],
            stdoutEncoding: latin1,
            stderrEncoding: latin1)
        .timeout(const Duration(seconds: 4));
    if (processes.exitCode != 0 ||
        (processes.stdout as String).contains(',"${item.pid}",')) {
      throw StateError('Could not verify termination of PID ${item.pid}');
    }
    steps.add({'retiredPid': item.pid});
  }
}
