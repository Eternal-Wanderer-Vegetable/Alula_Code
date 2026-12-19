import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/explorer_drag.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

final fixture = jsonDecode(
  File('../tools/vscode-parity/fixtures/fs-04/drag-drop.json')
      .readAsStringSync(),
) as Map<String, dynamic>;

void main() {
  setUpAll(mockNativeDragDrop);
  final scenarios = (fixture['cases'] as List).cast<Map<String, dynamic>>();
  for (final scenario in scenarios) {
    testWidgets('FS-04 ${scenario['name']}', (tester) async {
      final fs =
          _DragFixture(tester, collision: scenario['collision'] as String?);
      await fs.mount();
      final sources = (scenario['sources'] as List).cast<String>();
      final before = fs.snapshot();
      final target = scenario['target'] as String;
      final shouldCheckWorkingCopy =
          target.endsWith(fixture['landing'] as String);
      final input = find.byType(RustTextInputField);
      const dirty = 'Unsaved 🙂\r\n';
      int? documentId;
      if (shouldCheckWorkingCopy) {
        await tester.tap(fs.row('left/source/${sources.single}'));
        await tester.pumpAndSettle();
        await tester.enterText(input, dirty);
        documentId =
            tester.widget<RustTextInputField>(input).inputWindow.document.id;
      }
      if (sources.length > 1) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        for (final name in sources) {
          await tester.tap(fs.row('left/source/$name'));
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
      }
      await fs.drag(sources.first, target, copy: scenario['copy'] == true);
      for (final (index, consent) in (scenario['confirm'] as List).indexed) {
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(fs.snapshot(), before,
            reason: 'The dialog precedes disk writes');
        await tester.tap(consent == true
            ? find.widgetWithText(FilledButton, index == 0 ? '移动' : '替换')
            : find.widgetWithText(TextButton, '取消'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(AlertDialog), findsNothing);
      final expected = Map<String, Object>.of(before);
      final result = scenario['result'];
      if (result != 'unchanged') {
        final parent = switch (target) {
          '' || 'right' => 'right',
          'left/source' => 'left/source',
          _ => 'left/dest',
        };
        for (final name in sources.where((name) => !name.contains('/'))) {
          final origin = 'left/source/$name';
          final destination = '$parent/$name';
          final resultPath =
              result == 'copy' && expected.containsKey(destination)
                  ? '$parent/${fixture['copy']}'
                  : destination;
          final contents = before.entries.where((entry) =>
              entry.key == origin || entry.key.startsWith('$origin/'));
          if (result == 'move') {
            expected.removeWhere((key, _) =>
                key == destination || key.startsWith('$destination/'));
          }
          for (final entry in contents) {
            expected['$resultPath${entry.key.substring(origin.length)}'] =
                entry.value;
            if (result == 'move') expected.remove(entry.key);
          }
        }
        await fs.until(() => mapEquals(fs.snapshot(), expected));
      }
      expect(fs.snapshot(), expected);
      if (documentId != null) {
        final document =
            tester.widget<RustTextInputField>(input).inputWindow.document;
        expect(document.id, documentId);
        expect(document.resync().content, dirty);
      }
    });
  }

  testWidgets('FS-04 Escape cancels a resource drag before release',
      (tester) async {
    final fs = _DragFixture(tester);
    await fs.mount();
    final before = fs.snapshot();
    await fs.drag(fixture['file'] as String, 'right', escape: true);
    expect(find.byType(AlertDialog), findsNothing);
    expect(fs.snapshot(), before);
  });

  testWidgets('FS-04 macOS Option changes the operation while hovering',
      (tester) async {
    final fs = _DragFixture(tester);
    await fs.mount();
    await fs.drag(fixture['file'] as String, 'left/source', copy: true);
    await fs
        .until(() => fs.file('left/source/${fixture['copy']}').existsSync());
    expect(find.byType(AlertDialog), findsNothing);
    expect(fs.file('left/source/${fixture['file']}').readAsBytesSync(),
        fixture['bytes']);
  }, variant: TargetPlatformVariant({TargetPlatform.macOS}));

  test('FS-04 failed replacement restores a staged nonempty target', () {
    final root = Directory.systemTemp.createTempSync('alula-fs04-rollback-');
    addTearDown(() => root.deleteSync(recursive: true));
    final target = Directory(p.join(root.path, 'target'))..createSync();
    final original = File(p.join(target.path, 'original'))
      ..writeAsStringSync('original');
    final source = Directory(p.join(root.path, 'source'))..createSync();
    expect(
      () => moveReplacingExplorerEntry(source.path, target.path, (from, to) {
        if (from == source.path) throw FileSystemException('Move denied', from);
        Directory(from).renameSync(to);
      }),
      throwsA(isA<FileSystemException>()),
    );
    expect(original.readAsStringSync(), 'original');
    expect(source.existsSync(), isTrue);
    expect(root.listSync().map((entry) => p.basename(entry.path)),
        unorderedEquals(['source', 'target']));
  });
}

class _DragFixture {
  _DragFixture(this.tester, {String? collision}) {
    final folder = 'left/source/${fixture['folder']}';
    Directory(file('$folder/${fixture['empty']}').path)
        .createSync(recursive: true);
    Directory(file('right').path).createSync();
    write('left/source/${fixture['file']}', 'bytes');
    write('left/source/${fixture['other']}', 'old');
    write('$folder/${fixture['child']}', 'binary');
    write('left/dest/${fixture['landing']}', 'old');
    if (collision != null) {
      write(
          collision == fixture['folder']
              ? 'right/$collision/old'
              : 'right/$collision',
          'old');
    }
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        for (var attempt = 0;; attempt++) {
          try {
            await scratch.delete(recursive: true);
            return;
          } on PathAccessException {
            if (attempt == 20) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        }
      });
    });
  }

  final WidgetTester tester;
  final Directory scratch = Directory.systemTemp.createTempSync('alula-fs04-');
  late CommandService commands;

  File file(String relative) =>
      File(p.joinAll([scratch.path, ...relative.split('/')]));

  void write(String relative, String bytes) {
    file(relative)
      ..createSync(recursive: true)
      ..writeAsBytesSync((fixture[bytes] as List).cast<int>());
  }

  Finder row(String relative) {
    if (relative.isEmpty) {
      return find.byKey(const ValueKey('explorer-drop-background'));
    }
    if (!relative.contains('/')) {
      return find.byKey(ValueKey('workspace-root:${file(relative).path}'));
    }
    final root = file(relative.split('/').first).path;
    return find.byKey(ValueKey((root, file(relative).path)));
  }

  Map<String, Object> snapshot() => {
        for (final root in ['left', 'right'])
          for (final entry
              in Directory(file(root).path).listSync(recursive: true))
            p.split(p.relative(entry.path, from: scratch.path)).join('/'):
                entry is Directory
                    ? 'directory'
                    : base64Encode(File(entry.path).readAsBytesSync()),
      };

  Future<void> mount() async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: file('left').path,
      useDesktopStartupEditor: true,
      layoutStore: LayoutStore(path: file('layout.json').path),
      sessionStore: SessionStore(path: file('session.json').path),
      keybindingsStore: KeybindingsStore(path: file('keys.json').path),
      recentHistoryPath: file('recent.json').path,
      onCommandServiceReady: (service) => commands = service,
    )));
    await tester.pumpAndSettle();
    final adding = commands.execute('workbench.action.addRootFolder');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        file('right').path);
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await tester.pumpAndSettle();
    await adding;
    for (final (parent, child) in [
      ('left', 'left/source'),
      ('left/source', 'left/source/${fixture['file']}'),
      ('left/dest', 'left/dest/${fixture['landing']}'),
      (
        'left/source/${fixture['folder']}',
        'left/source/${fixture['folder']}/nested'
      ),
      (
        'left/source/${fixture['folder']}/nested',
        'left/source/${fixture['folder']}/${fixture['child']}'
      ),
    ]) {
      if (row(child).evaluate().isEmpty) {
        await tester.tap(row(parent));
        await tester.pumpAndSettle();
      }
    }
  }

  Future<void> drag(String source, String target,
      {bool copy = false, bool escape = false}) async {
    final start = tester.getCenter(row('left/source/$source'));
    final end = tester.getCenter(row(target));
    final gesture =
        await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump();
    await gesture.moveTo(end);
    await tester.pump();
    final key = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.altLeft
        : LogicalKeyboardKey.controlLeft;
    if (copy) await tester.sendKeyDownEvent(key);
    if (escape) await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await gesture.up();
    if (copy) await tester.sendKeyUpEvent(key);
    if (copy) {
      // The copy progress spinner stays active while its isolate works.
      await tester.pump();
    } else {
      await tester.pumpAndSettle();
    }
  }

  Future<void> until(bool Function() condition) async {
    for (var attempt = 0; attempt < 100; attempt++) {
      if (condition()) {
        await tester.pump();
        if (find.text('正在复制资源…').evaluate().isEmpty) return;
      }
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    fail('Explorer drop did not reach the expected disk state: ${snapshot()}');
  }
}
