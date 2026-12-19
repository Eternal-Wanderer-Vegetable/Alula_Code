import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_editor.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:alula_app/workbench/workspace_trust_editor.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;
import 'package:alula_app/workbench/desktop_window.dart';

import 'helpers/native_drag_drop.dart';

const _styles = 'markdown.styles';
const _allowedCharacters = 'editor.unicodeHighlight.allowedCharacters';
const _trustEnabled = 'security.workspace.trust.enabled';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets(
      'parity-cfg-17 refreshes an open Settings editor on grant and revocation',
      (tester) async {
    final scratch =
        Directory.systemTemp.createTempSync('alula-cfg-17-settings');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final profile = p.join(scratch.path, 'profile');
    final left = p.join(scratch.path, 'left');
    final right = p.join(scratch.path, 'right');
    final manifest = p.join(scratch.path, 'example.code-workspace');
    final store = WorkspaceTrustStore(applicationDataDirectory: profile);
    final fixture = jsonDecode(File(
      '../tools/vscode-parity/fixtures/cfg-17/restricted-settings.json',
    ).readAsStringSync()) as Map<String, dynamic>;
    final workspace = fixture['workspace'] as Map<String, dynamic>;
    final folders = fixture['folders'] as Map<String, dynamic>;
    void write(String path, Object? data) {
      File(path)
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode(data));
    }

    final settingsPath = p.join(profile, 'settings.json');
    final folderPath = p.join(left, '.vscode', 'settings.json');
    write(settingsPath, fixture['user']);
    write(folderPath, folders['left']);
    write(p.join(right, '.vscode', 'settings.json'), folders['right']);
    write(manifest, {
      'folders': [
        {'path': 'left'},
        {'path': 'right'}
      ],
      _trustEnabled: false,
      'settings': workspace,
    });
    final originalManifest = File(manifest).readAsStringSync();
    final originalFolder = File(folderPath).readAsStringSync();
    final session = SessionStore(path: p.join(profile, 'session.json'));
    session.save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});

    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: manifest,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(profile, 'layout.json')),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: p.join(profile, 'keys.json')),
        recentHistoryPath: p.join(profile, 'recent.json'),
        workspaceTrustStore: store,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
    expect(await commands.execute('workbench.action.openSettings2'),
        CommandExecutionStatus.executed);
    await tester.pumpAndSettle();

    final editor = find.byType(SettingsEditor, skipOffstage: false);
    final sameEditor = tester.element(editor);
    ConfigurationLayers layers() => tester
        .widget<SettingsEditor>(editor)
        .configuration
        .forResource(localFileUri(p.join(left, 'readme.md')));

    void expectRestricted() {
      expect(layers().inspect(_styles).source, ConfigurationLayer.user);
      expect(layers().getValue(_styles), ['user.css']);
      expect(layers().getValue(_allowedCharacters, languageId: 'markdown'),
          {'u': true});
      expect(layers().getValue('editor.tabSize', languageId: 'markdown'), 9);
      expect(layers().getValue(_trustEnabled, languageId: 'markdown'), true);
    }

    Future<void> until(bool Function() reached) async {
      for (var attempt = 0; attempt < 80 && !reached(); attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(reached(), isTrue);
      await tester.pumpAndSettle();
    }

    expectRestricted();
    final management = commands.execute(manageWorkspaceTrustCommandId);
    await until(() => find.text('当前工作区未受信任').evaluate().isNotEmpty);
    await tester.tap(find.text('信任当前工作区'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '信任'));
    await until(() => find.text('当前工作区受信任').evaluate().isNotEmpty);
    expect(layers().inspect(_styles).source, ConfigurationLayer.folder);
    expect(layers().getValue(_styles), ['left.css']);
    expect(layers().getValue(_allowedCharacters, languageId: 'markdown'),
        {'u': true, 'w': true, 'f': true});

    await tester.tap(find.byMaterialTooltip('关闭信任管理'));
    await tester.pumpAndSettle();
    expect(await management, CommandExecutionStatus.executed);
    expect(tester.element(editor), same(sameEditor));

    // A grant revoked by another window is reloaded when this one regains focus.
    final workbench =
        tester.state(find.byType(WorkbenchPage)) as WindowListener;
    workbench.onWindowBlur();
    await tester.runAsync(() => store.setTrust(right, trusted: false));
    workbench.onWindowFocus();
    await until(
        () => layers().inspect(_styles).source == ConfigurationLayer.user);
    expectRestricted();
    expect(tester.element(editor), same(sameEditor));
    expect(File(manifest).readAsStringSync(), originalManifest);
    expect(File(folderPath).readAsStringSync(), originalFolder);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
