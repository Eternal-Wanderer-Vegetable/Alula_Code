// Windows-only QA entry. Run only with the loopback fixture in git-14.
// This is not imported by the application or used for ordinary SSH reads.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_askpass.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_installation.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void check(bool ok) {
  if (!ok) throw StateError('SSH probe failed');
}

Future<void> capture(String path) async {
  final view = WidgetsBinding.instance.renderViews.first;
  final size = view.flutterView.physicalSize;
  // ignore: invalid_use_of_protected_member
  final scene = view.layer!.buildScene(ui.SceneBuilder());
  try {
    final frame = await scene.toImage(size.width.toInt(), size.height.toInt());
    try {
      final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
      File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
    } finally {
      frame.dispose();
    }
  } finally {
    scene.dispose();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final python = env['ALULA_SSH_PYTHON']!;
  final fixtures = env['ALULA_SSH_FIXTURES']!;
  final git = env['ALULA_SSH_GIT']!;
  final path = env['ALULA_PROBE_OUTPUT']!;
  check(
      Platform.isWindows && [python, fixtures, git, path].every(p.isAbsolute));
  final endpoint = Directory(p.join(path, 'endpoint'))..createSync();
  final core = AlulaCore.load();
  final output = GitOutput()..configure(['ls-remote']);
  final panel = GlobalKey();
  final controller = GitAskpassController();
  runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
          body: Stack(children: [
        GitAskpassPanel(key: panel, controller: controller)
      ]))));
  final random = Random.secure();
  final phrase = List.generate(
      32, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  final server = await Process.start(
      python, ['-I', '-B', p.join(fixtures, 'ssh_server.py'), endpoint.path]);
  unawaited(server.stderr.drain<void>());
  final stream = StreamIterator(
      server.stdout.transform(utf8.decoder).transform(const LineSplitter()));
  Future<Map> receive() async {
    check(await stream.moveNext().timeout(const Duration(seconds: 25)));
    return jsonDecode(stream.current) as Map;
  }

  final cases = <Map<String, dynamic>>[];
  final report = <String, dynamic>{
    'platform': 'Windows x64 Release, SSH probe',
    'abi': core.abiVersion,
    'cases': cases
  };
  final launcher = p.join(path, 'one-use-git.exe');
  var stage = 'setup';
  try {
    server.stdin.writeln(jsonEncode({'passphrase': phrase}));
    final data = await receive();
    final url = data['url'] as String;
    final root = data['root'] as String;
    final host = Uri.parse(url).host;
    final target = '$host:${Uri.parse(url).port}';
    final known = File(data['knownHosts'] as String);
    final events = File(data['events'] as String);
    check(host == '127.0.0.1' && known.lengthSync() == 0);
    stage = 'build';
    final build = await Process.run('rustc', [
      '--edition',
      '2021',
      p.join(fixtures, 'ssh_client.rs'),
      '-o',
      launcher
    ], environment: {
      'TEST_SSH_ROOT': root,
      'TEST_SSH_URL': url,
      'TEST_SSH_GIT': git,
      'TEST_SSH_COMMAND': data['sshCommand'] as String,
      'TEST_SSH_AGENT': data['agentSocket'] as String
    });
    check(build.exitCode == 0);
    report['expected'] = data['sha'];
    bool safe(String text) => ![
          phrase,
          'ssh://',
          'git@',
          path,
          root,
          'SSH_AUTH_SOCK',
          'SSH_ASKPASS',
          'known_hosts',
          'identity',
          data['fingerprint'] as String
        ].any(text.contains);

    Future<void> read(String name, String expected, List<String> prompts,
        {String mode = 'normal',
        bool agent = false,
        bool silent = false,
        String? cancel,
        bool decline = false,
        bool close = false}) async {
      stage = name;
      final seen = <String>[];
      final row = <String, dynamic>{
        'case': name,
        'agent': agent,
        'silent': silent,
        'prompts': seen
      };
      cases.add(row);
      server.stdin.writeln(jsonEncode({'mode': mode, 'agent': agent}));
      check((await receive())['ok'] == true);
      final before = known.readAsBytesSync();
      final offset = events.readAsLinesSync().length;
      late AlulaGitRunner runner;
      Future<String?> prompt(GitAskpassPrompt req) async {
        seen.add(req.kind);
        row['pid'] = req.pid;
        row['targetMatched'] = req.root == root && req.host == target;
        if (seen.length > prompts.length ||
            prompts[seen.length - 1] != req.kind ||
            row['targetMatched'] != true) {
          return null;
        }
        final confirm = req.kind == 'confirm';
        if (confirm) {
          row['fingerprintMatched'] = req.fingerprint == data['fingerprint'];
          if (row['fingerprintMatched'] != true) return null;
        }
        final answer = controller.prompt(req);
        await Future<void>.delayed(const Duration(milliseconds: 450));
        if (name == 'first') await capture(p.join(path, '${req.kind}.png'));
        if (close) {
          runner.close();
          return answer;
        }
        final action = cancel == req.kind
            ? 'cancel'
            : confirm
                ? (decline ? 'no' : 'yes')
                : 'submit';
        TextField? input;
        ButtonStyleButton? button;
        void visit(Element element) {
          final widget = element.widget;
          if (widget.key == const ValueKey('git-askpass-input')) {
            input = widget as TextField;
          }
          if (widget.key == ValueKey('git-askpass-$action')) {
            button = widget as ButtonStyleButton;
          }
          element.visitChildren(visit);
        }

        panel.currentContext!.visitChildElements(visit);
        if (action == 'submit') {
          check(input!.obscureText);
          input!.controller!.text = phrase;
          input!.onChanged!(phrase);
        }
        button!.onPressed!();
        return answer;
      }

      runner = AlulaGitRunner(core,
          askpass: GitAskpass(enabled: (_) => true, prompt: prompt));
      final client = GitCli(
          root: root,
          commands: runner,
          output: output,
          resolveInstallation: () async =>
              GitInstallation('available', path: launcher));
      try {
        final got =
            await client.readSshBranch(url, 'main', interactive: !silent);
        row['sha'] = got;
        row['result'] = got == data['sha'] ? 'match' : 'mismatch';
      } on GitRunFailure catch (e) {
        check(safe(e.toString()));
        row['result'] = e.status;
      } on GitError catch (e) {
        check(safe(e.toString()));
        row['result'] = e.diagnostic;
      } finally {
        runner.close();
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final after = known.readAsBytesSync();
      final log = events
          .readAsLinesSync()
          .skip(offset)
          .map((s) => jsonDecode(s)['event'])
          .toList();
      row['events'] = log;
      row['state'] = output.rows.last.state;
      row['hostKeyAdded'] = before.isEmpty && after.isNotEmpty;
      row['hostFileUnchanged'] = listEquals(before, after);
      row['pending'] = controller.pendingCount;
      row['ownedGit'] = core.runtime
          .processSnapshot()
          .where((r) => r.kind == 'git' && r.workspace == root)
          .length;
      check(row['result'] == expected && listEquals(prompts, seen));
      check(log.where((e) => e == 'refs').length ==
          (expected == 'match' ? 1 : 0));
      check(name == 'first'
          ? row['hostKeyAdded'] == true
          : row['hostFileUnchanged'] == true);
      check(row['pending'] == 0 &&
          row['ownedGit'] == 0 &&
          output.running.isEmpty);
      check(safe(output.exportDiagnostics()) &&
          output.rows.every((r) => r.stdout == null));
    }

    await read('decline', 'hostKeyRejected', ['confirm'], decline: true);
    await read('cancel-host', 'cancelled', ['confirm'], cancel: 'confirm');
    await read('first', 'match', ['confirm', 'passphrase']);
    await read('known', 'match', ['passphrase']);
    await read('cancel-key', 'cancelled', ['passphrase'], cancel: 'passphrase');
    await read('close-owner', 'cancelled', ['passphrase'], close: true);
    await read('silent-locked', 'interactionRequired', [], silent: true);
    await read('agent', 'match', [], agent: true);
    await read('silent-agent', 'match', [], agent: true, silent: true);
    await read('changed', 'hostKeyMismatch', [], mode: 'changed', agent: true);
    await read('denied', 'authentication', [], mode: 'reject', agent: true);
    await read('lost', 'cannotConnect', [], mode: 'disconnect', agent: true);
    await read('restored', 'match', [], agent: true);
    await read('unloaded', 'match', ['passphrase']);
    report['diagnosticsFiltered'] = true;
  } catch (e) {
    report['failedStage'] = stage;
    report['errorType'] = e.runtimeType.toString();
  } finally {
    try {
      server.stdin.writeln('stop');
      await server.stdin.close();
      report['stopped'] = (await receive())['stopped'];
      await stream.cancel();
      report['exit'] =
          await server.exitCode.timeout(const Duration(seconds: 15));
      report['identityAndAgentRemoved'] = ![
        'identity',
        'identity.pub',
        'agent.sock'
      ].any((s) => File(p.join(endpoint.path, s)).existsSync());
      if (File(launcher).existsSync()) File(launcher).deleteSync();
    } catch (_) {
      report['stopped'] = false;
    }
    report['success'] = !report.containsKey('failedStage') &&
        report['stopped'] == true &&
        report['exit'] == 0 &&
        report['identityAndAgentRemoved'] == true;
    final text = const JsonEncoder.withIndent('  ').convert(report);
    check(!text.contains(phrase));
    File(p.join(path, 'report.json')).writeAsStringSync('$text\n', flush: true);
    exit(report['success'] == true ? 0 : 1);
  }
}
