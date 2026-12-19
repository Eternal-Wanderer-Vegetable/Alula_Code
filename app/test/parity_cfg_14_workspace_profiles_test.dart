import 'dart:async';
import 'dart:io';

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
  late Directory folder;
  late File workspace;
  late UserDataProfile defaults;
  late UserDataProfileStore registry;
  late UserDataProfile alpha;
  late UserDataProfile beta;
  late String folderKey;
  late String workspaceKey;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('alula-workspace-profiles');
    folder = Directory(p.join(root.path, 'work'))..createSync();
    workspace = File(p.join(root.path, 'team.code-workspace'))
      ..writeAsStringSync('{"folders":[{"path":"work"}]}');
    defaults = UserDataProfile.defaultProfile(p.join(root.path, '.alula'));
    registry = UserDataProfileStore(defaults);
    alpha = await registry.save(name: 'Alpha Profile', icon: 'book');
    beta = await registry.save(name: 'Beta Profile', icon: 'code');
    folderKey = workspaceProfileKey(folder.path, workspaceFile: false);
    workspaceKey = workspaceProfileKey(workspace.path, workspaceFile: true);
  });
  tearDown(() async {
    for (var attempt = 0;; attempt++) {
      try {
        if (await root.exists()) await root.delete(recursive: true);
        return;
      } on FileSystemException {
        if (!Platform.isWindows || attempt == 9) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  test('parity-cfg-14: folder and saved workspace retain independent profiles',
      () async {
    final canonical = workspaceProfileKey(
      p.join(folder.path, '..', 'work', '.'),
      workspaceFile: false,
    );
    expect(canonical, folderKey);
    expect(workspaceProfileKey(folder.path, workspaceFile: true),
        isNot(folderKey));
    final emptyJournal = p.join(root.path, 'empty.json');
    final folderJournal = p.join(root.path, 'folder.json');
    final workspaceJournal = p.join(root.path, 'workspace.json');

    final starting = await WindowUserDataProfiles.load(
      registry,
      folderJournal,
      workspace: folderKey,
    );
    await starting.activate(alpha.id, () async {}, workspace: folderKey);
    await registry.setWorkspaceProfile(workspaceKey, beta.id);

    final reopened = UserDataProfileStore(defaults);
    Future<UserDataProfile> resolve(String journal,
            {String? workspace}) async =>
        (await WindowUserDataProfiles.load(
          reopened,
          journal,
          workspace: workspace,
        ))
            .current;

    expect((await resolve(folderJournal, workspace: folderKey)).id, alpha.id);
    expect(
        (await resolve(workspaceJournal, workspace: workspaceKey)).id, beta.id);
    expect((await resolve(emptyJournal)).isDefault, isTrue);

    final old = await WindowUserDataProfiles.load(
      reopened,
      folderJournal,
      workspace: folderKey,
    );
    await expectLater(
      old.activate(defaults.id, () async => throw StateError('spawn failed'),
          workspace: folderKey),
      throwsStateError,
    );
    expect((await resolve(folderJournal, workspace: folderKey)).id, alpha.id);

    // Return to the default profile even if a new window inherits a named one.
    await old.activate(defaults.id, () async {}, workspace: folderKey);
    await WindowUserDataProfiles.selectionFile(folderJournal)
        .writeAsString(alpha.id);
    expect(
        (await resolve(folderJournal, workspace: folderKey)).isDefault, isTrue);
    await reopened.remove(beta.id);
    expect((await resolve(workspaceJournal, workspace: workspaceKey)).isDefault,
        isTrue);
    expect((await resolve(emptyJournal)).isDefault, isTrue);
    expect((await reopened.load()).map((profile) => profile.id),
        [UserDataProfile.defaultId, alpha.id]);
  });

  test('parity-cfg-14: inherited profiles and cached journal startup',
      () async {
    final path = p.join(root.path, 'restart.json');
    final first = SessionStore(path: path);
    expect(first.save({'workspaceFile': workspace.path, 'text': '未保存 🔧'}),
        isTrue);
    await WindowUserDataProfiles.selectionFile(path).writeAsString(beta.id);
    final startup = SessionStore(path: path);
    final boot = startup.prepareStartup();
    expect(boot?['workspaceFile'], workspace.path);
    final profile = await WindowUserDataProfiles.load(
      registry,
      path,
      workspace: workspaceKey,
    );
    expect(profile.current.id, beta.id);
    expect((await registry.resolveWorkspace(workspaceKey)).id, beta.id);
    expect(
        first.save({'workspaceFile': workspace.path, 'text': 'new'}), isTrue);
    expect(startup.tryLoad(), same(boot));
    expect(startup.tryLoad()?['text'], 'new');
  });

  testWidgets(
      'parity-cfg-14: choosing a new window preserves the source profile',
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
    final launches = <String>[];
    var restarts = 0;
    late CommandService commands;
    await tester
        .runAsync(() => registry.setWorkspaceProfile(folderKey, alpha.id));
    final profiles = (await tester.runAsync(() => WindowUserDataProfiles.load(
          registry,
          defaults.sessionPath,
          workspace: folderKey,
        )))!;
    expect(profiles.current.id, alpha.id);
    final keybindings = KeybindingsStore(profile: profiles.current);

    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: folder.path,
        windowProfiles: profiles,
        keybindingsStore: keybindings,
        sessionStore: SessionStore(path: defaults.sessionPath),
        layoutStore: LayoutStore(path: p.join(root.path, 'layout.json')),
        profileWindowLauncher: (id) async => launches.add(id),
        restartWorkbenchWindow: () async => restarts++,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
    final picker = find.byKey(const ValueKey('quick-input'));
    final confirmation = find.widgetWithText(FilledButton, '重新加载');

    Future<void> settleDisk(bool Function() ready) async {
      for (var i = 0; i < 50; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
        if (ready()) return;
      }
      fail('The profile operation did not reach its expected state.');
    }

    Future<void> openPicker() async {
      unawaited(
          commands.execute('workbench.profiles.actions.newWindowWithProfile'));
      await settleDisk(() => picker.evaluate().isNotEmpty);
    }

    await openPicker();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(launches, isEmpty);

    await openPicker();
    await tester
        .tap(find.descendant(of: picker, matching: find.text(beta.name)));
    await settleDisk(() => launches.isNotEmpty);
    expect(launches, [beta.id]);
    final source =
        await tester.runAsync(() => registry.resolveWorkspace(folderKey));
    expect(source?.id, alpha.id);
    expect(
        WindowUserDataProfiles.selectionFile(defaults.sessionPath).existsSync(),
        isFalse);
    expect(restarts, 0);

    final saved = File(p.join(root.path, 'saved-from-folder.code-workspace'));
    final savedKey = workspaceProfileKey(saved.path, workspaceFile: true);
    var savedWorkspace = false;
    unawaited(commands.execute('workbench.action.saveWorkspaceAs').then((_) {
      savedWorkspace = true;
    }));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('save-workspace-as-path')),
      saved.path,
    );
    await tester.tap(find.byKey(const ValueKey('save-workspace-as-confirm')));
    await settleDisk(() => savedWorkspace);
    expect(saved.existsSync(), isTrue);
    final savedProfile =
        await tester.runAsync(() => registry.resolveWorkspace(savedKey));
    expect(savedProfile?.id, alpha.id);

    unawaited(commands.execute('alula.profiles.clearWorkspaceAssociation'));
    await tester.pumpAndSettle();
    expect(confirmation, findsOneWidget);
    await tester.tap(confirmation);
    await settleDisk(() => restarts == 1);
    final fallback =
        await tester.runAsync(() => registry.resolveWorkspace(savedKey));
    expect(fallback?.id, defaults.id);
    final unchangedFolder =
        await tester.runAsync(() => registry.resolveWorkspace(folderKey));
    expect(unchangedFolder?.id, alpha.id);
    expect(launches, [beta.id]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
