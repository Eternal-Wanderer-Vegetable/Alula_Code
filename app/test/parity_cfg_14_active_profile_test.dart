import 'dart:async';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  late Directory root;
  late UserDataProfile defaults;
  late UserDataProfileStore profiles;
  late UserDataProfile named;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('alula-active-profile');
    defaults = UserDataProfile.defaultProfile(p.join(root.path, '.alula'));
    profiles = UserDataProfileStore(defaults);
    named = await profiles.save(name: '工作档案', icon: 'book');
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<WindowUserDataProfiles> readWindow([String? journal]) =>
      WindowUserDataProfiles.load(profiles, journal ?? defaults.sessionPath);

  test('parity-cfg-14: active identity is scoped to a recovery journal',
      () async {
    final original = await readWindow();
    final selection = File('${defaults.sessionPath}.profile');
    expect(selection.existsSync(), isFalse);
    final other = p.join(root.path, 'other.json');
    expect((await readWindow(other)).current.id, UserDataProfile.defaultId);
    await expectLater(
      original.activate(named.id, () async => throw StateError('spawn failed')),
      throwsStateError,
    );
    expect(selection.existsSync(), isFalse);

    final obstruction = Directory('${selection.path}.tmp')..createSync();
    await expectLater(
      original.activate(
          named.id, () async => fail('The journal did not commit')),
      throwsA(isA<FileSystemException>()),
    );
    expect(selection.existsSync(), isFalse);
    obstruction.deleteSync();
    await original.activate(named.id, () async {
      expect((await readWindow()).current.id, named.id);
    });
    expect((await readWindow(other)).current.isDefault, isTrue);
    final activated = await readWindow();
    await expectLater(
      activated.activate(
          defaults.id, () async => throw StateError('spawn failed')),
      throwsStateError,
    );
    expect((await readWindow()).current.id, named.id);
    final renamed =
        await profiles.save(id: named.id, name: '改名', icon: 'star-empty');
    expect((await readWindow()).current.name, renamed.name);
    await profiles.remove(named.id);
    expect((await readWindow()).current.isDefault, isTrue);
    expect(selection.readAsStringSync(), named.id);
  });

  testWidgets('parity-cfg-14: switch, cancel, and restore editor state',
      (tester) async {
    mockNativeDragDrop();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const settings = '{"workbench.editor.useModal":"some"}\n';
    const namedSettings = '{"workbench.editor.useModal":"off"}\n';
    const draftSettings = '// 待保存 🔧\n$settings';
    const ordinaryDraft = '未保存 🔧\r\n第二行\r\n';
    const originalOnDisk = '初始正文\r\n';
    const docRange = TextSelection(baseOffset: 4, extentOffset: 6);
    const settingsRange = TextSelection(baseOffset: 7, extentOffset: 9);
    final file = File(p.join(root.path, 'draft.txt'))
      ..writeAsStringSync(originalOnDisk);
    File(defaults.settingsPath).writeAsStringSync(settings);
    Directory(named.location).createSync(recursive: true);
    File(named.settingsPath).writeAsStringSync(namedSettings);
    File(named.keybindingsPath).writeAsStringSync('[{"key":"ctrl+f9",'
        '"command":"workbench.profiles.actions.manageProfiles"}]');

    final sessionPath = defaults.sessionPath;
    final session = SessionStore(path: sessionPath);
    expect(
        session.save({
          'v': 1,
          'focused': 'editor',
          'groups': [
            {
              'region': 'editor',
              'active': 5,
              'docs': [
                {
                  'id': 5,
                  'path': file.path,
                  'text': ordinaryDraft,
                  'selection': [docRange.baseOffset, docRange.extentOffset],
                },
              ],
            },
          ],
        }),
        isTrue);
    final selection = File('$sessionPath.profile');
    final modal = find.byKey(const ValueKey('modal-editor-dialog'));
    final defaultRow = find.byKey(ValueKey(defaults.id));
    final namedRow = find.byKey(ValueKey(named.id));
    final switchButton = find.text('在此窗口使用');
    final reloadButton = find.widgetWithText(FilledButton, '重新加载');
    final close = find.byKey(const ValueKey('modal-editor-close'));
    final input = find.descendant(
      of: find.byType(RustTextInputField),
      matching: find.byType(EditableText),
    );
    final quickInput = find.byKey(const ValueKey('quick-input'));
    String textInEditor() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField))
        .inputWindow
        .document
        .resync()
        .content;

    var restarts = 0;
    late CommandService commands;
    Future<void> settleDisk(bool Function() ready) async {
      for (var i = 0; i < 50; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
        if (ready()) return;
      }
      fail('The workbench did not settle after disk I/O.');
    }

    Future<void> mount(String expectedId) async {
      final window = (await tester.runAsync(readWindow))!;
      expect(window.current.id, expectedId);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          key: ValueKey(restarts),
          layoutStore: LayoutStore(path: p.join(root.path, 'layout.json')),
          windowProfiles: window,
          keybindingsStore: KeybindingsStore(profile: window.current),
          sessionStore: SessionStore(path: sessionPath),
          onCommandServiceReady: (service) => commands = service,
          restartWorkbenchWindow: () async => restarts++,
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> manage() async {
      unawaited(commands.execute('workbench.profiles.actions.manageProfiles'));
      await tester.pumpAndSettle();
      await settleDisk(() => namedRow.evaluate().isNotEmpty);
    }

    void expectActive(Finder row) {
      expect(find.descendant(of: row, matching: find.byIcon(Icons.check)),
          findsOneWidget);
    }

    await mount(defaults.id);
    expect(textInEditor(), ordinaryDraft);
    expect(tester.widget<EditableText>(input).controller.selection, docRange);
    await manage();
    expect(modal, findsOneWidget);
    expectActive(defaultRow);

    // Closing a pending creation discards the draft and cannot change identity.
    await tester.tap(find.text('新建空白档案'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('profile-name')), '放弃的草稿');
    var ignoredSwitchCompleted = false;
    unawaited(
        commands.execute('workbench.profiles.actions.switchProfile').then((_) {
      ignoredSwitchCompleted = true;
    }));
    await settleDisk(
        () => ignoredSwitchCompleted || quickInput.evaluate().isNotEmpty);
    expect(ignoredSwitchCompleted, isTrue);
    expect(quickInput, findsNothing);
    expect(find.text('放弃的草稿'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(find.text('放弃的草稿'), findsNothing);
    expect(selection.existsSync(), isFalse);
    await tester.tap(find.text('新建空白档案'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('profile-name')), '保存的草稿');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await settleDisk(
        () => find.widgetWithText(ListTile, '保存的草稿').evaluate().isNotEmpty);
    await tester.tap(defaultRow);
    await tester.pumpAndSettle();
    await tester.tap(find.text('用户设置'));
    await tester.pumpAndSettle();
    expect(modal, findsOneWidget);
    await tester
        .tap(find.descendant(of: modal, matching: find.byType(EditableText)));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: draftSettings, selection: settingsRange),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('modal-editor-move-to-tab')));
    await tester.pumpAndSettle();
    expect(textInEditor(), draftSettings);
    await manage();
    await tester.tap(namedRow);
    await tester.pumpAndSettle();
    await tester.tap(switchButton);
    await tester.pumpAndSettle();
    expect(reloadButton, findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(restarts, 0);
    expect(selection.existsSync(), isFalse);
    expectActive(defaultRow);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(textInEditor(), draftSettings);
    expect(
        tester.widget<EditableText>(input).controller.selection, settingsRange);

    unawaited(commands.execute('workbench.profiles.actions.switchProfile'));
    await settleDisk(() => quickInput.evaluate().isNotEmpty);
    await tester
        .tap(find.descendant(of: quickInput, matching: find.text(named.name)));
    await tester.pumpAndSettle();
    await tester.tap(reloadButton);
    await settleDisk(() => restarts == 1);

    await mount(named.id);
    expect(textInEditor(), draftSettings);
    expect(
        tester.widget<EditableText>(input).controller.selection, settingsRange);
    expect(file.readAsStringSync(), originalOnDisk);
    expect(File(defaults.settingsPath).readAsStringSync(), settings);
    expect(File(named.settingsPath).readAsStringSync(), namedSettings);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settleDisk(() => namedRow.evaluate().isNotEmpty);
    expect(modal, findsOneWidget);
    expectActive(namedRow);
    expect(find.text(named.settingsPath), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('modal-editor-move-to-tab')));
    await settleDisk(
        () => modal.evaluate().isEmpty && namedRow.evaluate().isNotEmpty);
    expectActive(namedRow);
    await tester.tap(defaultRow);
    await tester.pumpAndSettle();
    await tester.tap(switchButton);
    await tester.pumpAndSettle();
    await tester.tap(reloadButton);
    await settleDisk(() => restarts == 2);
    await mount(defaults.id);
    final state = SessionStore(path: sessionPath).tryLoad()!;
    final docs = (state['groups'] as List).first['docs'] as List;
    final originalDraft = docs.singleWhere((doc) => doc['path'] == file.path);
    expect(originalDraft['text'], ordinaryDraft);
    expect(originalDraft['selection'],
        [docRange.baseOffset, docRange.extentOffset]);
    await manage();
    expectActive(defaultRow);
    expect(find.text('保存的草稿'), findsOneWidget);
    expect(find.text('放弃的草稿'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
