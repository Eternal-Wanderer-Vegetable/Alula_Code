import 'dart:io';

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_editor.dart';
import 'package:alula_app/workbench/window_chrome_configuration.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _titleStyle = WindowChromeConfiguration.titleBarStyleSetting;
const _compactFolders = 'explorer.compactFolders';
const _draft = 'unsaved 🧪\nsecond line';
final _restartPrompt = find.text('需要重启 Alula Code');
final _editor = find.byType(TextField).first;
final _commandCenter = find.byKey(const ValueKey('command-center'));
final _compactSegment = find.byWidgetPredicate((widget) {
  final key = widget.key;
  return key is ValueKey<String> &&
      key.value.startsWith('explorer-compact-segment:');
});

void main() {
  setUp(mockNativeDragDrop);

  testWidgets('parity-cfg-07 compact folders change the current Explorer',
      (tester) async {
    final fixture = _Fixture(tester);
    fixture.file('project/outer/inner/note.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('fixture');
    await fixture.open(workspace: fixture.file('project').path);
    await fixture.waitFor(() => find.text('outer').evaluate().isNotEmpty);
    await tester.tap(find.text('outer'));
    await fixture.waitFor(() => _compactSegment.evaluate().isNotEmpty);
    await fixture.showSetting(_compactFolders);
    await tester.tap(fixture.control(_compactFolders));
    await tester.pumpAndSettle();

    expect(fixture.saved[_compactFolders], false);
    expect(_compactSegment, findsNothing);
    expect(_restartPrompt, findsNothing);
    expect(fixture.restarts, 0);
  });

  testWidgets(
      'parity-cfg-07 cancel keeps the open draft and saved startup preference',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.open();
    await fixture.command('workbench.action.files.newUntitledFile');
    await tester.enterText(_editor, _draft);
    await tester.pumpAndSettle();

    await fixture.showSetting(_titleStyle);
    await fixture.chooseTitleStyle('native');
    expect(_restartPrompt, findsOneWidget);
    expect(fixture.saved[_titleStyle], 'native');
    expect(_commandCenter, findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(_restartPrompt, findsNothing);
    expect(fixture.restarts, 0);

    // A duplicate notification or a change to an immediate key must not re-prompt.
    fixture.writeSettings('{"$_titleStyle":"native","$_compactFolders":false}');
    await fixture.waitFor(() =>
        tester
            .widget<SettingsEditor>(find.byType(SettingsEditor))
            .configuration
            .forResource()
            .getValue(_compactFolders) ==
        false);
    await fixture.drainEvents();
    expect(_restartPrompt, findsNothing);
    expect(_commandCenter, findsOneWidget);
    await fixture.command('workbench.action.closeActiveEditor');
    expect(tester.widget<TextField>(_editor).controller!.text, _draft);

    await fixture.close();
    await fixture.open();
    expect(_commandCenter, findsNothing);
    expect(_restartPrompt, findsNothing);
    expect(tester.widget<TextField>(_editor).controller!.text, _draft);
  });

  testWidgets(
      'parity-cfg-07 reversion withdraws the prompt and confirmation journals before launch',
      (tester) async {
    final fixture = _Fixture(tester);
    fixture.writeSettings('{"$_titleStyle":"native"}');
    await fixture.open();
    expect(_commandCenter, findsNothing);
    await fixture.command('workbench.action.files.newUntitledFile');
    await tester.enterText(_editor, _draft);
    await tester.pumpAndSettle();

    fixture.writeSettings('{"$_titleStyle":"custom"}');
    await fixture.waitFor(() => _restartPrompt.evaluate().isNotEmpty);
    fixture.writeSettings('{"$_titleStyle":"custom","$_compactFolders":false}');
    await fixture.drainEvents();
    expect(_restartPrompt, findsOneWidget);
    fixture.writeSettings('{"$_titleStyle":"native"}');
    await fixture.waitFor(() => _restartPrompt.evaluate().isEmpty);
    expect(fixture.restarts, 0);

    fixture.writeSettings('{}');
    await fixture.waitFor(() => _restartPrompt.evaluate().isNotEmpty);
    expect(_commandCenter, findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, '重启'));
    await tester.pumpAndSettle();
    expect(fixture.restarts, 1);
    expect(fixture.journalAtRestart, _draft);
    expect(fixture.saved, isNot(contains(_titleStyle)));

    await fixture.close();
    await fixture.open();
    expect(_commandCenter, findsOneWidget);
    expect(_restartPrompt, findsNothing);
    expect(tester.widget<TextField>(_editor).controller!.text, _draft);
  });

  testWidgets('parity-cfg-07 an explicit CLI override masks the saved style',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture
        .open(arguments: [WindowChromeConfiguration.customTitleBarArgument]);
    await fixture.showSetting(_titleStyle);
    await fixture.chooseTitleStyle('native');
    expect(fixture.saved[_titleStyle], 'native');
    expect(_commandCenter, findsOneWidget);
    expect(_restartPrompt, findsNothing);
  });
}

class _Fixture {
  _Fixture(this.tester) {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await close();
      await deleteWatchedFixture(directory);
    });
  }

  final WidgetTester tester;
  final directory =
      Directory.systemTemp.createTempSync('parity-cfg-07-startup-');
  late CommandService commands;
  var restarts = 0;
  String? journalAtRestart;

  File file(String name) => File(p.join(directory.path, name));
  File get settings => file('settings.json');
  Map<String, Object?> get saved =>
      decodeJsonc(settings.readAsStringSync()) as Map<String, Object?>;

  void writeSettings(String content) =>
      settings.writeAsStringSync(content, flush: true);

  Future<void> open(
      {String? workspace, List<String> arguments = const []}) async {
    final keys = KeybindingsStore(path: file('keybindings.json').path);
    final sessionPath = file('session.json').path;
    final chrome = WindowChromeConfiguration.fromArguments(
      arguments,
      targetPlatform: TargetPlatform.windows,
      userSettingsPath: keys.userSettingsPath,
    );
    await tester.pumpWidget(MaterialApp(
      home: WindowChromeConfigurationScope(
        configuration: chrome,
        child: WorkbenchPage(
          autoFolder: workspace,
          layoutStore: LayoutStore(path: file('layout.json').path),
          sessionStore: SessionStore(path: sessionPath),
          keybindingsStore: keys,
          recentHistoryPath: file('recent.json').path,
          onCommandServiceReady: (service) => commands = service,
          restartWorkbenchWindow: () async {
            restarts++;
            final journal = SessionStore(path: sessionPath).tryLoad();
            final groups = (journal?['groups'] as List?) ?? const [];
            final documents = groups.expand((group) => group['docs'] as List);
            journalAtRestart = documents
                .map((document) => document['text'])
                .whereType<String>()
                .firstWhere((text) => text == _draft, orElse: () => '');
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Future<void> command(String id) async {
    expect(await commands.execute(id), CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
  }

  Future<void> showSetting(String key) async {
    await command('workbench.action.openSettings2');
    await tester.enterText(
        find.byKey(const ValueKey('settings-search')), '@id:$key');
    await tester.pumpAndSettle();
  }

  Finder control(String key) => find.byKey(ValueKey('settings-control-$key'));

  Future<void> chooseTitleStyle(String value) async {
    await tester.tap(control(_titleStyle));
    await tester.pumpAndSettle();
    await tester.tap(find.text(value).last);
    await tester.pumpAndSettle();
  }

  Future<void> drainEvents() async {
    for (var attempt = 0; attempt < 8; attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  Future<void> waitFor(bool Function() ready) async {
    for (var attempt = 0; attempt < 60; attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) {
        await tester.pumpAndSettle();
        return;
      }
    }
    fail('The workbench did not receive the settings change.');
  }
}
