import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/definition_peek.dart';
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

const _script = '/* 😀 */ export interface TaskPort { run(): void }\n';
const _library = 'import { TaskPort } from "./entry";\n'
    'export class Runner implements TaskPort { run() {} }\n'
    'export const task: TaskPort = new Runner();\n';

void main() {
  setUp(mockNativeDragDrop);
  final runtime = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();
  for (final mode in ['ts', 'none', 'injected']) {
    testWidgets(
        'References view $mode supports independent queries and navigation',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-refview-');
      final root = Directory(p.join(scratch.path, '修复😀'))..createSync();
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      File write(Directory parent, String name, String text) =>
          File(p.join(parent.path, name))..writeAsStringSync(text);

      String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
      final inputFile =
          write(root, mode == 'ts' ? 'entry.ts' : 'entry.txt', disk(_script));
      final library = write(root, 'lib.ts', disk(_library));
      write(root, 'tsconfig.json',
          '{"compilerOptions":{"module":"Preserve","moduleResolution":"Bundler","strict":true}}');
      write(
          profile,
          'settings.json',
          jsonEncode({
            'editor.quickSuggestions': false,
            'editor.tabSize': 2,
            'js/ts.tsserver.automaticTypeAcquisition.enabled': false,
            'js/ts.preferences.quoteStyle': 'double',
          }));
      final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
      await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await deleteWatchedFixture(scratch, tester: tester);
      });
      final session = SessionStore(path: p.join(profile.path, 'session.json'))
        ..save({
          'v': 1,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 435001,
              'docs': [
                {'id': 435001, 'path': inputFile.path}
              ],
            },
          ],
        });
      tester.view.physicalSize = const Size(1540, 1120);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final delayed = Completer<ReferencesResult?>();
      var count = 0;
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() =>
          messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          referencesRequest: mode != 'injected'
              ? null
              : (id, offset, version, include) async {
                  count++;
                  if (count == 1) return delayed.future;
                  return ReferencesResult(
                      version: version,
                      targets: count == 2
                          ? []
                          : [
                              for (var i = 0; i < 512; i++)
                                DefinitionTarget(
                                    uri: library.uri.toString(),
                                    line: i,
                                    character: 0,
                                    endLine: i,
                                    endCharacter: 1),
                            ]);
                },
          useDesktopStartupEditor: true,
          workspaceTrustStore: trust,
          onCommandServiceReady: (service) => commands = service,
          layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
          sessionStore: session,
          keybindingsStore:
              KeybindingsStore(path: p.join(profile.path, 'keys.json')),
          recentHistoryPath: p.join(profile.path, 'recent.json'),
        ),
      ));

      Future<void> until(bool Function() condition, String reason) async {
        for (var pass = 0; !condition() && pass < 620; pass++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(condition(), isTrue, reason: reason);
      }

      Future<void> execute(String id) async {
        CommandExecutionStatus? status;
        final result = commands.execute(id).then((value) => status = value);
        await until(() => status != null, id);
        expect(await result, CommandExecutionStatus.executed);
      }

      final editor = find.byType(RustTextInputField).first;
      final editable = find
          .descendant(of: editor, matching: find.byType(EditableText))
          .first;
      TextEditingController controller() =>
          tester.widget<EditableText>(editable).controller;
      AlulaDoc document() =>
          tester.widget<RustTextInputField>(editor).inputWindow.document;
      final view = find.byKey(const ValueKey('references-view.tree'));
      Finder row(String text) =>
          find.descendant(of: view, matching: find.textContaining(text));
      Future<void> action(String name) => execute('references-view.$name');
      await until(() => editable.evaluate().isNotEmpty, 'open source');
      if (mode == 'ts') {
        await until(
            () =>
                document().core.typescript.status(document().id)?['alive'] ==
                true,
            'real TS server');
      }
      await tester.showKeyboard(editable);
      final value = controller().value;
      tester.testTextInput.updateEditingValue(value.copyWith(
          selection: TextSelection.collapsed(
              offset: value.text.indexOf('TaskPort') + 2)));
      await tester.pump();
      if (mode == 'none') {
        await action('findReferences');
        expect(row('没有可用的引用提供程序'), findsOneWidget);
        expect(commands.context['reference-list.hasHistory'], false);
        expect(tester.widget<Focus>(view).focusNode!.hasFocus, isTrue);
        return;
      }
      if (mode == 'injected') {
        final pending = commands.execute('references-view.findReferences');
        await until(
            () => view.evaluate().isNotEmpty && count == 1, 'pending request');
        await action('clear');
        await pending;
        delayed.complete(
            ReferencesResult(version: document().version, targets: [
          DefinitionTarget(uri: inputFile.uri.toString(), line: 0, character: 0)
        ]));
        await tester.pumpAndSettle();
        expect(commands.context['reference-list.hasHistory'], false);
        await action('find');
        expect(row('未找到引用'), findsOneWidget);
        await action('findReferences');
        expect(row('512 处引用'), findsOneWidget);
        final list = find.descendant(of: view, matching: find.byType(ListView));
        await tester.drag(list, const Offset(0, -16000));
        await tester.pumpAndSettle();
        expect(row('512, 1:'), findsOneWidget);
        library.deleteSync();
        await tester.tap(row('512, 1:'));
        await until(
            () => row('目标文件已移除').evaluate().isNotEmpty, 'missing target');
        expect(row('处引用'), findsNothing);
        expect(commands.context['reference-list.hasResult'], false);
        final sibling = Directory(p.join(scratch.path, 'other'))..createSync();
        final switching = commands.execute('file.openFolder');
        await tester.pumpAndSettle();
        await tester.enterText(
            find.byWidgetPredicate(
                (w) => w is TextField && w.decoration?.labelText == '文件夹路径'),
            sibling.path);
        await tester.tap(find.widgetWithText(FilledButton, '打开'));
        await tester.pumpAndSettle();
        await until(() => view.evaluate().isEmpty, 'workspace switch');
        expect(await switching, CommandExecutionStatus.executed);
        await action('tree.focus');
        expect(row('尚未查找引用'), findsOneWidget);
        expect(commands.context['reference-list.hasHistory'], false);
        return;
      }
      await until(() => commands.context['editorHasReferenceProvider'] == true,
          'native TS');
      await execute('editor.action.referenceSearch.trigger');
      await until(
          () => find.byType(DefinitionPeek).evaluate().isNotEmpty, 'Peek');
      expect(tester.widget<DefinitionPeek>(find.byType(DefinitionPeek)).entries,
          hasLength(4));
      expect(view, findsNothing);
      await execute('closeReferenceSearch');
      await tester.showKeyboard(editable);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f12);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await until(() => row('4 处引用').evaluate().isNotEmpty,
          'sidebar via Shift Alt F12');
      expect(find.byType(DefinitionPeek), findsNothing);
      expect(tester.widget<Focus>(view).focusNode!.hasFocus, isTrue);
      expect(row('entry.ts'), findsOneWidget);
      expect(row('lib.ts'), findsOneWidget);
      expect(commands.context['reference-list.source'],
          'vscode.executeReferenceProvider');
      await tester.tap(row('entry.ts'), buttons: 2);
      await tester.pumpAndSettle();
      expect(find.text('复制路径'), findsOneWidget);
      await tester.tapAt(const Offset(1200, 900));
      await tester.pumpAndSettle();
      await tester.tap(row('1, ${_script.indexOf('TaskPort') + 1}:'),
          buttons: 2);
      await tester.pumpAndSettle();
      expect(find.text('复制路径'), findsNothing);
      expect(find.text('复制全部'), findsOneWidget);
      await tester.tapAt(const Offset(1200, 900));
      await tester.pumpAndSettle();
      await action('copyPath');
      expect(copied, p.normalize(inputFile.path));
      await action('copy');
      expect(copied,
          '1, ${_script.indexOf('TaskPort') + 1}: ${_script.substring(_script.indexOf('TaskPort') - 21).trimRight()}');
      await action('copyAll');
      expect(copied, contains('entry.ts\n  1, '));
      expect(copied, contains('\n\nlib.ts\n  1, 10: import { TaskPort }'));
      expect(copied, contains('3, 20: export const task: TaskPort'));
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await until(
          () =>
              controller().text == _library &&
              controller().selection.textInside(_library) == 'TaskPort',
          'next to import');
      await action('prev');
      expect(controller().selection.textInside(_script), 'TaskPort');
      await action('removeReferenceItem');
      expect(row('3 处引用'), findsOneWidget);
      await action('refresh');
      expect(row('4 处引用'), findsOneWidget);
      await tester.tap(row('lib.ts'));
      await tester.pump();
      await action('copyPath');
      expect(copied, p.normalize(library.path));
      await action('removeReferenceItem');
      expect(row('1 处引用'), findsOneWidget);
      await action('findImplementations');
      expect(row('1 处实现'), findsOneWidget);
      expect(commands.context['reference-list.source'],
          'vscode.executeImplementationProvider');
      await action('clear');
      expect(row('TaskPort'), findsNWidgets(2));
      final history = commands.execute('references-view.pickFromHistory');
      final picker = find.byKey(const ValueKey('quick-input'));
      await until(() => picker.evaluate().isNotEmpty, 'history picker');
      final pick = find.descendant(
          of: picker,
          matching: find.textContaining('引用 ·', findRichText: true));
      await tester.tap(pick.first);
      await until(
          () => row('4 处引用').evaluate().isNotEmpty, 'history reruns provider');
      await history;
      await action('clear');
      await action('refind');
      expect(row('4 处引用'), findsOneWidget);
      await action('clearHistory');
      expect(row('尚未查找引用'), findsOneWidget);
      expect(commands.context['reference-list.hasHistory'], false);
      expect(inputFile.readAsBytesSync(), utf8.encode(disk(_script)));
    },
        skip: mode == 'ts' && !runtime,
        variant: const TargetPlatformVariant({TargetPlatform.windows}));
  }
}
