import 'dart:async';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/recent_history_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _setting = 'security.workspace.trust.untrustedFiles';
final _open = find.byKey(const ValueKey('untrusted-files-open'));
final _newWindow = find.byKey(const ValueKey('untrusted-files-new-window'));
final _remember = find.byKey(const ValueKey('untrusted-files-remember'));

void main() {
  setUp(mockNativeDragDrop);

  testWidgets(
      'parity-cfg-17 cancels before touching the dirty editor or history',
      (tester) async {
    final fixture = await _Fixture.create(tester);
    // Both the trusted folder and the untrusted folder try to set the user key.
    fixture.writeFolderSetting(fixture.root, 'open');
    fixture.writeFolderSetting(fixture.outsideRoot, 'open');
    await fixture.mount();
    await fixture.pickFile(fixture.inside);
    expect(_remember, findsNothing);
    tester.testTextInput.enterText('unsaved 🐙');
    await tester.pumpAndSettle();
    expect(fixture.activeText, 'unsaved 🐙');

    await fixture.pickFile(fixture.outside);
    expect(_remember, findsOneWidget);
    await tester.tap(_remember);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(fixture.activeText, 'unsaved 🐙');
    expect(File(fixture.inside).readAsStringSync(), 'inside');
    expect(fixture.recents.load().files.map((entry) => entry.path),
        [fixture.inside]);
    expect(fixture.launched, isEmpty);
    expect(fixture.settings.existsSync(), isFalse);

    await fixture.pickFile(fixture.trustedOutside);
    expect(_remember, findsNothing);
    expect(fixture.activeText, 'trusted outside');
    await fixture.pickFile(fixture.inside);
    expect(fixture.activeText, 'unsaved 🐙');
    await fixture.unmount();
  });

  testWidgets('parity-cfg-17 keeps an unchecked Open choice for its workspace',
      (tester) async {
    final fixture = await _Fixture.create(tester);
    await fixture.mount();
    await fixture.pickFile(fixture.outside);
    await tester.tap(_open);
    await tester.pumpAndSettle();
    expect(fixture.activeText, 'outside');
    expect(fixture.settings.existsSync(), isFalse);
    await fixture.openRecent(fixture.secondOutside);
    expect(fixture.activeText, 'second outside');
    expect(_remember, findsNothing);

    await fixture.unmount();
    await fixture.mount();
    await fixture.pickFile(fixture.outside);
    expect(_remember, findsNothing);
    expect(fixture.activeText, 'outside');

    await fixture.openWorkspace(fixture.otherTrustedRoot);
    await fixture.pickFile(fixture.outside);
    expect(_remember, findsOneWidget);
    await tester.tap(_newWindow);
    await tester.pumpAndSettle();
    expect(fixture.launched.single.path, fixture.outside);
    expect(fixture.activeText, isNull);
    expect(fixture.settings.existsSync(), isFalse);

    await fixture.openWorkspace(fixture.root);
    await fixture.pickFile(fixture.secondOutside);
    expect(_remember, findsNothing);
    expect(fixture.activeText, 'second outside');
    await fixture.unmount();
  });

  for (final choice in ['open', 'newWindow']) {
    testWidgets('parity-cfg-17 remembers $choice in User across restart',
        (tester) async {
      final fixture = await _Fixture.create(tester);
      fixture.settings.writeAsStringSync('{\n  // Keep this comment.\n}\n');
      fixture.writeFolderSetting(
          fixture.otherTrustedRoot, choice == 'open' ? 'newWindow' : 'open');
      await fixture.mount();
      await fixture.pickFile(fixture.inside);
      tester.testTextInput.enterText('still dirty');
      await tester.pumpAndSettle();
      await fixture.pickFile(fixture.outside);
      await tester.tap(_remember);
      await tester.tap(choice == 'open' ? _open : _newWindow);
      await tester.pumpAndSettle();
      expect(fixture.settings.readAsStringSync(),
          contains('"$_setting": "$choice"'));
      expect(fixture.settings.readAsStringSync(),
          contains('// Keep this comment.'));
      await fixture.pickFile(fixture.inside);
      expect(fixture.activeText, 'still dirty');
      expect(File(fixture.inside).readAsStringSync(), 'inside');

      await fixture.unmount();
      await fixture.mount(folder: fixture.otherTrustedRoot, newSession: true);
      await fixture.openRecent(fixture.secondOutside);
      expect(_remember, findsNothing);
      if (choice == 'open') {
        expect(fixture.launched, isEmpty);
        expect(fixture.activeText, 'second outside');
      } else {
        expect(fixture.launched.map((entry) => entry.path),
            [fixture.outside, fixture.secondOutside]);
        expect(fixture.activeText, isNull);
      }
      await fixture.unmount();
    });
  }

  testWidgets('parity-cfg-17 loose-file window starts and restores restricted',
      (tester) async {
    final fixture = await _Fixture.create(tester);
    fixture.settings.writeAsStringSync('{"$_setting":"newWindow"}');
    await fixture.mount(startupFile: fixture.outside, empty: true);
    expect(fixture.activeText, 'outside');
    await fixture.openRecent(fixture.secondOutside);
    expect(fixture.activeText, 'second outside');
    expect(fixture.launched, isEmpty);

    await fixture.unmount();
    await fixture.mount(empty: true);
    await fixture.pickFile(fixture.outside);
    expect(fixture.activeText, 'outside');
    expect(fixture.launched, isEmpty);
    expect(_remember, findsNothing);
    await fixture.unmount();
  });
}

class _Fixture {
  _Fixture(this.tester, this.scratch);

  static Future<_Fixture> create(WidgetTester tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-loose-files');
    final fixture = _Fixture(tester, scratch);
    addTearDown(() => deleteWatchedFixture(scratch));
    fixture._write(fixture.inside, 'inside');
    fixture._write(fixture.trustedOutside, 'trusted outside');
    fixture._write(fixture.outside, 'outside');
    fixture._write(fixture.secondOutside, 'second outside');
    Directory(fixture.otherTrustedRoot).createSync();
    await tester.runAsync(() => fixture.trust.setTrustForPaths(
          [
            fixture.root,
            fixture.otherTrustedRoot,
            p.dirname(fixture.trustedOutside)
          ],
          trusted: true,
        ));
    fixture.snapshot = (await tester.runAsync(fixture.trust.load))!;
    return fixture;
  }

  final WidgetTester tester;
  final Directory scratch;
  late CommandService commands;
  late final WorkspaceTrustSnapshot snapshot;
  final launched = <RecentHistoryEntry>[];

  String get root => p.join(scratch.path, 'first');
  String get otherTrustedRoot => p.join(scratch.path, 'other');
  String get outsideRoot => p.join(scratch.path, 'first-untrusted');
  String get inside => p.join(root, 'inside.txt');
  String get outside => p.join(outsideRoot, 'outside.txt');
  String get secondOutside => p.join(outsideRoot, 'outside2.txt');
  String get trustedOutside => p.join(scratch.path, 'trusted', 'outside.txt');
  File get settings => File(p.join(scratch.path, 'settings.json'));
  late final trust =
      WorkspaceTrustStore(applicationDataDirectory: scratch.path);
  late final recents =
      RecentHistoryStore(path: p.join(scratch.path, 'recents.json'));

  String? get activeText {
    final input = find.byType(RustTextInputField);
    return input.evaluate().isEmpty
        ? null
        : tester
            .widget<RustTextInputField>(input)
            .inputWindow
            .document
            .resync()
            .content;
  }

  void _write(String path, String text) {
    File(path)
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  void writeFolderSetting(String folder, String choice) {
    _write(
        p.join(folder, '.vscode', 'settings.json'), '{"$_setting":"$choice"}');
  }

  Future<void> mount({
    String? folder,
    String? startupFile,
    bool newSession = false,
    bool empty = false,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        useDesktopStartupEditor: true,
        autoFolder: empty ? null : folder ?? root,
        startupFile: startupFile,
        workspaceTrustStore: _LoadedTrust(scratch.path, snapshot),
        workspaceWindowLauncher: (entry,
            {List<String>? additionalFiles}) async {
          launched.add(entry);
        },
        keybindingsStore:
            KeybindingsStore(path: p.join(scratch.path, 'keys.json')),
        layoutStore: LayoutStore(path: p.join(scratch.path, 'layout.json')),
        sessionStore: SessionStore(
            path: p.join(
          scratch.path,
          newSession ? 'another-session.json' : 'session.json',
        )),
        recentHistoryPath: recents.path,
        onCommandServiceReady: (value) => commands = value,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> pickFile(String path) async {
    unawaited(commands.execute('workbench.action.files.openFile'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextField)), path);
    await tester.tap(find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
  }

  Future<void> openRecent(String path) async {
    unawaited(commands
        .execute('file.openRecent', arguments: {'path': path, 'kind': 'file'}));
    await tester.pumpAndSettle();
  }

  Future<void> openWorkspace(String path) async {
    await commands.execute('file.openRecent',
        arguments: {'path': path, 'kind': 'workspace'});
    await tester.pumpAndSettle();
  }

  Future<void> unmount() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}

class _LoadedTrust extends WorkspaceTrustStore {
  _LoadedTrust(String path, this.snapshot)
      : super(applicationDataDirectory: path);

  final WorkspaceTrustSnapshot snapshot;

  @override
  Future<WorkspaceTrustSnapshot> load() => SynchronousFuture(snapshot);
}
