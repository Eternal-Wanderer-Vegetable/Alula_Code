import 'dart:async';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets(
      'Reference Peek keeps grouped locations, exclusions and large results',
      (tester) async {
    final scratch =
        Directory.systemTemp.createTempSync('alula-lng-08-references');
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    File fixture(String name, String text) =>
        File(p.join(workspace.path, name))..writeAsStringSync(text);
    const text = 'fn first() { alias(); }\n'
        'fn massive() { test(); }\n'
        'fn wide() { test(); }\n'
        'fn slow() { alias(); }\n'
        'fn shadow() { let alias = || {}; alias(); }\n'
        '// alias(); "alias"\n';
    final source = fixture('source.rs', text);
    final origin = fixture('origin.rs', 'pub fn same() {}\n');
    const aliasText =
        'use crate::origin::same as alias;\n    alias();\n// alias in a comment\n';
    final alias = fixture('alias.rs', aliasText);
    final unrelated = fixture('unrelated.rs', 'fn same() {}\n// alias();\n');
    const repeated = '// 😀 test();\n';
    final many = fixture('many.rs', repeated * 2305);
    final trace = File(p.join(scratch.path, 'refs.log'));
    final release = File(p.join(scratch.path, 'refs.reference-release'));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final server = File.fromUri(
        Directory.current.parent.uri.resolve('target/debug/$binary'));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    tester.view.physicalSize = const Size(1300, 780);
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
        languageServerCommand: [server.path, trace.path, '0', 'reference-list'],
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
    Iterable<String> requests() =>
        events().where((line) => line.startsWith('textDocument/references {'));
    Future<void> until(bool Function() ready) async {
      for (var i = 0; i < 200 && !ready(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 24));
      }
      expect(ready(), isTrue, reason: events().join('\n'));
    }

    final fields = find.byType(RustTextInputField);
    final editable =
        find.descendant(of: fields, matching: find.byType(EditableText));
    EditableText? active() => tester
        .widgetList<EditableText>(editable)
        .where((widget) => widget.focusNode.hasFocus)
        .firstOrNull;
    String? activeText() => active()?.controller.text;
    final node = explorerFileNode(source.path);
    await until(() => node.evaluate().isNotEmpty);
    await tester.tap(node);
    await until(() =>
        fields.evaluate().isNotEmpty && commands.context['lspReady'] == true);
    tester.state<RustTextInputFieldState>(fields).requestFocus();
    await tester.pumpAndSettle();

    final peek = find.byKey(const ValueKey('references-peek'));
    Finder inPeek(Finder child) => find.descendant(of: peek, matching: child);
    Finder header(String name) => inPeek(find.text(name));
    Future<void> place(int position) async {
      await until(() => activeText()?.startsWith('fn first()') == true);
      active()!.controller.selection =
          TextSelection.collapsed(offset: position);
      await tester.pumpAndSettle();
    }

    void query({bool usesOnly = false}) => unawaited(commands.execute(
          usesOnly
              ? 'editor.action.peekReferencesWithoutDeclaration'
              : 'editor.action.referenceSearch.trigger',
        ));

    final originOffset = text.indexOf('alias');
    await place(originOffset);
    query();
    await until(() => inPeek(find.text('引用 (3)')).evaluate().isNotEmpty);
    expect(header('origin.rs'), findsOneWidget);
    expect(header('alias.rs'), findsOneWidget);
    expect(header('unrelated.rs'), findsNothing);
    expect(requests().last, contains('"includeDeclaration":true'));

    await tester.tap(header('alias.rs'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    final aliasRow = inPeek(find.byKey(const ValueKey('peek-result:1')));
    await until(() => aliasRow.evaluate().isNotEmpty);
    await tester.ensureVisible(aliasRow);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(aliasRow, kind: PointerDeviceKind.mouse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await until(() =>
        fields.evaluate().length == 2 &&
        activeText()?.contains('use crate::origin') == true);
    final aliasOffset = activeText()!.indexOf('alias();');
    expect(active()?.controller.selection,
        TextSelection(baseOffset: aliasOffset, extentOffset: aliasOffset + 5));
    unawaited(commands.execute(navigateBackCommandId));
    await until(() => activeText() == text);
    expect(active()?.controller.selection.extentOffset, originOffset);
    if (peek.evaluate().isNotEmpty) {
      unawaited(commands.execute('closeReferenceSearch'));
      await until(() => peek.evaluate().isEmpty);
    }

    query(usesOnly: true);
    await until(() => inPeek(find.text('引用 (2)')).evaluate().isNotEmpty);
    expect(header('origin.rs'), findsNothing);
    expect(requests().last, contains('"includeDeclaration":false'));
    unawaited(commands.execute('closeReferenceSearch'));
    await until(() => peek.evaluate().isEmpty);
    origin.deleteSync();
    await place(originOffset);
    query();
    await until(
        () => inPeek(find.text('引用 (2) · 1 处无法定位')).evaluate().isNotEmpty);
    expect(header('origin.rs'), findsNothing);
    unawaited(commands.execute('closeReferenceSearch'));
    await until(() => peek.evaluate().isEmpty);

    await place(text.indexOf('test();'));
    query();
    await until(() => inPeek(find.text('引用 (2305)')).evaluate().isNotEmpty);
    final last = inPeek(find.byKey(const ValueKey('peek-result:2304')));
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await until(() => last.hitTestable().evaluate().isNotEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await until(() => peek.evaluate().isEmpty);
    await until(() => fields.evaluate().length >= 2);
    expect(find.text('many.rs'), findsWidgets);
    final currentField = tester
        .widgetList<RustTextInputField>(fields)
        .firstWhere((field) =>
            field.inputWindow.totalUtf16Length == repeated.length * 2305);
    final largeInput = find.descendant(
        of: find.byWidget(currentField), matching: find.byType(EditableText));
    final selected =
        tester.widget<EditableText>(largeInput).controller.selection;
    final absoluteOffset =
        currentField.inputWindow.startUtf16 + selected.extentOffset;
    expect(absoluteOffset, 2304 * repeated.length + '// 😀 '.length);
    if (peek.evaluate().isNotEmpty) {
      unawaited(commands.execute('closeReferenceSearch'));
      await until(() => peek.evaluate().isEmpty);
    }
    unawaited(commands.execute(navigateBackCommandId));
    await until(() => activeText() == text);

    await place(text.indexOf('alias();', text.indexOf('fn slow')));
    query();
    await until(() => requests().any((line) => line.contains('"line":3')));
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: '$text// edited while waiting\n',
      selection: const TextSelection.collapsed(offset: 0),
    ));
    await tester.pump(const Duration(milliseconds: 60));
    await until(() => events().contains(r'$/cancelRequest'));
    release.createSync();
    await until(() => events().contains('references delayed reply'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(peek, findsNothing);
    expect(activeText(), endsWith('edited while waiting\n'));

    await place(originOffset);
    query(usesOnly: true);
    await until(() => inPeek(find.text('引用 (2)')).evaluate().isNotEmpty);
    expect(source.readAsStringSync(), text);
    expect(alias.readAsStringSync(), aliasText);
    expect(unrelated.readAsStringSync(), 'fn same() {}\n// alias();\n');
    expect(many.readAsStringSync(), repeated * 2305);
  });
}
