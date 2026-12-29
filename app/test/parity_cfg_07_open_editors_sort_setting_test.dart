import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _setting = 'explorer.openEditors.sortOrder';
const _legacyField = 'openEditorsSortOrder';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets('CFG-07 sorts Open Editors through JSON and the Settings editor',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-editor-sort-');
    final profile = Directory(p.join(temp.path, 'profile'))..createSync();
    final project = Directory(p.join(temp.path, 'project'))..createSync();
    final settings = File(p.join(profile.path, 'settings.json'));
    final workspaceSettings =
        File(p.join(project.path, '.vscode', 'settings.json'));
    final layout = LayoutStore(path: p.join(profile.path, 'layout.json'));
    final journal = SessionStore(path: p.join(profile.path, 'session.json'));
    final keys =
        KeybindingsStore(path: p.join(profile.path, 'keybindings.json'));
    final split = defaultLayout()
      ..splitLeaf('editor', 'editor-2', Axis.horizontal);
    layout.save(split);
    const draft = 'unsaved 🧪\nsecond line';

    Map<String, Object?> savedFile(int id, String directory, String name) {
      final file = File(p.join(project.path, directory, name))
        ..createSync(recursive: true)
        ..writeAsStringSync('fixture $id\n');
      return {'id': id, 'path': file.path};
    }

    journal.save({
      'v': 1,
      'openEditorsVisible': true,
      'focused': 'editor',
      'workbench.editor.useModal': 'off',
      'workbench.startupEditor': 'none',
      'editorTabMode': 'multiple',
      _legacyField: 'fullPath',
      'groups': [
        {
          'region': 'editor',
          'active': 12,
          'docs': [
            savedFile(10, 'z', 'same.txt'),
            savedFile(11, 'a', 'same.txt'),
            {
              'id': 12,
              'text': draft,
              'selection': [5, 5]
            },
            savedFile(13, 'b', 'alpha.txt'),
          ],
        },
        {
          'region': 'editor-2',
          'active': 20,
          'docs': [
            savedFile(20, 'z', 'zeta.txt'),
            savedFile(21, 'a', 'beta.txt'),
          ],
        },
      ],
    });

    tester.view.physicalSize = const Size(2200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(temp));
    });

    late CommandService commands;
    Finder row(String region, int id) =>
        find.byKey(ValueKey('open-editors-doc-$region-$id'));
    Finder tab(String region, int id) => find.descendant(
          of: find.byKey(ValueKey('editor-tab-strip-$region')),
          matching: find.byKey(ValueKey('tab-$id')),
        );
    final activeRow = row('editor', 12);
    final activeEditor = find.byWidgetPredicate(
      (widget) =>
          widget is RustTextInputField && widget.inputWindow.document.id == 12,
    );
    final control = find.byKey(const ValueKey('settings-control-$_setting'));

    bool selected(Finder row) =>
        (tester.widget<InkWell>(row).child! as Container).color !=
        Colors.transparent;

    List<int> ordered(List<int> ids, Finder Function(int) finder, Axis axis) {
      final positions = {
        for (final id in ids) id: tester.getTopLeft(finder(id)),
      };
      return [...ids]..sort((first, second) {
          final a = positions[first]!;
          final b = positions[second]!;
          return axis == Axis.vertical
              ? a.dy.compareTo(b.dy)
              : a.dx.compareTo(b.dx);
        });
    }

    List<int> rows(String region, List<int> ids) =>
        ordered(ids, (id) => row(region, id), Axis.vertical);
    const firstTabs = [10, 11, 12, 13];
    const secondTabs = [20, 21];

    void expectTabs() {
      expect(ordered(firstTabs, (id) => tab('editor', id), Axis.horizontal),
          firstTabs);
      expect(ordered(secondTabs, (id) => tab('editor-2', id), Axis.horizontal),
          secondTabs);
    }

    void expectDraft() {
      final editor = tester.state<RustTextInputFieldState>(activeEditor);
      expect(editor.editingValue.text, draft);
      expect(editor.editingValue.selection,
          const TextSelection.collapsed(offset: 5));
    }

    Future<void> settleUntil(bool Function() ready) async {
      for (var attempt = 0; attempt < 80; attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 70));
        if (ready()) {
          await tester.pumpAndSettle();
          return;
        }
      }
      fail('Open Editors did not reach the expected order');
    }

    Future<void> mount() async {
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: project.path,
          layoutStore: layout,
          sessionStore: journal,
          keybindingsStore: keys,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await settleUntil(() => activeEditor.evaluate().isNotEmpty);
    }

    Future<void> execute(String id) async {
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    await mount();
    expect(rows('editor', firstTabs), [12, 11, 13, 10]);
    expect(rows('editor-2', secondTabs), [21, 20]);
    expectTabs();
    expectDraft();
    expect(settings.existsSync(), isFalse);

    await tester.tap(activeRow);
    await tester.pumpAndSettle();
    final focus = Focus.of(tester.element(activeRow));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.tap(row('editor', 10));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    final secondFocus = Focus.of(tester.element(row('editor', 10)));
    expect(selected(activeRow), isTrue);
    expect(selected(row('editor', 10)), isTrue);
    expect(secondFocus.hasPrimaryFocus, isTrue);

    await tester.runAsync(
        () => settings.writeAsString(jsonEncode({_setting: 'alphabetical'})));
    await settleUntil(() => rows('editor', [10, 11, 13]).first == 13);
    expect(rows('editor', [10, 11, 13]), [13, 10, 11]);
    expect(rows('editor-2', secondTabs), [21, 20]);
    expect(selected(activeRow), isTrue);
    expect(selected(row('editor', 10)), isTrue);
    expect(Focus.of(tester.element(activeRow)), same(focus));
    expect(Focus.of(tester.element(row('editor', 10))), same(secondFocus));
    expect(secondFocus.hasPrimaryFocus, isTrue);
    expectTabs();
    expectDraft();

    await execute('workbench.action.openSettings2');
    await tester.enterText(
        find.byKey(const ValueKey('settings-search')), '@id:$_setting');
    await tester.pumpAndSettle();
    await tester.tap(control);
    await tester.pumpAndSettle();
    await tester.tap(find.text('fullPath').last);
    await settleUntil(() => rows('editor', firstTabs).first == 12);
    expect(rows('editor', firstTabs), [12, 11, 13, 10]);
    expect((decodeJsonc(settings.readAsStringSync()) as Map)[_setting],
        'fullPath');
    expectTabs();

    await tester.tap(find.byKey(const ValueKey('settings-menu-$_setting')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-action-reset')));
    await settleUntil(() => rows('editor', firstTabs).first == 10);
    expect(rows('editor', firstTabs), firstTabs);
    expect(rows('editor-2', secondTabs), secondTabs);
    expect(decodeJsonc(settings.readAsStringSync()), isNot(contains(_setting)));
    await execute('workbench.action.closeActiveEditor');
    expectTabs();
    expectDraft();
    expect(tester.widget<RustTextInputField>(activeEditor).focusNode!.hasFocus,
        isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(journal.tryLoad(), isNot(contains(_legacyField)));
    await mount();
    expect(rows('editor', firstTabs), firstTabs);
    expect(rows('editor-2', secondTabs), secondTabs);
    expectTabs();
    expectDraft();

    workspaceSettings.parent.createSync(recursive: true);
    await tester.runAsync(() =>
        workspaceSettings.writeAsString(jsonEncode({_setting: 'fullPath'})));
    await settleUntil(() => rows('editor', firstTabs).first == 12);
    expect(rows('editor', firstTabs), [12, 11, 13, 10]);
    expectTabs();
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
