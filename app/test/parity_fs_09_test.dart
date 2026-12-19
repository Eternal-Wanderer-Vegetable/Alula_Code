import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/recent_history_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/window_open_routing.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test(
      'parity-fs-09 matches dialog and Recent routing across desktop platforms',
      () {
    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    ]) {
      for (final source in WindowOpenSource.values) {
        for (final kind in RecentHistoryKind.values) {
          bool opens(Object? setting, [WindowOpenDisposition? disposition]) =>
              opensInNewWorkbenchWindow(
                setting: setting,
                kind: kind,
                source: source,
                platform: platform,
                disposition: disposition ?? WindowOpenDisposition.configured,
              );

          expect(opens(null), isFalse);
          expect(opens('off'), isFalse);
          expect(opens('on'), isTrue);
          expect(opens('invalid'), isFalse);
          expect(
            opens('default'),
            platform != TargetPlatform.macOS &&
                source == WindowOpenSource.recent &&
                kind == RecentHistoryKind.file,
          );
          expect(opens('on', WindowOpenDisposition.reuse), isFalse);
          expect(opens('off', WindowOpenDisposition.newWindow), isTrue);
        }
      }
    }
  });

  testWidgets(
      'dialog cancel keeps the window and recents, configured file opens '
      'reuse the empty window or launch from the single-file window',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount();
    final initial = fixture.recent.load();
    await fixture.pick(
        'workbench.action.files.openFile', fixture.firstFile.path,
        cancel: true);
    expect(fixture.activeText, isNull);
    expect(fixture.recent.load().isEmpty, initial.isEmpty);

    fixture.settings.writeAsStringSync('''
      {
        // A URL in another setting must survive JSONC parsing.
        "example": "https://example.com/a?b=c",
        "window.openFilesInNewWindow": "default",
        "security.workspace.trust.untrustedFiles": "open",
      }
    ''');
    await fixture.pick(
        'workbench.action.files.openFile', fixture.firstFile.path);
    expect(fixture.activeText, 'first 🐙\n');
    expect(fixture.recent.load().files.single.path, fixture.firstFile.path);

    fixture.settings.writeAsStringSync(
        '{"window.openFilesInNewWindow":"on","security.workspace.trust.untrustedFiles":"open"}');
    await fixture.pick(
        'workbench.action.files.openFile', fixture.secondFile.path);
    expect(fixture.launched.single.path, fixture.secondFile.path);
    expect(fixture.activeText, 'first 🐙\n');
    expect(fixture.recent.load().files.single.path, fixture.firstFile.path);
    await fixture.unmount();
  });

  testWidgets('folder open honors reuse, new window and same-folder focus',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount(startupFile: fixture.firstFile.path);
    expect(fixture.activeText, 'first 🐙\n');
    await fixture.pick('file.openFolder', fixture.first.path);
    expect(fixture.activeText, isNull);
    expect(fixture.recent.load().workspaces.single.path, fixture.first.path);

    fixture.settings
        .writeAsStringSync('{"window.openFoldersInNewWindow":"on"}');
    await fixture.pick('file.openFolder', fixture.second.path, cancel: true);
    expect(fixture.launched, isEmpty);
    expect(fixture.recent.load().workspaces.single.path, fixture.first.path);
    await fixture.pick('file.openFolder', fixture.first.path);
    expect(fixture.launched, isEmpty);
    await fixture.pick('file.openFolder', fixture.second.path);
    expect(fixture.launched.single.path, fixture.second.path);
    expect(fixture.recent.load().workspaces.single.path, fixture.first.path);
    await tester.pump(const Duration(milliseconds: 550));
    expect(fixture.session.tryLoad()?['workspace'], fixture.first.path);
    await fixture.unmount();
  });

  testWidgets('dirty folder reuse can be cancelled before changing root or MRU',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount(autoFolder: fixture.first.path);
    await fixture.pick(
        'workbench.action.files.openFile', fixture.firstFile.path);
    tester.testTextInput.enterText('unsaved 🐙');
    await tester.pumpAndSettle();
    expect(fixture.activeText, 'unsaved 🐙');

    final opening = fixture.commands.execute('file.openFolder');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        fixture.second.path);
    await tester.tap(find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor-close-dirty-dialog')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('editor-close-cancel')));
    await tester.pumpAndSettle();
    await opening;
    expect(fixture.activeText, 'unsaved 🐙');
    expect(fixture.recent.load().workspaces.single.path, fixture.first.path);
    expect(
        fixture.firstFile.readAsBytesSync(), utf8.encode('\uFEFFfirst 🐙\r\n'));
    await fixture.unmount();
  });

  testWidgets('restarted windows reopen shared recents and honor modifiers',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount(autoFolder: fixture.first.path);
    await fixture.pick(
        'workbench.action.files.openFile', fixture.firstFile.path);
    await fixture.unmount();

    await fixture.mount(newSession: true);
    expect(fixture.activeText, isNull);
    final showing = fixture.commands.execute('file.openRecent');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await showing;
    expect(fixture.activeText, isNull);

    final platform = defaultTargetPlatform;
    await fixture.openRecent(
      fixture.firstFile.path,
      modifier: platform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft,
    );
    expect(fixture.launched.single.path, fixture.firstFile.path);
    expect(fixture.activeText, isNull);

    fixture.settings.writeAsStringSync(
        '{"window.openFilesInNewWindow":"on","security.workspace.trust.untrustedFiles":"open"}');
    await fixture.openRecent(fixture.firstFile.path,
        modifier: LogicalKeyboardKey.altLeft);
    expect(fixture.launched, hasLength(1));
    expect(fixture.activeText, 'first 🐙\n');
    await fixture.openRecent(fixture.first.path);
    expect(fixture.recent.load().workspaces.single.path, fixture.first.path);
    expect(fixture.activeText, isNull);
    await fixture.unmount();
  });
}

class _Fixture {
  _Fixture(this.tester) {
    root = Directory.systemTemp.createTempSync('alula-fs-09-');
    first = Directory(p.join(root.path, 'first workspace'))..createSync();
    second = Directory(p.join(root.path, 'second workspace'))..createSync();
    firstFile = File(p.join(first.path, 'first.txt'))
      ..writeAsStringSync('\uFEFFfirst 🐙\r\n');
    secondFile = File(p.join(second.path, 'second.txt'))
      ..writeAsStringSync('second');
    settings = File('${root.path}/settings.json')
      ..writeAsStringSync('{"security.workspace.trust.untrustedFiles":"open"}');
    recent = RecentHistoryStore(path: '${root.path}/recent.json');
    session = SessionStore(path: '${root.path}/session.json');
    addTearDown(() => root.deleteSync(recursive: true));
  }

  final WidgetTester tester;
  late final Directory root;
  late final Directory first;
  late final Directory second;
  late final File firstFile;
  late final File secondFile;
  late final File settings;
  late final RecentHistoryStore recent;
  late final SessionStore session;
  late CommandService commands;
  final launched = <RecentHistoryEntry>[];

  String? get activeText {
    final editor = find.byType(RustTextInputField);
    return editor.evaluate().isEmpty
        ? null
        : tester
            .widget<RustTextInputField>(editor)
            .inputWindow
            .document
            .resync()
            .content;
  }

  Future<void> mount({
    String? autoFolder,
    String? startupFile,
    bool newSession = false,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        useDesktopStartupEditor: true,
        autoFolder: autoFolder,
        startupFile: startupFile,
        workspaceWindowLauncher: (entry, {additionalFiles}) async =>
            launched.add(entry),
        recentHistoryPath: recent.path,
        keybindingsStore:
            KeybindingsStore(path: '${root.path}/keybindings.json'),
        layoutStore: LayoutStore(path: '${root.path}/layout.json'),
        sessionStore: newSession
            ? SessionStore(path: '${root.path}/restarted-session.json')
            : session,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> pick(String command, String path, {bool cancel = false}) async {
    final picking = commands.execute(command);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        path);
    await tester.tap(cancel
        ? find.widgetWithText(TextButton, '取消')
        : find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
    await picking;
  }

  Future<void> openRecent(String path, {LogicalKeyboardKey? modifier}) async {
    final showing = commands.execute('file.openRecent');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey('quick-input')),
            matching: find.byType(TextField)),
        p.basename(path));
    await tester.pumpAndSettle();
    if (modifier != null) await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    if (modifier != null) await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
    await showing;
  }

  Future<void> unmount() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}
