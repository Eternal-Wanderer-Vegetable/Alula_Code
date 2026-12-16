import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/call_hierarchy.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _script = 'import { ping } from "./lib";\n'
    '/* 😀 */ export function coreTask(n: number): void {\n'
    '  ping(); ping();\n'
    '  if (n > 0) coreTask(n-1);\n'
    '}\n';
const _library = 'import { coreTask } from "./entry";\n'
    'export function ping(): void {}\n'
    'export function invoke(): void { /* 😀 */ coreTask(3); coreTask(4); }\n';

void main() {
  setUp(mockNativeDragDrop);
  final runtime = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();
  for (final mode in ['ts', 'none']) {
    testWidgets('Call hierarchy $mode uses versioned roots, edges and ranges',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-hierarchy-');
      final root = Directory(p.join(scratch.path, '修复😀'))..createSync();
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      File write(Directory parent, String name, String text) =>
          File(p.join(parent.path, name))..writeAsStringSync(text);

      String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
      final inputFile =
          write(root, mode == 'ts' ? 'entry.ts' : 'entry.txt', disk(_script));
      write(root, 'lib.ts', disk(_library));
      final callers = List.generate(
          55, (i) => 'export function caller$i() { coreTask($i); }').join('\n');
      write(root, 'many.ts',
          disk('import { coreTask } from "./entry";\n$callers'));
      write(root, 'tsconfig.json',
          '{"compilerOptions":{"module":"Preserve","moduleResolution":"Bundler","strict":true}}');
      write(
          profile,
          'settings.json',
          jsonEncode({
            'references.preferredLocation': 'view',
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
        await tester.runAsync(() => deleteWatchedFixture(scratch));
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
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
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
              offset: value.text.indexOf('coreTask') + 2)));
      await tester.pump();
      final hierarchy = find.byType(CallHierarchyPeek);
      CallHierarchyPeek view() => tester.widget<CallHierarchyPeek>(hierarchy);
      List<String> names() => hierarchy.evaluate().isEmpty
          ? []
          : view().rows.map((e) => e.name).toList();
      Future<void> openView() async {
        await execute('references-view.showCallHierarchy');
        await tester.pump();
        expect(view().sidebar, isTrue);
      }

      if (mode == 'none') {
        await openView();
        expect(view().message, '没有可用的调用层级提供程序');
        expect(view().rows, isEmpty);
        expect(commands.isEnabled('references-view.next'), false);
        expect(commands.isEnabled('references-view.removeCallItem'), false);
        expect(commands.context['reference-list.hasHistory'], false);
        return;
      }
      await until(
          () => commands.context['editorHasCallHierarchyProvider'] == true,
          'native call hierarchy');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await until(() => names().length >= 3, 'sidebar via Shift Alt H');
      expect(view().sidebar, isTrue);
      expect(commands.context['reference-list.source'], 'callHierarchy');
      expect(commands.context['references-view.callHierarchyMode'],
          'showIncoming');
      expect(commands.context['reference-list.hasHistory'], true);
      expect(commands.isEnabled('references-view.next'), true);
      expect(commands.isEnabled('references-view.showIncomingCalls'), false);
      expect(commands.isEnabled('references-view.showOutgoingCalls'), true);
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await until(
          () =>
              controller().selection.textInside(controller().text) == 'invoke',
          'F4 advances from recursive child');
      await execute('references-view.prev');
      await until(
          () =>
              controller().selection.textInside(controller().text) ==
              'coreTask',
          'previous sibling');
      await execute('references-view.refresh');
      await tester.pumpAndSettle();
      expect(view().direction, HierarchyDirection.incoming);
      expect(names().take(3), ['coreTask', 'coreTask', 'invoke']);
      expect(view().rows[2].sites, 2);
      expect(view().rows.last.more, isTrue);
      view().onOpen(view().rows.length - 1);
      await tester.pump();
      expect(names(), contains('caller54'));
      expect(view().rows.last.more, isFalse);
      view().onToggle(1);
      await until(
          () => view().rows.any((e) => e.depth == 2), 'expand recursive edge');
      expect(view().rows[2].name, 'coreTask');
      view().onToggle(1);
      await tester.pumpAndSettle();
      expect(view().rows[2].name, 'invoke');
      await tester.tap(find.byKey(const ValueKey('call-hierarchy-sites-2')));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('调用点 2'));
      await until(
          () =>
              controller().text == _library &&
              controller().selection.start == _library.lastIndexOf('coreTask'),
          'incoming second site in caller');
      expect(controller().selection.textInside(_library), 'coreTask');
      await execute('references-view.showOutgoingCalls');
      expect(names(), ['coreTask', 'coreTask', 'ping']);
      expect(view().rows[2].sites, 2);
      view().onSite!(2, 1);
      await until(
          () =>
              controller().text == _script &&
              controller().selection.start == _script.lastIndexOf('ping'),
          'outgoing second site in source');
      expect(controller().selection.textInside(_script), 'ping');
      view().onToggle(2);
      await until(() => view().rows[2].expanded == null, 'cross-file leaf');
      await tester.tap(find.byKey(const ValueKey('call-hierarchy-row-1')));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await execute('references-view.removeCallItem');
      expect(names(), ['coreTask', 'ping']);
      await execute('references-view.showIncomingCalls');
      expect(names(), contains('caller54'));
      await execute('references-view.showOutgoingCalls');
      expect(names(), ['coreTask', 'ping']);
      await tester.tap(find.byKey(const ValueKey('call-hierarchy-row-1')));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await execute('editor.refocusCallHierarchy');
      expect(names(), ['ping']);
      expect(view().message, contains('没有传出调用'));
      await execute('editor.closeCallHierarchy');
      expect(hierarchy, findsNothing);
      await execute('editor.showCallHierarchy');
      expect(view().sidebar, isFalse);
      expect(names(), ['ping']);
      await execute('editor.showIncomingCalls');
      expect(names(), ['ping', 'coreTask']);
      expect(view().rows.last.sites, 2);
      await execute('editor.closeCallHierarchy');
      await openView();
      await execute('references-view.clear');
      await tester.pumpAndSettle();
      expect(hierarchy, findsNothing);
      expect(commands.context['reference-list.hasHistory'], true);
      await execute('references-view.refind');
      await tester.pumpAndSettle();
      expect(view().sidebar, isTrue);
      expect(commands.context['reference-list.source'], 'callHierarchy');
      await tester.tap(find.byKey(const ValueKey('call-hierarchy-row-1')),
          buttons: 2);
      await tester.pumpAndSettle();
      expect(find.text('显示传出调用'), findsOneWidget);
      expect(find.text('显示传入调用'), findsOneWidget);
      await tester.tap(find.text('显示传出调用'));
      await until(
          () =>
              view().direction == HierarchyDirection.outgoing &&
              names().first == 'coreTask',
          'reroot selected item');
      await execute('references-view.clear');
      await execute('references-view.clearHistory');
      expect(commands.context['reference-list.hasHistory'], false);
      expect(inputFile.readAsBytesSync(), utf8.encode(disk(_script)));
    },
        skip: mode == 'ts' && !runtime,
        variant: const TargetPlatformVariant({TargetPlatform.windows}));
  }

  test('TS spans keep UTF-16 columns and reject malformed or reversed edges',
      () {
    final file = p.absolute('😀.ts');
    final column = '/* 😀 */ '.length;
    final span = {
      'start': {'line': 2, 'offset': column + 1},
      'end': {'line': 2, 'offset': column + 4}
    };
    final item = {
      'file': file,
      'name': 'foo',
      'kind': 'function',
      'span': span,
      'selectionSpan': span
    };
    final result = typeScriptHierarchyResult(
        9,
        [
          {
            'to': item,
            'fromSpans': [
              span,
              {'start': span['end'], 'end': span['start']}
            ]
          },
          {
            'to': {...item, 'selectionSpan': {}},
            'fromSpans': [span]
          },
        ],
        direction: HierarchyDirection.outgoing);
    expect(result.version, 9);
    final site = result.entries.single.fromRanges.single;
    expect(site.start.line, 1);
    expect(site.start.character, column);
    expect(site.end.character, column + 3);
  });
}
