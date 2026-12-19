import 'dart:io';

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

import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets('late completion cannot replace or insert a stale result',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lsp-cancel');
    final root = Directory(p.join(scratch.path, 'workspace'))..createSync();
    final profile = p.join(scratch.path, 'profile');
    final source = File(p.join(root.path, 'document.rs'))
      ..writeAsStringSync('first');
    final trace = File(p.join(scratch.path, 'completion.log'));
    final release = File(p.join(scratch.path, 'completion.release'));
    final session = SessionStore(path: p.join(profile, 'session.json'));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    session.save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});

    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      scratch.deleteSync(recursive: true);
    });

    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final fixture = File.fromUri(
        Directory.current.parent.uri.resolve('target/debug/$binary'));
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
        autoLsp: true,
        languageServerCommand: [
          fixture.path,
          trace.path,
          '0',
          'completion-cancel'
        ],
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(profile, 'layout.json')),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: p.join(profile, 'keys.json')),
        recentHistoryPath: p.join(profile, 'recent.json'),
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('document.rs').first);
    await tester.pumpAndSettle();

    final input = find.byType(RustTextInputField);
    final document =
        tester.widget<RustTextInputField>(input).inputWindow.document;
    bool traced(String line) =>
        trace.existsSync() && trace.readAsLinesSync().contains(line);

    Future<void> until(bool Function() reached) async {
      for (var attempt = 0; attempt < 100 && !reached(); attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(reached(), true);
    }

    await until(() => commands.context['lspReady'] == true);
    if (commands.context['panelVisible'] != true) {
      await commands.execute('view.togglePanel');
      await tester.pumpAndSettle();
    }
    final first = commands.execute('editor.completion');
    await until(() => traced('older completion requested'));
    final second = commands.execute('editor.completion');
    await until(() => find.text('newerCompletion').evaluate().isNotEmpty);
    await first;
    await second;
    expect(traced('older completion returned'), false);
    await until(() => traced(r'$/cancelRequest'));

    release.writeAsStringSync('');
    await until(() => traced('older completion returned'));
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('olderCompletion'), findsNothing);
    expect(find.text('newerCompletion'), findsOneWidget);
    expect(document.resync().content, 'first');

    final staleTap = tester
        .widget<ListTile>(find.widgetWithText(ListTile, 'newerCompletion'))
        .onTap!;
    tester.state<RustTextInputFieldState>(input).setEditingValue(
          const TextEditingValue(
            text: 'changed',
            selection: TextSelection.collapsed(offset: 7),
          ),
        );
    staleTap();
    await tester.pumpAndSettle();
    expect(
        tester.widget<RustTextInputField>(input).inputWindow.text, 'changed');
    expect(find.text('newerCompletion'), findsNothing);
    expect(source.readAsStringSync(), 'first');
  });
}
