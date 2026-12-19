import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/quick_open_query.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);
  late Directory temp;
  late List<String> roots;
  final config = jsonDecode(
      File('../tools/vscode-parity/fixtures/src-14/quick-open-files.json')
          .readAsStringSync()) as Map<String, dynamic>;
  final prefix = config['prefix'] as String;
  final target = config['target'] as String;
  final ignoredName = config['excludedFile'] as String;
  final ignoredDirectory = config['excludedDirectory'] as String;
  final leftCount = config['leftCount'] as int;
  final rightCount = config['rightCount'] as int;
  String numberedFile(int number) =>
      '$prefix${number.toString().padLeft(5, '0')}.txt';

  setUpAll(() {
    temp = Directory.systemTemp.createTempSync('alula-src14-files-');
    roots = [
      for (final name in config['roots'] as List)
        (Directory(p.join(temp.path, name as String, 'workspace'))
              ..createSync(recursive: true))
            .path,
    ];
    for (var i = 0; i < leftCount + rightCount; i++) {
      File(p.join(roots[i < leftCount ? 0 : 1], numberedFile(i)))
          .writeAsStringSync('candidate');
    }
    for (var i = 0; i < roots.length; i++) {
      File(p.join(roots[i], target)).writeAsStringSync('root $i\n😀target');
    }
    for (final folder in [ignoredDirectory, '.git']) {
      final file = File(p.join(roots.last, folder, ignoredName));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('hidden');
    }
    final settings = File(p.join(roots.last, '.vscode', 'settings.json'));
    settings.parent.createSync();
    settings.writeAsStringSync(jsonEncode({
      'search.exclude': {'**/$ignoredDirectory': true},
    }));
  });
  tearDownAll(() => temp.deleteSync(recursive: true));

  test('SRC-14 walks both roots in bounded pages after file 2000', () async {
    final search = QuickOpenSearch();
    final returned = <String>[];
    const pageCount = 11;
    for (var page = 0; page < pageCount; page++) {
      final matches = await search.searchMatches(roots.first, prefix,
          additionalRoots: roots.skip(1),
          page: page,
          includePath: (_, path) => !path.startsWith('$ignoredDirectory/'));
      expect(matches.length, lessThanOrEqualTo(QuickOpenSearch.pageSize));
      expect(search.hasMore, page < pageCount - 1);
      returned.addAll(matches.map((entry) => entry.path));
    }
    expect(returned.length, leftCount + rightCount + 2);
    expect(returned.toSet(), hasLength(returned.length));
    expect(returned.take(2000), everyElement(startsWith(roots.first)));
    expect(
        returned.skip(2000), contains(p.join(roots.last, numberedFile(2000))));
    expect(returned.map(p.basename), isNot(contains(ignoredName)));

    final cancelled = search.searchMatches(roots.first, prefix,
        additionalRoots: roots.skip(1), page: 10);
    search.cancel();
    expect(await cancelled, isEmpty);
    final refined = await search.searchMatches(roots.first, target,
        additionalRoots: roots.skip(1));
    expect(refined.map((entry) => entry.path),
        roots.map((root) => p.join(root, target)));
  });

  testWidgets(
      'SRC-14 Quick Open refines across roots and Escape restores focus',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async => tester.pumpWidget(const SizedBox.shrink()));
    late CommandService commands;
    final session = SessionStore(path: p.join(temp.path, 'session.json'));
    expect(
        session.save({'groups': const [], 'workspaceFolders': roots}), isTrue);
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoLsp: false,
        sessionStore: session,
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(temp.path, 'keys.json')),
        onCommandServiceReady: (value) => commands = value,
      ),
    ));
    final panel = find.byKey(const ValueKey('quick-input'));
    final filter = find.descendant(of: panel, matching: find.byType(TextField));
    final editor = find.byType(RustTextInputField);
    final next = find.byKey(const ValueKey('quick-open-next-page'));
    final previous = find.byKey(const ValueKey('quick-open-previous-page'));
    Finder rootDescription(String name) => find.descendant(
        of: panel, matching: find.text(p.join(name, 'workspace')));
    final rightDescription = rootDescription('right');

    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 250 && !condition(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(condition(), isTrue);
    }

    await tester.pump(const Duration(milliseconds: 600));
    await commands.execute('workbench.action.quickOpen', arguments: prefix);
    await waitFor(() => next.evaluate().isNotEmpty);
    await tester.tap(next);
    await waitFor(() => previous.evaluate().isNotEmpty);
    await tester.enterText(filter, ignoredName);
    await waitFor(() =>
        previous.evaluate().isEmpty && find.text('无匹配项').evaluate().isNotEmpty);
    await tester.enterText(filter, '$target:2:3');
    await waitFor(() => rightDescription.evaluate().isNotEmpty);
    expect(rootDescription('left'), findsOneWidget);
    expect(previous, findsNothing);
    expect(next, findsNothing);
    await tester.tap(rightDescription);
    await waitFor(
        () => editor.evaluate().isNotEmpty && panel.evaluate().isEmpty);
    final opened = tester.widget<RustTextInputField>(editor);
    expect(opened.inputWindow.text, 'root 1\n😀target');
    expect(opened.inputWindow.initialValue.selection.extentOffset, 9);
    await waitFor(() => opened.focusNode!.hasPrimaryFocus);

    await commands.execute('workbench.action.quickOpen', arguments: prefix);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await waitFor(
        () => panel.evaluate().isEmpty && opened.focusNode!.hasPrimaryFocus);
    expect(tester.widget<RustTextInputField>(editor).inputWindow.text,
        'root 1\n😀target');
  });
}
