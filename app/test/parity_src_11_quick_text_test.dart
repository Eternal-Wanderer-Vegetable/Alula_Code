import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  final fixture = jsonDecode(
      File('../tools/vscode-parity/fixtures/src-11/quick-text.json')
          .readAsStringSync()) as Map<String, dynamic>;
  final needle = fixture['query'] as String;
  final alternative = fixture['requery'] as String;
  final files = (fixture['files'] as Map).cast<String, String>();

  testWidgets(
      'SRC-11 previews, opens and transfers literal searches and cancels workers',
      (tester) async {
    mockNativeDragDrop();
    final temp = Directory.systemTemp.createTempSync('alula-src11-test-');
    final root = Directory(p.join(temp.path, 'workspace'))..createSync();
    for (final file in files.entries) {
      File(p.join(root.path, file.key)).writeAsStringSync(file.value);
    }
    tester.view.physicalSize = const Size(1360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final workers = <Process>[];
    final exited = <int, int>{};
    addTearDown(() async {
      for (final worker in workers) {
        if (!exited.containsKey(worker.pid)) worker.kill();
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temp.delete(recursive: true));
    });
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
        autoLsp: false,
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(temp.path, 'keys.json')),
        onCommandServiceReady: (value) => commands = value,
        searchProcessStarter: (exe, args, {workingDirectory}) async {
          if (exe == 'rg' &&
              args.contains('--json') &&
              args.any((arg) => arg.contains('hold-worker'))) {
            final worker = await Process.start(
              'node',
              ['-e', 'setInterval(() => {}, 1000)'],
              workingDirectory: workingDirectory,
            );
            workers.add(worker);
            worker.exitCode.then((code) => exited[worker.pid] = code);
            return worker;
          }
          return Process.start(exe, args, workingDirectory: workingDirectory);
        },
      ),
    ));

    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 200 && !condition(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(condition(), isTrue);
    }

    final panel = find.byKey(const ValueKey('quick-input'));
    final field = find.descendant(of: panel, matching: find.byType(TextField));
    TextField input() => tester.widget<TextField>(field);
    final editor = find.byType(RustTextInputField);
    RustTextInputField view() => tester.widget<RustTextInputField>(editor);
    Future<void> findQuick(String query) async {
      await tester.enterText(field, '%$query');
      await tester.pump();
    }

    await tester.pump(const Duration(milliseconds: 600));
    await commands.execute('workbench.action.quickOpen',
        arguments: p.join(root.path, 'origin.txt'));
    await waitFor(() =>
        find.byKey(const ValueKey('qi-origin.txt')).evaluate().isNotEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await waitFor(
        () => panel.evaluate().isEmpty && editor.evaluate().isNotEmpty);
    expect(view().inputWindow.text, files['origin.txt']);

    await commands.execute('workbench.action.quickOpen');
    await waitFor(() => field.evaluate().isNotEmpty);
    await findQuick(needle);
    await waitFor(() =>
        field.evaluate().length == 1 &&
        input().decoration?.hintText == '跨文件快速搜索');
    await waitFor(() => view().inputWindow.text.contains('prefix'));
    expect(input().focusNode!.hasPrimaryFocus, isTrue);
    expect(view().inputWindow.initialValue.selection.baseOffset, 7);
    expect(view().inputWindow.initialValue.selection.extentOffset, 15);
    final secondMatch = find.byKey(ValueKey('qi-repeat $needle here'));
    await waitFor(() => secondMatch.evaluate().isNotEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await waitFor(
        () => view().inputWindow.initialValue.selection.baseOffset == 30);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await waitFor(
        () => panel.evaluate().isEmpty && view().focusNode!.hasPrimaryFocus);
    expect(view().inputWindow.initialValue.selection.extentOffset, 38);

    await commands.execute('workbench.action.quickTextSearch');
    await waitFor(() => field.evaluate().isNotEmpty);
    await findQuick('hold-worker-one');
    await waitFor(() => workers.length == 1);
    await findQuick(alternative);
    await waitFor(() =>
        exited.containsKey(workers.first.pid) &&
        view().inputWindow.text.contains('alt'));
    expect(exited[workers.first.pid], isNot(0));
    await findQuick('hold-worker-two');
    await waitFor(() => workers.length == 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await waitFor(
        () => panel.evaluate().isEmpty && exited.containsKey(workers.last.pid));
    expect(exited[workers.last.pid], isNot(0));
    expect(view().inputWindow.text,
        files['a-matches.txt']!.replaceAll('\r\n', '\n'));
    expect(view().inputWindow.initialValue.selection.extentOffset, 38);

    await commands.execute('workbench.action.quickTextSearch');
    await waitFor(() => field.evaluate().isNotEmpty);
    await findQuick(alternative);
    await waitFor(() => view().inputWindow.text.contains('alt'));
    await tester.tap(find.byKey(const ValueKey('quick-search-transfer')));
    final searchTerm = find.byKey(const ValueKey('search-input'));
    await waitFor(() =>
        panel.evaluate().isEmpty &&
        searchTerm.evaluate().isNotEmpty &&
        find.text('z-alternate.txt').evaluate().isNotEmpty);
    expect(tester.widget<TextField>(searchTerm).controller!.text, alternative);
    expect(view().inputWindow.text.contains('repeat'), isTrue);
  }, skip: !_available('rg') || !_available('node'));
}

bool _available(String executable) {
  try {
    return Process.runSync(executable, ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
