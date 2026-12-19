import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/code_profile_import.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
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

const _profileName = 'Pinned Import';
const _extensionId = 'demo.reference';
const _editorText = '{\r\n  // pinned 😀\r\n  "editor.fontSize": 23,\r\n'
    '  "files.exclude": {"import-hidden.txt": true}\r\n}\r\n';

String _fixture() {
  if (Platform.environment['ALULA_CFG16_PINNED_EXPORT'] case final path?) {
    return File(path).readAsStringSync();
  }
  return jsonEncode({
    'name': _profileName,
    'icon': 'book',
    'settings': jsonEncode({'settings': _editorText}),
    'keybindings': jsonEncode({
      'platform': 3,
      'keybindings':
          '[{"key":"f8","command":"editor.action.insertFinalNewLine"}]',
    }),
    'tasks': jsonEncode({
      'tasks':
          '{"version":"2.0.0","tasks":[{"label":"Pinned task","type":"shell","command":"echo pinned"}]}',
    }),
    'snippets': jsonEncode({
      'snippets': {
        'javascript.json': '{"Pinned":{"prefix":"pin","body":"// pinned 😀"}}'
      },
    }),
    'globalState': jsonEncode({
      'storage': {
        'workbench.panel.alignment': 'right',
        'workbench.activity.showAccounts': 'false',
      },
    }),
    'extensions': jsonEncode([
      {
        'identifier': {'id': _extensionId, 'uuid': 'pinned-fixture'},
        'displayName': 'Pinned Fixture',
        'version': '1.2.0',
        'applicationScoped': false,
        'disabled': true,
      },
    ]),
  });
}

Finder _key(String value) => find.byKey(ValueKey(value));
File _write(String path, String contents) => File(path)
  ..createSync(recursive: true)
  ..writeAsStringSync(contents, flush: true);

void main() => profileImportTests();

void profileImportTests({bool desktop = false}) {
  test(
      'parity-cfg-16 rejects invalid templates and includes only supported resources',
      () {
    expect(() => parseCodeProfile('{incomplete'), throwsFormatException);
    expect(() => parseCodeProfile('{"icon":"book"}'), throwsFormatException);
    expect(() => parseCodeProfile('{"name":"A","settings":"{}"}'),
        throwsFormatException);
    expect(() => parseCodeProfile('{"name":"A","extensions":"{}"}'),
        throwsFormatException);
    for (final badName in [
      '../settings.json',
      r'a\b.json',
      'NUL.json',
      'copy:stream.json'
    ]) {
      final text = jsonEncode({
        'name': 'A',
        'snippets': jsonEncode({
          'snippets': {badName: '{}'}
        }),
      });
      expect(() => parseCodeProfile(text), throwsFormatException,
          reason: badName);
    }
    final source = jsonDecode(_fixture()) as Map<String, Object?>;
    source['futureResource'] = '<ignored>';
    final parsed = parseCodeProfile(jsonEncode(source));
    expect(parsed.resources, ProfileResource.values.toSet());
    expect(parsed.unknownFields, ['futureResource']);
    expect(parsed.uiState['workbench.panel.alignment'], 'right');
    expect(parsed.uiState['workbench.activity.showAccounts'], isFalse);
  });

  test(
      'parity-cfg-16 imports all resources and selectively replaces a named profile',
      () async {
    final temp =
        Directory.systemTemp.createTempSync('alula-code-profile-import');
    addTearDown(() => temp.deleteSync(recursive: true));
    final defaults =
        UserDataProfile.defaultProfile(p.join(temp.path, 'config'));
    final store = UserDataProfileStore(defaults);
    final active = await store.save(name: 'Active', icon: 'code');
    _write(active.settingsPath, '{"editor.fontSize":10}');
    final source = _write(p.join(temp.path, 'pinned.code-profile'), _fixture());
    final sourceBytes = source.readAsBytesSync();
    final payload = await readCodeProfile(source.path);
    final imported = await store.importCodeProfile(
      payload,
      name: payload.name,
      selected: payload.resources,
    );
    expect(imported.name, _profileName);
    expect(imported.icon, 'book');
    expect(
        File(imported.settingsPath).readAsStringSync(), contains('pinned 😀'));
    expect(File(imported.keybindingsPath).readAsStringSync(),
        contains('insertFinalNewLine'));
    expect(
        File(p.join(imported.snippetsDirectory, 'javascript.json'))
            .readAsStringSync(),
        contains('// pinned 😀'));
    expect(
        File(imported.tasksPath).readAsStringSync(), contains('Pinned task'));
    expect(ProfileUiStateFile(imported.uiStatePath).read(), {
      'workbench.panel.alignment': 'right',
      'workbench.activity.showAccounts': false,
    });
    final extensions = await store.loadExtensions(imported.id);
    expect(extensions.selection(_extensionId)?.version, '1.2.0');
    expect(extensions.isEnabled(_extensionId), isFalse);

    final project =
        workspaceProfileKey(p.join(temp.path, 'project'), workspaceFile: false);
    await store.setWorkspaceProfile(project, imported.id);
    _write(defaults.keybindingsPath, '[{"key":"f5","command":"default"}]');
    final originalOwnedKeys = File(imported.keybindingsPath).readAsBytesSync();
    await store.save(
        id: imported.id,
        name: imported.name,
        icon: imported.icon,
        resourceInheritance: {ProfileResource.keybindings: true});
    _write(imported.settingsPath,
        '{"editor.fontSize":12,"php.validate.executablePath":"local machine"}');
    final tasksBefore = File(imported.tasksPath).readAsBytesSync();

    await expectLater(
        store.importCodeProfile(payload,
            name: payload.name, selected: {ProfileResource.settings}),
        throwsFormatException);
    final updated = await store.importCodeProfile(payload,
        name: payload.name,
        selected: {ProfileResource.settings, ProfileResource.keybindings},
        replaceId: imported.id);
    expect(updated.id, imported.id);
    expect(updated.keybindingsPath, defaults.keybindingsPath);
    expect(File(imported.keybindingsPath).readAsBytesSync(), originalOwnedKeys);
    expect(File(defaults.keybindingsPath).readAsStringSync(),
        contains('"default"'));
    final settings =
        decodeJsonc(File(updated.settingsPath).readAsStringSync()) as Map;
    expect(settings['editor.fontSize'], 23);
    expect(settings['php.validate.executablePath'], 'local machine');
    expect(File(updated.tasksPath).readAsBytesSync(), tasksBefore);
    expect((await store.resolveWorkspace(project)).id, imported.id);
    expect(
        File(active.settingsPath).readAsStringSync(), '{"editor.fontSize":10}');
    expect(source.readAsBytesSync(), sourceBytes);
  });

  test('parity-cfg-16 restores published resources if catalog commit fails',
      () async {
    final temp =
        Directory.systemTemp.createTempSync('alula-profile-import-rollback');
    addTearDown(() => temp.deleteSync(recursive: true));
    final store =
        UserDataProfileStore(UserDataProfile.defaultProfile(temp.path));
    final profile = await store.save(name: _profileName, icon: 'code');
    final settings = _write(profile.settingsPath, '{"editor.fontSize":41}');
    final tasks = _write(profile.tasksPath, '{"version":"2.0.0","tasks":[]}');
    final beforeSettings = settings.readAsBytesSync();
    final beforeTasks = tasks.readAsBytesSync();
    final original = File(store.catalogPath).readAsBytesSync();
    final blocked = Directory('${store.catalogPath}.tmp')..createSync();
    final payload = parseCodeProfile(_fixture());
    Future<UserDataProfile> update() => store.importCodeProfile(
          payload,
          name: _profileName,
          selected: payload.resources,
          replaceId: profile.id,
        );

    await expectLater(update(), throwsA(isA<FileSystemException>()));
    expect(settings.readAsBytesSync(), beforeSettings);
    expect(tasks.readAsBytesSync(), beforeTasks);
    expect(File(profile.keybindingsPath).existsSync(), isFalse);
    expect(Directory(profile.snippetsDirectory).existsSync(), isFalse);
    expect(File(profile.uiStatePath).existsSync(), isFalse);
    expect(File(store.catalogPath).readAsBytesSync(), original);
    expect((await store.loadExtensions(profile.id)).selection(_extensionId),
        isNull);
    expect(
        Directory(p.dirname(profile.location))
            .listSync()
            .map((e) => p.basename(e.path)),
        [profile.id]);
    blocked.deleteSync();
    expect((await update()).id, profile.id);
    expect(settings.readAsStringSync(), contains('23'));
  });

  testWidgets(
      'parity-cfg-16 file picker previews valid imports and supports cancel and retry',
      (tester) async {
    if (desktop) {
      tester.testTextInput.register();
      addTearDown(tester.testTextInput.unregister);
    } else {
      mockNativeDragDrop();
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }
    final temp = Directory.systemTemp.createTempSync('alula-profile-import-ui');
    final root = Directory(p.join(temp.path, 'project'))..createSync();
    final marker =
        _write(p.join(root.path, 'import-hidden.txt'), 'workspace bytes');
    final input = _write(p.join(temp.path, 'pinned.code-profile'), _fixture());
    final invalid =
        _write(p.join(temp.path, 'invalid.code-profile'), '{incomplete');
    final sourceBytes = input.readAsBytesSync();
    final defaults =
        UserDataProfile.defaultProfile(p.join(temp.path, 'config'));
    final store = UserDataProfileStore(defaults);
    final existing = (await tester
        .runAsync(() => store.save(name: _profileName, icon: 'code')))!;
    final old = _write(
        existing.settingsPath, '{"files.exclude":{"import-hidden.txt":false}}');
    final oldBytes = old.readAsBytesSync();
    final journal = p.join(temp.path, 'window.json');
    final workspace = workspaceProfileKey(root.path, workspaceFile: false);
    final catalogBefore = File(store.catalogPath).readAsBytesSync();
    late CommandService commands;
    var restarts = 0;

    Future<void> unmount() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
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

    Future<UserDataProfile> mount() async {
      final window = (await tester.runAsync(() =>
          WindowUserDataProfiles.load(store, journal, workspace: workspace)))!;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          layoutStore: LayoutStore(path: '$journal.layout'),
          sessionStore: SessionStore(path: journal),
          keybindingsStore: KeybindingsStore(profile: window.current),
          windowProfiles: window,
          restartWorkbenchWindow: () async {
            restarts++;
          },
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await tester.pumpAndSettle();
      return window.current;
    }

    Future<void> waitFor(bool Function() ready, String reason) async {
      for (var attempt = 0; attempt < 150; attempt++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
      fail('Timed out waiting for $reason');
    }

    expect((await mount()).id, defaults.id);
    final markerRow = find.text(p.basename(marker.path));
    await waitFor(() => markerRow.evaluate().isNotEmpty, 'workspace marker');
    final open = _key('profile-import-open');
    final browse = _key('profile-import-path');
    final load = _key('profile-import-preview');
    final preview = _key('profile-import-name');
    final apply = _key('profile-import-apply');
    final replace = _key('profile-import-replace');

    unawaited(commands.execute('workbench.profiles.actions.manageProfiles'));
    await waitFor(
        () =>
            open.evaluate().isNotEmpty &&
            tester.widget<TextButton>(open).onPressed != null,
        'Profiles import button');
    await tester.pumpAndSettle();
    await tester.tap(open);
    await waitFor(() => find.text(p.basename(input.path)).evaluate().isNotEmpty,
        'file picker rows');
    await tester.pumpAndSettle();

    await tester.enterText(browse, invalid.path);
    await tester.tap(load);
    await waitFor(() => _key('profile-import-error').evaluate().isNotEmpty,
        'invalid JSON error');
    expect(preview, findsNothing);
    expect(File(store.catalogPath).readAsBytesSync(), catalogBefore);

    await tester.tap(find.text(p.basename(input.path)));
    await waitFor(() => preview.evaluate().isNotEmpty, 'valid preview');
    expect(tester.widget<TextField>(preview).controller?.text, _profileName);
    final tasks = _key('profile-import-tasks');
    await tester.ensureVisible(tasks);
    await tester.tap(tasks);
    await tester.pumpAndSettle();
    await tester.tap(apply);
    await waitFor(
        () => replace.evaluate().isNotEmpty, 'name conflict confirmation');
    await tester.pumpAndSettle();
    final confirm =
        find.ancestor(of: replace, matching: find.byType(AlertDialog));
    await tester.tap(find.descendant(of: confirm, matching: find.text('取消')));
    await tester.pumpAndSettle();
    expect(File(store.catalogPath).readAsBytesSync(), catalogBefore);
    expect(old.readAsBytesSync(), oldBytes);
    expect(preview, findsOneWidget);

    await tester.tap(apply);
    await waitFor(() => replace.evaluate().isNotEmpty, 'confirm retry');
    await tester.pumpAndSettle();
    await tester.tap(replace);
    await waitFor(
        () =>
            preview.evaluate().isEmpty &&
            find.text('在此窗口使用').evaluate().isNotEmpty,
        'success dialog');
    expect(old.readAsStringSync(), contains('pinned 😀'));
    expect(File(existing.tasksPath).existsSync(), isFalse);
    expect(input.readAsBytesSync(), sourceBytes);
    expect(
        (await tester.runAsync(store.load))!
            .where((e) => e.name == _profileName),
        hasLength(1));

    final switchProfile = find.text('在此窗口使用');
    await tester.ensureVisible(switchProfile);
    await tester.tap(switchProfile);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '重新加载'));
    await waitFor(() => restarts == 1, 'switch to imported profile');
    await unmount();
    expect((await mount()).id, existing.id);
    await tester.pumpAndSettle();
    expect(markerRow, findsNothing);
    expect(marker.readAsStringSync(), 'workspace bytes');
  });
}
