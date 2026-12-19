import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

void main() {
  testWidgets('FS-01 Explorer follows the shared Code-OSS creation fixture',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount();
    final cases = (jsonDecode(
      File('../tools/vscode-parity/fixtures/fs-01/create.json')
          .readAsStringSync(),
    ) as List)
        .cast<Map<String, dynamic>>();
    for (final test in cases) {
      final input = test['input'] as String;
      final result = test['result'] as String;
      final folder = test['command'] == 'folder';
      final label = folder ? '新建文件夹' : '新建文件';
      switch (test['target']) {
        case 'default':
          await tester.tap(find.byMaterialTooltip(label));
        case 'keep':
          await fixture.openCreationMenu(fixture.keep.path, label);
        case 'selected':
          await fixture.openCreationMenu(fixture.selected.path, label);
      }
      await tester.pumpAndSettle();
      expect(fixture.field, findsOneWidget, reason: input);
      await tester.enterText(fixture.field, input);
      await tester.pumpAndSettle();
      if (result == 'invalid' || result == 'conflict') {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(fixture.field, findsOneWidget, reason: input);
        expect(
          find.text(
              result == 'conflict' ? '目标位置已存在同名文件或文件夹。' : '请输入有效的相对文件或文件夹路径。'),
          findsOneWidget,
        );
      }
      await tester.sendKeyEvent(
        result == 'file' || result == 'folder'
            ? LogicalKeyboardKey.enter
            : LogicalKeyboardKey.escape,
      );
      await tester.pumpAndSettle();
      expect(fixture.field, findsNothing);

      if (result == 'file' || result == 'folder') {
        final path =
            p.normalize(p.join(fixture.directory.path, test['path'] as String));
        final root = test['target'] == 'default' ? fixture.left : fixture.right;
        expect(fixture.row(root.path, path), findsOneWidget, reason: input);
        expect(
          FileSystemEntity.typeSync(path),
          result == 'file'
              ? FileSystemEntityType.file
              : FileSystemEntityType.directory,
        );
        if (result == 'file') {
          expect(File(path).lengthSync(), 0);
          expect(find.byType(RustTextInputField), findsOneWidget);
          expect(fixture.activeText, isEmpty);
        }
      }
      if (result != 'file') fixture.expectExplorerFocus();
    }
    expect(fixture.keep.readAsStringSync(), 'original 🐙');
    expect(fixture.left.listSync().map((entry) => p.basename(entry.path)),
        ['first.txt']);
    expect(fixture.selected.listSync().map((entry) => p.basename(entry.path)),
        unorderedEquals(['branch', 'folder', 'slash', 'keep.txt', 'locked']));
    expect(
        File(p.join(fixture.right.path, 'escape.txt')).existsSync(), isFalse);

    if (Platform.isWindows) {
      await fixture.openCreationMenu(fixture.selected.path, '新建文件夹');
      await tester.enterText(fixture.field, 'BRANCH/case-insensitive');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        fixture.row(fixture.right.path,
            p.join(fixture.selected.path, 'branch', 'case-insensitive')),
        findsOneWidget,
      );
      fixture.expectExplorerFocus();
    }

    // Creating a directory selects it for the next header action.
    await fixture.openCreationMenu(fixture.selected.path, '新建文件夹');
    await tester.enterText(fixture.field, 'focus-target');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    fixture.expectExplorerFocus();
    await tester.tap(find.byMaterialTooltip('新建文件'));
    await tester.pumpAndSettle();
    await tester.enterText(fixture.field, 'after.txt');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
        File(p.join(fixture.selected.path, 'focus-target', 'after.txt'))
            .existsSync(),
        isTrue);

    await fixture.unmount();
  });

  testWidgets('FS-01 permission failure keeps the tree and existing bytes',
      (tester) async {
    final fixture = _Fixture(tester);
    final locked = Directory(p.join(fixture.selected.path, 'locked'));
    final original = File(p.join(locked.path, 'original.txt'))
      ..writeAsStringSync('unchanged');
    await fixture.mount();
    final restorePermissions = _denyCreate(locked.path);
    try {
      await fixture.openCreationMenu(locked.path, '新建文件');
      await tester.enterText(fixture.field, 'denied.txt');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.textContaining('PermissionDenied'), findsWidgets);
      expect(original.readAsStringSync(), 'unchanged');
      expect(locked.listSync().map((entry) => entry.path), [original.path]);
      fixture.expectExplorerFocus();
      final command = fixture.commands.execute('explorer.newFolder');
      await tester.pumpAndSettle();
      expect(fixture.field, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await command;
      fixture.expectExplorerFocus();
    } finally {
      restorePermissions();
    }
    await fixture.unmount();
  },
      skip: !Platform.isWindows &&
          Process.runSync('id', ['-u']).stdout.toString().trim() == '0');

  test('FS-01 bridge refuses existing entries and a vanished parent', () {
    final core = AlulaCore.load();
    final directory = Directory.systemTemp.createTempSync('alula-fs01-bridge-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final root = directory.path;
    final existingDirectory = Directory(p.join(root, 'existing'))..createSync();
    final existing = File(p.join(existingDirectory.path, 'keep.txt'))
      ..writeAsStringSync('original 🐙');
    final conflict = throwsA(isA<AlulaException>()
        .having((error) => error.code, 'code', 'AlreadyExists'));
    expect(() => core.workspace.createEntry(root, 'existing', directory: true),
        conflict);
    expect(
      () => core.workspace
          .createEntry(root, 'existing/keep.txt', directory: false),
      conflict,
    );
    expect(existing.readAsStringSync(), 'original 🐙');
    final missing = p.join(root, 'vanished');
    expect(
      () => core.workspace
          .createEntry(missing, 'nested/file.txt', directory: false),
      throwsA(isA<AlulaException>()
          .having((error) => error.code, 'code', 'NotFound')),
    );
    expect(Directory(missing).existsSync(), isFalse);
  });
}

VoidCallback _denyCreate(String path) {
  String run(String executable, List<String> arguments) {
    final result = Process.runSync(executable, arguments);
    if (result.exitCode != 0) {
      throw ProcessException(
          executable, arguments, result.stderr.toString(), result.exitCode);
    }
    return result.stdout as String;
  }

  if (Platform.isWindows) {
    final account = run('whoami', ['/user', '/fo', 'csv', '/nh']);
    final sid = RegExp(r'S-1-[\d-]+').firstMatch(account)!.group(0);
    run('icacls', [path, '/deny', '*$sid:(WD,AD)']);
    return () => run('icacls', [path, '/remove:d', '*$sid']);
  }
  run('chmod', ['0555', path]);
  return () => run('chmod', ['0755', path]);
}

class _Fixture {
  _Fixture(this.tester) {
    addTearDown(() => directory.deleteSync(recursive: true));
    tester.view.physicalSize = const Size(1200, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    left.createSync();
    selected.createSync(recursive: true);
    Directory(p.join(selected.path, 'locked')).createSync();
    keep.writeAsStringSync('original 🐙');
  }

  final WidgetTester tester;
  final Directory directory =
      Directory.systemTemp.createTempSync('alula-fs01-');
  late final left = Directory(p.join(directory.path, 'left'));
  late final right = Directory(p.join(directory.path, 'right'));
  late final selected = Directory(p.join(right.path, 'selected'));
  late final keep = File(p.join(selected.path, 'keep.txt'));
  late CommandService commands;

  Finder row(String root, String path) => find.byKey(ValueKey((root, path)));
  Finder get field => find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      );
  String get activeText => tester
      .widget<RustTextInputField>(find.byType(RustTextInputField))
      .inputWindow
      .document
      .resync()
      .content;

  void expectExplorerFocus() {
    final focus =
        tester.widget<Focus>(find.byKey(const ValueKey('explorer-tree-focus')));
    expect(focus.focusNode!.hasPrimaryFocus, isTrue);
  }

  Future<void> mount() async {
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: left.path,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(directory.path, 'layout.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(directory.path, 'keys.json')),
        sessionStore:
            SessionStore(path: p.join(directory.path, 'session.json')),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
    final adding = commands.execute('workbench.action.addRootFolder');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextField)),
      right.path,
    );
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await tester.pumpAndSettle();
    await adding;
    final rightRow = find.byKey(ValueKey('workspace-root:${right.path}'));
    if (row(right.path, selected.path).evaluate().isEmpty) {
      await tester.tap(rightRow);
      await tester.pumpAndSettle();
    }
    if (row(right.path, keep.path).evaluate().isEmpty) {
      await tester.tap(row(right.path, selected.path));
      await tester.pumpAndSettle();
    }
    // Start with no Explorer child selection while keeping both roots visible.
    await tester.tap(find.byKey(ValueKey('workspace-root:${left.path}')));
    await tester.pumpAndSettle();
  }

  Future<void> openCreationMenu(String path, String label) async {
    await tester.tap(row(right.path, path), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, label));
    await tester.pumpAndSettle();
  }

  Future<void> unmount() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
