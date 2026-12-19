import 'dart:async';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_grid.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/panel_alignment.dart';
import 'package:alula_app/workbench/panel_position.dart';
import 'package:alula_app/workbench/profile_ui_state.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

const _alignmentKey = 'workbench.panel.alignment';
const _accountsKey = 'workbench.activity.showAccounts';

Finder _key(String value) => find.byKey(ValueKey(value));

void main() => profileUiStateTests();

void profileUiStateTests({bool desktop = false}) {
  test('parity-cfg-15 projects only portable profile layout keys', () async {
    final layout = <String, Object?>{
      'panelAlignment': 'left',
      'activityBarAccountsVisible': false,
      'activityBarOrder': ['git', 'explorer'],
      'activityBarPinned': ['git'],
      'sidebarViewLocations': {'git': 'secondary'},
      'activityBarBadgesDisabled': ['git'],
      'sideBarPosition': 'right',
      'panelGroupPaneWeights': {
        'output': {'git': 0.4}
      },
      'primarySidebarView': 'explorer',
      'workspace': 'fixture',
      'groups': [
        {'path': 'fixture/readme.md', 'text': 'dirty sample'},
      ],
    };
    final storage = captureProfileUiState(layout);
    expect(storage.keys, [
      _alignmentKey,
      _accountsKey,
      'workbench.activity.pinnedViewlets2',
      'views.customizations',
    ]);
    final restored = applyProfileUiState(layout, {
      ...storage,
      'workspace': 'rejected',
      'groups': [],
      'views.customizations': {
        'sidebarViewLocations': {'git': 'panel'},
        'primarySidebarView': 'ignored',
      },
    });
    expect(restored['workspace'], layout['workspace']);
    expect(restored['groups'], layout['groups']);
    expect(restored['sideBarPosition'], layout['sideBarPosition']);
    expect(restored['panelGroupPaneWeights'], layout['panelGroupPaneWeights']);
    expect(restored['primarySidebarView'], layout['primarySidebarView']);
    expect(restored['sidebarViewLocations'], {'git': 'panel'});
    expect(restored['activityBarAccountsVisible'], false);

    final temp = Directory.systemTemp.createTempSync('profile-ui-projection');
    addTearDown(() => temp.deleteSync(recursive: true));
    final path = p.join(temp.path, 'ui-state.json');
    final first = ProfileUiStateFile(path);
    final second = ProfileUiStateFile(path);
    await Future.wait([
      first.write({_alignmentKey: 'right'}),
      second.write({_accountsKey: false, 'workspace': 'rejected'}),
    ]);
    expect(first.read(), {_alignmentKey: 'right', _accountsKey: false});
    await second.write({_alignmentKey: null});
    expect(first.read(), {_accountsKey: false});
    await second.write({_alignmentKey: 'left'}, onlyIfMissing: true);
    expect(first.read(), {_accountsKey: false});
    File(path).writeAsStringSync('broken state');
    await expectLater(
        first.write({_alignmentKey: 'left'}), throwsFormatException);
    expect(File(path).readAsStringSync(), 'broken state');
  });

  testWidgets('parity-cfg-15 profiles share UI without sharing draft recovery',
      (tester) async {
    if (!desktop) {
      mockNativeDragDrop();
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }
    final temp = Directory.systemTemp.createTempSync('profile-window-ui');
    final defaultProfile =
        UserDataProfile.defaultProfile(p.join(temp.path, 'profile'));
    final profileStore = UserDataProfileStore(defaultProfile);
    final a = (await tester.runAsync(
      () => profileStore.save(name: 'Profile A', icon: 'book'),
    ))!;
    final b = (await tester.runAsync(
      () => profileStore.save(name: 'Profile B', icon: 'code'),
    ))!;

    final legacyLayout =
        LayoutStore(path: p.join(defaultProfile.location, 'layout.json'));
    legacyLayout.save(defaultLayout()
      ..panelAlignment = PanelAlignment.left
      ..activityBarAccountsVisible = false);
    final firstRoot = Directory(p.join(temp.path, 'first'))..createSync();
    final secondRoot = Directory(p.join(temp.path, 'second'))..createSync();
    final firstDoc = File(p.join(firstRoot.path, 'first.txt'))
      ..writeAsStringSync('first disk');
    final secondDoc = File(p.join(secondRoot.path, 'second.txt'))
      ..writeAsStringSync('second disk');
    const aDraft = 'A unsaved 🐈';
    const bDraft = 'B unsaved 🧭';
    const selection = TextSelection(baseOffset: 2, extentOffset: 12);

    SessionStore journal(
        Directory root, File file, String draft, UserDataProfile profile) {
      final path = p.join(temp.path, '${p.basename(root.path)}.session');
      final store = SessionStore(path: path);
      expect(
          store.save({
            'v': 1,
            'workspace': root.path,
            'focused': 'editor',
            'groups': [
              {
                'region': 'editor',
                'active': 5,
                'docs': [
                  {
                    'id': 5,
                    'path': file.path,
                    'text': draft,
                    'selection': [selection.baseOffset, selection.extentOffset],
                  },
                ],
              },
            ],
          }),
          isTrue);
      File('$path.profile').writeAsStringSync(profile.id);
      return store;
    }

    final first = journal(firstRoot, firstDoc, aDraft, a);
    final second = journal(secondRoot, secondDoc, bDraft, b);
    final defaults = SessionStore(path: p.join(temp.path, 'default.session'));
    final layoutFirst = LayoutStore(path: '${first.resolvePath()}.layout');
    final layoutSecond = LayoutStore(path: '${second.resolvePath()}.layout');

    Future<void> unmount() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
    }

    addTearDown(() async {
      await unmount();
      for (var attempt = 0;; attempt++) {
        try {
          if (await temp.exists()) await temp.delete(recursive: true);
          break;
        } on FileSystemException {
          if (!Platform.isWindows || attempt == 19) rethrow;
          await tester.pump(const Duration(milliseconds: 50));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
    });

    late WindowUserDataProfiles window;
    late CommandService commands;
    var restarts = 0;
    Future<void> mount(
        SessionStore session, LayoutStore layout, UserDataProfile expected,
        {Directory? root}) async {
      if (root != null) {
        final workspace = workspaceProfileKey(root.path, workspaceFile: false);
        window = (await tester.runAsync(() => WindowUserDataProfiles.load(
            profileStore, session.resolvePath(),
            workspace: workspace)))!;
      } else {
        window = (await tester.runAsync(() =>
            WindowUserDataProfiles.load(profileStore, session.resolvePath())))!;
      }
      expect(window.current.id, expected.id);
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          layoutStore: layout,
          sessionStore: session,
          keybindingsStore: KeybindingsStore(profile: window.current),
          windowProfiles: window,
          onCommandServiceReady: (service) => commands = service,
          restartWorkbenchWindow: () async {
            restarts++;
          },
        ),
      ));
      await tester.pumpAndSettle();
    }

    WorkbenchGrid grid() =>
        tester.widget<WorkbenchGrid>(find.byType(WorkbenchGrid).first);
    Map<String, Object?>? state(UserDataProfile profile) {
      try {
        return ProfileUiStateFile(profile.uiStatePath).read();
      } on PathAccessException catch (error) {
        if (Platform.isWindows &&
            const {5, 32, 33}.contains(error.osError?.errorCode)) {
          return null;
        }
        rethrow;
      }
    }

    Future<void> waitFor(bool Function() ready, String reason) async {
      for (var attempt = 0; attempt < 80; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
      }
      fail('Profile UI did not converge: $reason');
    }

    Future<void> command(String id) async {
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    void expectDraft(String draft) {
      final editable = tester.widget<EditableText>(
        find.descendant(
          of: find.byType(RustTextInputField).first,
          matching: find.byType(EditableText),
        ),
      );
      expect(editable.controller.text, draft);
      expect(editable.controller.selection, selection);
    }

    Future<void> share(bool enabled, PanelAlignment alignment) async {
      unawaited(commands.execute('workbench.profiles.actions.manageProfiles'));
      final edit = find.text('编辑名称和图标');
      await waitFor(() => edit.evaluate().isNotEmpty, 'Profiles details');
      await tester.tap(edit);
      await tester.pumpAndSettle();
      final choice = _key('profile-use-default-globalState');
      await tester.ensureVisible(choice);
      expect(tester.widget<CheckboxListTile>(choice).value, !enabled);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, '保存');
      await tester.tap(save);
      await waitFor(
          () =>
              window.current.useDefaultResources
                      .contains(ProfileResource.globalState) ==
                  enabled &&
              grid().layout.panelAlignment == alignment &&
              save.evaluate().isEmpty,
          'default UI State sharing = $enabled');
      await tester.tap(_key('modal-editor-close'));
      await tester.pumpAndSettle();
    }

    await mount(defaults, legacyLayout, defaultProfile);
    expect(grid().layout.panelAlignment, PanelAlignment.left);
    expect(grid().layout.root.activityBarAccountsVisible, false);
    await waitFor(() => state(defaultProfile)?[_alignmentKey] == 'left',
        'legacy default migrated');
    await unmount();

    await mount(first, layoutFirst, a, root: firstRoot);
    expect(grid().layout.panelAlignment, PanelAlignment.center);
    expectDraft(aDraft);
    await command('workbench.action.alignPanelRight');
    await command('workbench.action.positionPanelTop');
    await waitFor(
        () => state(a)?[_alignmentKey] == 'right', 'A independent state');
    expect(grid().layout.panelPosition, PanelPosition.top);
    await unmount();
    expect(layoutFirst.tryLoad()!.toJson(), isNot(contains('panelAlignment')));

    await mount(second, layoutSecond, b, root: secondRoot);
    expect(grid().layout.panelAlignment, PanelAlignment.center);
    expectDraft(bDraft);
    await command('workbench.action.alignPanelJustify');
    await waitFor(
        () => state(b)?[_alignmentKey] == 'justify', 'B independent state');

    final recoveryLayout = grid().layout.root;
    await share(true, PanelAlignment.left);
    expect(identical(grid().layout.root, recoveryLayout), isTrue);
    expect(grid().layout.root.activityBarAccountsVisible, false);
    expect(grid().layout.panelPosition, PanelPosition.bottom);
    expectDraft(bDraft);

    await tester.runAsync(() => ProfileUiStateFile(defaultProfile.uiStatePath)
        .write({_alignmentKey: 'center'}));
    await waitFor(() => grid().layout.panelAlignment == PanelAlignment.center,
        'default file watched by B');
    await command('workbench.action.alignPanelLeft');
    await waitFor(() => state(defaultProfile)?[_alignmentKey] == 'left',
        'B writes the shared state');
    expect(state(a)?[_alignmentKey], 'right');
    expect(state(b)?[_alignmentKey], 'justify');
    await share(false, PanelAlignment.justify);
    expectDraft(bDraft);

    unawaited(commands.execute('workbench.profiles.actions.switchProfile'));
    final palette = _key('quick-input');
    await waitFor(() => palette.evaluate().isNotEmpty, 'switch profile opened');
    await tester.tap(find.descendant(of: palette, matching: find.text(a.name)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '重新加载'));
    await waitFor(() => restarts == 1, 'workspace B switches to A');
    await unmount();
    await mount(second, layoutSecond, a, root: secondRoot);
    expect(grid().layout.panelAlignment, PanelAlignment.right);
    expect(grid().layout.panelPosition, PanelPosition.bottom);
    expectDraft(bDraft);

    await unmount();
    await mount(first, layoutFirst, a, root: firstRoot);
    expect(grid().layout.panelAlignment, PanelAlignment.right);
    expect(grid().layout.panelPosition, PanelPosition.top);
    expectDraft(aDraft);
    expect(firstDoc.readAsStringSync(), 'first disk');
    expect(secondDoc.readAsStringSync(), 'second disk');
    expect(state(b)?[_alignmentKey], 'justify');
  });
}
