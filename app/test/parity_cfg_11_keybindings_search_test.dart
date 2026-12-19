import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/keybindings_table.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  final fixture = jsonDecode(
    File('test/fixtures/parity-cfg-11-keybindings-search.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>;
  final labels = {
    for (final [id, label] in (fixture['commands'] as List).cast<List>())
      id as String: label as String,
  };
  final userJson = jsonEncode(fixture['overrides']);
  List<String> ids(List<KeybindingTableRow> rows) => [
        ...{
          for (final row in rows)
            if (labels.containsKey(row.command)) row.command
        },
      ];
  Command command(String id, [List<String>? calls]) => Command(
        id: id,
        title: labels[id]!,
        category: '',
        run: () async => calls?.add(id),
      );

  test('parity-cfg-11: pinned shortcut search results and rule precedence', () {
    final keys = KeybindingSet.load(
      platform: TargetPlatform.windows,
      userJson: userJson,
    );
    final commands = labels.keys.map(command);
    final rows = keybindingTableRows(keys, commands);
    for (final [query, expected] in (fixture['queries'] as List).cast<List>()) {
      expect(ids(filterKeybindingTableRows(rows, query as String)), expected,
          reason: query);
    }
    final synthetic = filterKeybindingTableRows(
            rows, '@command:fixture.saveEditor +when:filesExplorerFocus')
        .single;
    expect(synthetic.keybinding, isNull);
    expect(synthetic.when, 'filesExplorerFocus');
    expect(synthetic.user, isTrue);
    final sorted = keybindingTableRows(keys, commands, sortByPrecedence: true);
    expect(
        ids(filterKeybindingTableRows(sorted, '"F4"')), fixture['precedence']);
  });

  setUp(mockNativeDragDrop);
  testWidgets('parity-cfg-11: same-key menus, search focus, and F4 dispatch',
      (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-cfg11-search-');
    final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
    Directory(p.join(workspace.path, 'subfolder')).createSync();
    File(p.join(workspace.path, 'example.txt')).writeAsStringSync('Focus test');
    final overrides = File(p.join(temp.path, 'keybindings.json'))
      ..writeAsStringSync(userJson);
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        recentHistoryPath: p.join(temp.path, 'recent.json'),
        keybindingsStore: KeybindingsStore(path: overrides.path),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(temp));
    });
    await tester.pumpAndSettle();
    final calls = <String>[];
    for (final id in labels.keys) {
      commands.register(command(id, calls));
    }
    await tester.tap(find.text('example.txt').first);
    await tester.pumpAndSettle();
    final editor =
        tester.widget<RustTextInputField>(find.byType(RustTextInputField));
    editor.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    final opened = commands.execute(keybindingsTableCommandId);
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('keybindings-table-search'));
    final clear = find.byKey(const ValueKey('keybindings-table-clear-search'));
    final sort = find.byKey(const ValueKey('keybindings-table-sort'));
    final navigation =
        find.byKey(const ValueKey('keybindings-table-navigation'));
    final searchField = tester.widget<TextField>(search);
    Future<void> enter(String query) async {
      await tester.enterText(search, query);
      await tester.pumpAndSettle();
      expect(searchField.focusNode!.hasPrimaryFocus, isTrue);
    }

    Finder row(String command) => find.byWidgetPredicate((widget) =>
        widget is Semantics &&
        widget.key is ValueKey<KeybindingTableRow> &&
        (widget.key! as ValueKey<KeybindingTableRow>).value.command == command);
    Future<void> chooseSameKey() async {
      await tester.pumpAndSettle();
      await tester.tap(find.text('显示相同键位'));
      await tester.pumpAndSettle();
      expect(searchField.controller!.text, '"F4"');
      expect(row('fixture.saveEditor'), findsOneWidget);
      expect(row('fixture.saveExplorer'), findsOneWidget);
    }

    await enter('no-matching-shortcut');
    expect(find.text('没有匹配的快捷方式'), findsOneWidget);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(searchField.controller!.text, isEmpty);
    expect(searchField.focusNode!.hasPrimaryFocus, isTrue);
    await enter('@source:system "f4"');
    expect(row(focusNextSearchResultCommandId), findsOneWidget);
    expect(row('fixture.saveEditor'), findsNothing);
    await tester.tap(row(focusNextSearchResultCommandId),
        buttons: kSecondaryMouseButton);
    await chooseSameKey();

    await enter('@source:user editor save');
    expect(row('fixture.saveEditor'), findsOneWidget);
    expect(row('fixture.saveExplorer'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(tester.widget<Focus>(navigation).focusNode!.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await chooseSameKey();

    expect(tester.getTopLeft(row('fixture.saveExplorer')).dy,
        lessThan(tester.getTopLeft(row('fixture.saveEditor')).dy));
    expect(tester.getTopLeft(row(focusNextSearchResultCommandId)).dy,
        lessThan(tester.getTopLeft(row('fixture.saveEditor')).dy));
    await tester.tap(sort);
    await tester.pumpAndSettle();
    final expected = (fixture['precedence'] as List).cast<String>();
    final positions = [
      for (final id in expected) tester.getTopLeft(row(id)).dy
    ];
    expect(positions, [...positions]..sort());

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    if (search.evaluate().isNotEmpty) {
      // Non-modal configuration opens the table as a pathless editor.
      await commands.execute('workbench.action.closeActiveEditor');
      await tester.pumpAndSettle();
    }
    await opened;
    expect(search, findsNothing);
    editor.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.pumpAndSettle();
    expect(calls, ['fixture.saveEditor']);
    await tester.tap(find.text('subfolder').first);
    await tester.pumpAndSettle();
    expect(commands.context['filesExplorerFocus'], isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.pumpAndSettle();
    expect(calls, ['fixture.saveEditor', 'fixture.saveExplorer']);
  });
}
