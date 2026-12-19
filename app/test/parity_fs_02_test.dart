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

void main() {
  setUpAll(mockNativeDragDrop);
  final fixture = (jsonDecode(
    File('../tools/vscode-parity/fixtures/fs-02/delete.json')
        .readAsStringSync(),
  ) as Map)
      .cast<String, String>();
  final file = fixture['file']!;
  final directory = fixture['folder']!;
  final child = p.join(directory, fixture['child']!);
  final other = fixture['other']!;
  final missing = fixture['missing']!;
  final bytes = utf8.encode(fixture['bytes']!);
  final confirm = find.byKey(const ValueKey('explorer-delete-confirm'));

  late Directory sandbox;
  late Directory root;
  late CommandService commands;
  File resource(String name) => File(p.join(root.path, name));
  Finder row(String name) => find.byKey(
        ValueKey('explorer-node:${resource(name).path}'),
      );

  Future<void> start(WidgetTester tester) async {
    sandbox = Directory.systemTemp.createTempSync('alula-fs02-test-');
    root = Directory(p.join(sandbox.path, 'workspace'))..createSync();
    Directory(resource(directory).path).createSync();
    for (final name in [file, child, other, missing]) {
      resource(name).writeAsBytesSync(bytes);
    }
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      sandbox.deleteSync(recursive: true);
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

  testWidgets('FS-02 dirty descendant cancels before either delete route',
      (tester) async {
    await start(tester);
    await tester.tap(row(directory));
    await tester.pumpAndSettle();
    await tester.tap(row(child));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('rust-bounded-text-input')),
      fixture['dirty']!,
    );
    await tester.pumpAndSettle();
    for (final label in ['移到回收站…', '永久删除…']) {
      await secondary(tester, directory);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.textContaining('未保存的修改'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
      expect(resource(child).readAsBytesSync(), bytes);
      expect(
        tester
            .widget<RustTextInputField>(find.byType(RustTextInputField))
            .inputWindow
            .document
            .resync()
            .content,
        fixture['dirty'],
      );
    }
    await secondary(tester, directory);
    await tester.tap(find.text('永久删除…'));
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    await until(tester, () => row(directory).evaluate().isEmpty);
    expect(resource(child).existsSync(), isFalse);
    expect(find.byType(RustTextInputField), findsNothing);
    expect(resource(other).readAsBytesSync(), bytes);
  });

  testWidgets(
      'FS-02 permanent-delete shortcut removes a mixed selection and restores bytes',
      (tester) async {
    await start(tester);
    await tester.tap(row(file));
    await tester.pumpAndSettle();
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final modifier =
        mac ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(modifier);
    await tester.tap(row(directory));
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
    if (mac) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    } else {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
    await tester.pumpAndSettle();
    expect(find.text('永久删除所选资源？'), findsOneWidget);
    expect(find.textContaining('无法通过工作台还原'), findsOneWidget);
    expect(resource(file).readAsBytesSync(), bytes);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    await until(tester, () => row(file).evaluate().isEmpty);
    expect(Directory(resource(directory).path).existsSync(), isFalse);
    expect(resource(other).readAsBytesSync(), bytes);

    final restored = commands.execute('alula.explorer.undoDelete');
    await until(tester, () => row(file).evaluate().isNotEmpty);
    expect(await restored, CommandExecutionStatus.executed);
    expect(resource(file).readAsBytesSync(), bytes);
    expect(resource(child).existsSync(), isFalse);
  },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS
      }));

  testWidgets(
      'FS-02 Delete reports a recycle failure without permanent fallback',
      (tester) async {
    await start(tester);
    await tester.tap(row(missing));
    await tester.pumpAndSettle();
    final treeFocus = tester
        .widget<Focus>(find.byKey(const ValueKey('explorer-tree-focus')))
        .focusNode!;
    treeFocus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text('移到回收站所选资源？'), findsOneWidget);
    resource(missing).renameSync(resource('still-on-disk.txt').path);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    await until(
        tester, () => find.textContaining('移到回收站失败').evaluate().isNotEmpty);
    expect(find.text('永久删除所选资源？'), findsNothing);
    expect(resource('still-on-disk.txt').readAsBytesSync(), bytes);
    expect(resource(other).readAsBytesSync(), bytes);
    expect(treeFocus.hasFocus, isTrue);
  });
}
