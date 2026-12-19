import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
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
import 'helpers/save_chord.dart';

void main() {
  setUpAll(mockNativeDragDrop);
  final fixture = jsonDecode(
    File('../tools/vscode-parity/fixtures/fs-03/copy.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final file = fixture['file'] as String;
  final copy = fixture['firstCopy'] as String;
  final secondCopy = fixture['secondCopy'] as String;
  final directory = fixture['folder'] as String;
  final folderCopy = fixture['folderCopy'] as String;
  final destination = fixture['destination'] as String;
  final child = p.joinAll((fixture['child'] as String).split('/'));
  final empty = fixture['empty'] as String;
  final bytes = (fixture['bytes'] as List).cast<int>();
  final binary = (fixture['binary'] as List).cast<int>();
  final dirty = fixture['dirty'] as String;

  late Directory sandbox;
  late Directory root;
  late CommandService commands;
  File resource(String name) => File(p.join(root.path, name));
  Finder row(String name) => find.byKey(
        ValueKey('explorer-node:${resource(name).path}'),
      );

  Future<void> start(WidgetTester tester) async {
    sandbox = Directory.systemTemp.createTempSync('alula-fs03-test-');
    root = Directory(p.join(sandbox.path, 'workspace'))..createSync();
    Directory(resource(p.join(directory, empty)).path)
        .createSync(recursive: true);
    Directory(resource(destination).path).createSync();
    resource(file).writeAsBytesSync(bytes);
    final nested = resource(p.join(directory, child));
    nested.parent.createSync(recursive: true);
    nested.writeAsBytesSync(binary);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        for (var attempt = 0;; attempt++) {
          try {
            await sandbox.delete(recursive: true);
            return;
          } on PathAccessException {
            if (attempt == 20) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        }
      });
    });
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(sandbox.path, 'layout.json')),
        sessionStore: SessionStore(path: p.join(sandbox.path, 'session.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(sandbox.path, 'keys.json')),
        recentHistoryPath: p.join(sandbox.path, 'recent.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> secondary(WidgetTester tester, String name) async {
    await tester.tap(row(name), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
  }

  Future<void> until(WidgetTester tester, bool Function() condition) async {
    for (var tries = 0; tries < 150; tries++) {
      if (condition()) return;
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 20),
          ));
      await tester.pump(const Duration(milliseconds: 20));
    }
    fail('The Explorer operation did not complete');
  }

  Future<void> action(WidgetTester tester, String name, String label) async {
    await secondary(tester, name);
    await tester.tap(find.text(label));
    await tester.pump();
  }

  testWidgets('FS-03 Duplicate keeps source identity and disk bytes',
      (tester) async {
    await start(tester);
    await tester.tap(row(file));
    await tester.pumpAndSettle();
    final input = find.byType(RustTextInputField);
    final source =
        tester.widget<RustTextInputField>(input).inputWindow.document;
    await tester.enterText(input, dirty);
    await tester.pumpAndSettle();
    final version = source.version;
    await action(tester, file, '创建副本');
    await until(tester, () => row(copy).evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    final target =
        tester.widget<RustTextInputField>(input).inputWindow.document;
    expect(target.id, isNot(source.id));
    expect(target.resync().content, dirty);
    expect(source.version, version);
    expect(source.resync().content, dirty);
    expect(resource(file).readAsBytesSync(), bytes);
    expect(resource(copy).readAsBytesSync(), bytes);

    await action(tester, file, '创建副本');
    await until(tester, () => row(secondCopy).evaluate().isNotEmpty);
    expect(resource(secondCopy).readAsBytesSync(), bytes);
    expect(resource(copy).readAsBytesSync(), bytes);
  });

  testWidgets('FS-03 keyboard Copy/Paste deduplicates selected descendants',
      (tester) async {
    await start(tester);
    await tester.tap(row(directory));
    await tester.pumpAndSettle();
    final nested = p.join(directory, p.dirname(child));
    await tester.tap(row(nested));
    await tester.pumpAndSettle();
    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.tap(row(file));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(modifier);
    await tester.tap(row(directory));
    await tester.tap(row(p.join(directory, child)));
    final treeFocus = tester
        .widget<Focus>(find.byKey(const ValueKey('explorer-tree-focus')))
        .focusNode!;
    treeFocus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
    await tester.tap(row(destination));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(modifier);
    final folder = p.join(destination, directory);
    await until(tester, () => row(folder).evaluate().isNotEmpty);
    expect(resource(p.join(destination, file)).readAsBytesSync(), bytes);
    expect(resource(p.join(folder, child)).readAsBytesSync(), binary);
    expect(
        Directory(resource(p.join(folder, empty)).path).existsSync(), isTrue);
    expect(
        resource(p.join(destination, p.basename(child))).existsSync(), isFalse);
    expect(resource(p.join(directory, child)).readAsBytesSync(), binary);
    expect(treeFocus.hasFocus, isTrue);
  },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS,
      }));

  testWidgets('FS-03 missing source and descendant destination fail safely',
      (tester) async {
    await start(tester);
    await tester.tap(row(directory));
    await tester.pumpAndSettle();
    await action(tester, directory, '复制资源');
    await action(tester, p.join(directory, empty), '粘贴资源');
    await until(
        tester, () => find.textContaining('复制失败').evaluate().isNotEmpty);
    expect(
        Directory(resource(p.join(directory, empty, directory)).path)
            .existsSync(),
        isFalse);
    expect(resource(p.join(directory, child)).readAsBytesSync(), binary);

    await action(tester, file, '复制资源');
    resource(file).renameSync(resource('moved.txt').path);
    await action(tester, destination, '粘贴资源');
    await until(
        tester,
        () => find
            .textContaining('Source could not be read')
            .evaluate()
            .isNotEmpty);
    expect(resource(p.join(destination, file)).existsSync(), isFalse);
    expect(resource('moved.txt').readAsBytesSync(), bytes);
  });

  testWidgets('FS-03 cancel before the batch leaves disk and clipboard intact',
      (tester) async {
    await start(tester);
    await action(tester, directory, '复制资源');
    final paste = commands.execute('filesExplorer.paste');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, '取消').first);
    await until(
        tester, () => find.textContaining('已取消复制').evaluate().isNotEmpty);
    expect(await paste, CommandExecutionStatus.executed);
    expect(Directory(resource(folderCopy).path).existsSync(), isFalse);
    expect(resource(p.join(directory, child)).readAsBytesSync(), binary);
    final retry = commands.execute('filesExplorer.paste');
    await until(tester, () => row(folderCopy).evaluate().isNotEmpty);
    expect(await retry, CommandExecutionStatus.executed);
    expect(resource(p.join(folderCopy, child)).readAsBytesSync(), binary);
  });

  testWidgets('FS-03 cut moves a dirty file and Explorer Undo moves it back',
      (tester) async {
    await start(tester);
    await tester.tap(row(file));
    await tester.pumpAndSettle();
    final input = find.byType(RustTextInputField);
    final source =
        tester.widget<RustTextInputField>(input).inputWindow.document;
    await tester.enterText(input, dirty);
    await tester.pumpAndSettle();
    final version = source.version;
    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    final focus = tester
        .widget<Focus>(find.byKey(const ValueKey('explorer-tree-focus')))
        .focusNode!;

    Future<void> shortcut(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
    }

    final mark = find.descendant(of: row(file), matching: find.byType(Opacity));

    focus.requestFocus();
    await tester.pump();
    await shortcut(LogicalKeyboardKey.keyX);
    expect(tester.widget<Opacity>(mark).opacity, 0.5);
    expect(resource(file).readAsBytesSync(), bytes);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(mark, findsNothing);

    await shortcut(LogicalKeyboardKey.keyX);
    await tester.tap(row(destination));
    await tester.pumpAndSettle();
    focus.requestFocus();
    await tester.pump();
    await shortcut(LogicalKeyboardKey.keyV);
    final moved = p.join(destination, file);
    expect(row(moved), findsOneWidget);
    expect(row(file), findsNothing);
    expect(resource(file).existsSync(), isFalse);
    expect(resource(moved).readAsBytesSync(), bytes);
    expect(tester.widget<RustTextInputField>(input).inputWindow.document.id,
        source.id);
    expect(source.version, version);
    expect(source.resync().content, dirty);
    expect(focus.hasFocus, isTrue);

    resource(file).writeAsBytesSync(binary);
    await shortcut(LogicalKeyboardKey.keyZ);
    expect(find.textContaining('撤销移动失败'), findsWidgets);
    expect(resource(file).readAsBytesSync(), binary);
    expect(resource(moved).readAsBytesSync(), bytes);
    expect(source.resync().content, dirty);
    resource(file).deleteSync();

    await shortcut(LogicalKeyboardKey.keyZ);
    expect(row(file), findsOneWidget);
    expect(resource(file).readAsBytesSync(), bytes);
    expect(resource(moved).existsSync(), isFalse);
    expect(source.resync().content, dirty);
    expect(
        await commands.execute('editor.undo'), CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    expect(source.resync().content, '🌟\n');
  },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS,
      }));

  testWidgets('FS-03 cut keeps both files and the dirty editor on conflict',
      (tester) async {
    await start(tester);
    await tester.tap(row(file));
    await tester.pumpAndSettle();
    final input = find.byType(RustTextInputField);
    final source =
        tester.widget<RustTextInputField>(input).inputWindow.document;
    await tester.enterText(input, dirty);
    await tester.pumpAndSettle();
    final target = resource(p.join(destination, file))
      ..writeAsBytesSync(binary);
    await action(tester, file, '剪切资源');
    await action(tester, destination, '粘贴资源');
    await tester.pumpAndSettle();
    expect(find.textContaining('同名文件或文件夹'), findsWidgets);
    expect(row(file), findsOneWidget);
    final mark = find.descendant(of: row(file), matching: find.byType(Opacity));
    expect(mark, findsNothing);
    expect(resource(file).readAsBytesSync(), bytes);
    expect(target.readAsBytesSync(), binary);
    expect(source.resync().content, dirty);
    await sendDefaultSaveChord(tester);
    await tester.pumpAndSettle();
    expect(resource(file).readAsBytesSync(), isNot(bytes));
    expect(target.readAsBytesSync(), binary);
  });

  testWidgets('FS-03 moving a folder rebinds its open descendants',
      (tester) async {
    await start(tester);
    final nested = resource(p.join(directory, p.dirname(child), file))
      ..writeAsBytesSync(bytes);
    await tester.tap(row(directory));
    await tester.pumpAndSettle();
    await tester.tap(row(p.join(directory, p.dirname(child))));
    await tester.pumpAndSettle();
    await tester.tap(row(p.relative(nested.path, from: root.path)));
    await tester.pumpAndSettle();
    final input = find.byType(RustTextInputField);
    final id = tester.widget<RustTextInputField>(input).inputWindow.document.id;
    await tester.enterText(input, dirty);
    await tester.pumpAndSettle();
    await action(tester, directory, '剪切资源');
    await action(tester, destination, '粘贴资源');
    await tester.pumpAndSettle();
    expect(row(directory), findsNothing);
    expect(row(p.join(destination, directory)), findsOneWidget);
    expect(nested.existsSync(), isFalse);
    final movedFolder = p.join(destination, directory);
    expect(resource(p.join(movedFolder, child)).readAsBytesSync(), binary);
    expect(Directory(resource(p.join(movedFolder, empty)).path).existsSync(),
        isTrue);
    expect(
        tester.widget<RustTextInputField>(input).inputWindow.document.id, id);
    final moved =
        resource(p.join(destination, p.relative(nested.path, from: root.path)));
    expect(moved.readAsBytesSync(), bytes);
    await sendDefaultSaveChord(tester);
    await tester.pumpAndSettle();
    expect(moved.readAsBytesSync(), isNot(bytes));
    expect(nested.existsSync(), isFalse);
  });

  testWidgets('FS-03 permission denial retains the source editor and selection',
      (tester) async {
    await start(tester);
    await tester.tap(row(file));
    await tester.pumpAndSettle();
    final input = find.byType(RustTextInputField);
    final source =
        tester.widget<RustTextInputField>(input).inputWindow.document;
    await tester.enterText(input, dirty);
    await tester.pumpAndSettle();
    await action(tester, file, '剪切资源');

    void chmod(String mode) {
      expect(
          Process.runSync('chmod', [mode, resource(destination).path]).exitCode,
          0);
    }

    chmod('555');
    try {
      await action(tester, destination, '粘贴资源');
      await tester.pumpAndSettle();
      expect(find.textContaining('PermissionDenied'), findsWidgets);
      expect(resource(p.join(destination, file)).existsSync(), isFalse);
      expect(resource(file).readAsBytesSync(), bytes);
      expect(source.resync().content, dirty);
      expect(row(file), findsOneWidget);
    } finally {
      chmod('755');
    }
    await sendDefaultSaveChord(tester);
    await tester.pumpAndSettle();
    expect(resource(file).readAsBytesSync(), isNot(bytes));
  },
      skip: !Platform.isLinux ||
          Process.runSync('id', ['-u']).stdout.toString().trim() == '0');
}
