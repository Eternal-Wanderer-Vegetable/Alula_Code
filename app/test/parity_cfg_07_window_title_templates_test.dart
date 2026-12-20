import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:alula_app/workbench/desktop_window.dart';

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';
import 'helpers/save_chord.dart';

void main() => windowTitleTemplateTests();

void windowTitleTemplateTests({bool desktop = false}) {
  testWidgets('CFG-07 updates workbench and desktop title from active context',
      (tester) async {
    if (!desktop) mockNativeDragDrop();
    tester.view.physicalSize = const Size(1250, 810);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = createAliasedTempFixture('alula-title-');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    final defaults =
        UserDataProfile.defaultProfile(p.join(home.path, 'profile'));
    final profiles = UserDataProfileStore(defaults);
    final named = (await tester.runAsync(
      () => profiles.save(name: 'Review', icon: 'book'),
    ))!;
    final source = File(p.join(home.path, 'right', 'src', 'main.rs'));
    source.parent.createSync(recursive: true);
    source.writeAsStringSync('fn main() {}\n');
    final left = Directory(p.join(home.path, 'left'))..createSync();
    final right = source.parent.parent;
    await tester.runAsync(() async {
      for (final arguments in [
        ['init', '-q', '-b', 'title-branch'],
        ['add', 'right/src/main.rs'],
        [
          '-c',
          'user.name=Title Fixture',
          '-c',
          'user.email=title-fixture@example.invalid',
          '-c',
          'commit.gpgSign=false',
          'commit',
          '-qm',
          'Start test repository',
        ],
      ]) {
        final git =
            await Process.run('git', arguments, workingDirectory: home.path);
        expect(git.exitCode, 0, reason: '${git.stderr}');
      }
    });
    final workspace = File(p.join(home.path, 'pair.code-workspace'));
    workspace.writeAsStringSync(jsonEncode({
      'folders': [
        {'path': right.path, 'name': 'Right root'},
        {'path': left.path},
      ],
    }));
    final namedSettings = File(named.settingsPath)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({
        'window.title':
            r'Named${separator}${profileName}${separator}${activeEditorShort}',
        'window.titleSeparator': ' : ',
      }));
    final defaultSettings = File(defaults.settingsPath)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('{}');

    late CommandService commands;
    late VoidCallback retainTestWindow;
    var restarts = 0;
    final titleBar = find.byType(AlulaTitleBar);
    String visibleTitle() => tester.widget<AlulaTitleBar>(titleBar).windowTitle;

    Future<void> settleUntil(bool Function() ready) async {
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pumpAndSettle();
        if (ready()) return;
      }
      fail('Workbench did not settle. Current title: ${visibleTitle()}');
    }

    Future<void> expectTitle(String value) async {
      await settleUntil(() => visibleTitle() == value);
      expect(visibleTitle(), value);
      if (desktop) expect(await windowManager.getTitle(), value);
    }

    Future<void> mount(
      SessionStore session, {
      bool openWorkspace = false,
      bool openFile = false,
    }) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      final window = (await tester.runAsync(
        () => WindowUserDataProfiles.load(
          profiles,
          session.resolvePath(),
          workspace: openWorkspace
              ? workspaceProfileKey(workspace.path, workspaceFile: true)
              : null,
        ),
      ))!;
      final layout = LayoutStore(path: p.join(home.path, 'layout.json'));
      final keybindings = KeybindingsStore(profile: window.current);
      var windowControls = desktop;
      await tester.pumpWidget(MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            retainTestWindow = () => setState(() => windowControls = false);
            return WorkbenchPage(
              autoFolder: openWorkspace ? workspace.path : null,
              startupFile: openFile ? source.path : null,
              useDesktopStartupEditor: true,
              windowControls: windowControls,
              layoutStore: layout,
              sessionStore: session,
              keybindingsStore: keybindings,
              windowProfiles: window,
              onCommandServiceReady: (service) => commands = service,
              restartWorkbenchWindow: () async => restarts++,
            );
          },
        ),
      ));
      await tester.pumpAndSettle();
    }

    SessionStore session(String name) =>
        SessionStore(path: p.join(home.path, '$name.session.json'))
          ..save({
            'v': 1,
            'workbench.startupEditor': 'none',
            'workbench.editor.useModal': 'off',
            'groups': [],
          });

    await mount(session('empty'));
    await expectTitle('Alula Code');
    await mount(session('file'), openFile: true);
    await expectTitle('main.rs - Alula Code');
    final workspaceSession = session('workspace');
    await mount(workspaceSession, openWorkspace: true, openFile: true);
    await expectTitle('main.rs - pair (Workspace) - Alula Code');

    await tester.runAsync(() => defaultSettings.writeAsString(jsonEncode({
          'window.title':
              r'${dirty}${activeEditorShort}${separator}${activeEditorLanguageId}${separator}${rootNameShort}${separator}${folderName}${separator}${activeFolderShort}${separator}${activeEditorMedium}${separator}${profileName}${separator}${remoteName}',
          'window.titleSeparator': ' | ',
        })));
    final relative = p.join('src', 'main.rs');
    final custom =
        'main.rs | rust | pair | Right root | src | Right root • $relative';
    await expectTitle(custom);

    final input = find.descendant(
      of: find.byType(RustTextInputField),
      matching: find.byType(EditableText),
    );
    const edited = 'fn main() { /* 😀 */ }\n';
    await tester.enterText(input, edited);
    await expectTitle('● $custom');
    await sendDefaultSaveChord(tester);
    await expectTitle(custom);
    expect(source.readAsStringSync(), edited);

    await tester.runAsync(() => defaultSettings.writeAsString(jsonEncode({
          'window.title':
              r'${activeEditorLong}${separator}${activeFolderMedium}${separator}${activeFolderLong}${separator}${folderPath}${separator}${rootPath}${separator}${activeRepositoryName}${separator}${activeRepositoryBranchName}${separator}${activeEditorState}${separator}${focusedView}',
        })));
    final visiblePaths = [
      source.path,
      'Right root • src',
      source.parent.path,
      right.path,
      workspace.path,
    ];
    // The repository is outside both workspace folders. Before approval no
    // repository name, branch or Git status may leak into the window title.
    await expectTitle(visiblePaths.join(' - '));
    await settleUntil(
        () => commands.isEnabled('git.openRepositoriesInParentFolders'));
    final settings = jsonDecode(defaultSettings.readAsStringSync()) as Map;
    settings['git.openRepositoryInParentFolders'] = 'always';
    await tester
        .runAsync(() => defaultSettings.writeAsString(jsonEncode(settings)));
    final detailed = [
      ...visiblePaths,
      p.basename(home.path),
      'title-branch',
      'Modified',
    ].join(' - ');
    await expectTitle(detailed);
    await commands.execute('workbench.view.explorer');
    await expectTitle('$detailed - 资源管理器');

    // The profile switch can save the journal without closing the test runner.
    if (desktop) {
      retainTestWindow();
      await tester.pumpAndSettle();
    }
    final picker = find.byKey(const ValueKey('quick-input'));
    unawaited(commands.execute('workbench.profiles.actions.switchProfile'));
    await settleUntil(() => picker.evaluate().isNotEmpty);
    await tester
        .tap(find.descendant(of: picker, matching: find.text(named.name)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '重新加载'));
    await settleUntil(() => restarts == 1);
    await mount(workspaceSession, openWorkspace: true);
    await expectTitle('Named : Review : main.rs');

    await tester.runAsync(() => namedSettings.writeAsString('{}'));
    await expectTitle('main.rs - pair (Workspace) - Review - Alula Code');
    await tester.runAsync(() async {
      final catalog = File(profiles.catalogPath);
      final data = jsonDecode(await catalog.readAsString()) as Map;
      final entries = data['profiles'] as List;
      final row = entries.whereType<Map>().singleWhere(
            (entry) => entry['id'] == named.id,
          );
      row['name'] = 'Review renamed';
      await catalog.writeAsString(jsonEncode(data), flush: true);
    });
    await expectTitle(
        'main.rs - pair (Workspace) - Review renamed - Alula Code');
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
