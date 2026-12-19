import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets(
      'Problems combines both roots and refreshes either owner with all editors closed',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-18-markers');
    final left = Directory(p.join(scratch.path, 'left'))..createSync();
    final right = Directory(p.join(scratch.path, 'right'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final manifest = File(p.join(scratch.path, 'both.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': 'left'},
          {'path': 'right'}
        ],
      }));
    final open = File(p.join(left.path, 'open.rs'))
      ..writeAsStringSync('😀 abc\n');
    final unopened = File(p.join(left.path, 'unopened.rs'))
      ..writeAsStringSync('😀 xyz\n');
    final rightFile = File(p.join(right.path, 'right.rs'))
      ..writeAsStringSync('fn right() {}\n');
    final trace = File(p.join(scratch.path, 'wire.log'));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(scratch.path, trusted: true));

    final native = AlulaCore.load();
    final firstProbe = native.openDoc(987425, '');
    final secondProbe = native.openDoc(987426, '');
    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final executable = File.fromUri(
        Directory.current.parent.uri.resolve('target/debug/$binary'));
    final command = [executable.path, trace.path, '0', 'marker-owners'];
    native.lsp.start(firstProbe.id, left.path, command);
    native.lsp.start(secondProbe.id, right.path, command);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      native.lsp.shutdownWorkspace(left.path);
      native.lsp.shutdownWorkspace(right.path);
      firstProbe.close();
      secondProbe.close();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });

    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'workspaceFile': manifest.path,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 12,
            'docs': [
              {'id': 12, 'path': open.path},
              {'id': 13, 'path': rightFile.path},
            ],
          }
        ],
      });
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: manifest.path,
        languageServerCommand: command,
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));

    List<String> events() => trace.existsSync() ? trace.readAsLinesSync() : [];
    Future<void> until(bool Function() condition, {int attempts = 240}) async {
      for (var i = 0; i < attempts && !condition(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(condition(), isTrue, reason: events().take(24).join('\n'));
    }

    Future<void> execute(String id, {Object? arguments}) async {
      CommandExecutionStatus? result;
      final future = commands
          .execute(id, arguments: arguments)
          .then((value) => result = value);
      await until(() => result != null);
      expect(await future, CommandExecutionStatus.executed);
    }

    await until(() => find.byType(RustTextInputField).evaluate().isNotEmpty);
    await execute('lsp.start');
    expect(commands.context['lspReady'], isTrue,
        reason: tester
            .widget<AlulaStatusBar>(find.byType(AlulaStatusBar))
            .lspStatus);
    await tester.tap(find.byKey(const ValueKey('editor-tab-label-editor-13')));
    await tester.pumpAndSettle();
    await execute('lsp.start');
    await until(() =>
        events().where((line) => line == 'textDocument/didOpen').length >= 2);

    Map<String, Object?> notification(
            File resource, String? message, int severity, String source) =>
        {
          'uri': resource.uri.toString(),
          'diagnostics': [
            if (message != null)
              {
                'message': message,
                'severity': severity,
                'source': source,
                'code': 'SHARED',
                'tags': [1],
                'range': {
                  'start': {'line': 0, 'character': 5},
                  'end': {'line': 0, 'character': 8},
                },
              },
          ],
        };
    void feed(Directory root, int step, List<Map<String, Object?>> rows) {
      final destination = p.join(root.path, '.alula-markers-$step.json');
      File('$destination.tmp').writeAsStringSync(jsonEncode(rows));
      File('$destination.tmp').renameSync(destination);
    }

    int total() => tester
        .widget<AlulaStatusBar>(find.byType(AlulaStatusBar))
        .problems
        .total;
    feed(left, 0, [
      notification(open, 'left open marker', 1, 'left'),
      notification(unopened, 'left unopened marker', 2, 'left'),
    ]);
    feed(right, 0, [
      notification(open, 'right open marker', 1, 'right'),
      notification(unopened, 'right unopened marker', 2, 'right'),
    ]);
    await until(() => total() == 4);
    await execute('workbench.actions.view.problems');
    await until(() =>
        find.text('left open marker').evaluate().isNotEmpty &&
        find.text('right open marker').evaluate().isNotEmpty &&
        find.text('left unopened marker').evaluate().isNotEmpty &&
        find.text('right unopened marker').evaluate().isNotEmpty);

    await execute('workbench.action.closeAllEditors');
    await until(() =>
        find.byType(RustTextInputField).evaluate().isEmpty && total() == 4);
    feed(right, 1, [
      notification(unopened, 'right fresh marker', 3, 'right'),
      notification(open, null, 1, 'right'),
    ]);
    // The native subscription updates counters even with no attached editor.
    await until(() =>
        total() == 3 && find.text('right fresh marker').evaluate().isNotEmpty);
    expect(find.text('right open marker'), findsNothing);
    expect(find.text('left open marker'), findsOneWidget);

    await execute('removeRootFolder', arguments: left.path);
    await until(() =>
        total() == 1 && find.text('right fresh marker').evaluate().isNotEmpty);
    expect(find.text('left unopened marker'), findsNothing);
    expect(find.text('left open marker'), findsNothing);
    expect(open.readAsStringSync(), '😀 abc\n');
    expect(unopened.readAsStringSync(), '😀 xyz\n');
  });
}
