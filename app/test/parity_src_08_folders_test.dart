import 'dart:convert';
import 'dart:io';

import 'package:alula_app/search/search_path_filter.dart';
import 'package:alula_app/search/search_service.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  final fixture = jsonDecode(File(
    '../tools/vscode-parity/fixtures/src-08/explorer-folders.json',
  ).readAsStringSync()) as Map<String, dynamic>;
  final files = fixture['roots'] as Map<String, dynamic>;
  final query = fixture['query'] as String;
  final hasRipgrep = _hasRipgrep();
  late Directory temp;
  String root(String id) => p.join(temp.path, id, 'mirror');
  String path(String selected) {
    final [id, ...rest] = selected.split('/');
    return p.joinAll([root(id), ...rest]);
  }

  String slashes(String value) => value.replaceAll('\\', '/');

  setUpAll(() {
    temp = Directory.systemTemp.createTempSync('alula-src08-folders-');
    for (final entry in files.entries) {
      for (final file in (entry.value as Map<String, dynamic>).entries) {
        final destination = File(path('${entry.key}/${file.key}'));
        destination.parent.createSync(recursive: true);
        destination.writeAsStringSync(file.value as String);
      }
    }
  });
  tearDownAll(() => temp.deleteSync(recursive: true));

  for (final entry in fixture['cases'] as List) {
    final testCase = entry as Map<String, dynamic>;
    test('SRC-08 ${testCase['id']}', () async {
      final single = testCase['single'] == true;
      final duplicates = testCase['duplicates'] == true;
      final ids = single ? ['left'] : files.keys;
      final roots = {
        for (final id in ids)
          root(id): duplicates ? 'Mirror' : (id == 'left' ? 'Left' : 'Right'),
      };
      final selection = (testCase['selected'] as List).cast<String>().map(path);
      final include = searchIncludeForFolders(
            roots: roots,
            directories: selection,
            multiRoot: !single,
          ) ??
          '';
      expect(
        include.isEmpty ? [] : include.split(', '),
        testCase['absolute'] == true
            ? selection.map(slashes).toList()
            : testCase['relative'],
      );
      final scope = SearchPathFilter.forWorkspace(
        roots: roots,
        multiRoot: !single,
        include: include,
        exclude: '',
      );
      final hits = await SearchService(
        root: roots.keys.first,
        defaultBackend: SearchBackend.ripgrep,
      ).search(query, paths: scope).toList();
      final result = [
        for (final hit in hits)
          '${ids.firstWhere((id) => root(id) == hit.root)}/${slashes(hit.path)}',
      ];
      expect(result, unorderedEquals(testCase['expected'] as List));
    }, skip: !hasRipgrep);
  }

  test('whole folder selection admits the complete owning root', () {
    final scope = SearchPathFilter.forWorkspace(
      roots: {root('left'): 'Left', root('right'): 'Right'},
      multiRoot: true,
      include: './Right, ./Right/extra',
      exclude: '',
    );
    expect(scope.keys, [root('right')]);
    expect(scope[root('right')]!.allows('pkg/outside-right.txt'), isTrue);
    expect(scope[root('right')]!.allows('extra/hit-right.txt'), isTrue);
  });

  test('an absolute scope resolves to the closest nested workspace root', () {
    final nested = path('left/pkg');
    final roots = {root('left'): 'Mirror', nested: 'Mirror'};
    final include = searchIncludeForFolders(
      roots: roots,
      directories: [nested],
      multiRoot: true,
    );
    expect(include, slashes(nested));
    final filters = SearchPathFilter.forWorkspace(
      roots: roots,
      multiRoot: true,
      include: include!,
      exclude: '',
    );
    expect(filters.keys, [nested]);
    expect(filters[nested]!.allows('hit-left.txt'), isTrue);
  });

  testWidgets(
      'Explorer menu scopes selected directories and clear restores all roots',
      (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1320, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    final session = SessionStore(path: p.join(temp.path, 'session.json'));
    expect(
        session.save({
          'groups': const [],
          'workspaceFolders': [root('left'), root('right')],
          'workspaceFolderNames': {
            root('left'): 'Mirror',
            root('right'): 'Mirror'
          },
        }),
        isTrue);
    late CommandService commands;
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoLsp: false,
          sessionStore: session,
          layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
          keybindingsStore:
              KeybindingsStore(path: p.join(temp.path, 'keys.json')),
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      Finder rootRow(String id) =>
          find.byKey(ValueKey('workspace-root:${root(id)}'));
      Finder folderRow(String id, String directory) =>
          find.byKey(ValueKey((root(id), path('$id/$directory'))));
      await _wait(tester, () => rootRow('right').evaluate().isNotEmpty);
      final left = folderRow('left', 'pkg');
      final right = folderRow('right', 'extra');
      if (left.evaluate().isEmpty) await tester.tap(rootRow('left'));
      if (right.evaluate().isEmpty) await tester.tap(rootRow('right'));
      await _wait(tester,
          () => left.evaluate().isNotEmpty && right.evaluate().isNotEmpty);
      await tester.tap(left);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(right);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.tap(right, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('在文件夹中查找…'));
      final include = find.byKey(const ValueKey('search-include'));
      await _wait(tester, () => include.evaluate().isNotEmpty);
      expect(
          tester.widget<TextField>(include).controller!.text.split(', '),
          unorderedEquals(
              [slashes(path('left/pkg')), slashes(path('right/extra'))]));
      final input = find.byKey(const ValueKey('search-input'));
      final status = find.byKey(const ValueKey('search-status'));
      Future<void> expectCount(int count) => _wait(
          tester,
          () =>
              tester.widget<Text>(status).data?.contains('$count 个匹配') ??
              false);
      await tester.enterText(input, query);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await expectCount(2);
      expect(find.text('hit-left.txt'), findsOneWidget);
      expect(find.text('hit-right.txt'), findsOneWidget);
      expect(find.text('outside-left.txt'), findsNothing);
      expect(find.text('outside-right.txt'), findsNothing);

      await tester.enterText(include, '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await expectCount(5);
      expect(find.text('outside-left.txt'), findsOneWidget);
      expect(find.text('outside-right.txt'), findsOneWidget);

      await commands.execute('workbench.view.explorer');
      await _wait(tester, () => rootRow('right').evaluate().isNotEmpty);
      await tester.tap(rootRow('right'));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await _wait(tester, () => include.evaluate().isNotEmpty);
      expect(tester.widget<TextField>(include).controller!.text,
          slashes(root('right')));
      await expectCount(2);
      expect(find.text('hit-left.txt'), findsNothing);
      expect(find.text('outside-right.txt'), findsOneWidget);
    });
  }, skip: !hasRipgrep);
}

Future<void> _wait(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 100 && !ready(); attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(ready(), isTrue);
}

bool _hasRipgrep() {
  try {
    return Process.runSync('rg', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
