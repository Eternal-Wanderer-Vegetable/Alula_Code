import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final hasRuntime = File(p.join(
          'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'))
      .existsSync();

  testWidgets('tsserver starts on demand, recovers edits, logs and exits', (
    tester,
  ) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-10-');
    final root = Directory(p.join(scratch.path, '工程😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final notes = File(p.join(root.path, 'notes.txt'))
      ..writeAsStringSync('unrelated');
    const onDisk = '/* 😀 */ const value = 1;\r\nvalue;\r\n';
    const edited = '/* 😀 */ const value = "changed";\r\nvalue;\r\n';
    final script = File(p.join(root.path, '脚本😀.ts'))
      ..writeAsStringSync(onDisk);
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    final native = AlulaCore.load();
    List<int> pids({bool rootsOnly = false}) => native.runtime
        .processSnapshot()
        .where((row) =>
            row.label == 'tsserver' &&
            row.workspace == root.path &&
            (!rootsOnly || row.pid == row.rootPid))
        .map((row) => row.pid)
        .toList();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });

    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'workspace': root.path,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 12,
            'docs': [
              {'id': 12, 'path': notes.path},
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));

    Future<void> until(bool Function() check) async {
      for (var step = 0; step < 360; step++) {
        if (check()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(check(), isTrue);
    }

    Future<void> execute(String id) async {
      CommandExecutionStatus? result;
      final future = commands.execute(id).then((value) => result = value);
      await until(() => result != null);
      expect(await future, CommandExecutionStatus.executed);
    }

    AlulaDoc current() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document;

    final explorerScript = find.text(p.basename(script.path));
    await until(() =>
        explorerScript.evaluate().isNotEmpty &&
        find.byType(RustTextInputField).evaluate().isNotEmpty);
    expect(current().id, 12);
    expect(pids(), isEmpty);
    await tester.tap(explorerScript.first);
    await until(() => current().id != 12);
    final doc = current();
    Map<String, Object?>? status() => native.typescript.status(doc.id);
    await until(() => status()?['alive'] == true);
    expect(status()?['version'], '6.0.3');
    final firstPid = status()!['pid'] as int;
    expect(pids(rootsOnly: true), [firstPid]);

    final beforeEdit = doc.version;
    await tester.showKeyboard(find.byType(EditableText).first);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: edited,
      selection: TextSelection.collapsed(offset: edited.length),
    ));
    await until(() => doc.version > beforeEdit);
    expect(script.readAsStringSync(), onDisk);
    expect(Process.killPid(firstPid, ProcessSignal.sigkill), isTrue);
    await until(
        () => status()?['alive'] == true && status()?['pid'] != firstPid);
    final recoveredPid = status()!['pid'] as int;

    Future<void> checkUnsavedContent() async {
      final request = native.typescript.request(
        doc.id,
        'quickinfo',
        version: doc.version,
        arguments: {'line': 2, 'offset': 1},
      );
      Map<String, Object?>? result;
      await until(() {
        result = native.typescript.poll(doc.id, request);
        return result?['status'] != 'pending';
      });
      expect(result?['status'], 'completed');
      final response = result?['response'] as Map<String, Object?>;
      expect(response['request_seq'], request.seq);
      expect((response['body'] as Map)['displayString'], contains('changed'));
    }

    await checkUnsavedContent();
    await execute('typescript.restartTsServer');
    await until(
        () => status()?['alive'] == true && status()?['pid'] != recoveredPid);
    expect(pids(rootsOnly: true), [status()!['pid']]);
    await checkUnsavedContent();
    await execute('typescript.openTsServerLog');
    expect(current().readOnly, isTrue);
    expect(
        current().readRange(0, maxLenUtf16: 8192).text, contains('quickinfo'));

    await tester.pumpWidget(const SizedBox.shrink());
    await until(() => pids().isEmpty);
    expect(native.typescript.status(doc.id), isNull);
  }, skip: !hasRuntime);
}
