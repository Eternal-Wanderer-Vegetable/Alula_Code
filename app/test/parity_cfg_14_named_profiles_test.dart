import 'dart:io';

import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  late Directory temp;
  late UserDataProfile defaultProfile;
  late UserDataProfileStore store;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('alula-named-profiles');
    defaultProfile =
        UserDataProfile.defaultProfile(p.join(temp.path, '.alula'));
    store = UserDataProfileStore(defaultProfile);
  });

  tearDown(() => temp.deleteSync(recursive: true));

  test('parity-cfg-14: identity, default restrictions, and concurrent saves',
      () async {
    final [first, second] = await Future.wait([
      store.save(name: '文档 🔧', icon: 'book'),
      UserDataProfileStore(defaultProfile).save(name: '终端', icon: 'terminal'),
    ]);
    expect(first.id, isNot(second.id));
    expect(
        first.location, p.join(defaultProfile.location, 'profiles', first.id));
    expect(File(first.settingsPath).existsSync(), isFalse);
    expect(File(first.keybindingsPath).existsSync(), isFalse);
    expect((await store.load()).first.id, UserDataProfile.defaultId);
    await expectLater(
      () => store.save(name: '  ', icon: 'code'),
      throwsFormatException,
    );
    await expectLater(
      store.save(name: ' 文档 🔧 ', icon: 'code'),
      throwsFormatException,
    );
    await expectLater(
      () =>
          store.save(id: UserDataProfile.defaultId, name: '替换默认', icon: 'code'),
      throwsFormatException,
    );
    await expectLater(
        store.remove(UserDataProfile.defaultId), throwsFormatException);
    final updated = await store.save(id: first.id, name: '重命名', icon: 'cloud');
    expect(updated.id, first.id);
    expect(updated.location, first.location);
    final reopened = await UserDataProfileStore(defaultProfile).load();
    expect(reopened.first.isDefault, isTrue);
    expect(reopened.where((row) => row.id == first.id).single.icon, 'cloud');
    expect(reopened.where((row) => row.id == second.id).single.name, '终端');
    await store.remove(first.id);
    final surviving = await UserDataProfileStore(defaultProfile).load();
    expect(
        surviving.map((row) => row.id), [UserDataProfile.defaultId, second.id]);
  });

  test('parity-cfg-14: failed writes and malformed metadata preserve user data',
      () async {
    final created = await store.save(name: '保留', icon: 'book');
    final settings = File(created.settingsPath);
    settings.createSync(recursive: true);
    settings.writeAsStringSync('// 原有内容\r\n{}\r\n');
    final metadata = File(p.join(defaultProfile.location, 'profiles.json'));
    final bytes = metadata.readAsBytesSync();
    final obstruction = Directory('${metadata.path}.tmp')..createSync();
    await expectLater(
      store.save(id: created.id, name: '改名失败', icon: 'cloud'),
      throwsA(isA<FileSystemException>()),
    );
    await expectLater(
        store.remove(created.id), throwsA(isA<FileSystemException>()));
    expect(metadata.readAsBytesSync(), bytes);
    expect(settings.readAsStringSync(), '// 原有内容\r\n{}\r\n');
    expect((await store.load()).last.name, '保留');
    obstruction.deleteSync();
    metadata.writeAsStringSync('{"version":1,"profiles":[');
    await expectLater(
        store.save(name: '新档案', icon: 'code'), throwsFormatException);
    expect(metadata.readAsStringSync(), '{"version":1,"profiles":[');
    metadata.writeAsBytesSync(bytes);
    await store.save(id: created.id, name: '重试成功', icon: 'cloud');
    expect((await store.load()).last.name, '重试成功');
    expect(settings.readAsStringSync(), '// 原有内容\r\n{}\r\n');
  });

  testWidgets('parity-cfg-14: Preferences manages two empty named profiles',
      (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final newProfile = find.widgetWithText(FilledButton, '新建空白档案');
    final save = find.widgetWithText(FilledButton, '保存');
    final name = find.byKey(const ValueKey('profile-name'));
    final icon = find.byKey(const ValueKey('profile-icon'));
    final remove = find.text('删除配置档案');
    final modal = find.byKey(const ValueKey('modal-editor-dialog'));
    final closeProfiles = find.byKey(const ValueKey('modal-editor-close'));

    Future<void> settleDisk(bool Function() ready) async {
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pumpAndSettle();
        if (ready()) return;
      }
      fail('The profile data did not reach the expected state.');
    }

    Future<void> openProfiles() async {
      await tester.tap(find.text('文件(F)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('首选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('配置档案'));
      await tester.pumpAndSettle();
      await settleDisk(
          () => tester.widget<FilledButton>(newProfile).onPressed != null);
    }

    Future<void> startNew() async {
      await tester.tap(newProfile);
      await tester.pumpAndSettle();
    }

    Future<void> chooseIcon(String label) async {
      await tester.tap(icon);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    Future<void> cancel() async {
      await tester.tap(find.text('取消').last);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      keybindingsStore: KeybindingsStore(profile: defaultProfile),
      sessionStore: SessionStore(profile: defaultProfile),
      layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
    )));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
    await tester.pumpAndSettle();
    await openProfiles();
    expect(modal, findsOneWidget);
    expect(
        find.byKey(const ValueKey(UserDataProfile.defaultId)), findsOneWidget);
    expect(remove, findsNothing);

    await startNew();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('请输入配置档案名称。'), findsOneWidget);
    await tester.enterText(name, '草稿');
    await cancel();
    expect(find.text('草稿'), findsNothing);

    await startNew();
    await tester.enterText(name, 'Alpha');
    await chooseIcon('代码');
    await tester.tap(save);
    await settleDisk(
        () => find.widgetWithText(ListTile, 'Alpha').evaluate().isNotEmpty);
    final first = (await tester.runAsync(store.load))!.last;
    final firstRow = find.byKey(ValueKey(first.id));
    expect(tester.widget<ListTile>(firstRow).selected, isTrue);
    expect(tester.widget<ListTile>(firstRow).focusNode?.hasFocus, isTrue);

    await startNew();
    await tester.enterText(name, 'Alpha');
    await tester.tap(save);
    await settleDisk(() => find.text('配置档案「Alpha」已存在。').evaluate().isNotEmpty);
    await tester.enterText(name, 'Beta');
    await tester.tap(save);
    await settleDisk(
        () => find.widgetWithText(ListTile, 'Beta').evaluate().isNotEmpty);

    await tester.tap(firstRow);
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑名称和图标'));
    await tester.pumpAndSettle();
    await tester.enterText(name, 'Alpha 存档');
    await chooseIcon('终端');
    await tester.tap(save);
    await settleDisk(
        () => find.widgetWithText(ListTile, 'Alpha 存档').evaluate().isNotEmpty);
    expect(tester.widget<ListTile>(firstRow).selected, isTrue);

    await tester.tap(closeProfiles);
    await tester.pumpAndSettle();
    await openProfiles();
    await tester.tap(firstRow);
    await tester.pumpAndSettle();
    expect(find.descendant(of: firstRow, matching: find.byIcon(Icons.terminal)),
        findsOneWidget);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await cancel();
    expect(firstRow, findsOneWidget);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await settleDisk(() => firstRow.evaluate().isEmpty);
    expect(find.text('Beta'), findsOneWidget);
    await tester.tap(closeProfiles);
    await tester.pumpAndSettle();
    await openProfiles();
    expect(firstRow, findsNothing);
    final beta = find.widgetWithText(ListTile, 'Beta');
    expect(beta, findsOneWidget);
    await tester.tap(beta);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('modal-editor-move-to-tab')));
    await settleDisk(
        () => beta.evaluate().isNotEmpty && modal.evaluate().isEmpty);
    expect(tester.widget<ListTile>(beta).selected, isTrue);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
