import 'package:alula_app/configuration/configuration_defaults.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/settings_json_schema.dart';
import 'package:flutter_test/flutter_test.dart';

const _defaults = ConfigurationDefaults(ConfigurationPlatform.windows);
const _user = SettingsJsonSchema(SettingsDocumentScope.user, _defaults);
const _workspace =
    SettingsJsonSchema(SettingsDocumentScope.workspace, _defaults);
const _file =
    SettingsJsonSchema(SettingsDocumentScope.workspaceFile, _defaults);
const _folder = SettingsJsonSchema(SettingsDocumentScope.folder, _defaults);

List<SettingsCompletion> complete(SettingsJsonSchema schema, String marked) =>
    schema.complete(marked.replaceFirst('¦', ''), marked.indexOf('¦'));

Object? apply(String marked, SettingsCompletion item) => decodeJsonc(
    marked.replaceFirst('¦', '').replaceRange(item.start, item.end, item.text));

void main() {
  test('parity-cfg-04-key edits partial keys and preserves existing values',
      () {
    const draft = '\uFEFF{\r\n  // 😀\r\n  "editor.wordW¦": "on",\r\n}';
    final chosen = complete(_user, draft)
        .singleWhere((item) => item.label == 'editor.wordWrap');
    expect(chosen.start, draft.indexOf('"editor'));
    expect(chosen.text, '"editor.wordWrap"');
    expect(apply(draft, chosen), {'editor.wordWrap': 'on'});

    const empty = '{\r\n  // 😀\r\n  "editor.wordW¦",\r\n}';
    final insertion = complete(_user, empty)
        .singleWhere((item) => item.label == 'editor.wordWrap');
    expect(apply(empty, insertion), {'editor.wordWrap': 'off'});
    expect(complete(_user, '{// editor.word¦\r\n}'), isEmpty);
    expect(complete(_user, '{/* editor.word¦ */}'), isEmpty);
    expect(
        complete(_user, '{ "editor.wordWrap": "on", "editor.wordW¦" }')
            .any((item) => item.label == 'editor.wordWrap'),
        isFalse);
  });

  test(
      'parity-cfg-04-enum suggests and applies registered values during typing',
      () {
    const source = '{"editor.wordWrap": "¦"}';
    final values = complete(_user, source);
    expect(values.map((item) => item.label),
        ['"off"', '"on"', '"wordWrapColumn"', '"bounded"']);
    expect(apply(source, values[1]), {'editor.wordWrap': 'on'});
    expect(complete(_user, '{"editor.wordWrap": ¦').map((item) => item.label),
        contains('"on"'));
    expect(
        complete(_user, '{"editor.wordWrap": "off¦"}')
            .map((item) => item.label),
        contains('"on"'));
  });

  test('parity-cfg-04-scopes project workspace, folder and language contexts',
      () {
    expect(complete(_user, '{"window.openFolders¦"}').single.label,
        'window.openFoldersInNewWindow');
    expect(complete(_workspace, '{"window.openFolders¦"}'), isEmpty);
    expect(complete(_folder, '{"workbench.colorTh¦"}'), isEmpty);
    expect(complete(_workspace, '{"workbench.colorTh¦"}').single.label,
        'workbench.colorTheme');
    expect(
        complete(_file,
                '{"folders":[],"settings":{"[markdown][plaintext]":{"editor.wordW¦",},},}')
            .map((item) => item.label),
        contains('editor.wordWrap'));
    expect(
        complete(_file,
            '{"folders":[],"settings":{"[markdown]":{"workbench.colorTh¦",},},}'),
        isEmpty);
    expect(
        complete(_file, '{"folders":[],"tasks":{"editor.wordW¦",}}'), isEmpty);
    expect(complete(_file, '{"folders":[],"sett¦"}').single.label, 'settings');
  });

  test('parity-cfg-04-diagnostics distinguish property and value regions', () {
    const source = '\uFEFF{\r\n'
        '  "folders": [], "tasks": {"editor.tabSize":"wide"},\r\n'
        '  "settings": { /* 😀 */ "editor.tabSize": "wide",\r\n'
        '    "git.githubAuthentication": true,\r\n'
        '    "window.openFoldersInNewWindow": "on",\r\n'
        '    "[markdown]": {"workbench.colorTheme":"Dark 2026",},\r\n'
        '    "editor.wordWrap": "never",\r\n'
        '  },\r\n}';
    final markers = _file.diagnostics(source);
    expect(markers.map((item) => item.code),
        ['type', 'deprecated', 'scope', 'scope', 'enum']);
    expect(markers.map((item) => item.severity), [2, 2, 4, 4, 2]);
    expect(source.substring(markers[0].start, markers[0].end), '"wide"');
    expect(markers[0].start, source.lastIndexOf('"wide"'));
    expect(source.substring(markers[1].start, markers[1].end),
        '"git.githubAuthentication": true');
    expect(source.substring(markers[2].start, markers[2].end),
        '"window.openFoldersInNewWindow": "on"');
    expect(_workspace.diagnostics('{"workbench.colorTheme":"Dark 2026"}'),
        isEmpty);
    expect(
        _folder.diagnostics('{"workbench.colorTheme":"Dark 2026"}').single.code,
        'scope');
    expect(_user.diagnostics('{/*😀*/"editor.tabSize":4,}'), isEmpty);
  });
}
