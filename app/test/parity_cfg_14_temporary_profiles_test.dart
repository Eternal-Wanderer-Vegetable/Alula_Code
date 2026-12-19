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
  const originalSettings = '// 原档案 🔧\r\n{"editor.fontSize":16}\r\n';
  const originalKeys = '// 原键位 🔧\r\n[]\r\n';
  const temporarySettings = '{\n  "editor.fontSize": 18\n}\n';
  late Directory root;
  late UserDataProfileStore registry;
  late UserDataProfile named;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('alula-temporary-profile');
    registry = UserDataProfileStore(
      UserDataProfile.defaultProfile(p.join(root.path, '.alula')),
    );
    named = await registry.save(name: 'Temp 1', icon: 'book');
    Directory(named.location).createSync(recursive: true);
    File(named.settingsPath).writeAsStringSync(originalSettings);
    File(named.keybindingsPath).writeAsStringSync(originalKeys);
  });
  tearDown(() => root.deleteSync(recursive: true));

  String session(String name) => p.join(root.path, '$name.json');

  Future<WindowUserDataProfiles> open(
      String journal, UserDataProfile profile) async {
    await WindowUserDataProfiles.selectionFile(journal)
        .writeAsString(profile.id);
    return WindowUserDataProfiles.load(registry, journal);
  }

  test(
      'parity-cfg-14: independent temporary profiles retire after the last window',
      () async {
    final first = await registry.createTemporary(session('one'));
    final second = await registry.createTemporary(session('two'));
    expect(first.name, 'Temp 2');
    expect(second.name, 'Temp 3');
    expect(first.isTemporary, isTrue);
    expect(first.id, isNot(second.id));
    expect(File(first.settingsPath).existsSync(), isFalse);
    expect(File(second.keybindingsPath).existsSync(), isFalse);
    expect((await registry.load()).map((item) => item.id),
        [UserDataProfile.defaultId, named.id]);

    Directory(first.location).createSync(recursive: true);
    Directory(second.location).createSync(recursive: true);
    File(first.settingsPath).writeAsStringSync(temporarySettings);
    File(second.keybindingsPath)
        .writeAsStringSync('[{"key":"f8","command":"example"}]');
    final primary = await open(session('one'), first);
    final shared = await open(session('second-owner'), first);
    final independent = await open(session('two'), second);
    expect(primary.current.id, shared.current.id);
    expect(independent.current.id, isNot(primary.current.id));
    await primary.closeTemporaryWindow();
    expect(File(first.settingsPath).readAsStringSync(), temporarySettings);
    expect((await registry.resolveProfile(first.id)).id, first.id);

    await shared.closeTemporaryWindow();
    expect(Directory(first.location).existsSync(), isFalse);
    expect((await registry.resolveProfile(first.id)).isDefault, isTrue);
    expect(File(second.keybindingsPath).existsSync(), isTrue);
    await independent.closeTemporaryWindow();
    expect(Directory(second.location).existsSync(), isFalse);

    final defaults =
        await WindowUserDataProfiles.load(registry, session('default'));
    expect(defaults.current.isDefault, isTrue);
    expect((await registry.load()).map((item) => item.id),
        [UserDataProfile.defaultId, named.id]);
    expect(File(named.settingsPath).readAsStringSync(), originalSettings);
    expect(File(named.keybindingsPath).readAsStringSync(), originalKeys);
    final reopened =
        await WindowUserDataProfiles.load(registry, session('one'));
    expect(reopened.current.isDefault, isTrue);
  });

  testWidgets(
      'parity-cfg-14: edit, rename and retain the temporary profile in place',
      (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
    final journal = session('retained');
    final profile =
        (await tester.runAsync(() => registry.createTemporary(journal)))!;
    final window = (await tester.runAsync(() => open(journal, profile)))!;
    final keybindings = KeybindingsStore(profile: window.current);
    var newWindowRequests = 0;
    late CommandService commands;

    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        windowProfiles: window,
        keybindingsStore: keybindings,
        sessionStore: SessionStore(path: journal),
        layoutStore: LayoutStore(path: p.join(root.path, 'layout.json')),
        temporaryProfileWindowLauncher: () async => newWindowRequests++,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
    await commands.execute('workbench.profiles.actions.createTemporaryProfile');
    expect(newWindowRequests, 1);

    final profileRow = find.byKey(ValueKey(profile.id));
    final nameField = find.byKey(const ValueKey('profile-name'));
    final dialog = find.byKey(const ValueKey('modal-editor-dialog'));
    final close = find.byKey(const ValueKey('modal-editor-close'));
    final save = find.widgetWithText(FilledButton, '保存');

    Future<void> settleDisk(bool Function() ready) async {
      for (var i = 0; i < 50; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
        if (ready()) return;
      }
      fail('The temporary profile operation did not settle.');
    }

    Future<void> manage() async {
      unawaited(commands.execute('workbench.profiles.actions.manageProfiles'));
      await settleDisk(() =>
          profileRow.evaluate().isNotEmpty &&
          tester.widget<ListTile>(profileRow).selected);
    }

    await manage();
    expect(find.descendant(of: profileRow, matching: find.text('临时档案')),
        findsOneWidget);
    expect(find.text(profile.settingsPath), findsOneWidget);
    await tester.tap(find.text('用户设置'));
    await tester.pumpAndSettle();
    final editor = find.descendant(
      of: dialog,
      matching: find.descendant(
        of: find.byType(RustTextInputField),
        matching: find.byType(EditableText),
      ),
    );
    expect(editor, findsOneWidget);
    await tester.tap(editor);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: temporarySettings,
        selection: TextSelection.collapsed(offset: 8),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settleDisk(() =>
        File(profile.settingsPath).readAsStringSync() == temporarySettings);
    expect(File(named.settingsPath).readAsStringSync(), originalSettings);
    await tester.tap(close);
    await tester.pumpAndSettle();

    await manage();
    await tester.tap(find.text('编辑名称和图标'));
    await tester.pumpAndSettle();
    await tester.enterText(nameField, 'Renamed temporary');
    await tester.tap(save);
    await settleDisk(() => find
        .descendant(
          of: profileRow,
          matching: find.text('Renamed temporary'),
        )
        .evaluate()
        .isNotEmpty);
    expect(find.descendant(of: profileRow, matching: find.text('临时档案')),
        findsOneWidget);

    await tester.tap(find.text('保留配置档案'));
    await tester.pumpAndSettle();
    await tester.enterText(nameField, 'Retained profile');
    await tester.tap(save);
    await settleDisk(() => find
        .descendant(
          of: profileRow,
          matching: find.text('Retained profile'),
        )
        .evaluate()
        .isNotEmpty);
    expect(find.descendant(of: profileRow, matching: find.text('临时档案')),
        findsNothing);
    await tester.runAsync(window.closeTemporaryWindow);

    final saved =
        (await tester.runAsync(() => registry.resolveProfile(profile.id)))!;
    expect(saved.id, profile.id);
    expect(saved.location, profile.location);
    expect(saved.isTemporary, isFalse);
    expect(File(saved.settingsPath).readAsStringSync(), temporarySettings);
    expect(File(named.settingsPath).readAsStringSync(), originalSettings);
    expect(File(named.keybindingsPath).readAsStringSync(), originalKeys);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
