import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_defaults.dart';
import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/workbench/explorer_file_nesting.dart';
import 'package:alula_app/workbench/explorer_view_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const windows = ConfigurationDefaults(ConfigurationPlatform.windows);
  const linux = ConfigurationDefaults(ConfigurationPlatform.linux);
  const mac = ConfigurationDefaults(ConfigurationPlatform.macOS);

  for (final (host, defaults) in [('win32', windows), ('linux', linux)]) {
    test('parity-cfg-01-registry $host matches every scoped registry row', () {
      final lines = File(
        '../docs/diagnostics/2026-12-07-p07/cfg-01-inventory.ndjson',
      ).readAsLinesSync();
      final expectedKeys = <String>{};
      for (final line in lines.skip(1)) {
        final row = jsonDecode(line) as Map<String, dynamic>;
        final key = row['key'] as String;
        final schema = row['platform']['host'][host] as Map<String, dynamic>;
        if (row['kind'] == 'override') {
          if (row['decision'] == 'included' && schema['state'] == 'observed') {
            expect(defaults.getValue(key), schema['value'], reason: key);
          }
          continue;
        }
        if (row['decision'] != 'included' ||
            schema['visible'] != true && schema['experiment'] == null) {
          expect(defaults.lookup(key), isNull, reason: key);
          continue;
        }
        expectedKeys.add(key);
        final setting = defaults.lookup(key);
        expect(setting, isNotNull, reason: key);
        expect(setting!.type, schema['type'], reason: '$key type');
        expect(defaults.getValue(key), schema['default'], reason: '$key value');
      }
      expect(defaults.keys, unorderedEquals(expectedKeys));
    });
  }

  test('parity-cfg-01-values distinguishes defaults, explicit null and missing',
      () {
    expect(windows.getValue('explorer.compactFolders'), isTrue);
    expect(windows.getValue('explorer.sortOrder'), 'default');
    expect(windows.getValue('debug.javascript.autoAttachFilter'), 'disabled');
    expect(windows.getValue('editor.rulers'), isEmpty);
    expect(windows.getValue('files.exclude'), containsPair('**/.git', true));
    final gitPath = windows.lookup('git.path');
    expect(gitPath, isNotNull);
    expect(gitPath!.type, ['string', 'null', 'array']);
    expect(gitPath.value, isNull);
    expect(windows.lookup('missing.setting'), isNull);
    expect(windows.getValue('missing.setting'), isNull);
    expect(windows.getValue('missing.setting', languageId: 'markdown'), isNull);
  });

  test('parity-cfg-01-platform-defaults uses the desktop host and source gates',
      () {
    expect(windows.getValue('editor.fontFamily'),
        "Consolas, 'Courier New', monospace");
    expect(linux.getValue('editor.fontFamily'), "'Droid Sans Mono', monospace");
    expect(mac.getValue('editor.fontFamily'),
        "Menlo, Monaco, 'Courier New', monospace");
    expect(mac.getValue('editor.fontSize'), 12);
    expect(
        mac.getValue('terminal.integrated.rightClickBehavior'), 'selectWord');
    expect(mac.getValue('workbench.hover.delay'), 1500);
    expect(mac.getValue('window.nativeTabs'), isFalse);
    expect(windows.lookup('window.nativeTabs'), isNull);
    expect(linux.lookup('window.nativeTabs'), isNull);
    expect(mac.lookup('window.menuBarVisibility'), isNull);
    expect(mac.getValue('window.systemColorTheme'), 'default');
    expect(windows.lookup('editor.selectionClipboard'), isNull);
    expect(linux.getValue('editor.selectionClipboard'), isTrue);
    expect(mac.lookup('editor.selectionClipboard'), isNull);
    for (final defaults in [windows, linux, mac]) {
      expect(
          defaults.lookup('terminal.integrated.profiles.osx')?.type, 'object');
      expect(defaults.lookup('terminal.integrated.profiles.windows')?.type,
          'object');
    }
  });

  test('parity-cfg-01-contributions merges and protects shared JSON values',
      () {
    const key = 'editor.quickSuggestions';
    final base = linux.getValue(key) as Map<String, Object?>;
    final json =
        linux.getValue(key, languageId: 'json') as Map<String, Object?>;
    expect(json, {...base, 'strings': true});
    expect(() => json['strings'] = false, throwsUnsupportedError);
    expect(linux.getValue(key), base);
    expect(linux.getValue(key, languageId: 'json'), json);
    expect(linux.getValue(key, languageId: 'unknown'), base);
    expect(linux.getValue('editor.wordWrap'), 'off');
    expect(linux.getValue('editor.wordWrap', languageId: 'markdown'), 'on');
    expect(linux.getValue('editor.insertSpaces', languageId: 'go'), isFalse);
    expect(linux.getValue('files.eol', languageId: 'shellscript'), '\n');

    final commit = linux.getValue('[git-commit]') as Map<String, Object?>;
    final rulers = commit['editor.rulers'] as List<Object?>;
    expect(() => commit.clear(), throwsUnsupportedError);
    expect(() => rulers.clear(), throwsUnsupportedError);
    expect(linux.getValue('editor.rulers', languageId: 'git-commit'), [50, 72]);
    expect(linux.getValue('editor.rulers'), isEmpty);
    final hosts = linux.getValue('terminal.integrated.profiles.osx')
        as Map<String, Object?>;
    final profile = hosts['bash'] as Map<String, Object?>;
    expect(() => profile.clear(), throwsUnsupportedError);
    expect(() => (profile['args'] as List<Object?>).add('-i'),
        throwsUnsupportedError);
    expect(profile['args'], ['-l']);
    final autoRevealType =
        linux.lookup('explorer.autoReveal')!.type as List<Object?>;
    expect(() => autoRevealType.clear(), throwsUnsupportedError);
  });

  test('parity-cfg-01-explorer applies defaults and preserves overrides', () {
    const overrides = {
      'files.exclude': {'**/.git': false},
      'explorer.autoRevealExclude': {'**/node_modules': false},
      'explorer.fileNesting.enabled': true,
    };
    bool hasSibling(String _) => false;
    const defaults = ConfigurationLayers();
    const settings = ConfigurationLayers(user: overrides);
    final defaultRules = ExplorerFolderRules(defaults);
    final customRules = ExplorerFolderRules(settings);
    expect(defaultRules.excludes('.git', '.git', hasSibling), isTrue);
    expect(customRules.excludes('.git', '.git', hasSibling), isFalse);
    expect(customRules.excludes('.svn', '.svn', hasSibling), isTrue);
    final root = Directory.systemTemp.path;
    final nodeModules = '$root${Platform.pathSeparator}node_modules';
    expect(ExplorerRevealExcludes(defaults).matches(nodeModules, root), isTrue);
    expect(
        ExplorerRevealExcludes(settings).matches(nodeModules, root), isFalse);
    final nesting = ExplorerFileNesting(settings, caseSensitive: true);
    expect(nesting.group(['example.ts', 'example.js'], root), {
      'example.ts': ['example.js'],
    });
  });
}
