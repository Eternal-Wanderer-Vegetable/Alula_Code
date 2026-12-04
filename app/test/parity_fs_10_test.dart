import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('root identity preserves order, nesting and platform case semantics',
      () {
    final first = p.absolute('left', 'same');
    final second = p.absolute('right', 'same');
    final nested = p.join(first, 'nested');
    final single = WorkspaceRoots.folder(first);
    expect(single.add('$first${p.separator}'), same(single));
    final workspace = single.add(second).add(nested);
    expect(workspace.paths, [first, second, nested]);
    expect(workspace.isUntitled, isTrue);
    expect(workspace.add(second), same(workspace));
    final caseVariant = workspace.add(first.toUpperCase());
    expect(caseVariant.paths.length, Platform.isWindows ? 3 : 4);
    expect(workspace.remove(first).paths, [second, nested]);
    final empty = workspace.remove(nested).remove(first).remove(second);
    expect(empty.isUntitled, isTrue);
    expect(empty.paths, isEmpty);
    expect(const WorkspaceRoots.empty().add(first).isUntitled, isTrue);
  });

  testWidgets('same-name and nested roots can be operated independently',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount(fixture.first.path);
    await fixture.add(fixture.second.path, cancel: true);
    await fixture.add('${fixture.first.path}${p.separator}');
    expect(fixture.rootRow(fixture.first.path), findsNothing);
    await fixture.add(fixture.second.path);
    await fixture.add(fixture.nested.path);
    await fixture.add(fixture.second.path);
    expect(fixture.rootRow(fixture.first.path), findsOneWidget);
    expect(fixture.rootRow(fixture.second.path), findsOneWidget);
    expect(fixture.rootRow(fixture.nested.path), findsOneWidget);

    final nestedAsChild =
        fixture.fileRow(fixture.first.path, fixture.nested.path);
    final nestedRoot = fixture.rootRow(fixture.nested.path);
    final nestedFile =
        fixture.fileRow(fixture.nested.path, fixture.nestedFile.path);
    await tester.tap(nestedAsChild);
    await tester.pumpAndSettle();
    final nestedFileUnderParent =
        fixture.fileRow(fixture.first.path, fixture.nestedFile.path);
    expect(nestedFileUnderParent, findsOneWidget);
    await tester.tap(nestedRoot);
    await tester.pumpAndSettle();
    expect(nestedFile, findsNothing);
    expect(nestedFileUnderParent, findsOneWidget);
    await tester.tap(nestedRoot);
    await tester.pumpAndSettle();
    await fixture.openAndPin(nestedFile, 'nested');
    await fixture.openAndPin(
      fixture.fileRow(fixture.second.path, fixture.secondFile.path),
      'second',
    );
    await fixture.commands.execute(focusActiveEditorGroupCommandId);
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('unsaved second 🐙');
    await tester.pumpAndSettle();

    expect(fixture.activeText, 'unsaved second 🐙');
    await tester.tap(fixture.rootRow(fixture.first.path),
        buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('从工作区移除文件夹'));
    await tester.pumpAndSettle();
    expect(fixture.rootRow(fixture.first.path), findsNothing);
    expect(nestedRoot, findsOneWidget);
    expect(fixture.rootRow(fixture.second.path), findsOneWidget);
    expect(fixture.activeText, 'unsaved second 🐙');
    expect(fixture.secondFile.readAsStringSync(), 'second');
    expect(find.text('nested-only.txt'), findsWidgets);
    await tester.pump(const Duration(milliseconds: 550));
    expect(fixture.session.tryLoad()?['workspaceFolders'],
        [fixture.second.path, fixture.nested.path]);

    await fixture.unmount();
    await fixture.mount();
    expect(fixture.rootRow(fixture.second.path), findsOneWidget);
    expect(nestedRoot, findsOneWidget);
    await fixture.removeFirstFromPicker();
    expect(fixture.rootRow(fixture.second.path), findsNothing);
    expect(nestedRoot, findsOneWidget);
    await fixture.removeFirstFromPicker();
    expect(nestedRoot, findsNothing);
    expect(find.text('无标题工作区'), findsOneWidget);
    expect(fixture.commands.isEnabled('workbench.action.removeRootFolder'),
        isFalse);
    await fixture.unmount();

    await fixture.mount(fixture.first.path);
    expect(find.text('无标题工作区'), findsOneWidget);
    expect(fixture.rootRow(fixture.first.path), findsNothing);
    await fixture.unmount();
  });

  testWidgets('invalid add and removing the only single folder keep the editor',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount(fixture.second.path);
    await fixture.openAndPin(
      find.byKey(ValueKey('explorer-node:${fixture.secondFile.path}')),
      'second',
    );
    await fixture.add(p.join(fixture.directory.path, 'missing'));
    expect(fixture.activeText, 'second');
    expect(find.text('无标题工作区'), findsNothing);
    await fixture.removeFirstFromPicker();
    expect(find.text('无标题工作区'), findsOneWidget);
    expect(fixture.activeText, 'second');
    await fixture.unmount();
  });
}

class _Fixture {
  _Fixture(this.tester) {
    directory = Directory.systemTemp.createTempSync('alula-fs-10-');
    first = Directory(p.join(directory.path, 'left', 'same'))
      ..createSync(recursive: true);
    second = Directory(p.join(directory.path, 'right', 'same'))
      ..createSync(recursive: true);
    nested = Directory(p.join(first.path, 'nested'))..createSync();
    secondFile = File(p.join(second.path, 'second-only.txt'))
      ..writeAsStringSync('second');
    nestedFile = File(p.join(nested.path, 'nested-only.txt'))
      ..writeAsStringSync('nested');
    session = SessionStore(path: p.join(directory.path, 'session.json'));
    addTearDown(() => directory.deleteSync(recursive: true));
  }

  final WidgetTester tester;
  late final Directory directory, first, second, nested;
  late final File secondFile, nestedFile;
  late final SessionStore session;
  late CommandService commands;

  Finder rootRow(String path) => find.byKey(ValueKey('workspace-root:$path'));
  Finder fileRow(String root, String path) =>
      find.byKey(ValueKey((root, path)));

  String get activeText => tester
      .widget<RustTextInputField>(find.byType(RustTextInputField))
      .inputWindow
      .document
      .resync()
      .content;

  Future<void> mount([String? autoFolder]) async {
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: autoFolder,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(directory.path, 'layout.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(directory.path, 'keys.json')),
        sessionStore: session,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> add(String path, {bool cancel = false}) async {
    final running = commands.execute('workbench.action.addRootFolder');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        path);
    await tester.tap(cancel
        ? find.widgetWithText(TextButton, '取消')
        : find.widgetWithText(FilledButton, '添加'));
    await tester.pumpAndSettle();
    await running;
  }

  Future<void> openAndPin(Finder row, String content) async {
    await tester.tap(row);
    await tester.pump();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(activeText, content);
  }

  Future<void> removeFirstFromPicker() async {
    final running = commands.execute('workbench.action.removeRootFolder');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await running;
  }

  Future<void> unmount() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
