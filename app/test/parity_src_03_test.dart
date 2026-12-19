import 'dart:convert';
import 'dart:io';

import 'package:alula_app/search/search_path_filter.dart';
import 'package:alula_app/search/search_service.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);
  final fixture = jsonDecode(
    File('../tools/vscode-parity/fixtures/src-03/file-scope.json')
        .readAsStringSync(),
  ) as Map<String, Object?>;
  final query = fixture['query'] as String;
  final hasRipgrep = _hasRipgrep();

  void populate(Directory root) {
    final files = fixture['files'] as Map<String, Object?>;
    for (final MapEntry(key: path, :value) in files.entries) {
      final data = value as Map<String, Object?>;
      final file = File(p.join(root.path, path));
      if (data['text'] case final String text) {
        file.writeAsStringSync(text);
      } else {
        final hex = data['hex'] as String;
        file.writeAsBytesSync([
          for (var i = 0; i < hex.length; i += 2)
            int.parse(hex.substring(i, i + 2), radix: 16),
        ]);
      }
    }
  }

  Future<List<String>> search(
    Directory root,
    Map<String, Object?> config, {
    bool useExcludesAndIgnoreFiles = true,
    StreamProcessStarter starter = Process.start,
  }) async {
    final paths = SearchPathFilter.forWorkspace(
      roots: {root.path: 'fixture'},
      multiRoot: false,
      include: '',
      exclude: '',
      settings: {
        root.path: SearchFolderSettings(
          [config],
          useExcludesAndIgnoreFiles: useExcludesAndIgnoreFiles,
        ),
      },
    );
    final service = SearchService(
      root: root.path,
      starter: starter,
      defaultBackend: SearchBackend.ripgrep,
    );
    final hits = await service.search(query, paths: paths).toList();
    return [
      for (final hit in hits)
        for (final range in hit.matchRanges)
          '${hit.path}:${hit.line}:${range.startUtf16}:${range.endUtf16}',
    ]..sort();
  }

  test('SRC-03 fixed Code-OSS file and encoding matrix', skip: !hasRipgrep,
      () async {
    final root = Directory.systemTemp.createTempSync('alula-src03-');
    addTearDown(() => root.deleteSync(recursive: true));
    populate(root);
    for (final entry
        in (fixture['cases'] as List).cast<Map<String, Object?>>()) {
      final config = {
        if (entry['encoding'] case final String value) 'files.encoding': value,
        if (entry['exclude'] case final Map value) 'search.exclude': value,
      };
      expect(await search(root, config), entry['expected'],
          reason: entry['id'] as String);
    }
    expect(
      await search(root, {'files.encoding': 'gbk'},
          useExcludesAndIgnoreFiles: false),
      ['gbk.txt:1:2:4', 'utf16-be.txt:1:3:5', 'utf16-le.txt:1:3:5'],
    );
  });

  test('real ripgrep follows directory aliases and terminates at a loop',
      skip: !hasRipgrep, () async {
    final root = Directory.systemTemp.createTempSync('alula-src03-links-');
    addTearDown(() => root.deleteSync(recursive: true));
    final target = Directory(p.join(root.path, 'target'))..createSync();
    File(p.join(target.path, 'match.txt')).writeAsStringSync('😀 中文\n');
    Link(p.join(root.path, 'alias')).createSync(target.path);
    Link(p.join(target.path, 'loop')).createSync(root.path);
    expect(
      await search(root, {}).timeout(const Duration(seconds: 8)),
      ['alias/match.txt:1:3:5', 'target/match.txt:1:3:5'],
    );
    expect(
      await search(root, {'search.followSymlinks': false}),
      ['target/match.txt:1:3:5'],
    );
  });

  test('excessive loops restart with links disabled and retain unique hits',
      skip: !hasRipgrep, () async {
    final root = Directory.systemTemp.createTempSync('alula-src03-loop-cap-');
    addTearDown(() => root.deleteSync(recursive: true));
    File(p.join(root.path, 'match.txt')).writeAsStringSync('😀 中文\n');
    for (var i = 0; i <= 1000; i++) {
      Link(p.join(root.path, 'loop-$i')).createSync(root.path);
    }
    final attempts = <bool>[];
    final hits =
        await search(root, {}, starter: (executable, args, {workingDirectory}) {
      attempts.add(args.contains('--follow'));
      return Process.start(executable, args,
          workingDirectory: workingDirectory);
    }).timeout(const Duration(seconds: 15));
    expect(attempts, [true, false]);
    expect(hits, ['match.txt:1:3:5']);
  });

  test('ripgrep base64 lines preserve offsets in undecodable UTF-8', () {
    final hit = parseRgJsonLine(jsonEncode({
      'type': 'match',
      'data': {
        'path': {'text': 'sample.txt'},
        'line_number': 1,
        'lines': {
          'bytes': base64Encode([0xff, 0x20, ...utf8.encode('中文\n')])
        },
        'submatches': [
          {'start': 2, 'end': 8},
        ],
      },
    }))!;
    expect(hit.lineText, '� 中文');
    expect(hit.matchRanges.single.startUtf16, 2);
    expect(hit.matchRanges.single.endUtf16, 4);
  });

  testWidgets(
      'opening a result reuses the configured decoding and UTF-16 range',
      skip: !hasRipgrep, (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-src03-workbench-');
    final root = Directory(p.join(temp.path, 'workspace'))..createSync();
    populate(root);
    final settings = File(p.join(root.path, '.vscode', 'settings.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync('{"files.encoding":"utf16le"}');
    final session = SessionStore(path: p.join(temp.path, 'session.json'));
    expect(session.save({'groups': [], 'workspace': root.path}), isTrue);
    tester.view.physicalSize = const Size(1250, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => temp.delete(recursive: true));
    });
    late CommandService commands;
    await tester.pumpWidget(
      MaterialApp(
        home: WorkbenchPage(
          autoLsp: false,
          layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
          keybindingsStore:
              KeybindingsStore(path: p.join(temp.path, 'keys.json')),
          sessionStore: session,
          onCommandServiceReady: (value) => commands = value,
          searchProcessStarter: Process.start,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await commands.execute('view.search');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('search-input')), query);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    final rawResult = find.text('raw-le.txt · 行 1');
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(
              const Duration(milliseconds: 20),
            ));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(finder, findsOneWidget);
    }

    await waitFor(rawResult);
    await tester.tap(rawResult);
    final editor = find.byWidgetPredicate(
      (widget) => widget is EditableText && widget.controller.text == '😀 中文\n',
    );
    await waitFor(editor);
    final controller = tester.widget<EditableText>(editor).controller;
    expect(controller.selection,
        const TextSelection(baseOffset: 3, extentOffset: 5));
    expect(settings.readAsStringSync(), '{"files.encoding":"utf16le"}');
  });
}

bool _hasRipgrep() {
  try {
    return Process.runSync('rg', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
