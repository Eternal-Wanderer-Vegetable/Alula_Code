import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final hasRuntime = File(p.join(
          'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'))
      .existsSync();

  testWidgets('automatic type acquisition follows live TS settings',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-ata-setting-');
    final workspace = Directory(p.join(scratch.path, 'project😀'))
      ..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final settingsDir = Directory(p.join(workspace.path, '.vscode'))
      ..createSync();
    final settings = File(p.join(settingsDir.path, 'settings.json'));
    void configure(Map<String, Object?> values) =>
        settings.writeAsStringSync(jsonEncode(values));

    configure({'typescript.disableAutomaticTypeAcquisition': true});
    final js = File(p.join(workspace.path, 'entry.js'))
      ..writeAsStringSync('const answer = 42;\nanswer;\n');
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'workspace': workspace.path,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 12,
            'docs': [
              {'id': 12, 'path': js.path}
            ],
          },
        ],
      });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));

    final native = AlulaCore.load();
    Future<int> generation({required bool enabled, int? previous}) async {
      Map<String, Object?>? status;
      bool reached() {
        status = native.typescript.status(12);
        return status?['alive'] == true &&
            status?['typeAcquisitionEnabled'] == enabled &&
            status?['generation'] != previous;
      }

      for (var step = 0; step < 600; step++) {
        if (reached()) break;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(reached(), isTrue,
          reason: 'expected ATA=$enabled after generation '
              '$previous, observed $status');
      return status!['generation'] as int;
    }

    final legacy = await generation(enabled: false);
    configure({
      'typescript.disableAutomaticTypeAcquisition': true,
      'js/ts.tsserver.automaticTypeAcquisition.enabled': true,
      'js/ts.tsserver.npm.path':
          p.join(workspace.path, 'ignored by window scope'),
    });
    final unified = await generation(enabled: true, previous: legacy);
    expect(native.typescript.status(12)?['typeAcquisitionInvalidNpmPath'],
        isFalse);

    configure({'js/ts.tsserver.automaticTypeAcquisition.enabled': false});
    final disabled = await generation(enabled: false, previous: unified);
    configure({});
    await generation(enabled: true, previous: disabled);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(native.typescript.status(12), isNull);
  }, skip: !hasRuntime);
}
