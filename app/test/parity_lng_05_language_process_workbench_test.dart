import 'dart:convert';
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
import 'package:alula_app/workbench/desktop_window.dart';

import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets('language tools start on demand per root and stop on trust loss',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lsp-process');
    final profile = p.join(scratch.path, 'profile');
    final left = Directory(p.join(scratch.path, 'left'))..createSync();
    final right = Directory(p.join(scratch.path, 'right'))..createSync();
    File(p.join(left.path, 'left.rs')).writeAsStringSync('fn left() {}\n');
    File(p.join(right.path, 'right.rs')).writeAsStringSync('fn right() {}\n');
    final workspace = File(p.join(scratch.path, 'pair.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': 'left'},
          {'path': 'right'},
        ],
      }));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile);
    await tester.runAsync(() => trust.setTrustForPaths(
          [left.path, right.path, workspace.path],
          trusted: true,
        ));
    final session = SessionStore(path: p.join(profile, 'session.json'));
    session.save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    final core = AlulaCore.load();
    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final fixture = File.fromUri(
        Directory.current.parent.uri.resolve('target/debug/$binary'));

    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      core.lsp.shutdownWorkspace(right.path);
      core.lsp.shutdownWorkspace(left.path);
      scratch.deleteSync(recursive: true);
    });

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        useDesktopStartupEditor: true,
        autoLsp: true,
        languageServerCommand: [
          fixture.path,
          p.join(scratch.path, 'wire.log'),
          '0',
        ],
        layoutStore: LayoutStore(path: p.join(profile, 'layout.json')),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: p.join(profile, 'keys.json')),
        recentHistoryPath: p.join(profile, 'recent.json'),
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();

    Set<int> roots(String workspaceRoot) => core.runtime
        .processSnapshot()
        .where((process) =>
            process.kind == 'languageServer' &&
            p.equals(process.workspace ?? '', workspaceRoot))
        .map((process) => process.rootPid)
        .toSet();

    Future<void> until(bool Function() reached) async {
      for (var attempt = 0; attempt < 190 && !reached(); attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(reached(), true,
          reason:
              'left=${core.lsp.workspaceStatus(left.path)} right=${core.lsp.workspaceStatus(right.path)} context=${commands.context['lspReady']}');
    }

    bool ready(Directory dir) =>
        core.lsp.workspaceStatus(dir.path).state == 'ready';

    expect(find.byType(RustTextInputField), findsNothing);
    expect(roots(left.path), isEmpty);
    expect(roots(right.path), isEmpty);
    expect(core.lsp.workspaceStatus(left.path).state, 'idle');
    expect(core.lsp.workspaceStatus(right.path).state, 'idle');

    await tester.tap(find.text('left.rs').first);
    await until(() => ready(left) && commands.context['lspReady'] == true);
    final leftPids = roots(left.path);
    expect(leftPids, hasLength(1));
    expect(roots(right.path), isEmpty);

    await commands.execute('workbench.action.pinEditor');
    await commands.execute('workbench.action.splitEditorRight');
    await tester.pumpAndSettle();
    expect(find.byType(RustTextInputField), findsWidgets);
    expect(roots(left.path), leftPids);

    await tester.tap(find.text('right.rs').first);
    await until(() => ready(right));
    final rightPids = roots(right.path);
    expect(rightPids, hasLength(1));
    expect(rightPids.intersection(leftPids), isEmpty);
    expect(roots(left.path), leftPids);

    final window = tester.state(find.byType(WorkbenchPage)) as WindowListener;
    Future<void> setTrust(bool value) async {
      window.onWindowBlur();
      await tester.runAsync(() => trust.setTrust(right.path, trusted: value));
      window.onWindowFocus();
    }

    await setTrust(false);
    await until(() =>
        roots(left.path).isEmpty &&
        roots(right.path).isEmpty &&
        commands.context['lspReady'] == false);
    await commands.execute('lsp.start');
    expect(roots(left.path), isEmpty);
    expect(roots(right.path), isEmpty);

    await setTrust(true);
    await until(() => ready(left) && ready(right));
    expect(roots(left.path).intersection(roots(right.path)), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await until(() => roots(left.path).isEmpty && roots(right.path).isEmpty);
  });
}
