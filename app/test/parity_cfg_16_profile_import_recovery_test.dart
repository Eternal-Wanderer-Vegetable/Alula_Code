import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/profile_import_dialog.dart';
import 'package:alula_app/workbench/profile_import_progress.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/profile_import_recovery_fixture.dart';

const _oldSettings = '{"editor.fontSize":13}';
const _oldKeys = '[{"key":"f5","command":"original"}]';
const _oldTasks = '{"version":"2.0.0","tasks":[{"label":"keep"}]}';

File _write(String path, String text) => File(path)
  ..createSync(recursive: true)
  ..writeAsStringSync(text, flush: true);

String _read(String path) => File(path).readAsStringSync();
Finder _key(String key) => find.byKey(ValueKey(key));

// Hash the exact on-disk bytes with the same FNV-1a algorithm as SessionStore.
String _hash(String path) {
  var value = 0x811c9dc5;
  for (final byte in File(path).readAsBytesSync()) {
    value = ((value ^ byte) * 0x01000193) & 0xffffffff;
  }
  return value.toRadixString(16).padLeft(8, '0');
}

String _marker(UserDataProfileStore store) => '${store.catalogPath}.import';

Future<UserDataProfile> _existing(UserDataProfileStore store) async {
  final profile = await store.save(name: recoveryProfileName, icon: 'code');
  _write(profile.settingsPath, _oldSettings);
  _write(profile.keybindingsPath, _oldKeys);
  _write(profile.tasksPath, _oldTasks);
  return profile;
}

void _readOnlyFile(String path, bool value) {
  final result = Platform.isWindows
      ? Process.runSync('attrib', [value ? '+R' : '-R', path])
      : Process.runSync('chmod', [value ? '444' : '644', path]);
  expect(result.exitCode, 0, reason: result.stderr.toString());
}

Future<void> _killAt(
  UserDataProfileStore store,
  String? target,
  String checkpoint,
  void Function() observe,
) async {
  final writer =
      File('test/helpers/profile_import_crash_writer.dart').absolute.path;
  final child = await Process.start(
    Platform.isWindows ? 'dart.exe' : 'dart',
    [writer, store.defaultProfile.location, target ?? '-', checkpoint],
    workingDirectory: Directory.current.path,
  );
  final errors = StringBuffer();
  child.stderr.transform(utf8.decoder).listen(errors.write);
  try {
    final line = await child.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .firstWhere((line) => line == 'PROFILE_IMPORT_CHECKPOINT')
        .timeout(const Duration(seconds: 20));
    expect(line, 'PROFILE_IMPORT_CHECKPOINT');
    observe();
  } finally {
    try {
      child.kill(ProcessSignal.sigkill);
    } on ArgumentError {
      child.kill();
    }
    await child.exitCode.timeout(const Duration(seconds: 15));
  }
  expect(errors.toString(), isEmpty);
}

void main() {
  test('parity-cfg-16 recovers a committed marker with long Unicode names',
      () async {
    final temp = Directory.systemTemp.createTempSync('alula-import-long-plan');
    addTearDown(() => temp.deleteSync(recursive: true));
    final store =
        UserDataProfileStore(UserDataProfile.defaultProfile(temp.path));
    final profile = await store.save(name: 'Unicode', icon: 'code');
    final catalog =
        jsonDecode(_read(store.catalogPath)) as Map<String, dynamic>;
    const token = '0123456789abcdef0123456789abcdef';
    _write(store.catalogPath,
        jsonEncode({...catalog, 'lastProfileImport': token}));
    final prefix = List.filled(175, '片').join();
    final marker = _write(
        _marker(store),
        jsonEncode({
          'version': 1,
          'token': token,
          'profile': profile.id,
          'files': [
            for (var index = 0; index < 256; index++)
              {'path': 'snippets/$prefix$index.json', 'hadOriginal': true},
          ],
          'newDirectories': [],
        }));
    expect(marker.lengthSync(), greaterThan(128 * 1024));
    expect((await store.resolveProfile(profile.id)).id, profile.id);
    expect(marker.existsSync(), isFalse);
  });

  test(
      'parity-cfg-16 an interrupted replacement restores resource hashes and selection',
      () async {
    final temp =
        Directory.systemTemp.createTempSync('alula-import-crash-update');
    addTearDown(() => temp.deleteSync(recursive: true));
    final defaults =
        UserDataProfile.defaultProfile(p.join(temp.path, 'config'));
    final store = UserDataProfileStore(defaults);
    final profile = await _existing(store);
    final session = p.join(temp.path, 'workspace-window.json');
    final selection = _write('$session.profile', profile.id);
    final paths = [
      store.catalogPath,
      profile.settingsPath,
      profile.keybindingsPath,
      profile.tasksPath,
      selection.path,
    ];
    final before = {for (final path in paths) path: _hash(path)};

    await _killAt(store, profile.id, 'middle', () {
      expect(File(_marker(store)).existsSync(), isTrue);
      expect(_read(profile.settingsPath), incomingSettings);
      expect(_read(profile.keybindingsPath), _oldKeys);
    });

    final recovered = UserDataProfileStore(defaults);
    final window = await WindowUserDataProfiles.load(recovered, session);
    expect(window.current.id, profile.id);
    expect(File(_marker(store)).existsSync(), isFalse);
    expect({for (final path in paths) path: _hash(path)}, before);

    final retry = await recovered.importCodeProfile(
      recoveryPayload,
      name: recoveryProfileName,
      selected: selectedRecoveryResources,
      replaceId: profile.id,
    );
    final oneTime = UserDataProfileStore(
      UserDataProfile.defaultProfile(p.join(temp.path, 'once')),
    );
    final original = await _existing(oneTime);
    final once = await oneTime.importCodeProfile(
      recoveryPayload,
      name: recoveryProfileName,
      selected: selectedRecoveryResources,
      replaceId: original.id,
    );
    expect(retry.id, profile.id);
    expect(_hash(retry.settingsPath), _hash(once.settingsPath));
    expect(_hash(retry.keybindingsPath), _hash(once.keybindingsPath));
    expect(_hash(retry.tasksPath), before[profile.tasksPath]);
    expect(_hash(selection.path), before[selection.path]);
    expect(File(_marker(store)).existsSync(), isFalse);
  });

  test('parity-cfg-16 recovers both unpublished creation and committed import',
      () async {
    final temp =
        Directory.systemTemp.createTempSync('alula-import-crash-create');
    addTearDown(() => temp.deleteSync(recursive: true));
    final defaults = UserDataProfile.defaultProfile(temp.path);
    final store = UserDataProfileStore(defaults);
    final active = await store.save(name: 'Active', icon: 'code');
    final session = p.join(temp.path, 'window.json');
    final selected = _write('$session.profile', active.id);
    final catalogHash = _hash(store.catalogPath);
    late Directory pending;
    await _killAt(store, null, 'middle', () {
      final marker = jsonDecode(_read(_marker(store))) as Map<String, Object?>;
      pending = Directory(
          p.join(temp.path, 'profiles', marker['profile']! as String));
      expect(_read(p.join(pending.path, 'settings.json')), incomingSettings);
    });

    final reopened = UserDataProfileStore(defaults);
    expect((await WindowUserDataProfiles.load(reopened, session)).current.id,
        active.id);
    expect(_hash(store.catalogPath), catalogHash);
    expect((await reopened.load()).map((row) => row.name), ['默认', 'Active']);
    expect(pending.existsSync(), isFalse);
    expect(File(_marker(store)).existsSync(), isFalse);

    await _killAt(store, null, 'committed', () {
      expect(File(_marker(store)).existsSync(), isTrue);
      expect(_hash(store.catalogPath), isNot(catalogHash));
    });
    final restored = await reopened.load();
    final imported =
        restored.singleWhere((row) => row.name == recoveryProfileName);
    expect(_read(imported.settingsPath), incomingSettings);
    expect(_read(imported.keybindingsPath), incomingKeys);
    expect(File(imported.tasksPath).existsSync(), isFalse);
    expect(selected.readAsStringSync(), active.id);
    expect(File(_marker(store)).existsSync(), isFalse);
  });

  test(
      'parity-cfg-16 a middle resource permission error restores earlier writes',
      () async {
    final temp = Directory.systemTemp.createTempSync('alula-import-permission');
    addTearDown(() => temp.deleteSync(recursive: true));
    final store =
        UserDataProfileStore(UserDataProfile.defaultProfile(temp.path));
    final profile = await _existing(store);
    final paths = [
      profile.settingsPath,
      profile.keybindingsPath,
      profile.tasksPath,
      store.catalogPath
    ];
    final before = {for (final path in paths) path: _hash(path)};
    final notices = <ProfileImportProgress>[];
    try {
      await expectLater(
        store.importCodeProfile(
          recoveryPayload,
          name: recoveryProfileName,
          selected: selectedRecoveryResources,
          replaceId: profile.id,
          onProgress: (progress) {
            notices.add(progress);
            if (progress.phase == ProfileImportPhase.write &&
                progress.resource == 'keybindings.json') {
              expect(_read(profile.settingsPath), incomingSettings);
              _readOnlyFile(profile.keybindingsPath, true);
            }
          },
        ),
        throwsA(isA<FileSystemException>().having(
          (error) => error.path,
          'failed resource',
          profile.keybindingsPath,
        )),
      );
      expect(notices.last,
          (phase: ProfileImportPhase.write, resource: 'keybindings.json'));
      expect({for (final path in paths) path: _hash(path)}, before);
      expect(File(_marker(store)).existsSync(), isFalse);
    } finally {
      _readOnlyFile(profile.keybindingsPath, false);
    }
    final recovered = await store.importCodeProfile(
      recoveryPayload,
      name: recoveryProfileName,
      selected: selectedRecoveryResources,
      replaceId: profile.id,
    );
    expect(recovered.id, profile.id);
    expect(_read(profile.settingsPath), incomingSettings);
    expect(_read(profile.keybindingsPath), incomingKeys);
    expect(_hash(profile.tasksPath), before[profile.tasksPath]);
  });

  profileImportRecoveryUiTest();
}

void profileImportRecoveryUiTest({bool desktop = false}) {
  testWidgets(
      'parity-cfg-16 failed imports retain selections and display the resource stage',
      (tester) async {
    if (desktop) {
      tester.testTextInput.register();
      addTearDown(tester.testTextInput.unregister);
    } else {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }
    final temp = Directory.systemTemp.createTempSync('alula-import-prepare-ui');
    final store =
        UserDataProfileStore(UserDataProfile.defaultProfile(temp.path));
    final name = recoveryProfileName;
    final profile = (await tester.runAsync(() => _existing(store)))!;
    final originalTasks = _hash(profile.tasksPath);
    final source = _write(
        p.join(temp.path, 'recovery.code-profile'),
        jsonEncode({
          'name': name,
          'settings': jsonEncode({'settings': incomingSettings}),
          'keybindings':
              jsonEncode({'platform': 3, 'keybindings': incomingKeys}),
          'tasks': jsonEncode({'tasks': incomingTasks}),
        }));
    final originalSource = _hash(source.path);
    addTearDown(() {
      _readOnlyFile(profile.keybindingsPath, false);
      temp.deleteSync(recursive: true);
    });
    _readOnlyFile(profile.keybindingsPath, true);

    await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDialog<UserDataProfile>(
                    context: context,
                    builder: (_) =>
                        ProfileImportDialog(store: store, profiles: [profile]),
                  ),
                  child: const Text('打开导入'),
                ),
              )),
    ));
    Future<void> waitFor(bool Function() ready, String reason) async {
      for (var attempt = 0; attempt < 150; attempt++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
      fail('Timed out waiting for $reason');
    }

    final path = _key('profile-import-path');
    final nameField = _key('profile-import-name');
    final tasks = _key('profile-import-tasks');
    final apply = _key('profile-import-apply');
    final replace = _key('profile-import-replace');
    final error = _key('profile-import-error');

    await tester.tap(find.text('打开导入'));
    await tester.pump(const Duration(milliseconds: 240));
    await tester.enterText(path, source.path);
    await tester.tap(_key('profile-import-preview'));
    await waitFor(() => nameField.evaluate().isNotEmpty, 'resource preview');
    await tester.pumpAndSettle();
    await tester.tap(tasks);
    await tester.pumpAndSettle();

    Future<void> confirm() async {
      await tester.tap(apply);
      await waitFor(() => replace.evaluate().isNotEmpty, 'confirmation');
      await tester.pumpAndSettle();
      await tester.tap(replace);
    }

    await confirm();
    await waitFor(() => error.evaluate().isNotEmpty, 'failure stage');
    expect(tester.widget<Text>(error).data, contains('准备资源 keybindings.json'));
    expect(tester.widget<TextField>(nameField).controller?.text, name);
    expect(tester.widget<CheckboxListTile>(tasks).value, isFalse);
    expect(_read(profile.settingsPath), _oldSettings);
    expect(_hash(profile.tasksPath), originalTasks);

    _readOnlyFile(profile.keybindingsPath, false);
    await confirm();
    await waitFor(
        () =>
            nameField.evaluate().isEmpty &&
            _read(profile.settingsPath) == incomingSettings,
        'successful retry');
    expect(_read(profile.keybindingsPath), incomingKeys);
    expect(_hash(profile.tasksPath), originalTasks);
    expect(_hash(source.path), originalSource);
  });
}
