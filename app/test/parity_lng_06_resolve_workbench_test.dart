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

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets('resolves the selected row once and keeps its original edit',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-06-resolve');
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    final source = File(p.join(workspace.path, 'resolve.rs'))
      ..writeAsStringSync('😀ap');
    File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'editor.quickSuggestions': false,
      'editor.wordBasedSuggestions': 'off',
      'editor.suggest.showInlineDetails': false,
    }));
    final trace = File(p.join(scratch.path, 'resolve.log'));
    final release = File(p.join(scratch.path, 'resolve.resolve-release'));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final fixture = File.fromUri(
      Directory.current.parent.uri.resolve('target/debug/$binary'),
    );
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: true,
        languageServerCommand: [fixture.path, trace.path, '0', 'resolve-list'],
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

    List<String> events() => trace.existsSync() ? trace.readAsLinesSync() : [];
    Iterable<Map<String, Object?>> requests() => events()
        .where((line) => line.startsWith('completionItem/resolve {'))
        .map((event) => jsonDecode(
              event.substring('completionItem/resolve '.length),
            ) as Map<String, Object?>);
    int requested(String key) =>
        requests().where((item) => (item['data'] as Map)['key'] == key).length;
    Future<void> until(bool Function() ready) async {
      for (var attempt = 0; attempt < 180 && !ready(); attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(ready(), isTrue, reason: events().join('\n'));
    }

    final node = explorerFileNode(source.path);
    await until(() => node.evaluate().isNotEmpty);
    await tester.tap(node);
    final field = find.byType(RustTextInputField);
    final editable =
        find.descendant(of: field, matching: find.byType(EditableText));
    await until(() =>
        editable.evaluate().isNotEmpty && commands.context['lspReady'] == true);
    final rust = tester.widget<RustTextInputField>(field).inputWindow.document;
    final editor = tester.state<RustTextInputFieldState>(field);
    final focus = tester.widget<EditableText>(editable).focusNode;
    focus.requestFocus();
    editor.setSelection(const TextSelection.collapsed(offset: 4));
    await tester.pump();

    final apple = find.widgetWithText(ListTile, 'apple');
    final pane = find.byKey(const ValueKey('suggest-documentation-pane'));
    final trigger = commands.execute('editor.completion');
    await until(() => apple.evaluate().length == 2 && requested('first') == 1);
    await trigger;
    expect(pane, findsNothing);
    expect(find.text('Original first signature'), findsNothing);
    final firstWire = requests().first;
    expect(
      ((firstWire['textEdit'] as Map)['range'] as Map)['start'],
      {'line': 0, 'character': 4},
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(pane, findsOneWidget);
    expect(requested('first'), 1);
    expect(focus.hasFocus, isTrue);
    expect(find.text('正在读取补全文档…'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await until(() => find.text('Second documentation').evaluate().isNotEmpty);
    expect(requested('second'), 1);
    final code = find.byKey(const ValueKey('suggest-documentation-code'));
    expect(tester.widget<Text>(code).data, 'let x = apple();');
    expect(
        find.descendant(of: pane, matching: find.text('已弃用')), findsOneWidget);
    expect(focus.hasFocus, isTrue);

    release.createSync();
    await until(() => events().contains('completionItem/resolve sent first'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Deferred first documentation'), findsNothing);
    expect(find.text('Second documentation'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('suggest-documentation-close')));
    await tester.pump();
    expect(pane, findsNothing);
    expect(apple, findsNWidgets(2));
    expect(focus.hasFocus, isTrue);
    await commands.execute('toggleSuggestionDetails');
    await tester.pump();
    expect(find.text('Second documentation'), findsOneWidget);
    expect(requested('second'), 1);
    tester.view.physicalSize = const Size(850, 800);
    await tester.pumpAndSettle();
    expect(pane, findsOneWidget);
    final docsScroll =
        find.descendant(of: pane, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(code, 35, scrollable: docsScroll);
    expect(code, findsOneWidget);
    expect(focus.hasFocus, isTrue);
    tester.view.physicalSize = const Size(1440, 1000);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await until(() => requested('failure') == 1);
    await tester.pumpAndSettle();
    expect(find.text('Original fallback stays usable'), findsOneWidget);
    expect(find.text('Second documentation'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(find.text('Second documentation'), findsOneWidget);
    expect(requested('second'), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await until(() => rust.resync().content == '😀appleTwo');
    await tester.pumpAndSettle();
    expect(pane, findsNothing);
    expect(focus.hasFocus, isTrue);

    // A fresh selection starts a new request. A version change and Escape
    // invalidate its display even if the provider sends the reply later.
    release.deleteSync();
    editor.setEditingValue(const TextEditingValue(
      text: '😀ap',
      selection: TextSelection.collapsed(offset: 4),
    ));
    await tester.pumpAndSettle();
    final next = commands.execute('editor.completion');
    await until(() => requested('first') == 2);
    await next;
    await tester.pump();
    expect(pane, findsOneWidget);
    expect(find.text('正在读取补全文档…'), findsOneWidget);
    editor.setEditingValue(const TextEditingValue(
      text: '😀ap\nx',
      selection: TextSelection.collapsed(offset: 6),
    ));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    // The provider can write its trace before until() pumps even one frame.
    // Check dismissal while the response is blocked, then render it arriving.
    await tester.pump();
    expect(pane, findsNothing);
    release.createSync();
    await until(() =>
        events()
            .where((event) => event == 'completionItem/resolve sent first')
            .length ==
        2);
    await tester.pumpAndSettle();
    expect(pane, findsNothing);
    expect(find.text('Deferred first documentation'), findsNothing);
    await until(() => rust.resync().content == '😀ap\nx');
  });
}
