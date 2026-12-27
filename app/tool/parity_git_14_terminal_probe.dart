// Windows Release QA only. In Explorer use fixture.txt → 路径操作… →
// 在集成终端中打开. The only terminal provider here is an external ConPTY.
// The regular application does not depend on Python or on this entry point.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void check(bool ok) {
  if (!ok) throw StateError('Terminal fixture failed');
}

Future<void> capture(String path) async {
  final view = WidgetsBinding.instance.renderViews.first;
  final size = view.flutterView.physicalSize;
  // ignore: invalid_use_of_protected_member
  final scene = view.layer!.buildScene(ui.SceneBuilder());
  try {
    final image = await scene.toImage(size.width.toInt(), size.height.toInt());
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File(path).writeAsBytesSync(data!.buffer.asUint8List(), flush: true);
    } finally {
      image.dispose();
    }
  } finally {
    scene.dispose();
  }
}

Element? locate(bool Function(Widget) matches) {
  Element? found;
  void walk(Element e) {
    if (found != null) return;
    if (matches(e.widget)) {
      found = e;
    } else {
      e.visitChildren(walk);
    }
  }

  walk(WidgetsBinding.instance.rootElement!);
  return found;
}

Future<Element> waitFor(String name) async {
  for (var i = 0; i < 200; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final control = locate((w) => w.key == ValueKey(name));
    if (control != null) return control;
  }
  throw TimeoutException('Missing UI control');
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final python = env['ALULA_PTY_PYTHON']!;
  final driver = env['ALULA_PTY_SCRIPT']!;
  final site = env['ALULA_PTY_SITE']!;
  final output = env['ALULA_PROBE_OUTPUT']!;
  check(
      Platform.isWindows && [python, driver, site, output].every(p.isAbsolute));
  String path(String name) => p.join(output, name);
  final root = Directory(path('repo 文 件'))..createSync();
  check(!FileSystemEntity.isDirectorySync(p.join(root.path, '.git')));
  final isolation = {
    'GIT_CONFIG_GLOBAL': (File(path('empty'))..writeAsStringSync('')).path,
    'GIT_CONFIG_NOSYSTEM': '1',
    'GIT_TERMINAL_PROMPT': '0',
    'LC_ALL': 'C',
  };
  String git(List<String> args) {
    final r = Process.runSync('git', args,
        workingDirectory: root.path,
        environment: isolation,
        stdoutEncoding: utf8);
    check(r.exitCode == 0);
    return (r.stdout as String).trim();
  }

  git(['init', '-q', '-b', 'main']);
  git(['config', 'user.name', 'Fixture']);
  git(['config', 'user.email', 'fixture@example.invalid']);
  git(['config', 'commit.gpgSign', 'false']);
  final file = File(p.join(root.path, 'fixture.txt'))
    ..writeAsStringSync('one\n');
  git(['add', '.']);
  final message = File(p.join(root.path, '.git', 'COMMIT_EDITMSG'));
  File(path('settings.json')).writeAsStringSync(jsonEncode({
    'security.workspace.trust.enabled': false,
    'git.autorefresh': false,
    'git.terminalGitEditor': true,
    'git.terminalAuthentication': true,
  }));
  var running = false;
  final cases = <Map>[];
  final report = {
    'platform': 'Windows x64 Release, external ConPTY, cmd.exe',
    'git': git(['--version']),
    'cases': cases
  };
  runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: WorkbenchPage(
        autoFolder: root.path,
        layoutStore: LayoutStore(path: path('layout.json')),
        sessionStore: SessionStore(path: path('session.json')),
        keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
        recentHistoryPath: path('recent.json'),
        openIntegratedTerminal: (
            {required cwd, required openGitSession}) async {
          if (running) return;
          running = true;
          var stage = 'explorer';
          try {
            check(cwd == root.path);
            String? head;
            for (final mode in ['credential', 'accept', 'discard', 'close']) {
              stage = mode;
              final session = (await openGitSession())!;
              try {
                final overlay = session.environment;
                check(overlay.containsKey('GIT_ASKPASS') &&
                    overlay.containsKey('GIT_EDITOR') &&
                    !overlay.containsKey('SSH_ASKPASS'));
                final process = Process.run(
                    python, ['-I', '-B', driver, site, mode],
                    workingDirectory: cwd,
                    environment: {...isolation, ...overlay});
                String? before;
                if (mode == 'credential') {
                  final field =
                      (await waitFor('git-askpass-input')).widget as TextField;
                  check(field.obscureText &&
                      locate((w) =>
                              w is Text &&
                              w.data == '目标 terminal.example.invalid') !=
                          null);
                  await Future<void>.delayed(const Duration(milliseconds: 350));
                  await capture(path('credential.png'));
                  field.controller!.text = 'fixture-terminal-691';
                  final button = (await waitFor('git-askpass-submit')).widget
                      as FilledButton;
                  button.onPressed!();
                } else {
                  final accept = (await waitFor('git.commitMessageAccept'))
                      .widget as IconButton;
                  before = message.readAsStringSync();
                  check(before.isNotEmpty);
                  final editor =
                      locate((w) => w is RustTextInputField) as StatefulElement;
                  final state = editor.state as RustTextInputFieldState;
                  const text = 'Terminal commit 😀\n\n正文\n';
                  state.setEditingValue(TextEditingValue(
                      text: text,
                      selection: TextSelection.collapsed(offset: text.length)));
                  await Future<void>.delayed(const Duration(milliseconds: 400));
                  await capture(path('$mode.png'));
                  if (mode == 'close') {
                    session.close();
                  } else if (mode == 'discard') {
                    final discard = (await waitFor('git.commitMessageDiscard'))
                        .widget as IconButton;
                    discard.onPressed!();
                  } else {
                    accept.onPressed!();
                  }
                }
                final result =
                    await process.timeout(const Duration(seconds: 125));
                check(result.exitCode == 0);
                final data = jsonDecode(result.stdout as String) as Map;
                check(data['mode'] == mode &&
                    data['tty'] == true &&
                    (data['gitExit'] == 0) ==
                        (mode == 'credential' || mode == 'accept'));
                if (mode == 'accept') {
                  head = git(['rev-parse', 'HEAD']);
                  check(git(['log', '-1', '--format=%B']) ==
                      'Terminal commit 😀\n\n正文');
                  file.writeAsStringSync('two\n');
                  git(['add', '.']);
                  data['commitMessageMatched'] = true;
                } else if (mode != 'credential') {
                  check(git(['rev-parse', 'HEAD']) == head &&
                      message.readAsStringSync() ==
                          (mode == 'discard' ? '' : before));
                  data['headUnchanged'] = true;
                  data['message'] = mode == 'discard' ? 'empty' : 'unchanged';
                }
                session.close();
                await Future<void>.delayed(const Duration(milliseconds: 300));
                check(overlay.isEmpty &&
                    locate((w) =>
                            w.key == const ValueKey('git-askpass-panel') ||
                            w.key ==
                                const ValueKey('git.commitMessageAccept')) ==
                        null);
                data['retired'] = true;
                cases.add(data);
              } finally {
                session.close();
              }
            }
            report['passed'] = true;
          } catch (_) {
            report['failed'] = stage;
          } finally {
            File(path('report.json')).writeAsStringSync(
                const JsonEncoder.withIndent('  ').convert(report),
                flush: true);
          }
        },
      )));
}
