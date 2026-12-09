import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_editor.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _settingsUi = 'workbench.action.openSettings2';
const _fontSize = 'editor.fontSize';
const _tabSize = 'editor.tabSize';
const _userSettings = 'profile/nested/settings.json';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets(
      'parity-cfg-07 user UI and external saves update the open consumer',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount();
    await fixture.command(_settingsUi);
    expect(fixture.configuration.user, isEmpty);
    await fixture.external(_userSettings, 'write', [
      jsonEncode({_fontSize: 15})
    ]);
    await fixture.until(() => fixture.value(_fontSize) == 15);

    final control =
        find.byKey(const ValueKey('settings-control-editor.fontSize'));
    await tester.enterText(control, '19');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(fixture.value(_fontSize), 19);
    expect(
        jsonDecode(fixture.file(_userSettings).readAsStringSync())[_fontSize],
        19);

    await fixture.external(_userSettings, 'write', [
      jsonEncode({_fontSize: 24}),
      jsonEncode({_fontSize: 26}),
    ]);
    await fixture.until(
      () => fixture.value(_fontSize) == 26,
      check: () => expect(fixture.value(_fontSize), isIn([19, 26])),
    );
    expect(tester.widget<TextField>(control).controller!.text, '26');

    await fixture.external(_userSettings, 'write', ['{"editor.fontSize":']);
    await fixture.drain();
    expect(fixture.value(_fontSize), 26);

    await fixture.external(_userSettings, 'delete');
    await fixture.until(() => fixture.configuration.user.isEmpty);
    await fixture.external(_userSettings, 'replace', [
      jsonEncode({_fontSize: 32})
    ]);
    await fixture.until(() => fixture.value(_fontSize) == 32);
  });

  testWidgets(
      'parity-cfg-07 consecutive normal JSON saves publish the final workspace value',
      (tester) async {
    final fixture = _Fixture(tester);
    fixture.write('project/.vscode/settings.json', {_tabSize: 3});
    await fixture.mount(workspace: 'project');
    await fixture.command(_settingsUi);
    expect(fixture.value(_tabSize), 3);
    await fixture.command('workbench.action.openWorkspaceSettingsFile');

    for (final size in [5, 7]) {
      tester.testTextInput.enterText(jsonEncode({_tabSize: size}));
      await tester.pump();
      await fixture.command(saveFileCommandId, settle: false);
    }
    await fixture.command(_settingsUi);
    expect(fixture.value(_tabSize), 7);
    expect(
      jsonDecode(fixture
          .file('project/.vscode/settings.json')
          .readAsStringSync())[_tabSize],
      7,
    );
  });

  testWidgets(
      'parity-cfg-07 external root changes stay scoped across workspace replacement',
      (tester) async {
    final fixture = _Fixture(tester);
    fixture.write('left/.vscode/settings.json', {_tabSize: 5});
    fixture.write('right/.vscode/settings.json', {_tabSize: 8});
    fixture.file('left/left-only.txt').writeAsStringSync('left');
    fixture.file('right/right-only.txt').writeAsStringSync('right');
    final first =
        fixture.manifest('first/project.code-workspace', ['left', 'right'], 4);
    final second =
        fixture.manifest('second/project.code-workspace', ['right'], 10);
    await fixture.mount(workspace: 'first/project.code-workspace');
    await fixture.command(_settingsUi);

    final left = localFileUri(fixture.file('left/left-only.txt').path);
    final right = localFileUri(fixture.file('right/right-only.txt').path);
    expect(fixture.value(_tabSize, left), 5);
    expect(fixture.value(_tabSize, right), 8);
    expect(find.text('left-only.txt'), findsOneWidget);
    expect(find.text('right-only.txt'), findsOneWidget);

    await fixture.external('left/.vscode/settings.json', 'replace', [
      jsonEncode({
        _tabSize: 9,
        'files.exclude': {'left-only.txt': true}
      })
    ]);
    await fixture.until(
      () => fixture.value(_tabSize, left) == 9,
      check: () => expect(fixture.value(_tabSize, right), 8),
    );
    expect(find.text('left-only.txt'), findsNothing);
    expect(find.text('right-only.txt'), findsOneWidget);
    await fixture.external('left/.vscode/settings.json', 'delete');
    await fixture.until(() => fixture.value(_tabSize, left) == 4);
    expect(find.text('left-only.txt'), findsOneWidget);

    await fixture.external('first/project.code-workspace', 'replace', [
      jsonEncode({
        ...first,
        'settings': {_tabSize: 6}
      }),
    ]);
    await fixture.until(() => fixture.value(_tabSize, left) == 6);
    await fixture.external('first/project.code-workspace', 'delete');
    await fixture.until(() => fixture.configuration.workspace.isEmpty);
    expect(fixture.value(_tabSize, right), 8);
    await fixture.external(
        'first/project.code-workspace', 'replace', [jsonEncode(first)]);
    await fixture.until(() => fixture.value(_tabSize, left) == 4);

    // Leave a change queued on the old root before opening another workspace.
    await fixture.external('left/.vscode/settings.json', 'replace', [
      jsonEncode({_tabSize: 77})
    ]);
    final opening = fixture.commands.execute('workbench.action.openWorkspace');
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '.code-workspace 路径'),
        fixture.file('second/project.code-workspace').path);
    await tester.tap(find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
    expect(await opening, CommandExecutionStatus.executed);
    await fixture.command(_settingsUi);
    expect(fixture.value(_tabSize, left), 10);
    expect(fixture.value(_tabSize, right), 8);

    await fixture.external('first/project.code-workspace', 'replace', [
      jsonEncode({
        ...first,
        'settings': {_tabSize: 99}
      }),
    ]);
    await fixture.external('second/project.code-workspace', 'replace', [
      jsonEncode({
        ...second,
        'settings': {_tabSize: 11}
      }),
    ]);
    await fixture.until(
      () => fixture.value(_tabSize, left) == 11,
      check: () {
        expect(fixture.value(_tabSize, left), isIn([10, 11]));
        expect(fixture.value(_tabSize, right), 8);
      },
    );
    expect(fixture.configuration.rootForResource(left), isNull);
  });
}

class _Fixture {
  _Fixture(this.tester) {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await deleteWatchedFixture(directory);
    });
    file('write.dart').writeAsStringSync(r'''
import 'dart:io';

void main(List<String> args) {
  final file = File(args[0]);
  switch (args[1]) {
    case 'write':
      file.parent.createSync(recursive: true);
      for (final value in args.skip(2)) {
        file.writeAsStringSync(value, flush: true);
      }
    case 'replace':
      File('${file.path}.replacement')
        ..writeAsStringSync(args[2], flush: true)
        ..renameSync(file.path);
    case 'delete':
      file.deleteSync();
  }
}
''');
  }

  final WidgetTester tester;
  final directory = Directory.systemTemp.createTempSync('alula-cfg07-');
  late CommandService commands;

  File file(String name) => File(p.join(directory.path, name));

  void write(String name, Object contents) {
    file(name)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(contents));
  }

  Map<String, Object> manifest(String name, List<String> roots, int size) {
    final contents = <String, Object>{
      'folders': [
        for (final root in roots) {'path': '../$root'}
      ],
      'settings': {_tabSize: size},
    };
    write(name, contents);
    return contents;
  }

  Future<void> mount({String? workspace}) async {
    final session = SessionStore(path: file('session.json').path);
    session.save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace == null ? null : file(workspace).path,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: file('layout.json').path),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: file('profile/nested/keys.json').path),
        recentHistoryPath: file('recent.json').path,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
  }

  WorkspaceConfiguration get configuration =>
      tester.widget<SettingsEditor>(find.byType(SettingsEditor)).configuration;

  Object? value(String key, [String? resource]) =>
      configuration.forResource(resource).getValue(key);

  Future<void> command(String id, {bool settle = true}) async {
    expect(await commands.execute(id), CommandExecutionStatus.executed);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> external(String path, String operation,
      [List<String> values = const []]) async {
    final flutter = Platform.environment['FLUTTER_ROOT'];
    final dart = flutter == null
        ? 'dart'
        : p.join(flutter, 'bin', 'cache', 'dart-sdk', 'bin',
            Platform.isWindows ? 'dart.exe' : 'dart');
    final result = await tester.runAsync(() => Process.run(
          dart,
          [file('write.dart').path, file(path).path, operation, ...values],
        ));
    expect(result?.exitCode, 0, reason: '${result?.stderr}');
  }

  Future<void> drain() async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> until(bool Function() done, {void Function()? check}) async {
    for (var i = 0; i < 150; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
      check?.call();
      if (done()) return;
    }
    fail(
        'The open Settings editor did not receive the expected configuration.');
  }
}
