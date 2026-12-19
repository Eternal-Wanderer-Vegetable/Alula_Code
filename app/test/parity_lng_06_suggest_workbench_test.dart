import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets('one suggestion session handles trigger context and input safely',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-06-suggest');
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    final config = Directory(p.join(workspace.path, '.vscode'))..createSync();
    File(p.join(workspace.path, 'suggest.rs')).writeAsStringSync('ap');
    File(p.join(config.path, 'fixture.code-snippets')).writeAsStringSync(
      jsonEncode({
        'User fruit': {
          'scope': 'rust',
          'prefix': 'apple',
          'body': 'apple body'
        },
      }),
    );
    File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'editor.quickSuggestions': false,
      'editor.suggestOnTriggerCharacters': true,
      'editor.suggest.showMethods': false,
    }));
    final trace = File(p.join(scratch.path, 'suggest.log'));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final fixture = File.fromUri(
        Directory.current.parent.uri.resolve('target/debug/$binary'));
    final session = SessionStore(path: p.join(profile.path, 'session.json'));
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

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: true,
        languageServerCommand: [fixture.path, trace.path, '30', 'suggest-list'],
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('suggest.rs').first);

    Future<void> until(bool Function() reached) async {
      for (var attempt = 0; attempt < 180 && !reached(); attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(reached(), true,
          reason:
              trace.existsSync() ? trace.readAsStringSync() : 'no LSP trace');
    }

    List<int> triggers() => trace.existsSync()
        ? trace
            .readAsLinesSync()
            .where((line) => line.startsWith('textDocument/completion '))
            .map((line) =>
                (jsonDecode(line.substring('textDocument/completion '.length))
                    as Map<String, Object?>)['context'] as Map<String, Object?>)
            .map((context) => context['triggerKind']! as int)
            .toList()
        : [];

    final input = find.byType(RustTextInputField);
    final editable =
        find.descendant(of: input, matching: find.byType(EditableText));
    await until(() =>
        commands.context['lspReady'] == true && editable.evaluate().isNotEmpty);
    final field = tester.state<RustTextInputFieldState>(input);
    final coreDoc =
        tester.widget<RustTextInputField>(input).inputWindow.document;
    void edit(String text, {TextRange composing = TextRange.empty}) {
      field.setEditingValue(TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
        composing: composing,
      ));
    }

    final focus = tester.widget<EditableText>(editable).focusNode;
    focus.requestFocus();
    field.setSelection(const TextSelection.collapsed(offset: 2));
    await tester.pump();
    final invoked = commands.execute('editor.completion');
    Finder tile(String label) => find.widgetWithText(ListTile, label);
    await until(() => tile('apple').evaluate().length == 2);
    await invoked;
    expect(triggers(), [1]);
    expect(tile('apHidden'), findsNothing);
    expect(focus.hasFocus, true);
    expect(tester.getTopLeft(tile('apricot')).dy,
        lessThan(tester.getTopLeft(tile('apple').first).dy));
    final lspApple = tester
        .widgetList<ListTile>(tile('apple'))
        .singleWhere((tile) => (tile.trailing! as Text).data == 'LSP');
    expect(lspApple.selected, true);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(tester.widget<ListTile>(tile('apricot')).selected, true);
    expect(coreDoc.resync().content, 'ap');

    edit('app');
    await until(() => tile('applet').evaluate().isNotEmpty);
    expect(triggers(), [1, 3]);
    edit('appl');
    await tester.pumpAndSettle();
    expect(tile('apply'), findsOneWidget);
    edit('app');
    await tester.pumpAndSettle();
    expect(tile('applet'), findsOneWidget);
    expect(triggers(), [1, 3]);

    edit('zzz');
    await tester.pumpAndSettle();
    expect(tile('applet'), findsNothing);
    expect(coreDoc.resync().content, 'zzz');
    expect(focus.hasFocus, true);
    edit('app');
    await tester.pumpAndSettle();
    expect(tile('applet'), findsOneWidget);
    expect(triggers(), [1, 3]);

    edit('app.');
    await until(() => tile('fieldWork').evaluate().isNotEmpty);
    expect(triggers(), [1, 3, 2]);
    expect(focus.hasFocus, true);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tile('fieldWork'), findsNothing);
    expect(coreDoc.resync().content, 'app.');
    expect(focus.hasFocus, true);

    edit('app');
    await tester.pumpAndSettle();
    expect(triggers(), [1, 3, 2]);
    edit('app.');
    await until(() => tile('fieldWork').evaluate().isNotEmpty);
    expect(triggers(), [1, 3, 2, 2]);
    edit('app.候', composing: const TextRange(start: 4, end: 5));
    await tester.pumpAndSettle();
    expect(tile('fieldWork'), findsNothing);
    expect(coreDoc.resync().content, 'app.');
  });
}
