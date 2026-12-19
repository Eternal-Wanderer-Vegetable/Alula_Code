import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/context_keys.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;
import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final data = jsonDecode(
      File('../tools/vscode-parity/fixtures/lng-20-refmap.json')
          .readAsStringSync()) as Map;
  final rows = (data['rows'] as List).cast<Map>();
  test(
      'pinned 21 commands, 40 menu rows and four shortcuts have distinct owners',
      () {
    expect(rows.map((row) => row['command']).toSet(), hasLength(21));
    final menus = [
      for (final row in rows)
        for (final menu in row['menus']) (row['command'], menu)
    ];
    expect(menus, hasLength(40));
    expect(menus.map((item) => jsonEncode([item.$1, item.$2])).toSet(),
        hasLength(40));
    final context = ContextKeyService();
    addTearDown(context.dispose);
    for (final (id, menu) in menus) {
      final when = menu['when'] as String;
      final name = (id as String).split('.').last;
      final item = switch (name) {
        'removeCallItem' ||
        'showOutgoingCalls' ||
        'showIncomingCalls' =>
          'call-item',
        'removeTypeItem' || 'showSupertypes' || 'showSubtypes' => 'type-item',
        'refind' => 'history-item',
        'copyPath' => 'file-item',
        _ => 'reference-item',
      };
      context.setValues({
        'view': data['tree'],
        'viewItem': item,
        'reference-list.isActive': true,
        'reference-list.hasHistory': true,
        'reference-list.hasResult': name != 'clearHistory',
        'reference-list.source':
            item == 'call-item' ? 'callHierarchy' : 'typeHierarchy',
        'references-view.callHierarchyMode':
            name == 'showOutgoingCalls' ? 'showIncoming' : 'showOutgoing',
        'references-view.typeHierarchyMode':
            name == 'showSubtypes' ? 'supertypes' : 'subtypes',
        'editorHasCallHierarchyProvider': true,
        'editorHasTypeHierarchyProvider': true,
        'editorHasReferenceProvider': true,
        'editorHasImplementationProvider': true,
      });
      expect(context.matches(when), when != 'never', reason: '$id $when');
      if (menu['menu'] == 'view/item/context') {
        context.setValue('viewItem', 'unrelated-item');
        expect(context.matches(when), false, reason: '$id wrong item');
      }
      context.setValues({
        'view': 'other',
        'reference-list.isActive': false,
        'reference-list.hasResult': false,
        'editorHasReferenceProvider': false,
        'editorHasCallHierarchyProvider': false,
        'editorHasTypeHierarchyProvider': false,
        'editorHasImplementationProvider': false
      });
      expect(context.matches(when), false, reason: '$id inactive');
    }
    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS
    ]) {
      final keys = KeybindingSet.load(platform: platform);
      String? command(String key) => keys
          .bindingForChord(parseChord(key)!, matchesWhen: context.matches)
          ?.commandId;
      final bindings = [
        for (final row in rows)
          for (final key in row['keys']) (row['command'], key)
      ];
      expect(bindings, hasLength(4));
      context.setValues({
        'references-view.preferSidebar': true,
        'editorTextFocus': true,
        'editorHasReferenceProvider': true,
        'editorHasCallHierarchyProvider': true,
        'reference-list.hasResult': true,
        'references-view.canNavigate': true
      });
      for (final (id, key) in bindings) {
        expect(context.matches(key['when']), isTrue);
        expect(command(key['key']), id, reason: '$platform $id');
      }
      context.setValues({
        'references-view.preferSidebar': false,
        'reference-list.hasResult': false,
        'references-view.canNavigate': false
      });
      expect(command('shift+alt+h'), 'editor.showCallHierarchy');
      expect(command('f4'), isNot('references-view.next'));
      expect(command('shift+f4'), isNot('references-view.prev'));
    }
  });
  for (final mode in ['peek', 'view']) {
    testWidgets(
        'reference command inventory, empty state and supplied locations $mode',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-refmap-');
      final root = Directory(p.join(scratch.path, 'root'))..createSync();
      final input = File(p.join(root.path, '样本.txt'))
        ..writeAsStringSync('\ufeff😀 Task\r\n');
      final settings = File(p.join(scratch.path, 'settings.json'))
        ..writeAsStringSync(jsonEncode({'references.preferredLocation': mode}));
      final session = SessionStore(path: p.join(scratch.path, 'session.json'))
        ..save({
          'v': 1,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 435001,
              'docs': [
                {'id': 435001, 'path': input.path}
              ]
            }
          ],
        });
      tester.view.physicalSize = const Size(1500, 1080);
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
        autoFolder: root.path,
        autoLsp: false,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(scratch.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(scratch.path, 'keys.json')),
        onCommandServiceReady: (value) => commands = value,
      )));
      Future<void> until(bool Function() condition, String reason) async {
        for (var i = 0; i < 500 && !condition(); i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(condition(), isTrue, reason: reason);
      }

      await until(() => find.byType(RustTextInputField).evaluate().isNotEmpty,
          'restore');
      final ids = commands.registry.all
          .map((c) => c.id)
          .where((id) =>
              id == 'editor.action.showReferences' ||
              id.startsWith('_references-view.') ||
              id.startsWith('references-view.') &&
                  id != 'references-view.tree.focus')
          .toList()
        ..sort();
      expect(ids, data[mode]);
      for (final row in rows) {
        final command = commands.registry.byId(row['command'])!;
        for (final menu in row['menus']) {
          if (menu['menu'] == 'commandPalette') {
            expect(command.showInPalette, menu['when'] != 'never',
                reason: command.id);
          }
        }
        if (row['enablement'] != null) {
          expect(command.enablement, row['enablement']);
        }
      }
      expect(commands.context['reference-list.hasResult'], false);
      expect(commands.isEnabled('references-view.next'), false);
      expect(commands.isEnabled('references-view.prev'), false);
      expect(commands.isEnabled('references-view.removeCallItem'), false);
      expect(commands.isEnabled('references-view.removeTypeItem'), false);
      await commands.execute('references-view.pickFromHistory');
      await tester.pumpAndSettle();
      expect(find.text('尚未查找引用'), findsOneWidget);
      expect(commands.context['reference-list.hasHistory'], false);
      expect(commands.context['reference-list.isActive'], true);
      if (mode == 'peek') return;
      final uri = input.uri.toString();
      const position = {'line': 0, 'character': 3};
      expect(
          await commands.executePositional('editor.action.showReferences', [
            uri,
            position,
            [
              {
                'uri': uri,
                'range': {
                  'start': position,
                  'end': {'line': 0, 'character': 7}
                }
              }
            ]
          ]),
          CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
      expect(find.textContaining('1 处引用'), findsOneWidget);
      expect(commands.context['reference-list.source'],
          'vscode.executeReferenceProvider');
      expect(commands.isEnabled('references-view.next'), true);
      await commands.execute('references-view.clear');
      await tester.pumpAndSettle();
      expect(commands.context['reference-list.hasHistory'], true);
      expect(commands.isEnabled('references-view.next'), false);
      expect(find.byMaterialTooltip('重新查找'), findsOneWidget);
      await commands.execute('_references-view.showHistoryItem', arguments: 0);
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<RustTextInputField>(find.byType(RustTextInputField))
              .inputWindow
              .initialValue
              .selection
              .extentOffset,
          3);
      await commands.execute('references-view.clearHistory');
      await tester.pumpAndSettle();
      expect(commands.context['reference-list.hasHistory'], false);
      expect(
          jsonDecode(
              settings.readAsStringSync())['references.preferredLocation'],
          mode);
    });
  }
}
