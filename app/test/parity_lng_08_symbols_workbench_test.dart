import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/breadcrumb_navigation.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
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

  testWidgets(
      'Semantic symbol navigation uses both roots and resolves on demand',
      (tester) async {
    final scratch =
        Directory.systemTemp.createTempSync('alula-lng-08-symbols-');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    File write(String relative, String contents) =>
        File(p.join(scratch.path, relative))
          ..createSync(recursive: true)
          ..writeAsStringSync(contents);
    String source(String root) => '/*😀*/ pub struct Shared {\n'
        '    // $root symbol fixture\n'
        '    pub field: u32,\n'
        '    pub alpha: u32,\n'
        '}\n';
    final left = write('left/lib.rs', source('left'));
    final right = write('right/lib.rs', source('right'));
    final flat = write('right/flat.rs', 'fn FlatOnly() {}\n');
    write('left/pending.rs', source('pending sentinel'));
    write('right/pending.rs', source('pending sentinel'));
    write('right/.vscode/settings.json', '{"breadcrumbs.showFields":false}');
    write('profile/settings.json', '{"breadcrumbs.symbolSortOrder":"name"}');
    final workspace = write(
      'project.code-workspace',
      jsonEncode({
        'folders': [
          {'path': 'left'},
          {'path': 'right'},
        ],
      }),
    );
    final profile = Directory(p.join(scratch.path, 'profile'));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(scratch.path, trusted: true));

    final layout = LayoutStore(path: p.join(profile.path, 'layout.json'))
      ..save(defaultLayout()..splitLeaf('editor', 'editor-2', Axis.horizontal));
    final journal = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': left.path},
            ],
          },
          {
            'region': 'editor-2',
            'active': 11,
            'docs': [
              {'id': 11, 'path': right.path},
              {'id': 12, 'path': flat.path},
            ],
          },
        ],
      });
    final trace = File(p.join(scratch.path, 'symbol.log'));
    final release = File(p.join(scratch.path, 'symbol.symbol-release'));
    final program = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final server = File.fromUri(
      Directory.current.parent.uri.resolve('target/debug/$program'),
    );
    tester.view.physicalSize = const Size(1760, 930);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: true,
        languageServerCommand: [
          server.path,
          trace.path,
          '0',
          'symbol-navigation'
        ],
        workspaceTrustStore: trust,
        layoutStore: layout,
        sessionStore: journal,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));

    Finder input(int id) => find.byWidgetPredicate((widget) =>
        widget is RustTextInputField && widget.inputWindow.document.id == id);
    EditableText editable(int id) {
      final fields = tester.widgetList<EditableText>(
        find.descendant(of: input(id), matching: find.byType(EditableText)),
      );
      return fields.where((field) => field.focusNode.hasFocus).firstOrNull ??
          fields.first;
    }

    Finder crumb(String group, String name) => find.descendant(
          of: find.byKey(ValueKey('breadcrumb-navigation-$group')),
          matching: find.text(name),
        );
    List<String> events() => trace.existsSync() ? trace.readAsLinesSync() : [];
    Future<void> until(bool Function() ready) async {
      for (var i = 0; i < 190 && !ready(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(ready(), isTrue, reason: events().join('\n'));
    }

    final quick = find.byKey(const ValueKey('quick-input'));
    Finder quickMatch(String text) => find.descendant(
        of: quick, matching: find.textContaining(text, findRichText: true));
    final queryField =
        find.descendant(of: quick, matching: find.byType(TextField));
    final outline = find.byKey(const ValueKey('outline-symbols-focus'));
    final breadcrumbRows = find.byType(BreadcrumbMenuEntry);

    Future<void> focus(int id, int position) async {
      final tab = find.byKey(ValueKey('tab-$id')).first;
      await until(() => tab.evaluate().isNotEmpty);
      await tester.tap(tab);
      await until(() => input(id).evaluate().isNotEmpty);
      final field = editable(id);
      field.focusNode.requestFocus();
      field.controller.selection = TextSelection.collapsed(offset: position);
      await tester.pumpAndSettle();
    }

    Future<void> accept(String text) async {
      await until(() => quickMatch(text).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.tap(quickMatch(text).first);
      await tester.pump();
      await until(() => quick.evaluate().isEmpty);
    }

    await focus(11, source('right').indexOf('field'));
    await until(() =>
        events()
            .where((line) => line.startsWith('symbol.resolveSupport'))
            .length ==
        2);
    await until(() => events().any((line) =>
        line.contains('documentSymbol') && line.contains('/right/lib.rs')));
    expect(crumb('editor-2', 'field'), findsNothing);
    expect(crumb('editor-2', 'Shared'), findsOneWidget);

    await focus(10, source('left').indexOf('field'));
    await until(() => crumb('editor', 'field').evaluate().isNotEmpty);
    await tester.tap(crumb('editor', 'field'));
    await until(() => breadcrumbRows.evaluate().isNotEmpty);
    final nested = tester
        .widgetList<BreadcrumbMenuEntry>(breadcrumbRows)
        .where((row) => row.depth == 1)
        .map((row) => (row.item as BreadcrumbSymbolMenuItem).navigationLabel);
    expect(nested, ['alpha', 'field']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await until(() =>
        breadcrumbRows.evaluate().isEmpty && editable(10).focusNode.hasFocus);

    unawaited(commands.execute('outline.focus'));
    await until(() => outline.evaluate().isNotEmpty);
    await until(() => find
        .descendant(of: outline, matching: find.text('field'))
        .evaluate()
        .isNotEmpty);
    await focus(10, 0);
    unawaited(commands.execute('workbench.action.gotoSymbol'));
    await until(() => queryField.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.enterText(queryField, '@field Shared');
    final fieldRow = find.byKey(const ValueKey('qi-field'));
    await until(() => fieldRow.evaluate().isNotEmpty);
    expect(find.descendant(of: fieldRow, matching: find.text('field · 行 3')),
        findsOneWidget);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await until(() => quick.evaluate().isEmpty);
    await until(() => editable(10).focusNode.hasFocus);
    expect(editable(10).controller.selection.extentOffset,
        source('left').indexOf('field'));

    unawaited(commands.execute('workbench.action.showAllSymbols'));
    await until(() => queryField.evaluate().isNotEmpty);
    await tester.enterText(queryField, '#Shared');
    await until(() =>
        quickMatch('LeftContainer').evaluate().isNotEmpty &&
        quickMatch('RightContainer').evaluate().isNotEmpty);
    expect(events().where((line) => line.startsWith('workspaceSymbol/resolve')),
        isEmpty);
    await accept('RightContainer');
    await until(() => editable(11).focusNode.hasFocus);
    expect(editable(11).controller.selection.extentOffset,
        source('right').indexOf('Shared'));
    expect(events().where((line) => line.startsWith('workspaceSymbol/resolve')),
        ['workspaceSymbol/resolve "RightContainer" "Shared" true']);

    unawaited(commands.execute('workbench.action.showAllSymbols'));
    await until(() => queryField.evaluate().isNotEmpty);
    await tester.enterText(queryField, '#Pending');
    final pendingRows = find.byKey(const ValueKey('qi-Pending'));
    await until(() => pendingRows.evaluate().length == 2);
    await tester.pumpAndSettle();
    final cancelCount =
        events().where((line) => line == r'$/cancelRequest').length;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await until(() => events().any((line) =>
        line.startsWith('workspaceSymbol/resolve') &&
        line.contains('Pending')));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await until(() =>
        events().where((line) => line == r'$/cancelRequest').length >
        cancelCount);
    release.createSync();
    await until(() => events().contains('pending symbol resolved'));
    await until(
        () => quick.evaluate().isEmpty && editable(11).focusNode.hasFocus);
    expect(
        find.byWidgetPredicate((widget) =>
            widget is RustTextInputField &&
            widget.inputWindow.text.contains('pending sentinel')),
        findsNothing);

    await focus(10, source('left').indexOf('field'));
    final renamed = source('left').replaceFirst('field', 'renamed');
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: renamed,
      selection: TextSelection.collapsed(offset: renamed.indexOf('renamed')),
    ));
    await until(() => crumb('editor', 'renamed').evaluate().isNotEmpty);
    expect(crumb('editor', 'field'), findsNothing);
    expect(left.readAsStringSync(), source('left'));
    expect(right.readAsStringSync(), source('right'));

    await focus(12, 0);
    unawaited(commands.execute('workbench.action.gotoSymbol'));
    await until(() => queryField.evaluate().isNotEmpty);
    await tester.enterText(queryField, '@FlatOnly FlatContainer');
    await until(
        () => find.byKey(const ValueKey('qi-FlatOnly')).evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await until(() => quick.evaluate().isEmpty);
    await until(() => editable(12).focusNode.hasFocus);
    expect(editable(12).controller.selection.extentOffset, 3);
  });
}
