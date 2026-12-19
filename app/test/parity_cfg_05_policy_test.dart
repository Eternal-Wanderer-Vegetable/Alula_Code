import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/configuration/configuration_policy.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc_edit.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_json.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _key = 'dictation.model';
const _name = 'DictationModel';

void main() {
  test('parity-cfg-05-policy wins after language and returns its origin', () {
    final fixture = jsonDecode(
      File('../tools/vscode-parity/fixtures/cfg-05/policy.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    final key = fixture['key'] as String;
    final languageKey = fixture['languageKey'] as String;
    final language = fixture['language'] as String;
    final root = p.absolute('policy-root');
    String? current;
    final configuration = WorkspaceConfiguration(
      roots: WorkspaceRoots.untitled([root]),
      user: fixture['user'] as Map<String, dynamic>,
      workspace: fixture['workspace'] as Map<String, dynamic>,
      folders: {root: fixture['folder'] as Map<String, dynamic>},
      readPolicy: (key) {
        final value = current;
        if (value == null) return null;
        return (
          name: key == languageKey ? 'InjectedTabSize' : _name,
          location: '/fixture/policy.json',
          value: key == languageKey ? 12 : value,
        );
      },
    ).forResource(localFileUri(p.join(root, 'document.md')));

    for (final value in fixture['snapshots'] as List) {
      current = value as String?;
      final result = configuration.inspect(key, languageId: language);
      expect(result.value, current ?? 'workspace');
      expect(
          result.source,
          current == null
              ? ConfigurationLayer.workspace
              : ConfigurationLayer.policy);
      expect(result.layerValues[ConfigurationLayer.user], 'user');
      expect(result.layerValues[ConfigurationLayer.workspace], 'workspace');
      expect(result.layerValues[ConfigurationLayer.folder], isNull);
      expect(result.layerValues[ConfigurationLayer.policy], current);
      expect(result.policy?.location,
          current == null ? null : '/fixture/policy.json');
      expect(result.lockReason, current == null ? isNull : contains(_name));
      expect(configuration.getValue(languageKey, languageId: language),
          current == null ? 8 : 12);
    }
  });

  test('parity-cfg-05-policy replaces objects and freezes policy inspection',
      () {
    final raw = <String, Object?>{
      'present': <Object?>['a']
    };
    final result = ConfigurationLayers(
      user: const {
        'extensions.allowed': {'lower': true}
      },
      readPolicy: (_) =>
          (name: 'AllowedExtensions', location: 'fixture', value: raw),
    ).inspect('extensions.allowed');
    raw['present'] = 'changed';
    expect(result.value, {
      'present': ['a']
    });
    expect(result.policy?.value, result.value);
    expect(
        () => (result.value as Map)['present'] = null, throwsUnsupportedError);
    expect(() => (result.value as Map)['present'].add('b'),
        throwsUnsupportedError);
  });

  testWidgets(
      'parity-cfg-05-policy locks the settings write command only while managed',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('cfg-05-policy-write-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'settings.json'));
    final bytes = utf8
        .encode('\uFEFF{\r\n  // 😀\r\n  "dictation.model": "user",\r\n}\r\n');
    file.writeAsBytesSync(bytes);
    ConfigurationPolicy? policy =
        (name: _name, location: 'fixture.json', value: 'required');
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      keybindingsStore:
          KeybindingsStore(path: p.join(dir.path, 'keybindings.json')),
      layoutStore: LayoutStore(path: p.join(dir.path, 'layout.json')),
      sessionStore: SessionStore(path: p.join(dir.path, 'session.json')),
      recentHistoryPath: p.join(dir.path, 'recent.json'),
      readConfigurationPolicy: (key) => key == _key ? policy : null,
      onCommandServiceReady: (service) => commands = service,
    )));
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpAndSettle();

    Future<void> write(List<String> path, Object value) => commands.execute(
          writeSettingsJsonCommandId,
          arguments: SettingsJsonWrite(
              SettingsJsonScope.user, JsoncPropertyEdit.set(path, value)),
        );
    for (final path in [
      const [_key],
      const ['[markdown]', _key]
    ]) {
      await expectLater(
          write(path, 'local edit'),
          throwsA(isA<FormatException>()
              .having((error) => error.message, 'policy name', contains(_name))
              .having((error) => error.message, 'location',
                  contains('fixture.json'))));
    }
    expect(file.readAsBytesSync(), bytes);
    await write(['editor.tabSize'], 7);
    expect(file.readAsStringSync(), contains('"editor.tabSize": 7'));
    policy = null;
    await write([_key], 'local edit');
    expect(
        file.readAsStringSync(), contains('"dictation.model": "local edit"'));
    expect(file.readAsBytesSync().take(3), [0xef, 0xbb, 0xbf]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  test(
      'parity-cfg-05-policy Windows registry update, invalid type and deletion',
      () {
    final fixture = Directory.systemTemp.createTempSync('cfg-05-policy-');
    final path = 'Software\\AlulaCodeTest-${p.basename(fixture.path)}';
    final userKey = 'HKCU\\$path';
    void reg(List<String> arguments) {
      final result = Process.runSync('reg.exe', arguments);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }

    final config = ConfigurationLayers(
      user: const {_key: 'user'},
      readPolicy: (key) =>
          readDesktopConfigurationPolicy(key, windowsKey: path),
    );
    try {
      reg(['add', userKey, '/v', _name, '/t', 'REG_SZ', '/d', 'first', '/f']);
      expect(config.inspect(_key).policy,
          (name: _name, location: userKey, value: 'first'));
      reg([
        'add',
        userKey,
        '/v',
        _name,
        '/t',
        'REG_SZ',
        '/d',
        'second 😀',
        '/f'
      ]);
      expect(config.getValue(_key), 'second 😀');
      reg([
        'add',
        userKey,
        '/v',
        _name,
        '/t',
        'REG_MULTI_SZ',
        '/s',
        '|',
        '/d',
        'first|second',
        '/f',
      ]);
      expect(config.getValue(_key), 'first\nsecond');
      reg(['add', userKey, '/v', _name, '/t', 'REG_DWORD', '/d', '42', '/f']);
      expect(config.getValue(_key), 'user');
      expect(config.inspect(_key).lockReason, isNull);
      reg([
        'add',
        userKey,
        '/v',
        _name,
        '/t',
        'REG_SZ',
        '/d',
        'restored',
        '/f'
      ]);
      reg([
        'add',
        userKey,
        '/v',
        'DictationEnabled',
        '/t',
        'REG_DWORD',
        '/d',
        '0',
        '/f'
      ]);
      expect(config.getValue('dictation.enabled'), isFalse);
      expect(config.inspect('dictation.enabled').source,
          ConfigurationLayer.policy);
      reg(['delete', userKey, '/v', _name, '/f']);
      expect(config.inspect(_key).source, ConfigurationLayer.user);
    } finally {
      Process.runSync('reg.exe', ['delete', userKey, '/f']);
      fixture.deleteSync();
    }
  }, skip: !Platform.isWindows);

  test('parity-cfg-05-policy Linux native policy file replacement and loss',
      () {
    final dir = Directory.systemTemp.createTempSync('cfg-05-policy-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'policy.json'));
    final config = ConfigurationLayers(
      user: const {
        _key: 'user',
        'extensions.allowed': {'local': true}
      },
      readPolicy: (key) =>
          readDesktopConfigurationPolicy(key, linuxFile: file.path),
    );
    file.writeAsStringSync(
        '{"DictationModel":"forced","AllowedExtensions":{"a":true}}');
    expect(config.inspect(_key).policy,
        (name: _name, location: file.path, value: 'forced'));
    expect(config.getValue('extensions.allowed'), {'a': true});
    File(p.join(dir.path, 'next.json'))
      ..writeAsStringSync(
          '{"DictationModel":"updated","AllowedExtensions":"[broken"}')
      ..renameSync(file.path);
    expect(config.getValue(_key), 'updated');
    expect(config.getValue('extensions.allowed'), {'local': true});
    file.writeAsStringSync('{"DictationModel":false}');
    expect(config.inspect(_key).lockReason, isNull);
    file.writeAsStringSync('[malformed');
    expect(config.getValue(_key), 'user');
    file.writeAsStringSync('{"DictationModel":"restored","editor.tabSize":99}');
    expect(config.getValue(_key), 'restored');
    expect(config.getValue('editor.tabSize'), 4);
    file.deleteSync();
    expect(config.inspect(_key).source, ConfigurationLayer.user);
  }, skip: !Platform.isLinux);

  test('parity-cfg-05-policy macOS ordinary preferences remain editable', () {
    final domain =
        'com.alula.policy-test.${pid}_${DateTime.now().microsecondsSinceEpoch}';
    addTearDown(() => Process.runSync('defaults', ['delete', domain]));
    final result = Process.runSync(
        'defaults', ['write', domain, _name, '-string', 'ordinary']);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    final config = ConfigurationLayers(
      user: const {_key: 'user'},
      readPolicy: (key) =>
          readDesktopConfigurationPolicy(key, macDomain: domain),
    );
    expect(config.getValue(_key), 'user');
    expect(config.inspect(_key).lockReason, isNull);
  }, skip: !Platform.isMacOS);
}
