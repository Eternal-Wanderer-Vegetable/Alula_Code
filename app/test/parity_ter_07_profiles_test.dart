import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_defaults.dart';
import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/terminal/terminal_profile_detector.dart';
import 'package:alula_app/terminal/terminal_profile_menu.dart';
import 'package:alula_app/terminal/terminal_profile_probe.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/product_icon_theme.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_json_schema.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

const _win = ConfigurationDefaults(ConfigurationPlatform.windows);
const _profiles = 'terminal.integrated.profiles.windows';
const _default = 'terminal.integrated.defaultProfile.windows';
const _ps = r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe';
const _cmd = r'C:\Windows\System32\cmd.exe';
const _cyg = r'C:\cygwin64\bin\bash.exe';
const _args = ['-NoLogo', 'a b', '', 'x"y', 'a b\\', '汉字👩🏾‍💻'];
const _user = <String, Object?>{
  _profiles: {
    'Custom PS': {
      'source': 'PowerShell',
      'args': _args,
      'env': {'KEEP': 'a b', 'REMOVE': null},
      'cwd': r'D:\My Work',
      'color': 'terminal.ansiRed',
      'icon': 'terminal-bash',
    },
    'Windows PowerShell': null,
    'Raw': {'path': _cmd, 'args': r'/d /s /c "echo hello world"'},
  },
  'terminal.integrated.defaultProfile.linux': 'fish',
  'workbench.colorCustomizations': {'terminal.ansiRed': '#123456'},
};

class _Probe implements TerminalProfileProbe {
  @override
  Map<String, String> get environment =>
      const {'WINDIR': r'C:\Windows', 'HOMEDRIVE': 'C:', 'PATH': '/bin'};
  @override
  Future<bool> executable(String path) async =>
      const {_ps, _cmd, _cyg, '/bin/bash', '/bin/zsh'}.contains(path);
  @override
  Future<List<String>> children(String path) async => [];
  @override
  Future<List<String>> distributions(Future<void> cancelled) async => [];
  @override
  Future<List<String>> unixShells() async => [];
}

Future<TerminalProfileMenu> _menu(ConfigurationLayers layers) async {
  final detected =
      await TerminalProfileDetector(probe: _Probe()).detect(layers);
  return TerminalProfileMenu.from(layers, detected);
}

void main() {
  test('parity-ter-07-profiles dropdown, presentation and argv fixture',
      () async {
    final menu = await _menu(
        const ConfigurationLayers(defaults: _win, user: _user, workspace: {
      _default: 'Custom PS',
      _profiles: {
        'Custom PS': {
          'env': {'WORK': 'new'}
        },
        'Raw': null
      },
    }));
    expect(menu.problems, isEmpty);
    final row = menu.dropdown.first;
    expect(row.label, 'Custom PS');
    expect(row.command, newTerminalWithProfile);
    expect(row.arguments, {'profileName': 'Custom PS'});
    expect(row.icon, 'terminal-bash');
    expect(row.color, 'terminal.ansiRed');
    expect(menu.entries.map((e) => e.name), isNot(contains('Raw')));
    final item = menu.entries.first;
    expect(item.path, _ps);
    expect(item.source, 'PowerShell');
    expect(item.cwd, r'D:\My Work');
    expect(item.env, {'KEEP': 'a b', 'REMOVE': null, 'WORK': 'new'});
    expect(item.args, _args);
    expect(item.windowsArguments, r'-NoLogo "a b" "" "x\"y" "a b\\" 汉字👩🏾‍💻');
    expect(item.description, contains('"a b"'));
    expect(menu.defaultEdits(item).single.path, [_default]);
    expect(() => item.args.add('mutation'), throwsUnsupportedError);
    final raw =
        await _menu(const ConfigurationLayers(defaults: _win, user: _user));
    expect(raw.entries.singleWhere((e) => e.name == 'Raw').windowsArguments,
        r'/d /s /c "echo hello world"');
  });

  test(
      'parity-ter-07-profiles invalid fields, missing source, disabled profiles',
      () async {
    final menu = await _menu(const ConfigurationLayers(defaults: _win, user: {
      _profiles: {
        'Bad args': {
          'path': _cmd,
          'args': ['ok', 7]
        },
        'Bad env': {
          'path': _cmd,
          'env': {'SECRET': 'private-value', 'A=B': null}
        },
        'Bad cwd': {'path': _cmd, 'cwd': 42},
        'Bad source': {'source': 'NotInstalled'},
        'Bad path': {
          'path': [null, false]
        },
        'Decor': {'path': _cmd, 'color': 'invalid', 'icon': 'invalid'},
        'Command Prompt': null,
      },
      _default: 'Missing'
    }));
    expect(
        menu.entries.map((e) => e.name),
        unorderedEquals(
            ['PowerShell', 'Windows PowerShell', 'Cygwin', 'Decor']));
    final item = menu.entries.singleWhere((e) => e.name == 'Decor');
    expect(item.icon, 'terminal');
    expect(item.color, isNull);
    final text = menu.problems.join('\n');
    for (final field in [
      'path',
      'source',
      'args',
      'env',
      'cwd',
      'icon',
      'color',
      'Missing'
    ]) {
      expect(text, contains(field));
    }
    expect(text, isNot(contains('private-value')));
  });

  test(
      'parity-ter-07-profiles platform separation and custom default diagnostics',
      () async {
    final mac = await _menu(const ConfigurationLayers(
        defaults: ConfigurationDefaults(ConfigurationPlatform.macOS),
        user: {
          'terminal.integrated.defaultProfile.osx': 'zsh',
          _default: 'PowerShell'
        }));
    expect(mac.defaultName, 'zsh');
    expect(mac.entries.first.args, ['-l']);
    expect(mac.defaultEdits(mac.entries.first).single.path,
        ['terminal.integrated.defaultProfile.osx']);
    final linux = await _menu(const ConfigurationLayers(
        defaults: ConfigurationDefaults(ConfigurationPlatform.linux),
        user: {
          'terminal.integrated.profiles.linux': {
            'bad': {'path': 'bash', 'args': '-l'}
          }
        }));
    expect(linux.problems.single, contains('args'));
    const checker = SettingsJsonSchema(SettingsDocumentScope.user, _win);
    expect(
        checker.diagnostics(jsonEncode({_default: 'New custom 🐚'})), isEmpty);
    expect(checker.diagnostics(jsonEncode({_default: 7})), isNotEmpty);
  });

  testWidgets(
      'parity-ter-07-profiles workbench cancel, persist, reopen and temporary launch',
      (tester) async {
    final fixture = _Workbench(tester);
    await fixture.mount();
    final initial = fixture.file.readAsBytesSync();
    final cancel = fixture.commands.execute(selectDefaultTerminalProfile);
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('qi-Custom PS'));
    expect(row, findsOneWidget);
    final icon = tester.widget<ProductIcon>(
        find.descendant(of: row, matching: find.byType(ProductIcon)));
    expect(icon.id, 'terminal-bash');
    expect(icon.color, const Color(0xff123456));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await cancel;
    expect(fixture.file.readAsBytesSync(), initial);

    final save = fixture.commands.execute(selectDefaultTerminalProfile);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await save;
    expect(fixture.values, {..._user, _default: 'Custom PS'});
    expect(fixture.file.readAsStringSync(), contains('// retained\r\n'));
    expect(fixture.file.readAsBytesSync().take(3), [239, 187, 191]);
    expect(fixture.launched, isEmpty);
    final before = fixture.file.readAsBytesSync();
    await fixture.unmount();
    await fixture.mount();
    final pick = fixture.commands.execute(newTerminalWithProfile);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await pick;
    expect(fixture.launched.single.name, 'Custom PS');
    expect(fixture.launched.single.args, _args);
    await fixture.commands.execute(newTerminalWithProfile,
        arguments: const {'profileName': 'Raw', 'location': 'editor'});
    await tester.pumpAndSettle();
    expect(fixture.launched.last.location, 'editor');
    expect(fixture.launched.last.path, _cmd);
    expect(fixture.file.readAsBytesSync(), before);
  }, skip: !Platform.isWindows);

  testWidgets(
      'parity-ter-07-profiles unsafe selection needs explicit confirmation',
      (tester) async {
    final fixture = _Workbench(tester);
    await fixture.mount();
    final before = fixture.file.readAsBytesSync();
    for (final action in ['取消', '仍要使用']) {
      final save = fixture.commands.execute(selectDefaultTerminalProfile);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('qi-Cygwin')));
      await tester.pumpAndSettle();
      expect(find.textContaining(_cyg), findsOneWidget);
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      await save;
      if (action == '取消') expect(fixture.file.readAsBytesSync(), before);
    }
    expect(fixture.values[_default], 'Cygwin');
    final profiles = fixture.values[_profiles] as Map;
    expect(profiles['Cygwin'], {
      'path': _cyg,
      'args': ['--login']
    });
    expect(profiles['Custom PS'], (_user[_profiles] as Map)['Custom PS']);
    expect(profiles.containsKey('Windows PowerShell'), isTrue);
    expect(profiles['Windows PowerShell'], isNull);
  }, skip: !Platform.isWindows);

  testWidgets(
      'parity-ter-07-profiles concurrent edit invalidates pending picker',
      (tester) async {
    final fixture = _Workbench(tester);
    await fixture.mount();
    final save = fixture.commands.execute(selectDefaultTerminalProfile);
    await tester.pumpAndSettle();
    final changed = jsonEncode({..._user, _default: 'Raw'});
    fixture.file.writeAsStringSync(changed);
    await tester.tap(find.byKey(const ValueKey('qi-Custom PS')));
    await tester.pumpAndSettle();
    await save;
    expect(fixture.file.readAsStringSync(), changed);
    expect(fixture.launched, isEmpty);
  }, skip: !Platform.isWindows);
}

class _Workbench {
  _Workbench(this.tester) {
    file.writeAsStringSync('\uFEFF// retained\r\n${jsonEncode(_user)}\r\n');
    addTearDown(() async {
      await unmount();
      await tester.runAsync(() => deleteWatchedFixture(directory));
    });
  }
  final WidgetTester tester;
  final directory = Directory.systemTemp.createTempSync('alula-ter07-');
  File get file => File(p.join(directory.path, 'settings.json'));
  Map get values => decodeJsonc(file.readAsStringSync()) as Map;
  late CommandService commands;
  final launched = <TerminalProfileLaunch>[];
  Future<void> mount() async {
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      sessionStore: SessionStore(path: p.join(directory.path, 'session.json')),
      layoutStore: LayoutStore(path: p.join(directory.path, 'layout.json')),
      keybindingsStore:
          KeybindingsStore(path: p.join(directory.path, 'keys.json')),
      recentHistoryPath: p.join(directory.path, 'recent.json'),
      terminalProfileProbe: _Probe(),
      onCommandServiceReady: (service) => commands = service,
      onTerminalProfileLaunch: (item) async {
        launched.add(item);
      },
    )));
    await tester.pumpAndSettle();
  }

  Future<void> unmount() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
