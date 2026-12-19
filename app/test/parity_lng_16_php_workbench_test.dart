import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final runtime = File(p.join(
        'native',
        'tsserver',
        Platform.isWindows ? 'node.exe' : 'node',
      )).existsSync() &&
      Directory(p.join('..', 'scripts', 'html-language-server', 'node_modules'))
          .existsSync();
  testWidgets('PHP workbench shows built-in docs and live signature ranges',
      (tester) async {
    const original = '<span>strlen</span>\n<?php\n"😀"; strl\n'
        r'$local = $_S;'
        '\n'
        r'$value = substr("😀,a", strlen("a,b"), );'
        '\n';
    final scratch = Directory.systemTemp.createTempSync('alula-php-ui-');
    final workspace = Directory(p.join(scratch.path, '项目😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final disk = '\ufeff${original.replaceAll('\n', '\r\n')}';
    final source = File(p.join(workspace.path, 'mixed.php'))
      ..writeAsStringSync(disk);
    final missingPhp = p.join(scratch.path, 'missing-php.exe');
    final settings = File(p.join(workspace.path, '.vscode', 'settings.json'));
    settings.parent.createSync(recursive: true);
    void configure(bool enabled) => settings.writeAsStringSync(jsonEncode({
          'php.suggest.basic': enabled,
          'php.validate.executablePath': missingPhp,
          'editor.quickSuggestions': false,
          'editor.wordBasedSuggestions': 'off',
        }));
    configure(true);
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    const id = 454201;
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': id,
            'docs': [
              {'id': id, 'path': source.path}
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1540, 1040);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    late CommandService commands;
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
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    Future<void> until(bool Function() condition, String reason) async {
      for (var attempt = 0; !condition() && attempt < 400; attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 18));
      }
      expect(condition(), isTrue, reason: reason);
    }

    Future<void> execute(String command) async {
      CommandExecutionStatus? status;
      final pending = commands.execute(command).then((value) => status = value);
      await until(() => status != null, command);
      expect(await pending, CommandExecutionStatus.executed);
    }

    final core = AlulaCore.load();
    final editor = find.byType(RustTextInputField).first;
    final editable =
        find.descendant(of: editor, matching: find.byType(EditableText)).first;
    AlulaDoc active() =>
        tester.widget<RustTextInputField>(editor).inputWindow.document;
    Future<void> caret(String marker) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.showKeyboard(editable);
      final value = tester.widget<EditableText>(editable).controller.value;
      final index = value.text.indexOf(marker);
      expect(index, isNonNegative);
      tester.testTextInput.updateEditingValue(value.copyWith(
        selection: TextSelection.collapsed(offset: index + marker.length),
      ));
      await tester.pump();
    }

    bool ready() =>
        core.lsp
            .workspaceStatus(workspace.path, family: WorkspaceLspFamily.php)
            .state ==
        'ready';
    await until(
        () =>
            editor.evaluate().isNotEmpty &&
            active().id == id &&
            ready() &&
            core.lsp.completionProvider(id).supported,
        'start bundled PHP without its interpreter');
    expect(File(missingPhp).existsSync(), isFalse);
    final initial = core.runtime.processSnapshot().where((row) =>
        row.kind == 'languageServer' &&
        p.equals(row.workspace ?? '', workspace.path));
    expect(initial, hasLength(1));
    final workerPid = initial.single.rootPid;

    Finder row(String label) => find.byWidgetPredicate((widget) =>
        widget is ListTile &&
        widget.title is Text &&
        (widget.title as Text).data == label);
    await caret('"😀"; strl');
    await execute('editor.completion');
    await until(
        () => row('strlen').evaluate().isNotEmpty, 'complete a PHP function');
    await tester.tap(row('strlen'));
    await until(() => active().resync().content.contains('"😀"; strlen'),
        'apply the UTF-16 range after the Emoji');
    await execute('editor.undo');
    await until(
        () => active().resync().content == original, 'undo the completion');
    await caret(r'$local = $_S');
    await execute('editor.completion');
    await until(() => row(r'$_SERVER').evaluate().isNotEmpty,
        'offer superglobal variable');

    await caret('<span>str');
    await execute('editor.action.showHover');
    final documentation =
        find.textContaining('Get string length', findRichText: true);
    await until(() => documentation.evaluate().isNotEmpty,
        'stock PHP hover covers the mixed HTML text');
    await caret(r'$value = substr("😀,a", strlen("a,b"), ');
    await execute('editor.action.triggerParameterHints');
    final signature = find.byKey(const ValueKey('signature-label'));
    await until(
        () => signature.evaluate().isNotEmpty, 'show the outer signature');
    final span = tester.widget<Text>(signature).textSpan! as TextSpan;
    expect(
        span.children!
            .cast<TextSpan>()
            .where((part) => part.style?.fontWeight == FontWeight.bold)
            .single
            .text,
        contains(r'$length'));

    final hoverOffset = original.indexOf('strlen') + 3;
    Future<void> waitForSetting(bool enabled) async {
      for (var attempt = 0; attempt < 70; attempt++) {
        await tester.pump(const Duration(milliseconds: 80));
        final result = await tester.runAsync(
            () => core.lsp.hover(id, hoverOffset, isCurrent: () => true));
        if ((result != null) == enabled) return;
      }
      fail('PHP basic suggestions did not become $enabled');
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    configure(false);
    await waitForSetting(false);
    await caret('"😀"; strl');
    await execute('editor.completion');
    await tester.pump(const Duration(milliseconds: 200));
    expect(row('strlen'), findsNothing);
    configure(true);
    await waitForSetting(true);
    await execute('editor.completion');
    await until(
        () => row('strlen').evaluate().isNotEmpty, 'restore PHP suggestions');
    expect(
        core.runtime.processSnapshot().any((row) => row.rootPid == workerPid),
        isTrue);
    expect(source.readAsBytesSync(), utf8.encode(disk));

    await tester.pumpWidget(const SizedBox.shrink());
    await until(
        () =>
            !ready() &&
            core.runtime
                .processSnapshot()
                .every((row) => row.rootPid != workerPid),
        'release the PHP worker when the workbench closes');
  }, skip: !runtime);
}
