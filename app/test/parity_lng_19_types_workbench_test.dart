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
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _script = '#pragma once\n'
    'struct Interface { virtual void run() = 0; };\n'
    'struct Base {};\n'
    '/* 😀 */ struct Service : public Base, public Interface {};\n';
const _left = '#include "service.hpp"\n'
    'namespace west { struct Twin : public Service { void run() override {} }; }\n';
const _right = '#include "../left/service.hpp"\n'
    'namespace east { /* 😀 */ struct Twin : public Service { void run() override {} }; }\n'
    'struct Leaf : public east::Twin {};\n';

void main() {
  setUp(mockNativeDragDrop);
  final clangd = Platform.environment['ALULA_TEST_CLANGD'];
  for (final native in [false, true]) {
    testWidgets(
        native
            ? 'clangd supplies inheritance across workspace roots'
            : 'missing type provider disables the tree and leaves explicit Peek empty',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-hierarchy-');
      final root = Directory(p.join(scratch.path, '修复😀'))..createSync();
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      File write(Directory parent, String name, String text) =>
          File(p.join(parent.path, name))..writeAsStringSync(text);

      String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
      final left = Directory(p.join(root.path, 'left'))..createSync();
      final right = Directory(p.join(root.path, 'right'))..createSync();
      final workspace = write(
          root,
          'hierarchy.code-workspace',
          jsonEncode({
            'folders': [
              {'path': 'left'},
              {'path': 'right'}
            ]
          }));
      final inputFile = write(left, 'service.hpp', disk(_script));
      final west = write(left, 'west.cpp', disk(_left));
      final east = write(right, 'east.cpp', disk(_right));
      write(
          root,
          'compile_commands.json',
          jsonEncode([
            for (final file in [west, east])
              {
                'directory': root.path,
                'file': file.path,
                'arguments': ['clang++', '-std=c++17', '-c', file.path]
              }
          ]));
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
          'workspaceFile': workspace.path,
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
          autoFolder: workspace.path,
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
        await tester.pumpAndSettle();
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
      await tester.showKeyboard(editable);
      final value = controller().value;
      tester.testTextInput.updateEditingValue(value.copyWith(
          selection: TextSelection.collapsed(
              offset: value.text.indexOf('Service') + 2)));
      await tester.pump();
      final hierarchy = find.byType(CallHierarchyPeek);
      CallHierarchyPeek view() => tester.widget<CallHierarchyPeek>(hierarchy);
      List<String> names() => hierarchy.evaluate().isEmpty
          ? []
          : view().rows.map((e) => e.name).toList();
      const open = 'references-view.showTypeHierarchy';
      const up = 'references-view.showSupertypes';
      const down = 'references-view.showSubtypes';
      const remove = 'references-view.removeTypeItem';
      final caret = controller().selection;
      expect(commands.isEnabled(open), false);
      expect(commands.isEnabled(up), false);
      expect(commands.isEnabled(down), false);
      expect(commands.isEnabled(remove), false);
      if (!native) {
        await execute('editor.showTypeHierarchy');
        expect(view().message, '没有可用的类型层级提供程序');
        expect(view().rows, isEmpty);
        await execute('editor.closeTypeHierarchy');
        expect(controller().selection, caret);
        return;
      }
      final doc = document();
      final lsp = doc.core.lsp;
      lsp.start(doc.id, root.path, [
        clangd!,
        '-j=2',
        '--background-index',
        '--clang-tidy=false',
        '--offset-encoding=utf-16',
        '--compile-commands-dir=${root.path}'
      ]);
      addTearDown(() => lsp.shutdownWorkspace(root.path));
      lsp.setUri(doc.id, inputFile.uri.toString());
      lsp.didOpen(doc.id, languageId: 'cpp');
      await until(
          () => commands.isEnabled(open), 'actual typeHierarchyProvider');
      await execute(open);
      await tester.pump();
      for (var i = 0; i < 25 && names().length < 3; i++) {
        await execute('editor.closeTypeHierarchy');
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 150)));
        await execute(open);
        await tester.pump();
      }
      expect(view().sidebar, true);
      expect(view().direction, HierarchyDirection.subtypes);
      expect(names(), ['Service', 'Twin', 'Twin'], reason: view().message);
      expect(commands.context['reference-list.source'], 'typeHierarchy');
      expect(commands.context['reference-list.hasHistory'], true);
      expect(commands.isEnabled('references-view.next'), true);
      expect(commands.isEnabled('references-view.removeCallItem'), false);
      await tester.tap(find.byKey(const ValueKey('type-hierarchy-row-1')),
          buttons: 2);
      await tester.pumpAndSettle();
      expect(find.text('显示父类型'), findsOneWidget);
      expect(find.text('显示子类型'), findsOneWidget);
      await tester.tapAt(const Offset(1200, 900));
      await tester.pumpAndSettle();
      expect(view().rows[1].detail, contains('west.cpp'));
      expect(view().rows[2].detail, contains('east.cpp'));
      expect(commands.isEnabled(up), true);
      expect(commands.isEnabled(down), false);
      view().onToggle(2);
      await until(
          () => names().contains('Leaf'), 'east::Twin inherits further');
      await execute(up);
      expect(names(), ['Service', 'Interface', 'Base']);
      expect(
          commands.context['references-view.typeHierarchyMode'], 'supertypes');
      await execute(down);
      expect(names(), ['Service', 'Twin', 'Twin', 'Leaf']);
      expect(controller().selection, caret);
      await execute(remove);
      expect(names(), ['Service', 'Twin', 'Leaf']);
      view().onOpen(1);
      await until(
          () =>
              controller().text == _right &&
              controller().selection.textInside(_right) == 'Twin',
          'exact provider selection');
      expect(controller().selection.start, _right.indexOf('Twin'));
      expect(view().sidebar, true);
      await execute('editor.closeTypeHierarchy');
      await execute(navigateBackCommandId);
      expect(controller().text, _script);
      expect(controller().selection, caret);
      await execute(open);
      expect(view().direction, HierarchyDirection.subtypes);
      expect(names(), ['Service', 'Twin', 'Twin']);
      await execute('editor.refocusTypeHierarchy');
      expect(names().first, 'Twin');
      expect(controller().text, _left);
      await execute('editor.closeTypeHierarchy');
      await execute(navigateBackCommandId);
      expect(controller().selection, caret);
      await execute('editor.showTypeHierarchy');
      expect(view().sidebar, false);
      await execute('editor.showSupertypes');
      await execute('editor.closeTypeHierarchy');
      await execute(open);
      expect(view().direction, HierarchyDirection.supertypes);
      expect(names(), ['Service', 'Interface', 'Base']);
      await execute('references-view.refresh');
      expect(names(), ['Service', 'Interface', 'Base']);
      await execute('references-view.next');
      expect(controller().selection.textInside(controller().text), 'Base');
      await execute('references-view.prev');
      expect(controller().selection.textInside(controller().text), 'Interface');
      await execute('references-view.clear');
      expect(commands.isEnabled('references-view.next'), false);
      await execute('references-view.refind');
      expect(names(), ['Service', 'Interface', 'Base']);
      await execute('editor.closeTypeHierarchy');
      lsp.shutdownWorkspace(root.path);
      await until(() => !commands.isEnabled(open), 'capability removed');
      expect(inputFile.readAsBytesSync(), utf8.encode(disk(_script)));
      expect(west.readAsBytesSync(), utf8.encode(disk(_left)));
      expect(east.readAsBytesSync(), utf8.encode(disk(_right)));
    },
        skip: native && (clangd == null || !File(clangd).existsSync()),
        variant: const TargetPlatformVariant({TargetPlatform.windows}));
  }
}
