import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/editor/rust_text_input_window.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart'
    show kMiddleMouseButton, kSecondaryMouseButton;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Finder _openEditorsDoc(String region, int id) =>
    find.byKey(ValueKey('open-editors-doc-$region-$id'));

Finder _openEditorsClose(String region, int id) =>
    find.byKey(ValueKey('open-editors-close-$region-$id'));

Finder _openEditorsDirtyAction() =>
    find.byKey(const ValueKey('open-editors-dirty-count-action'));

Finder _openEditorsDirtyCountText() => find.descendant(
      of: find.byKey(const ValueKey('open-editors-dirty-count')),
      matching: find.byType(Text),
    );

Finder _tabIn(String region, int id) => find.descendant(
      of: find.byKey(ValueKey('editor-tab-strip-$region')),
      matching: find.byKey(ValueKey('tab-$id')),
    );

void main() {
  late Directory temp;
  late Directory workspace;
  late LayoutStore layoutStore;
  late SessionStore sessionStore;

  String baseOf() => temp.path.replaceAll(r'\', '/');

  Future<void> mountPage(
    WidgetTester tester, {
    void Function(CommandService)? onCommandServiceReady,
    Future<void> Function(String)? beforeDocumentWrite,
  }) async {
    tester.view.physicalSize = const Size(2400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        onCommandServiceReady: onCommandServiceReady,
        beforeDocumentWrite: beforeDocumentWrite,
        layoutStore: layoutStore,
        sessionStore: sessionStore,
        keybindingsStore:
            KeybindingsStore(path: '${baseOf()}/keybindings.json'),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> prepareWorkspace(WidgetTester tester) async {
    temp = Directory.systemTemp.createTempSync('alula-open-editors');
    workspace = Directory('${temp.path}/workspace')..createSync();
    layoutStore = LayoutStore(path: '${baseOf()}/layout.json');
    sessionStore = SessionStore(path: '${baseOf()}/session.json');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await _deleteDirectoryWithRetry(temp);
    });
  }

  Future<void> seedTwoGroups(WidgetTester tester) async {
    final alpha = File('${workspace.path}/alpha.rs')
      ..writeAsStringSync('fn alpha() {}\n');
    final beta = File('${workspace.path}/beta.rs')
      ..writeAsStringSync('fn beta() {}\n');
    final layout = defaultLayout();
    layout.splitLeaf('editor', 'editor-2', Axis.horizontal);
    layoutStore.save(layout);
    File('${baseOf()}/session.json').writeAsStringSync(jsonEncode({
      'v': 1,
      'openEditorsVisible': true,
      'editorTabMode': 'multiple',
      'focused': 'editor-2',
      'groups': [
        {
          'region': 'editor',
          'docs': [
            {'id': 10, 'path': alpha.path},
          ],
          'active': 10,
        },
        {
          'region': 'editor-2',
          'docs': [
            {'id': 11, 'path': beta.path},
          ],
          'active': 11,
        },
      ],
    }));
  }

  Future<void> seedDirtyCounterOrder(WidgetTester tester) async {
    final alpha = File('${workspace.path}/alpha.rs')
      ..writeAsStringSync('fn alpha() {}\n');
    final gamma = File('${workspace.path}/gamma.rs')
      ..writeAsStringSync('fn gamma() {}\n');
    final beta = File('${workspace.path}/beta.rs')
      ..writeAsStringSync('fn beta() {}\n');
    final layout = defaultLayout();
    layout.splitLeaf('editor', 'editor-2', Axis.horizontal);
    layoutStore.save(layout);
    sessionStore.save({
      'v': 1,
      'openEditorsVisible': true,
      'editorTabMode': 'multiple',
      'focused': 'editor-2',
      'groups': [
        {
          'region': 'editor',
          'docs': [
            {'id': 10, 'path': alpha.path},
            {'id': 12, 'path': gamma.path},
          ],
          'active': 12,
        },
        {
          'region': 'editor-2',
          'docs': [
            {'id': 11, 'path': beta.path},
          ],
          'active': 11,
        },
      ],
    });
  }

  Future<RustTextInputWindow> editDocument(
      WidgetTester tester, int documentId) async {
    final region = documentId == 11 ? 'editor-2' : 'editor';
    bool hasInputField() => tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .any((field) => field.inputWindow.document.id == documentId);
    if (!hasInputField()) {
      await tester.tap(_openEditorsDoc(region, documentId));
      await tester.pumpAndSettle();
    }
    final field = tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .firstWhere((field) => field.inputWindow.document.id == documentId);
    final text = 'dirty-$documentId\n';
    field.focusNode!.requestFocus();
    await tester.pump();
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ));
    await tester.pump();
    await tester.pump();
    expect(field.inputWindow.document.isDirty, isTrue);
    return field.inputWindow;
  }

  setUpClipboardCapture(WidgetTester tester, List<String> captured) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          captured.add(call.arguments['text'] as String);
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
  }

  testWidgets(
      'path sorting changes sidebar projection only and restores preference',
      (tester) async {
    await prepareWorkspace(tester);
    final zeta = File('${workspace.path}/a/z%done#.rs')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('fn zeta() {}\n');
    final alpha = File('${workspace.path}/z/alpha.rs')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('fn alpha() {}\n');
    sessionStore.save({
      'v': 1,
      'openEditorsVisible': true,
      'focused': 'editor',
      'groups': [
        {
          'region': 'editor',
          'active': 10,
          'docs': [
            {'id': 10, 'path': zeta.path},
            {'id': 11, 'path': alpha.path},
          ],
        },
      ],
    });
    await mountPage(tester);
    final field = tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .firstWhere((field) => field.inputWindow.document.id == 10);
    final inputWindow = field.inputWindow;
    final document = inputWindow.document;
    final text = document.resync().content;
    final tabZeta = tester.getTopLeft(_tabIn('editor', 10));
    final tabAlpha = tester.getTopLeft(_tabIn('editor', 11));
    expect(tester.getTopLeft(_openEditorsDoc('editor', 10)).dy,
        lessThan(tester.getTopLeft(_openEditorsDoc('editor', 11)).dy));

    Future<void> choose(String mode) async {
      await tester.tap(find.byKey(const ValueKey('open-editors-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('open-editors-sort-$mode')));
      await tester.pumpAndSettle();
    }

    await choose('fullPath');
    expect(tester.getTopLeft(_openEditorsDoc('editor', 10)).dy,
        lessThan(tester.getTopLeft(_openEditorsDoc('editor', 11)).dy));
    await choose('alphabetical');
    expect(tester.getTopLeft(_openEditorsDoc('editor', 11)).dy,
        lessThan(tester.getTopLeft(_openEditorsDoc('editor', 10)).dy));
    expect(tester.getTopLeft(_tabIn('editor', 10)), tabZeta);
    expect(tester.getTopLeft(_tabIn('editor', 11)), tabAlpha);
    final after = tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .firstWhere((field) => field.inputWindow.document.id == 10);
    expect(after.inputWindow, same(inputWindow));
    expect(after.inputWindow.document, same(document));
    expect(document.resync().content, text);
    await tester.pump(const Duration(milliseconds: 700));
    final settings = jsonDecode(
      File('${baseOf()}/settings.json').readAsStringSync(),
    ) as Map;
    expect(settings['explorer.openEditors.sortOrder'], 'alphabetical');
    expect(sessionStore.tryLoad(), isNot(contains('openEditorsSortOrder')));
    final saved = sessionStore.tryLoad()!;
    final groups = saved['groups'] as List;
    expect((groups.first as Map)['active'], 10);
    expect(
        ((groups.first as Map)['docs'] as List)
            .map((doc) => (doc as Map)['id'])
            .take(2),
        [10, 11]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
    await mountPage(tester);
    expect(tester.getTopLeft(_openEditorsDoc('editor', 11)).dy,
        lessThan(tester.getTopLeft(_openEditorsDoc('editor', 10)).dy));
    await choose('editorOrder');
    expect(tester.getTopLeft(_openEditorsDoc('editor', 10)).dy,
        lessThan(tester.getTopLeft(_openEditorsDoc('editor', 11)).dy));
    await choose('fullPath');
    expect(tester.getTopLeft(_openEditorsDoc('editor', 10)).dy,
        lessThan(tester.getTopLeft(_openEditorsDoc('editor', 11)).dy));
    await tester.tap(_openEditorsDoc('editor', 11));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    expect(((sessionStore.tryLoad()!['groups'] as List).first as Map)['active'],
        11);
    await tester.tap(_openEditorsClose('editor', 10));
    await tester.pumpAndSettle();
    expect(_openEditorsDoc('editor', 10), findsNothing);
    expect(_openEditorsDoc('editor', 11), findsOneWidget);
    expect(alpha.readAsStringSync(), 'fn alpha() {}\n');
    expect(zeta.readAsStringSync(), 'fn zeta() {}\n');
  });

  testWidgets(
    'the section renders grouped rows, the active highlight, and the dirty count',
    (tester) async {
      await prepareWorkspace(tester);
      await seedTwoGroups(tester);
      await mountPage(tester);
      expect(
          find.byKey(const ValueKey('open-editors-section')), findsOneWidget);
      expect(find.byKey(const ValueKey('open-editors-header')), findsOneWidget);
      expect(find.byKey(const ValueKey('open-editors-group-editor')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('open-editors-group-editor-2')),
          findsOneWidget);
      expect(_openEditorsDoc('editor', 10), findsOneWidget);
      expect(_openEditorsDoc('editor-2', 11), findsOneWidget);
      expect(
          find.byKey(const ValueKey('open-editors-dirty-count')), findsNothing,
          reason: 'no dirty documents yet');
      expect(_openEditorsDirtyAction(), findsNothing,
          reason: 'no action is exposed when the dirty count is zero');

      // Make beta dirty: the label gains the marker and the badge shows 1.
      final field = tester
          .widgetList<RustTextInputField>(find.byType(RustTextInputField))
          .firstWhere((field) => field.inputWindow.document.id == 11);
      field.focusNode!.requestFocus();
      await tester.pump();
      tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: 'dirty line\n',
        selection: TextSelection.collapsed(offset: 5),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('open-editors-dirty-count')),
          findsOneWidget);
      expect(
        tester
            .widget<Text>(find.descendant(
              of: find.byKey(const ValueKey('open-editors-dirty-count')),
              matching: find.byType(Text),
            ))
            .data,
        '1',
      );
      expect(
        find.text('beta.rs •', findRichText: true),
        findsWidgets,
        reason: 'the dirty marker shows on the Open Editors row',
      );
    },
  );

  testWidgets(
      'dirty counter opens the first dirty editor by layout and document order while collapsed',
      (tester) async {
    await prepareWorkspace(tester);
    await seedDirtyCounterOrder(tester);
    await mountPage(tester);

    final windows = <int, RustTextInputWindow>{};
    for (final id in [10, 12, 11]) {
      windows[id] = await editDocument(tester, id);
    }
    expect(windows.values.every((window) => window.document.isDirty), isTrue);

    final paths = {
      10: File('${workspace.path}/alpha.rs'),
      12: File('${workspace.path}/gamma.rs'),
      11: File('${workspace.path}/beta.rs'),
    };
    final snapshots = {
      for (final entry in windows.entries)
        entry.key: (
          text: entry.value.text,
          documentText: entry.value.document.resync().content,
          version: entry.value.version,
          documentVersion: entry.value.document.version,
          selection: entry.value.initialValue.selection,
          dirty: entry.value.document.isDirty,
          bytes: paths[entry.key]!.readAsBytesSync(),
        ),
    };
    for (final window in windows.values) {
      expect(window.pendingCount, 0,
          reason: 'snapshot after the normal input flush');
    }

    await tester.tap(find.byKey(const ValueKey('open-editors-header')));
    await tester.pumpAndSettle();
    expect(_openEditorsDoc('editor', 10), findsNothing,
        reason: 'the list is collapsed before activating its header badge');
    expect(_openEditorsDirtyCountText(), findsOneWidget);
    expect(tester.widget<Text>(_openEditorsDirtyCountText()).data, '3');

    await tester.tap(_openEditorsDirtyAction());
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(_openEditorsDoc('editor', 10), findsNothing,
        reason: 'the action does not expand the Open Editors section');
    expect(
      sessionStore.tryLoad()?['focused'],
      'editor',
      reason: 'the first visual group owns the first dirty document',
    );
    final savedGroups = sessionStore.tryLoad()!['groups'] as List;
    expect((savedGroups[0] as Map)['active'], 10,
        reason: 'document order wins within the first layout group');
    expect((savedGroups[1] as Map)['active'], 11,
        reason: 'the other group remains on its prior active document');
    expect(sessionStore.tryLoad()?['openEditorsCollapsed'], isTrue);
    expect(_openEditorsDirtyCountText(), findsOneWidget);
    expect(tester.widget<Text>(_openEditorsDirtyCountText()).data, '3');

    for (final entry in windows.entries) {
      final window = entry.value;
      final before = snapshots[entry.key]!;
      expect(window.text, before.text);
      expect(window.document.resync().content, before.documentText);
      expect(window.version, before.version);
      expect(window.document.version, before.documentVersion);
      expect(window.initialValue.selection, before.selection);
      expect(window.document.isDirty, before.dirty);
      expect(window.pendingCount, 0);
      expect(paths[entry.key]!.readAsBytesSync(), before.bytes,
          reason: 'activation must not write ${paths[entry.key]!.path}');
    }
  });

  testWidgets('dirty counter is a labeled button and Enter skips clean editors',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    await mountPage(tester);
    final betaWindow = await editDocument(tester, 11);

    // Move focus to the clean first group so activation must cross groups.
    await tester.tap(_openEditorsDoc('editor', 10));
    await tester.pumpAndSettle();

    final semanticsHandle = tester.ensureSemantics();
    try {
      final semantics =
          tester.getSemantics(_openEditorsDirtyAction()).getSemanticsData();
      expect(semantics.label, startsWith('打开未保存的编辑器，1 个未保存文档'));
      expect(semantics.flagsCollection.isButton, isTrue);
      expect(semantics.hasAction(SemanticsAction.tap), isTrue);
    } finally {
      semanticsHandle.dispose();
    }

    tester.widget<InkWell>(_openEditorsDirtyAction()).focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(sessionStore.tryLoad()?['focused'], 'editor-2');
    final groups = sessionStore.tryLoad()!['groups'] as List;
    expect((groups[0] as Map)['active'], 10,
        reason: 'the clean editor in the first group is skipped');
    expect((groups[1] as Map)['active'], 11);
    expect(betaWindow.document.isDirty, isTrue);
    expect(betaWindow.document.resync().content, betaWindow.text);
    expect(
        File('${workspace.path}/beta.rs').readAsStringSync(), 'fn beta() {}\n',
        reason: 'activation does not save the dirty document');
  });

  testWidgets('dirty counter Space activation opens the first dirty group',
      (tester) async {
    await prepareWorkspace(tester);
    await seedDirtyCounterOrder(tester);
    await mountPage(tester);
    final alphaWindow = await editDocument(tester, 10);

    // Ensure the action moves focus from the second group to the first.
    await tester.tap(_openEditorsDoc('editor-2', 11));
    await tester.pumpAndSettle();
    tester.widget<InkWell>(_openEditorsDirtyAction()).focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(sessionStore.tryLoad()?['focused'], 'editor');
    final groups = sessionStore.tryLoad()!['groups'] as List;
    expect((groups[0] as Map)['active'], 10);
    expect(alphaWindow.document.isDirty, isTrue);
    expect(alphaWindow.document.resync().content, alphaWindow.text);
    expect(File('${workspace.path}/alpha.rs').readAsStringSync(),
        'fn alpha() {}\n',
        reason: 'keyboard activation leaves the file on disk untouched');
  });

  testWidgets(
    'clicking a row activates the document and the copy path lands in the clipboard',
    (tester) async {
      await prepareWorkspace(tester);
      await seedTwoGroups(tester);
      final captured = <String>[];
      await mountPage(tester);
      setUpClipboardCapture(tester, captured);
      expect(sessionStore.tryLoad()?['focused'], 'editor-2');

      // Click the alpha row: alpha activates in its group and the group
      // gains focus.
      await tester.tap(_openEditorsDoc('editor', 10));
      await tester.pumpAndSettle();
      // 推进 500ms 会话保存防抖，使断言读到持久化状态。
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(sessionStore.tryLoad()?['focused'], 'editor');
      expect(_tabIn('editor', 10), findsOneWidget);
      expect(
        tester
            .widget<Container>(find
                .descendant(
                  of: _openEditorsDoc('editor', 10),
                  matching: find.byType(Container),
                )
                .first)
            .color,
        const Color(0x22FFFFFF),
        reason: 'the active row is highlighted',
      );

      // Right-click the beta row and copy its path.
      await tester.tap(_openEditorsDoc('editor-2', 11),
          buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制路径'));
      await tester.pumpAndSettle();
      expect(captured, hasLength(1));
      expect(captured.single, contains('beta.rs'));
    },
  );

  testWidgets(
    'keyboard focus with Enter activates the row and closing uses the dirty-safe route',
    (tester) async {
      await prepareWorkspace(tester);
      await seedTwoGroups(tester);
      await mountPage(tester);
      expect(sessionStore.tryLoad()?['focused'], 'editor-2');

      // Focus the alpha row and press Enter: the row activates.
      final focus = tester.widget<Focus>(
          find.byKey(const ValueKey('open-editors-focus-editor-10')));
      focus.focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(sessionStore.tryLoad()?['focused'], 'editor',
          reason: 'Enter activates the focused row');

      // The close buttons run the dirty-safe close route: the clean
      // documents close and the emptied group disappears (the welcome
      // untitled re-attaches to the focused group at mount).
      await tester.tap(_openEditorsClose('editor-2', 11));
      await tester.pumpAndSettle();
      await tester.tap(_openEditorsClose('editor-2', 1));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(_openEditorsDoc('editor-2', 11), findsNothing);
      expect(
          find.byKey(const ValueKey('editor-tab-strip-editor-2')), findsNothing,
          reason: 'the emptied group is removed');
    },
  );

  testWidgets(
      'middle-click closes the row in its owner group without activating it',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    await mountPage(tester);
    expect(sessionStore.tryLoad()?['focused'], 'editor-2');

    await tester.tap(
      _openEditorsDoc('editor', 10),
      buttons: kMiddleMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(_openEditorsDoc('editor', 10), findsNothing);
    expect(_openEditorsDoc('editor-2', 11), findsOneWidget);
    expect(
      sessionStore.tryLoad()?['focused'],
      'editor-2',
      reason: 'middle-clicking another group does not activate its row',
    );
    expect(File('${workspace.path}/alpha.rs').readAsStringSync(),
        'fn alpha() {}\n');
  });

  testWidgets('middle-click dirty close can cancel without losing edits',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    await mountPage(tester);
    final field = tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .firstWhere((field) => field.inputWindow.document.id == 10);
    const edited = 'fn alpha() {}\n// keep this edit\n';
    field.focusNode!.requestFocus();
    await tester.pump();
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: edited,
      selection: TextSelection.collapsed(offset: edited.length),
    ));
    await tester.pump();
    await tester.pump();
    expect(field.inputWindow.document.isDirty, isTrue);

    await tester.tap(_openEditorsDoc('editor-2', 11));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    expect(sessionStore.tryLoad()?['focused'], 'editor-2');

    await tester.tap(
      _openEditorsDoc('editor', 10),
      buttons: kMiddleMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor-close-dirty-dialog')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('editor-close-cancel')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(_openEditorsDoc('editor', 10), findsOneWidget);
    expect(field.inputWindow.document.resync().content, edited);
    expect(field.inputWindow.document.isDirty, isTrue);
    expect(File('${workspace.path}/alpha.rs').readAsStringSync(),
        'fn alpha() {}\n');
    expect(sessionStore.tryLoad()?['focused'], 'editor-2');
  });

  Future<void> pressOpenEditorsChord(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
  }

  Future<void> toggleSidebar(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
  }

  testWidgets('Open Editors chord restores focused rows and navigates groups',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final saved = sessionStore.tryLoad()!;
    final groups = saved['groups'] as List;
    (groups.last as Map)['welcomeEditor'] = {'index': 0, 'active': false};
    sessionStore.save(saved);
    await mountPage(tester);
    await tester.pumpAndSettle();
    final startupTab = _openEditorsClose('editor-2', 1);
    if (startupTab.evaluate().isNotEmpty) {
      await tester.tap(startupTab);
      await tester.pumpAndSettle();
    }

    final list = find.byKey(const ValueKey('open-editors-section'));
    final beta = _openEditorsDoc('editor-2', 11);
    final welcome = find.byKey(const ValueKey('open-editors-welcome-editor-2'));
    final firstHeader = find.byKey(const ValueKey('open-editors-group-editor'));
    final secondHeader =
        find.byKey(const ValueKey('open-editors-group-editor-2'));
    bool focused(Finder row) => Focus.of(tester.element(row)).hasPrimaryFocus;
    Future<void> key(LogicalKeyboardKey shortcut) async {
      await tester.sendKeyEvent(shortcut);
      await tester.pumpAndSettle();
    }

    await toggleSidebar(tester);
    expect(list, findsNothing);
    await pressOpenEditorsChord(tester);
    expect(list, findsOneWidget);
    expect(focused(beta), isTrue);

    await key(LogicalKeyboardKey.arrowDown);
    expect(focused(beta), isTrue);
    await key(LogicalKeyboardKey.arrowUp);
    expect(focused(welcome), isTrue);
    expect(find.byKey(const ValueKey('welcome-page')), findsNothing);
    await key(LogicalKeyboardKey.arrowUp);
    expect(focused(secondHeader), isTrue);

    await key(LogicalKeyboardKey.home);
    expect(focused(firstHeader), isTrue);
    await key(LogicalKeyboardKey.arrowUp);
    expect(focused(firstHeader), isTrue);
    await key(LogicalKeyboardKey.enter);
    expect(focused(firstHeader), isTrue);
    await tester.pump(const Duration(milliseconds: 700));
    expect(sessionStore.tryLoad()?['focused'], 'editor');

    await key(LogicalKeyboardKey.end);
    expect(focused(beta), isTrue);
    await toggleSidebar(tester);
    expect(list, findsNothing);
    await pressOpenEditorsChord(tester);
    expect(focused(beta), isTrue);
    await tester.pump(const Duration(milliseconds: 700));
    expect(sessionStore.tryLoad()?['focused'], 'editor',
        reason: 'restoring list focus preserves the active editor group');
    await toggleSidebar(tester);
    await tester.tap(
      find.byKey(const ValueKey('welcome-editor-tab-editor-2')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('welcome-page')), findsOneWidget);
    await pressOpenEditorsChord(tester);
    expect(focused(welcome), isTrue);

    expect(
        File('${workspace.path}/beta.rs').readAsStringSync(), 'fn beta() {}\n');
  });

  testWidgets('Open Editors keyboard reveals offscreen rows without activating',
      (tester) async {
    await prepareWorkspace(tester);
    final docs = <Map<String, Object?>>[];
    for (var i = 0; i < 32; i++) {
      final file = File('${workspace.path}/line-$i.txt')
        ..writeAsStringSync('sample $i\n');
      docs.add({'id': i + 10, 'path': file.path});
    }
    sessionStore.save({
      'v': 1,
      'openEditorsVisible': true,
      'editorTabMode': 'multiple',
      'focused': 'editor',
      'groups': [
        {'region': 'editor', 'active': 10, 'docs': docs},
      ],
    });
    await mountPage(tester);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    final sessionGroups = sessionStore.tryLoad()!['groups'] as List;
    final ordered = (sessionGroups.single as Map)['docs'] as List;
    final lastId = (ordered.last as Map)['id'] as int;

    bool focused(Finder row) => Focus.of(tester.element(row)).hasPrimaryFocus;
    final first = _openEditorsDoc('editor', 10);
    final last = _openEditorsDoc('editor', lastId);
    await pressOpenEditorsChord(tester);
    expect(focused(first), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(last.hitTestable(), findsOneWidget);
    expect(focused(last), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(first.hitTestable(), findsOneWidget);
    expect(focused(first), isTrue);
    expect(
        tester
            .widget<RustTextInputField>(find.byType(RustTextInputField))
            .inputWindow
            .document
            .id,
        10);

    final openEditorsList = find.descendant(
      of: find.byKey(const ValueKey('open-editors-list-focus')),
      matching: find.byType(ListView),
    );
    final scroll = tester.widget<ListView>(openEditorsList).controller!;
    final editor = tester.state<RustTextInputFieldState>(
      find.byType(RustTextInputField),
    );
    final caret = editor.editingValue.selection;
    expect(scroll.position.viewportDimension, 220);
    scroll.jumpTo(11);
    await tester.pumpAndSettle();

    Future<void> page(LogicalKeyboardKey key, int rowId, double offset) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      final row = _openEditorsDoc('editor', rowId);
      expect(row.hitTestable(), findsOneWidget);
      expect(focused(row), isTrue);
      expect(scroll.offset, offset);
      expect(editor.editingValue.selection, caret);
      expect(editor.widget.inputWindow.document.id, 10);
    }

    await page(LogicalKeyboardKey.pageDown, 19, 11);
    await page(LogicalKeyboardKey.pageDown, 29, 231);
    await page(LogicalKeyboardKey.pageUp, 21, 231);
    await page(LogicalKeyboardKey.pageUp, 11, 11);
    await page(LogicalKeyboardKey.pageUp, 10, 0);
    await page(LogicalKeyboardKey.pageUp, 10, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    final endOffset = scroll.offset;
    await page(LogicalKeyboardKey.pageDown, lastId, endOffset);
  });

  testWidgets('Open Editors palette focus follows a newly opened Welcome',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    await mountPage(tester);
    await tester.pumpAndSettle();

    Future<void> runPaletteCommand(String label) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      final input = find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      );
      await tester.enterText(input, '>$label');
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('qi-$label')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    await pressOpenEditorsChord(tester);
    final beta = _openEditorsDoc('editor-2', 11);
    expect(Focus.of(tester.element(beta)).hasPrimaryFocus, isTrue);
    await runPaletteCommand('帮助: 欢迎');
    expect(find.byKey(const ValueKey('welcome-page')), findsOneWidget);
    await runPaletteCommand('查看: 将焦点移到“打开的编辑器”视图');
    final welcome = find.byKey(const ValueKey('open-editors-welcome-editor-2'));
    expect(Focus.of(tester.element(welcome)).hasPrimaryFocus, isTrue);
  });

  testWidgets('Open Editors copies the clicked path relative to the workspace',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final nested = File('${workspace.path}/子 目录/code #%.rs');
    nested.parent.createSync(recursive: true);
    nested.writeAsStringSync('fn nested() {}\n');
    final external = File('${temp.path}/workspace-neighbor/code.rs');
    external.parent.createSync();
    external.writeAsStringSync('fn external() {}\n');
    final saved = sessionStore.tryLoad()!;
    final groups = saved['groups'] as List;
    final right = groups.last as Map;
    right['docs'] = [
      {'id': 11, 'path': nested.path},
      {'id': 12, 'path': external.path},
      {'id': 13, 'text': ''},
    ];
    right['welcomeEditor'] = {'index': 1, 'active': false};
    sessionStore.save(saved);
    final captured = <String>[];
    await mountPage(tester);
    setUpClipboardCapture(tester, captured);

    final source = _openEditorsDoc('editor', 10);
    await tester.tap(source);
    await tester.pumpAndSettle();
    final input = await editDocument(tester, 10);
    final edited = input.document.resync().content;
    final inputs =
        [nested, external].map((file) => file.readAsBytesSync()).toList();

    Future<void> menu(String region, int id) async {
      await tester.tap(_openEditorsDoc(region, id),
          buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
    }

    await menu('editor-2', 11);
    expect(find.text('复制路径'), findsOneWidget);
    expect(find.text('复制相对路径'), findsOneWidget);
    await tester.tap(find.text('复制相对路径'));
    await tester.pumpAndSettle();
    expect(captured, [
      ['子 目录', 'code #%.rs'].join(Platform.pathSeparator),
    ]);

    await menu('editor-2', 12);
    await tester.tap(find.text('复制相对路径'));
    await tester.pumpAndSettle();
    expect(captured.last, external.path);

    await menu('editor-2', 11);
    await tester.tap(find.text('复制路径'));
    await tester.pumpAndSettle();
    expect(captured.last, nested.path);

    await menu('editor-2', 11);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await menu('editor-2', 13);
    expect(find.text('复制相对路径'), findsNothing);
    expect(find.text('复制路径'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('open-editors-welcome-editor-2')),
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('复制相对路径'), findsNothing);
    expect(captured, hasLength(3));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          throw PlatformException(code: 'clipboard_busy');
        }
        return null;
      },
    );
    await menu('editor-2', 11);
    await tester.tap(find.text('复制相对路径'));
    await tester.pumpAndSettle();
    expect(find.text('复制路径失败：clipboard_busy'), findsOneWidget);
    expect(captured, hasLength(3));
    setUpClipboardCapture(tester, captured);
    await menu('editor-2', 11);
    await tester.tap(find.text('复制相对路径'));
    await tester.pumpAndSettle();
    expect(captured.last, ['子 目录', 'code #%.rs'].join(Platform.pathSeparator));
    expect(captured, hasLength(4));
    await tester.pump(const Duration(milliseconds: 700));
    expect(sessionStore.tryLoad()?['focused'], 'editor');
    expect(input.document.isDirty, isTrue);
    expect(input.document.resync().content, edited);
    expect(nested.readAsBytesSync(), inputs[0]);
    expect(external.readAsBytesSync(), inputs[1]);
  });

  for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
    testWidgets('Open Editors copies the focused file by key on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await prepareWorkspace(tester);
      await seedTwoGroups(tester);
      final nested = File('${workspace.path}/子目录/code #%.rs');
      nested.parent.createSync();
      nested.writeAsStringSync('fn nested() {}\n');
      final saved = sessionStore.tryLoad()!;
      final groups = saved['groups'] as List;
      final first = groups.first as Map;
      first['docs'] = [
        {'id': 10, 'path': nested.path},
        {'id': 12, 'text': ''},
      ];
      first['welcomeEditor'] = {'index': 1, 'active': false};
      sessionStore.save(saved);
      await mountPage(tester);
      final active = await editDocument(tester, 11);
      final edited = active.document.resync().content;
      final selection = active.initialValue.selection;
      final captured = <String>[];
      setUpClipboardCapture(tester, captured);

      Future<void> press(
        LogicalKeyboardKey key,
        List<LogicalKeyboardKey> modifiers,
      ) async {
        for (final modifier in modifiers) {
          await tester.sendKeyDownEvent(modifier);
        }
        await tester.sendKeyEvent(key);
        for (final modifier in modifiers.reversed) {
          await tester.sendKeyUpEvent(modifier);
        }
        await tester.pumpAndSettle();
      }

      final absoluteModifiers = [
        if (platform == TargetPlatform.windows)
          LogicalKeyboardKey.shift
        else
          LogicalKeyboardKey.control,
        LogicalKeyboardKey.alt,
      ];

      await press(LogicalKeyboardKey.keyC, absoluteModifiers);
      if (platform == TargetPlatform.linux) {
        expect(captured, isEmpty);
        await press(LogicalKeyboardKey.keyK, [LogicalKeyboardKey.control]);
        await press(LogicalKeyboardKey.keyC, absoluteModifiers);
      }
      final activePath = File('${workspace.path}/beta.rs').path;
      expect(captured, [activePath]);
      await press(LogicalKeyboardKey.keyK, [LogicalKeyboardKey.control]);
      await press(LogicalKeyboardKey.keyC, [
        LogicalKeyboardKey.control,
        LogicalKeyboardKey.shift,
        if (platform == TargetPlatform.linux) LogicalKeyboardKey.alt,
      ]);
      expect(captured, [activePath, 'beta.rs']);
      captured.clear();

      await pressOpenEditorsChord(tester);
      final row = _openEditorsDoc('editor', 10);
      final rowFocus = Focus.of(tester.element(row));
      rowFocus.requestFocus();
      await tester.pumpAndSettle();
      expect(rowFocus.hasPrimaryFocus, isTrue);
      await press(LogicalKeyboardKey.keyC, absoluteModifiers);
      expect(captured, [nested.path]);
      expect(rowFocus.hasPrimaryFocus, isTrue);

      if (platform == TargetPlatform.windows) {
        await press(LogicalKeyboardKey.keyK, [LogicalKeyboardKey.control]);
        expect(captured, hasLength(1));
      }
      await press(LogicalKeyboardKey.keyC, [
        LogicalKeyboardKey.control,
        LogicalKeyboardKey.shift,
        if (platform == TargetPlatform.linux) LogicalKeyboardKey.alt,
      ]);
      expect(captured, [
        nested.path,
        ['子目录', 'code #%.rs'].join(Platform.pathSeparator),
      ]);

      await tester.tap(row, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      expect(
        find.text(
          platform == TargetPlatform.windows ? 'Shift+Alt+C' : 'Ctrl+Alt+C',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          platform == TargetPlatform.windows
              ? 'Ctrl+K Ctrl+Shift+C'
              : 'Ctrl+Shift+Alt+C',
        ),
        findsOneWidget,
      );
      await press(LogicalKeyboardKey.escape, []);
      expect(captured, hasLength(2));

      for (final row in [
        _openEditorsDoc('editor', 12),
        find.byKey(const ValueKey('open-editors-welcome-editor')),
        find.byKey(const ValueKey('open-editors-group-editor')),
      ]) {
        Focus.of(tester.element(row)).requestFocus();
        await tester.pumpAndSettle();
        await press(LogicalKeyboardKey.keyC, absoluteModifiers);
      }
      expect(captured, hasLength(2));
      expect(active.document.resync().content, edited);
      expect(active.initialValue.selection, selection);
      expect(active.document.isDirty, isTrue);
      await tester.pump(const Duration(milliseconds: 700));
      expect(sessionStore.tryLoad()?['focused'], 'editor-2');
      expect(nested.readAsStringSync(), 'fn nested() {}\n');
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('File palette copies the active path and keeps editor focus', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final saved = sessionStore.tryLoad()!;
    final right = (saved['groups'] as List).last as Map;
    (right['docs'] as List).add({'id': 12, 'text': ''});
    sessionStore.save(saved);
    await mountPage(tester);
    final active = await editDocument(tester, 11);
    final before = active.document.resync().content;
    final selection = active.initialValue.selection;
    final captured = <String>[];
    setUpClipboardCapture(tester, captured);

    Future<void> runPaletteCommand(String label) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      final input = find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      );
      await tester.enterText(input, '>$label');
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('qi-$label')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    await runPaletteCommand('文件: 复制绝对路径');
    await runPaletteCommand('文件: 复制相对路径');
    expect(captured, [File('${workspace.path}/beta.rs').path, 'beta.rs']);
    expect(active.document.resync().content, before);
    expect(active.initialValue.selection, selection);
    expect(active.document.isDirty, isTrue);
    final editor = tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .firstWhere((field) => field.inputWindow.document.id == 11);
    expect(editor.focusNode?.hasFocus, isTrue);

    await tester.tap(_openEditorsDoc('editor-2', 12));
    await tester.pumpAndSettle();
    await runPaletteCommand('文件: 复制绝对路径');
    expect(captured, hasLength(2));
  });

  testWidgets(
    'active file path chord uses the active file when another row has focus',
    (tester) async {
      await prepareWorkspace(tester);
      await seedTwoGroups(tester);
      final saved = sessionStore.tryLoad()!;
      final right = (saved['groups'] as List).last as Map;
      (right['docs'] as List).add({'id': 12, 'text': ''});
      sessionStore.save(saved);
      await mountPage(tester);
      final editor = await editDocument(tester, 11);
      final edited = editor.document.resync().content;
      final selection = editor.initialValue.selection;
      final captured = <String>[];
      setUpClipboardCapture(tester, captured);

      Future<void> prefix() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
        await tester.pumpAndSettle();
      }

      Future<void> finishPathChord() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await tester.pumpAndSettle();
      }

      final beta = File('${workspace.path}/beta.rs').path;
      final alpha = File('${workspace.path}/alpha.rs').path;
      await prefix();
      expect(captured, isEmpty);
      await finishPathChord();
      expect(captured, [beta]);
      expect(editor.document.resync().content, edited);
      expect(editor.initialValue.selection, selection);
      expect(editor.document.isDirty, isTrue);

      await pressOpenEditorsChord(tester);
      final alphaFocus = Focus.of(
        tester.element(_openEditorsDoc('editor', 10)),
      );
      alphaFocus.requestFocus();
      await tester.pumpAndSettle();
      await prefix();
      await finishPathChord();
      expect(captured, [beta, beta]);
      expect(alphaFocus.hasPrimaryFocus, isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.alt);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.alt);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      expect(captured, [beta, beta, alpha]);

      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      final input = find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      );
      await tester.enterText(input, '>文件: 复制');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('qi-文件: 复制绝对路径')), findsOneWidget);
      expect(find.byKey(const ValueKey('qi-文件: 复制活动文件路径')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tester.tap(_openEditorsDoc('editor-2', 12));
      await tester.pumpAndSettle();
      await prefix();
      await finishPathChord();
      expect(captured, hasLength(3));
      expect(File(beta).readAsStringSync(), 'fn beta() {}\n');
    },
  );

  testWidgets('Open Editors copies a multi-selection with the target first', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final outside = File('${temp.path}/workspace-neighbor/outside.rs');
    outside.parent.createSync();
    outside.writeAsStringSync('fn outside() {}\n');
    final saved = sessionStore.tryLoad()!;
    final groups = saved['groups'] as List;
    ((groups.last as Map)['docs'] as List).add({
      'id': 15,
      'path': outside.path,
    });
    sessionStore.save(saved);
    await mountPage(tester);
    final captured = <String>[];
    setUpClipboardCapture(tester, captured);

    final alpha = _openEditorsDoc('editor', 10);
    final beta = _openEditorsDoc('editor-2', 11);
    final external = _openEditorsDoc('editor-2', 15);
    final absoluteAlpha = File('${workspace.path}/alpha.rs').path;
    final absoluteBeta = File('${workspace.path}/beta.rs').path;
    final lineEnd = Platform.isWindows ? '\r\n' : '\n';

    Future<void> toggle(Finder row) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.tap(row);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
    }

    Future<void> copy({bool relative = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.alt);
      if (relative) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      if (relative) {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.alt);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
    }

    await tester.tap(beta);
    await tester.pumpAndSettle();
    await toggle(alpha);
    await copy();
    expect(captured.last, [absoluteAlpha, absoluteBeta].join(lineEnd));
    expect(Focus.of(tester.element(alpha)).hasPrimaryFocus, isTrue);

    await toggle(external);
    await copy(relative: true);
    expect(captured.last, [outside.path, 'alpha.rs', 'beta.rs'].join(lineEnd));

    await tester.tap(alpha, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制相对路径'));
    await tester.pumpAndSettle();
    expect(captured.last, ['alpha.rs', 'beta.rs', outside.path].join(lineEnd));

    await pressOpenEditorsChord(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();
    expect(captured.last, absoluteBeta);

    await toggle(alpha);
    await copy();
    expect(captured.last, absoluteAlpha);
    expect(Focus.of(tester.element(alpha)).hasPrimaryFocus, isTrue);
    expect(captured, hasLength(5));
    await tester.pump(const Duration(milliseconds: 700));
    expect(sessionStore.tryLoad()?['focused'], 'editor-2');
    expect(File(absoluteAlpha).readAsStringSync(), 'fn alpha() {}\n');
    expect(outside.readAsStringSync(), 'fn outside() {}\n');
  });

  testWidgets('Open Editors keyboard selection extends and shrinks in place', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final gammaFile = File('${workspace.path}/gamma.rs')
      ..writeAsStringSync('fn gamma() {}\n');
    final saved = sessionStore.tryLoad()!;
    final first = (saved['groups'] as List).first as Map;
    (first['docs'] as List).addAll([
      {'id': 13, 'path': gammaFile.path},
      {'id': 14, 'text': ''},
    ]);
    first['welcomeEditor'] = {'index': 1, 'active': false};
    sessionStore.save(saved);
    await mountPage(tester);
    final captured = <String>[];
    setUpClipboardCapture(tester, captured);

    final alpha = _openEditorsDoc('editor', 10);
    final gamma = _openEditorsDoc('editor', 13);
    final welcome = find.byKey(const ValueKey('open-editors-welcome-editor'));
    final untitled = _openEditorsDoc('editor', 14);
    final beta = _openEditorsDoc('editor-2', 11);
    final rowKeys = [alpha, welcome, gamma, untitled, beta];

    bool selected(Finder row) =>
        (tester.widget<InkWell>(row).child! as Container).color !=
        Colors.transparent;

    Future<void> arrow(LogicalKeyboardKey key, {bool shift = false}) async {
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pumpAndSettle();
    }

    await tester.tap(alpha);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.tap(gamma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pumpAndSettle();
    expect(rowKeys.map(selected), [true, true, true, false, false]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.tap(welcome);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pumpAndSettle();
    expect(rowKeys.map(selected), [true, true, false, false, false]);

    await tester.tap(alpha);
    await tester.pumpAndSettle();
    await arrow(LogicalKeyboardKey.arrowDown, shift: true);
    expect(rowKeys.map(selected), [true, true, false, false, false]);
    await arrow(LogicalKeyboardKey.arrowDown, shift: true);
    expect(rowKeys.map(selected), [true, true, true, false, false]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.alt);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.alt);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    final lineEnd = Platform.isWindows ? '\r\n' : '\n';
    expect(captured, [
      ['gamma.rs', 'alpha.rs'].join(lineEnd),
    ]);

    await arrow(LogicalKeyboardKey.arrowUp, shift: true);
    expect(rowKeys.map(selected), [true, true, false, false, false]);
    await arrow(LogicalKeyboardKey.arrowDown);
    expect(Focus.of(tester.element(gamma)).hasPrimaryFocus, isTrue);
    expect(rowKeys.map(selected), [true, true, false, false, false]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    expect(rowKeys.map(selected), [true, true, true, true, true]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(rowKeys.map(selected), [false, false, false, false, false]);
    expect(Focus.of(tester.element(gamma)).hasPrimaryFocus, isTrue);
    await tester.pump(const Duration(milliseconds: 700));
    expect(sessionStore.tryLoad()?['focused'], 'editor');
    final group = (sessionStore.tryLoad()!['groups'] as List).first as Map;
    expect(group['active'], 10);
  });

  testWidgets('Open Editors closes selected views in both groups', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final betaFile = File('${workspace.path}/beta.rs');
    final saved = sessionStore.tryLoad()!;
    final first = (saved['groups'] as List).first as Map;
    (first['docs'] as List).add({'id': 11, 'path': betaFile.path});
    sessionStore.save(saved);
    await mountPage(tester);
    final sharedWindow = await editDocument(tester, 11);
    final pending = sharedWindow.document.resync().content;
    final alpha = _openEditorsDoc('editor', 10);
    final leftBeta = _openEditorsDoc('editor', 11);
    final rightBeta = _openEditorsDoc('editor-2', 11);
    final scratch = _openEditorsDoc('editor-2', 1);
    expect(scratch, findsOneWidget);
    final close = find.byKey(const ValueKey('open-editors-close-row'));

    await tester.tap(alpha);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.tap(rightBeta);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();

    await tester.tap(leftBeta, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(tester.widget<PopupMenuItem<String>>(close).enabled, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(alpha, findsOneWidget);
    expect(rightBeta, findsOneWidget);

    await tester.tap(alpha, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(close);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('editor-close-dirty-dialog')),
      findsNothing,
    );
    expect(alpha, findsNothing);
    expect(rightBeta, findsNothing);
    expect(leftBeta, findsOneWidget);
    expect(scratch, findsOneWidget);
    final editor = tester.widget<RustTextInputField>(
      find.byType(RustTextInputField).first,
    );
    expect(editor.inputWindow.document, same(sharedWindow.document));
    expect(editor.inputWindow.document.resync().content, pending);
    expect(editor.inputWindow.document.isDirty, isTrue);
    expect(editor.focusNode?.hasPrimaryFocus, isTrue);
    expect(betaFile.readAsStringSync(), 'fn beta() {}\n');
  });

  testWidgets('Open Editors cancel keeps the selected dirty file and Welcome', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final saved = sessionStore.tryLoad()!;
    final first = (saved['groups'] as List).first as Map;
    first['welcomeEditor'] = {'index': 1, 'active': false};
    sessionStore.save(saved);
    await mountPage(tester);
    final edited = await editDocument(tester, 10);
    final content = edited.document.resync().content;
    final alpha = _openEditorsDoc('editor', 10);
    final welcome = find.byKey(const ValueKey('open-editors-welcome-editor'));
    final beta = _openEditorsDoc('editor-2', 11);
    final close = find.byKey(const ValueKey('open-editors-close-row'));

    await tester.tap(alpha);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.tap(welcome);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();

    await tester.tap(alpha, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(close);
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey('editor-close-dirty-dialog'));
    expect(confirm, findsOneWidget);
    expect(welcome, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('editor-close-cancel')));
    await tester.pumpAndSettle();
    expect(alpha, findsOneWidget);
    expect(welcome, findsOneWidget);
    expect(edited.document.resync().content, content);
    expect(edited.document.isDirty, isTrue);
    expect(
      File('${workspace.path}/alpha.rs').readAsStringSync(),
      'fn alpha() {}\n',
    );

    await tester.tap(welcome, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(confirm, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('editor-close-discard')));
    await tester.pumpAndSettle();

    expect(alpha, findsNothing);
    expect(welcome, findsNothing);
    expect(beta, findsOneWidget);
    expect(
      File('${workspace.path}/alpha.rs').readAsStringSync(),
      'fn alpha() {}\n',
    );
  });

  Finder rowAction(String id) => find.byKey(ValueKey('open-editors-$id-row'));

  Future<void> openRowMenu(WidgetTester tester, Finder row) async {
    await tester.ensureVisible(row);
    await tester.tap(row, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
  }

  Future<void> chooseRowAction(WidgetTester tester, String id) async {
    await tester.tap(rowAction(id));
    await tester.pumpAndSettle();
  }

  testWidgets('Open Editors Close All removes an already empty group',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    late CommandService commands;
    await mountPage(tester, onCommandServiceReady: (value) => commands = value);
    await commands.execute('workbench.action.newGroupRight');
    await tester.pumpAndSettle();

    final heading = find.byKey(const ValueKey('open-editors-group-editor-3'));
    expect(heading, findsOneWidget);
    await openRowMenu(tester, heading);
    await tester
        .tap(find.byKey(const ValueKey('open-editors-group-close-saved')));
    await tester.pumpAndSettle();
    expect(heading, findsOneWidget);
    await openRowMenu(tester, heading);
    await tester
        .tap(find.byKey(const ValueKey('open-editors-group-close-all')));
    await tester.pumpAndSettle();

    expect(heading, findsNothing);
    expect(find.byKey(const ValueKey('open-editors-group-editor')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('open-editors-group-editor-2')),
        findsOneWidget);
    expect(_openEditorsDoc('editor', 10), findsOneWidget);
    expect(File('${workspace.path}/alpha.rs').readAsStringSync(),
        'fn alpha() {}\n');
  });

  testWidgets('Open Editors row menu distinguishes named files and drafts',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final state = sessionStore.tryLoad()!;
    final left = (state['groups'] as List).first as Map;
    (left['docs'] as List).add({'id': 20, 'text': ''});
    sessionStore.save(state);
    await mountPage(tester);
    final alpha = _openEditorsDoc('editor', 10);
    final draft = _openEditorsDoc('editor', 20);
    final beta = _openEditorsDoc('editor-2', 11);

    bool enabled(String id) =>
        tester.widget<PopupMenuItem<String>>(rowAction(id)).enabled;

    await openRowMenu(tester, alpha);
    expect(rowAction('open-side'), findsOneWidget);
    expect(rowAction('reveal'), findsOneWidget);
    expect(enabled('save'), isFalse);
    expect(enabled('revert'), isFalse);
    expect(enabled('compare-saved'), isFalse);
    expect(rowAction('select-compare'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    final edited = await editDocument(tester, 20);
    await openRowMenu(tester, draft);
    expect(enabled('save'), isTrue);
    expect(rowAction('revert'), findsNothing);
    expect(rowAction('reveal'), findsNothing);
    expect(rowAction('compare-saved'), findsNothing);
    expect(rowAction('select-compare'), findsOneWidget);
    expect(find.text('复制路径'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.tap(beta);
    await tester.pumpAndSettle();
    await openRowMenu(tester, draft);
    await chooseRowAction(tester, 'open-side');
    expect(_tabIn('editor', 20), findsOneWidget);
    expect(_tabIn('editor-3', 20), findsOneWidget);
    final copy = tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .firstWhere((field) =>
            field.inputWindow.document.id == 20 &&
            field.focusNode!.hasPrimaryFocus);
    expect(copy.inputWindow.document, same(edited.document));
    expect(copy.inputWindow.document.resync().content, 'dirty-20\n');
    expect(File('${workspace.path}/alpha.rs').readAsStringSync(),
        'fn alpha() {}\n');
    expect(
        File('${workspace.path}/beta.rs').readAsStringSync(), 'fn beta() {}\n');
  });

  testWidgets(
      'Open Editors named Revert uses the selected row and preserves focus on Cancel',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    await mountPage(tester);
    final alpha = _openEditorsDoc('editor', 10);
    final beta = _openEditorsDoc('editor-2', 11);
    final edited = await editDocument(tester, 10);
    await tester.tap(alpha);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.tap(beta);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    final betaFocus = Focus.of(tester.element(beta));
    expect(betaFocus.hasPrimaryFocus, isTrue);

    await openRowMenu(tester, alpha);
    expect(rowAction('compare-selected'), findsOneWidget);
    expect(rowAction('compare-saved'), findsNothing);
    await chooseRowAction(tester, 'revert');
    await tester.tap(find.byKey(const ValueKey('revert-cancel')));
    await tester.pumpAndSettle();
    expect(edited.document.resync().content, 'dirty-10\n');
    expect(edited.document.isDirty, isTrue);
    expect(betaFocus.hasPrimaryFocus, isTrue);

    await openRowMenu(tester, alpha);
    expect(rowAction('compare-selected'), findsOneWidget);
    await chooseRowAction(tester, 'revert');
    await tester.tap(find.byKey(const ValueKey('revert-confirm')));
    await tester.pumpAndSettle();
    expect(edited.document.resync().content, 'fn alpha() {}\n');
    expect(edited.document.isDirty, isFalse);
    expect(File('${workspace.path}/alpha.rs').readAsStringSync(),
        'fn alpha() {}\n');
    expect(
        File('${workspace.path}/beta.rs').readAsStringSync(), 'fn beta() {}\n');
  });

  for (final succeeds in [true, false]) {
    testWidgets(
      'Open Editors awaits a pending shared save before Close Saved (success=$succeeds)',
      (tester) async {
        await prepareWorkspace(tester);
        await seedTwoGroups(tester);
        final alphaFile = File('${workspace.path}/alpha.rs');
        final original = [0xef, 0xbb, 0xbf, ...utf8.encode('start\r\n')];
        alphaFile.writeAsBytesSync(original);
        final session = sessionStore.tryLoad()!;
        final groups = session['groups'] as List;
        final left = groups.first as Map;
        final right = groups.last as Map;
        (left['docs'] as List).add({'id': 20, 'text': ''});
        (right['docs'] as List).add({'id': 10, 'path': alphaFile.path});
        sessionStore.save(session);

        final write = Completer<void>();
        final writes = <String>[];
        late CommandService commands;
        await mountPage(
          tester,
          onCommandServiceReady: (value) => commands = value,
          beforeDocumentWrite: (path) {
            writes.add(path);
            return write.future;
          },
        );
        final draft = await editDocument(tester, 20);
        final alpha = await editDocument(tester, 10);
        final leftRow = _openEditorsDoc('editor', 10);
        final rightRow = _openEditorsDoc('editor-2', 10);
        final saving = commands.execute('workbench.action.files.save');
        await tester.pumpAndSettle();
        expect(writes, [alphaFile.absolute.path]);
        expect(alphaFile.readAsBytesSync(), original);

        await openRowMenu(tester, rightRow);
        for (final action in ['save', 'revert', 'compare-saved']) {
          expect(
              tester.widget<PopupMenuItem<String>>(rowAction(action)).enabled,
              isFalse,
              reason:
                  '$action is disabled on the other view of the same pending write');
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        final heading = find.byKey(const ValueKey('open-editors-group-editor'));
        await openRowMenu(tester, heading);
        await tester
            .tap(find.byKey(const ValueKey('open-editors-group-close-saved')));
        await tester.pumpAndSettle();
        expect(leftRow, findsOneWidget);
        expect(rightRow, findsOneWidget);

        final backup = File('${workspace.path}/alpha-original.rs');
        if (!succeeds) {
          alphaFile.renameSync(backup.path);
          Directory(alphaFile.path).createSync();
        }
        write.complete();
        await saving;
        await tester.pumpAndSettle();

        expect(leftRow, succeeds ? findsNothing : findsOneWidget);
        expect(rightRow, findsOneWidget);
        expect(_openEditorsDoc('editor', 20), findsOneWidget);
        expect(draft.document.isDirty, isTrue);
        expect(draft.document.resync().content, 'dirty-20\n');
        expect(alpha.document.isDirty, !succeeds);
        expect(alpha.document.resync().content, 'dirty-10\n');
        expect(find.byKey(const ValueKey('editor-close-dirty-dialog')),
            findsNothing);
        expect(writes, hasLength(1));
        if (succeeds) {
          expect(alphaFile.readAsBytesSync(),
              [0xef, 0xbb, 0xbf, ...utf8.encode('dirty-10\r\n')]);
        } else {
          expect(backup.readAsBytesSync(), original);
          expect(Directory(alphaFile.path).existsSync(), isTrue);
        }
      },
    );
  }

  testWidgets('Open Editors compares selected buffers in clicked-row order',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final session = sessionStore.tryLoad()!;
    final left = (session['groups'] as List).first as Map;
    (left['docs'] as List).add({'id': 20, 'text': ''});
    sessionStore.save(session);
    await mountPage(tester);
    await editDocument(tester, 20);
    await tester.tap(_openEditorsDoc('editor-2', 11));
    await tester.pumpAndSettle();
    final beta = await editDocument(tester, 11);
    final draft = _openEditorsDoc('editor', 20);
    final named = _openEditorsDoc('editor-2', 11);

    await tester.tap(draft);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.tap(named);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    await openRowMenu(tester, draft);
    await chooseRowAction(tester, 'compare-selected');

    final modified = find.descendant(
      of: find.byKey(const ValueKey('open-editors-compare-modified-editor')),
      matching: find.byType(RustTextInputField),
    );
    expect(modified, findsOneWidget);
    expect(tester.widget<RustTextInputField>(modified).inputWindow.document,
        same(beta.document));
    expect(find.textContaining('dirty-20', findRichText: true), findsWidgets);
    expect(
        File('${workspace.path}/beta.rs').readAsStringSync(), 'fn beta() {}\n');
  });

  testWidgets(
      'Open Editors group menu closes selected groups and keeps their selection on Cancel',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    await mountPage(tester);
    final alphaRow = _openEditorsDoc('editor', 10);
    final betaRow = _openEditorsDoc('editor-2', 11);
    final alpha = await editDocument(tester, 10);
    final input = tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .firstWhere((field) => field.inputWindow == alpha);

    final leftHeading = find.byKey(const ValueKey('open-editors-group-editor'));
    const closeAll = ValueKey('open-editors-group-close-all');

    expect(input.focusNode!.hasPrimaryFocus, isTrue);
    await openRowMenu(tester, leftHeading);
    await tester.tap(find.byKey(closeAll));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(input.focusNode!.hasPrimaryFocus, isTrue);

    await tester.tap(alphaRow);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.tap(betaRow);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    final betaFocus = Focus.of(tester.element(betaRow));

    await openRowMenu(tester, leftHeading);
    await tester.tap(find.byKey(closeAll));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor-close-cancel')));
    await tester.pumpAndSettle();
    expect(betaFocus.hasPrimaryFocus, isTrue);
    expect(alphaRow, findsOneWidget);
    expect(betaRow, findsOneWidget);
    expect(alpha.document.resync().content, 'dirty-10\n');

    await openRowMenu(tester, leftHeading);
    await tester.tap(find.byKey(closeAll));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor-close-discard')));
    await tester.pumpAndSettle();
    expect(alphaRow, findsNothing);
    expect(betaRow, findsNothing);
    expect(File('${workspace.path}/alpha.rs').readAsStringSync(),
        'fn alpha() {}\n');
    expect(
        File('${workspace.path}/beta.rs').readAsStringSync(), 'fn beta() {}\n');
  });
  testWidgets('Open Editors row Close Others uses each selected owner group', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final stickyFile = File('${workspace.path}/sticky.rs')
      ..writeAsStringSync('fn sticky() {}\n');
    final other = File('${workspace.path}/other.rs')
      ..writeAsStringSync('fn other() {}\n');
    final saved = sessionStore.tryLoad()!;
    final groups = saved['groups'] as List;
    final left = groups.first as Map;
    (left['docs'] as List).addAll([
      {'id': 11, 'path': '${workspace.path}/beta.rs'},
      {'id': 12, 'path': stickyFile.path},
    ]);
    left['sticky'] = [12];
    left['welcomeEditor'] = {'index': 2, 'active': false};
    ((groups.last as Map)['docs'] as List).add({'id': 15, 'path': other.path});
    sessionStore.save(saved);
    await mountPage(tester);
    final alpha = _openEditorsDoc('editor', 10);
    final leftBeta = _openEditorsDoc('editor', 11);
    final rightBeta = _openEditorsDoc('editor-2', 11);
    final sticky = _openEditorsDoc('editor', 12);
    final unselected = _openEditorsDoc('editor-2', 15);
    final welcome = find.byKey(const ValueKey('open-editors-welcome-editor'));
    expect(leftBeta, findsOneWidget);
    expect(unselected, findsOneWidget);
    expect(welcome, findsOneWidget);
    final edited = await editDocument(tester, 11);
    final content = edited.document.resync().content;

    await tester.tap(alpha);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.tap(rightBeta);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    await tester.tap(alpha, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-editors-close-others')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('editor-close-dirty-dialog')),
      findsNothing,
    );
    expect(alpha, findsOneWidget);
    expect(rightBeta, findsOneWidget);
    expect(sticky, findsOneWidget);
    expect(leftBeta, findsNothing);
    expect(unselected, findsNothing);
    expect(welcome, findsNothing);
    expect(edited.document.resync().content, content);
    expect(edited.document.isDirty, isTrue);
    expect(
      File('${workspace.path}/beta.rs').readAsStringSync(),
      'fn beta() {}\n',
    );
    expect(other.readAsStringSync(), 'fn other() {}\n');
  });

  testWidgets(
    'Open Editors row Close Saved and Close All respect group scope',
    (tester) async {
      await prepareWorkspace(tester);
      await seedDirtyCounterOrder(tester);
      final clean = File('${workspace.path}/clean.rs')
        ..writeAsStringSync('fn clean() {}\n');
      final saved = sessionStore.tryLoad()!;
      final left = (saved['groups'] as List).first as Map;
      (left['docs'] as List).add({'id': 13, 'path': clean.path});
      left['sticky'] = [12];
      left['welcomeEditor'] = {'index': 2, 'active': false};
      sessionStore.save(saved);
      await mountPage(tester);
      final edited = await editDocument(tester, 10);
      final content = edited.document.resync().content;
      final alpha = _openEditorsDoc('editor', 10);
      final sticky = _openEditorsDoc('editor', 12);
      final cleanRow = _openEditorsDoc('editor', 13);
      final beta = _openEditorsDoc('editor-2', 11);
      final welcome = find.byKey(const ValueKey('open-editors-welcome-editor'));
      final dialog = find.byKey(const ValueKey('editor-close-dirty-dialog'));
      expect(cleanRow, findsOneWidget);
      expect(welcome, findsOneWidget);

      Future<void> choose(String action) async {
        await tester.tap(alpha, buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('open-editors-close-$action')));
        await tester.pumpAndSettle();
      }

      await tester.tap(alpha);
      await tester.pumpAndSettle();
      await choose('saved');
      expect(dialog, findsNothing);
      expect(cleanRow, findsNothing);
      expect(welcome, findsNothing);
      expect(alpha, findsOneWidget);
      expect(sticky, findsOneWidget);
      expect(beta, findsOneWidget);
      expect(edited.document.resync().content, content);

      await choose('all');
      expect(dialog, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('editor-close-cancel')));
      await tester.pumpAndSettle();
      expect(alpha, findsOneWidget);
      expect(sticky, findsOneWidget);
      expect(beta, findsOneWidget);
      expect(edited.document.resync().content, content);
      expect(edited.document.isDirty, isTrue);

      await choose('all');
      expect(dialog, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('editor-close-discard')));
      await tester.pumpAndSettle();
      expect(alpha, findsNothing);
      expect(sticky, findsOneWidget);
      expect(beta, findsOneWidget);
      expect(
        File('${workspace.path}/alpha.rs').readAsStringSync(),
        'fn alpha() {}\n',
      );
      expect(clean.readAsStringSync(), 'fn clean() {}\n');
      expect(
        File('${workspace.path}/beta.rs').readAsStringSync(),
        'fn beta() {}\n',
      );
    },
  );

  testWidgets('Open Editors row Save writes only the selected file documents', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedDirtyCounterOrder(tester);
    final alphaFile = File('${workspace.path}/alpha.rs');
    final betaFile = File('${workspace.path}/beta.rs');
    final gammaFile = File('${workspace.path}/gamma.rs');
    final originalAlpha = [
      0xef,
      0xbb,
      0xbf,
      ...utf8.encode('fn alpha() {}\r\n'),
    ];
    alphaFile.writeAsBytesSync(originalAlpha);
    final originalGamma = gammaFile.readAsBytesSync();
    final saved = sessionStore.tryLoad()!;
    final left = (saved['groups'] as List).first as Map;
    (left['docs'] as List).add({'id': 11, 'path': betaFile.path});
    sessionStore.save(saved);
    await mountPage(tester);
    final alpha = _openEditorsDoc('editor', 10);
    final beta = _openEditorsDoc('editor-2', 11);
    final sharedBeta = _openEditorsDoc('editor', 11);
    final gamma = _openEditorsDoc('editor', 12);
    final save = find.byKey(const ValueKey('open-editors-save-row'));

    Future<void> menu(Finder row) async {
      await tester.tap(row, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
    }

    await menu(alpha);
    expect(tester.widget<PopupMenuItem<String>>(save).enabled, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final leftEdited = await editDocument(tester, 10);
    final rightEdited = await editDocument(tester, 11);
    final unrelated = await editDocument(tester, 12);
    expect(alphaFile.readAsBytesSync(), originalAlpha);
    expect(betaFile.readAsStringSync(), 'fn beta() {}\n');

    await tester.tap(alpha);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.tap(sharedBeta);
    await tester.tap(beta);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    await menu(gamma);
    expect(tester.widget<PopupMenuItem<String>>(save).enabled, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await menu(alpha);
    expect(tester.widget<PopupMenuItem<String>>(save).enabled, isTrue);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(alphaFile.readAsBytesSync(), [
      0xef,
      0xbb,
      0xbf,
      ...utf8.encode('dirty-10\r\n'),
    ]);
    expect(betaFile.readAsStringSync(), 'dirty-11\n');
    expect(gammaFile.readAsBytesSync(), originalGamma);
    expect(leftEdited.document.isDirty, isFalse);
    expect(rightEdited.document.isDirty, isFalse);
    expect(unrelated.document.isDirty, isTrue);
    expect(leftEdited.document.resync().content, 'dirty-10\n');
    expect(rightEdited.document.resync().content, 'dirty-11\n');
    expect(unrelated.document.resync().content, 'dirty-12\n');
    await tester.pump(const Duration(milliseconds: 650));
    expect(sessionStore.tryLoad()?['focused'], 'editor');
  });

  testWidgets(
    'Open Editors row Save protects both sides of an external conflict',
    (tester) async {
      await prepareWorkspace(tester);
      await seedTwoGroups(tester);
      await tester.runAsync(() async {
        await mountPage(tester);
        final edited = await editDocument(tester, 10);
        final local = edited.document.resync().content;
        final alphaFile = File('${workspace.path}/alpha.rs');
        final alpha = _openEditorsDoc('editor', 10);
        final save = find.byKey(const ValueKey('open-editors-save-row'));
        const external = 'external bytes 🐙\r\n';
        alphaFile.writeAsStringSync(external);
        await Future<void>.delayed(const Duration(milliseconds: 1900));
        await tester.pump();
        expect(find.byKey(const ValueKey('disk-state-10')), findsOneWidget);

        Future<void> chooseSave() async {
          await tester.tap(alpha, buttons: kSecondaryMouseButton);
          await tester.pumpAndSettle();
          await tester.tap(save);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('external-conflict-dialog')),
            findsOneWidget,
          );
        }

        await chooseSave();
        await tester.tap(
          find.byKey(const ValueKey('external-conflict-cancel')),
        );
        await tester.pumpAndSettle();
        expect(alphaFile.readAsStringSync(), external);
        expect(edited.document.resync().content, local);
        expect(edited.document.isDirty, isTrue);

        await chooseSave();
        await tester.tap(
          find.byKey(const ValueKey('external-conflict-confirm-overwrite')),
        );
        await tester.pumpAndSettle();
        expect(alphaFile.readAsStringSync(), local);
        expect(edited.document.isDirty, isFalse);
        expect(alpha, findsOneWidget);
      });
    },
  );

  testWidgets(
    'Open Editors untitled Save writes files before asking for a path',
    (tester) async {
      await prepareWorkspace(tester);
      await seedTwoGroups(tester);
      final saved = sessionStore.tryLoad()!;
      final left = (saved['groups'] as List).first as Map;
      (left['docs'] as List).addAll([
        {'id': 20, 'text': ''},
        {'id': 21, 'text': ''},
      ]);
      sessionStore.save(saved);
      await mountPage(tester);
      final alphaFile = File('${workspace.path}/alpha.rs');
      final output = File('${workspace.path}/chosen.txt');
      final alpha = _openEditorsDoc('editor', 10);
      final first = _openEditorsDoc('editor', 20);
      final second = _openEditorsDoc('editor', 21);
      final savedAlpha = await editDocument(tester, 10);
      final firstDraft = await editDocument(tester, 20);
      final secondDraft = await editDocument(tester, 21);
      final path = find.byKey(const ValueKey('save-as-path'));

      Future<void> chooseSave(Finder row) async {
        await tester.tap(row, buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('open-editors-save-row')));
        await tester.pumpAndSettle();
      }

      await tester.tap(alpha);
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.tap(first);
      await tester.tap(second);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      await chooseSave(second);

      expect(alphaFile.readAsStringSync(), 'dirty-10\n');
      expect(savedAlpha.document.isDirty, isFalse);
      expect(path, findsOneWidget);
      expect(
        tester
            .widgetList<RustTextInputField>(find.byType(RustTextInputField))
            .any((field) => field.inputWindow.document.id == 21),
        isTrue,
      );
      expect(output.existsSync(), isFalse);
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
      expect(path, findsNothing);
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);
      expect(firstDraft.document.isDirty, isTrue);
      expect(secondDraft.document.isDirty, isTrue);
      expect(firstDraft.document.resync().content, 'dirty-20\n');
      expect(secondDraft.document.resync().content, 'dirty-21\n');

      await tester.tap(second);
      await tester.pumpAndSettle();
      await chooseSave(second);
      await tester.enterText(path, output.path);
      await tester.tap(find.byKey(const ValueKey('save-as-confirm')));
      await tester.pumpAndSettle();
      expect(path, findsNothing);
      expect(output.readAsStringSync(), 'dirty-21\n');
      expect(secondDraft.document.isDirty, isFalse);
      expect(firstDraft.document.isDirty, isTrue);
      expect(second, findsOneWidget);
      final focused = tester
          .widgetList<RustTextInputField>(find.byType(RustTextInputField))
          .firstWhere((field) => field.inputWindow.document.id == 21);
      expect(focused.inputWindow.document, same(secondDraft.document));
      expect(focused.focusNode?.hasPrimaryFocus, isTrue);
    },
  );

  testWidgets('Open Editors untitled Save protects paths opened elsewhere', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final reserved = File('${workspace.path}/reserved.txt')
      ..writeAsStringSync('previous content\n');
    final saved = sessionStore.tryLoad()!;
    final left = (saved['groups'] as List).first as Map;
    (left['docs'] as List).add({'id': 20, 'text': ''});
    sessionStore.save(saved);
    await mountPage(tester);
    final unnamed = _openEditorsDoc('editor', 20);
    final item = find.byKey(const ValueKey('open-editors-save-row'));
    final path = find.byKey(const ValueKey('save-as-path'));

    Future<void> openMenu() async {
      await tester.tap(unnamed, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
    }

    await openMenu();
    expect(tester.widget<PopupMenuItem<String>>(item).enabled, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final draft = await editDocument(tester, 20);

    Future<void> tryPath(String value) async {
      await openMenu();
      await tester.tap(item);
      await tester.pumpAndSettle();
      await tester.enterText(path, value);
      await tester.tap(find.byKey(const ValueKey('save-as-confirm')));
      await tester.pumpAndSettle();
    }

    final beta = File('${workspace.path}/beta.rs');
    await tryPath(beta.path);
    expect(beta.readAsStringSync(), 'fn beta() {}\n');
    expect(draft.document.isDirty, isTrue);
    expect(find.text('该路径已在其他标签中打开'), findsOneWidget);

    await tryPath(reserved.path);
    await tester.tap(find.byKey(const ValueKey('save-as-overwrite-cancel')));
    await tester.pumpAndSettle();
    expect(reserved.readAsStringSync(), 'previous content\n');
    expect(draft.document.resync().content, 'dirty-20\n');
    expect(draft.document.isDirty, isTrue);
    expect(unnamed, findsOneWidget);
  });

  testWidgets('Open Editors Save key uses selection and unselected focus', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedDirtyCounterOrder(tester);
    await mountPage(tester);
    final alpha = _openEditorsDoc('editor', 10);
    final gamma = _openEditorsDoc('editor', 12);
    final beta = _openEditorsDoc('editor-2', 11);
    final alphaFile = File('${workspace.path}/alpha.rs');
    final betaFile = File('${workspace.path}/beta.rs');
    final gammaFile = File('${workspace.path}/gamma.rs');
    final a = await editDocument(tester, 10);
    final b = await editDocument(tester, 11);
    final c = await editDocument(tester, 12);

    Future<void> saveKey() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
    }

    await tester.tap(alpha);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.tap(beta);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(beta)).hasPrimaryFocus, isTrue);

    await saveKey();
    expect(alphaFile.readAsStringSync(), 'dirty-10\n');
    expect(betaFile.readAsStringSync(), 'dirty-11\n');
    expect(gammaFile.readAsStringSync(), 'fn gamma() {}\n');
    expect(a.document.isDirty, isFalse);
    expect(b.document.isDirty, isFalse);
    expect(c.document.isDirty, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(gamma)).hasPrimaryFocus, isTrue);
    await saveKey();
    expect(gammaFile.readAsStringSync(), 'dirty-12\n');
    expect(c.document.isDirty, isFalse);
    expect(Focus.of(tester.element(gamma)).hasPrimaryFocus, isTrue);

    final field = tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .firstWhere((field) => field.inputWindow.document.id == 10);
    field.focusNode!.requestFocus();
    await tester.pump();
    const editorText = 'editor focus write\n';
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: editorText,
        selection: TextSelection.collapsed(offset: 19),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(a.document.isDirty, isTrue);
    await saveKey();
    expect(alphaFile.readAsStringSync(), editorText);
    expect(a.document.isDirty, isFalse);
    expect(betaFile.readAsStringSync(), 'dirty-11\n');
    expect(gammaFile.readAsStringSync(), 'dirty-12\n');
  });

  testWidgets('Open Editors Save key opens untitled in displayed order', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final saved = sessionStore.tryLoad()!;
    final left = (saved['groups'] as List).first as Map;
    (left['docs'] as List).addAll([
      {'id': 20, 'text': ''},
      {'id': 21, 'text': ''},
    ]);
    left['welcomeEditor'] = {'index': 0, 'active': false};
    sessionStore.save(saved);
    await mountPage(tester);
    final firstDraft = await editDocument(tester, 20);
    final secondDraft = await editDocument(tester, 21);
    final first = _openEditorsDoc('editor', 20);
    final second = _openEditorsDoc('editor', 21);
    final welcome = find.byKey(const ValueKey('open-editors-welcome-editor'));
    final path = find.byKey(const ValueKey('save-as-path'));

    Future<void> addSelected(Finder row) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.tap(row);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
    }

    Future<void> saveKey() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
    }

    await tester.tap(second);
    await tester.pumpAndSettle();
    await addSelected(first);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(second)).hasPrimaryFocus, isTrue);

    await saveKey();
    expect(path, findsOneWidget);
    expect(
      tester
          .widgetList<RustTextInputField>(find.byType(RustTextInputField))
          .any((field) => field.inputWindow.document.id == 20),
      isTrue,
    );
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(path, findsNothing);

    await tester.tap(welcome);
    await tester.pumpAndSettle();
    await addSelected(second);
    expect(Focus.of(tester.element(second)).hasPrimaryFocus, isTrue);
    await saveKey();
    expect(path, findsOneWidget);
    expect(
      tester
          .widgetList<RustTextInputField>(find.byType(RustTextInputField))
          .any((field) => field.inputWindow.document.id == 21),
      isTrue,
    );
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(path, findsNothing);
    expect(firstDraft.document.isDirty, isTrue);
    expect(secondDraft.document.isDirty, isTrue);
    expect(File('${workspace.path}/untitled.txt').existsSync(), isFalse);
  });

  testWidgets('canonical Save keeps the legacy binding and title menu hint', (
    tester,
  ) async {
    const canonical = 'workbench.action.files.save';
    const legacy = 'file.save';
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    File('${baseOf()}/keybindings.json').writeAsStringSync(
      jsonEncode([
        {'key': 'ctrl+s', 'command': '-$legacy'},
        {'key': 'f7', 'command': legacy},
      ]),
    );
    await mountPage(tester);
    final alphaFile = File('${workspace.path}/alpha.rs');
    final betaFile = File('${workspace.path}/beta.rs');
    await tester.tap(_openEditorsDoc('editor', 10));
    await tester.pumpAndSettle();
    final alpha = await editDocument(tester, 10);
    final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
    final command = title.commands.byId(canonical);
    expect(command?.id, canonical);
    expect(title.commands.byId(legacy), same(command));
    expect(
      title.commands.all.where((entry) => entry.title == '保存').map((e) => e.id),
      [canonical],
    );
    final menu = title.menus.firstWhere((group) => group.$1.startsWith('文件'));
    final save = menu.$2.singleWhere((item) => item.commandId == canonical);
    expect(save.label, contains('F7'));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    expect(alphaFile.readAsStringSync(), 'fn alpha() {}\n');
    expect(alpha.document.isDirty, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.f7);
    await tester.pumpAndSettle();
    expect(alphaFile.readAsStringSync(), 'dirty-10\n');
    expect(alpha.document.isDirty, isFalse);

    await tester.tap(_openEditorsDoc('editor-2', 11));
    await tester.pumpAndSettle();
    final beta = await editDocument(tester, 11);
    await title.commands.execute(canonical);
    await tester.pumpAndSettle();
    expect(betaFile.readAsStringSync(), 'dirty-11\n');
    expect(beta.document.isDirty, isFalse);
  });

  testWidgets('Save All writes dirty files in both groups from the toolbar', (
    tester,
  ) async {
    const commandId = 'workbench.action.files.saveAll';
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final alphaFile = File('${workspace.path}/alpha.rs');
    final betaFile = File('${workspace.path}/beta.rs');
    final saved = sessionStore.tryLoad()!;
    final right = (saved['groups'] as List).last as Map;
    (right['docs'] as List).add({'id': 10, 'path': alphaFile.path});
    sessionStore.save(saved);
    await mountPage(tester);

    AlulaTitleBar titleBar() =>
        tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
    TitleMenuItem saveAllMenu() => titleBar()
        .menus
        .firstWhere((entry) => entry.$1.startsWith('文件'))
        .$2
        .singleWhere((item) => item.commandId == commandId);
    final toolbar = find.byKey(const ValueKey('open-editors-save-all'));
    expect(toolbar, findsOneWidget);
    expect(saveAllMenu().enabled, isFalse);
    final saveAll = titleBar().commands.byId(commandId);
    expect(saveAll?.id, commandId);
    expect(titleBar().commands.byId('saveAll'), same(saveAll));
    await tester.tap(toolbar);
    await tester.pumpAndSettle();
    expect(alphaFile.readAsStringSync(), 'fn alpha() {}\n');
    expect(betaFile.readAsStringSync(), 'fn beta() {}\n');

    final leftAlpha = _openEditorsDoc('editor', 10);
    await tester.tap(leftAlpha);
    await tester.pumpAndSettle();
    final alpha = await editDocument(tester, 10);
    await tester.tap(_openEditorsDoc('editor-2', 11));
    await tester.pumpAndSettle();
    final beta = await editDocument(tester, 11);
    await tester.tap(leftAlpha);
    await tester.pumpAndSettle();
    expect(saveAllMenu().enabled, isTrue);
    expect(alphaFile.readAsStringSync(), 'fn alpha() {}\n');
    expect(betaFile.readAsStringSync(), 'fn beta() {}\n');

    await tester.tap(toolbar);
    await tester.pumpAndSettle();
    expect(alphaFile.readAsStringSync(), 'dirty-10\n');
    expect(betaFile.readAsStringSync(), 'dirty-11\n');
    expect(alpha.document.isDirty, isFalse);
    expect(beta.document.isDirty, isFalse);
    expect(_openEditorsDoc('editor-2', 10), findsOneWidget);
    expect(saveAllMenu().enabled, isFalse);
  });

  testWidgets('Save All writes named files before opening recent drafts', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final saved = sessionStore.tryLoad()!;
    final groups = (saved['groups'] as List).cast<Map>();
    (groups.first['docs'] as List).add({'id': 20, 'text': ''});
    (groups.last['docs'] as List).add({'id': 21, 'text': ''});
    sessionStore.save(saved);
    await mountPage(tester);

    final alphaFile = File('${workspace.path}/alpha.rs');
    final betaFile = File('${workspace.path}/beta.rs');
    final first = _openEditorsDoc('editor', 20);
    final second = _openEditorsDoc('editor-2', 21);
    final path = find.byKey(const ValueKey('save-as-path'));
    final toolbar = find.byKey(const ValueKey('open-editors-save-all'));
    final alpha = await editDocument(tester, 10);
    final beta = await editDocument(tester, 11);
    final firstDraft = await editDocument(tester, 20);
    await tester.tap(second);
    await tester.pumpAndSettle();
    final secondDraft = await editDocument(tester, 21);

    RustTextInputField field(int id) => tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .firstWhere((field) => field.inputWindow.document.id == id);
    Future<void> expectDraftOwner(String region, int id) async {
      await tester.pump(const Duration(milliseconds: 550));
      final state = sessionStore.tryLoad()!;
      expect(state['focused'], region);
      final group = (state['groups'] as List)
          .cast<Map>()
          .singleWhere((record) => record['region'] == region);
      expect(group['active'], id);
    }

    Future<void> cancel() async {
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
    }

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pumpAndSettle();
    expect(path, findsOneWidget);
    await expectDraftOwner('editor-2', 21);
    expect(alphaFile.readAsStringSync(), 'dirty-10\n');
    expect(betaFile.readAsStringSync(), 'dirty-11\n');
    expect(alpha.document.isDirty, isFalse);
    expect(beta.document.isDirty, isFalse);
    await cancel();
    expect(path, findsNothing);
    expect(field(21).focusNode!.hasPrimaryFocus, isTrue);
    expect(firstDraft.document.isDirty, isTrue);
    expect(secondDraft.document.isDirty, isTrue);
    expect(workspace.listSync().length, 2);

    await tester.tap(first);
    await tester.pumpAndSettle();
    await tester.tap(toolbar);
    await tester.pumpAndSettle();
    expect(path, findsOneWidget);
    await expectDraftOwner('editor', 20);
    final firstPath = File('${workspace.path}/first.txt');
    await tester.enterText(path, firstPath.path);
    await tester.tap(find.byKey(const ValueKey('save-as-confirm')));
    await tester.pumpAndSettle();
    expect(firstPath.readAsStringSync(), 'dirty-20\n');
    expect(path, findsOneWidget);
    await expectDraftOwner('editor-2', 21);
    await cancel();
    expect(path, findsNothing);
    expect(firstDraft.document.isDirty, isFalse);
    expect(secondDraft.document.isDirty, isTrue);
    expect(secondDraft.document.resync().content, 'dirty-21\n');
    expect(field(21).focusNode!.hasPrimaryFocus, isTrue);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('group Save All follows the clicked group and dirty enablement', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedDirtyCounterOrder(tester);
    await mountPage(tester);

    final rightGroup =
        find.byKey(const ValueKey('open-editors-group-editor-2'));
    final action = find.byKey(const ValueKey('open-editors-group-save-all'));
    final alphaFile = File('${workspace.path}/alpha.rs');
    final betaFile = File('${workspace.path}/beta.rs');

    Future<void> openMenu() async {
      await tester.tap(rightGroup, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
    }

    await openMenu();
    expect(action, findsOneWidget);
    expect(tester.widget<PopupMenuItem<String>>(action).enabled, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    final alpha = await editDocument(tester, 10);
    await openMenu();
    expect(tester.widget<PopupMenuItem<String>>(action).enabled, isTrue);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(alphaFile.readAsStringSync(), 'fn alpha() {}\n');
    expect(alpha.document.isDirty, isTrue);

    final beta = await editDocument(tester, 11);
    await tester.tap(_openEditorsDoc('editor', 10));
    await tester.pumpAndSettle();
    await openMenu();
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(alphaFile.readAsStringSync(), 'fn alpha() {}\n');
    expect(betaFile.readAsStringSync(), 'dirty-11\n');
    expect(alpha.document.isDirty, isTrue);
    expect(beta.document.isDirty, isFalse);
  });

  testWidgets('group Save All includes all documents in selected row groups', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedDirtyCounterOrder(tester);
    await mountPage(tester);
    final alpha = await editDocument(tester, 10);
    final gamma = await editDocument(tester, 12);
    final beta = await editDocument(tester, 11);
    final rightGroup =
        find.byKey(const ValueKey('open-editors-group-editor-2'));

    await tester.tap(_openEditorsDoc('editor', 10));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.tap(_openEditorsDoc('editor-2', 11));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    await tester.tap(rightGroup, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-editors-group-save-all')));
    await tester.pumpAndSettle();

    for (final (name, doc, id) in [
      ('alpha.rs', alpha, 10),
      ('gamma.rs', gamma, 12),
      ('beta.rs', beta, 11),
    ]) {
      expect(File('${workspace.path}/$name').readAsStringSync(), 'dirty-$id\n');
      expect(doc.document.isDirty, isFalse);
    }
  });

  testWidgets('group Save All captures editor or list focus before palette', (
    tester,
  ) async {
    await prepareWorkspace(tester);
    await seedDirtyCounterOrder(tester);
    await mountPage(tester);
    final alpha = await editDocument(tester, 10);
    final gamma = await editDocument(tester, 12);
    final beta = await editDocument(tester, 11);
    final alphaRow = _openEditorsDoc('editor', 10);
    final betaRow = _openEditorsDoc('editor-2', 11);
    final alphaFile = File('${workspace.path}/alpha.rs');
    final betaFile = File('${workspace.path}/beta.rs');
    final gammaFile = File('${workspace.path}/gamma.rs');
    final palette = find.byKey(const ValueKey('quick-input'));
    final commandInput = find.descendant(
      of: palette,
      matching: find.byType(TextField),
    );
    Future<void> chooseSaveAllInGroup() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      await tester.enterText(commandInput, '组内全部保存');
      await tester.pumpAndSettle();
      final item = find.descendant(
        of: palette,
        matching: find.text('文件: 组内全部保存'),
      );
      expect(item, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
    }

    await tester.tap(alphaRow);
    await tester.pumpAndSettle();
    final alphaField = tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .firstWhere((field) => field.inputWindow.document.id == 10);
    alphaField.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    await chooseSaveAllInGroup();
    expect(alphaFile.readAsStringSync(), 'dirty-10\n');
    expect(gammaFile.readAsStringSync(), 'dirty-12\n');
    expect(betaFile.readAsStringSync(), 'fn beta() {}\n');
    expect(beta.document.isDirty, isTrue);
    expect(gamma.document.isDirty, isFalse);

    const revised = 'edited after palette\n';
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: revised,
        selection: TextSelection.collapsed(offset: 21),
      ),
    );
    await tester.pumpAndSettle();
    expect(alpha.document.isDirty, isTrue);
    await tester.tap(alphaRow);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.tap(betaRow);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    await chooseSaveAllInGroup();
    expect(alphaFile.readAsStringSync(), revised);
    expect(betaFile.readAsStringSync(), 'dirty-11\n');
    expect(alpha.document.isDirty, isFalse);
    expect(beta.document.isDirty, isFalse);
  });

  testWidgets('Save All Files saves paths and preserves both untitled drafts', (
    tester,
  ) async {
    const commandId = 'workbench.action.files.saveFiles';
    await prepareWorkspace(tester);
    await seedDirtyCounterOrder(tester);
    final alphaFile = File('${workspace.path}/alpha.rs');
    final betaFile = File('${workspace.path}/beta.rs');
    final gammaFile = File('${workspace.path}/gamma.rs');
    final saved = sessionStore.tryLoad()!;
    final groups = (saved['groups'] as List).cast<Map>();
    (groups.first['docs'] as List).add({'id': 20, 'text': ''});
    (groups.last['docs'] as List).addAll([
      {'id': 10, 'path': alphaFile.path},
      {'id': 21, 'text': ''},
    ]);
    sessionStore.save(saved);
    await mountPage(tester);

    final alpha = await editDocument(tester, 10);
    final gamma = await editDocument(tester, 12);
    final beta = await editDocument(tester, 11);
    final firstDraft = await editDocument(tester, 20);
    await tester.tap(_openEditorsDoc('editor-2', 21));
    await tester.pumpAndSettle();
    final secondDraft = await editDocument(tester, 21);
    final palette = find.byKey(const ValueKey('quick-input'));
    final pathDialog = find.byKey(const ValueKey('save-as-path'));

    Future<void> saveFiles() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        '保存所有文件',
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: palette, matching: find.text('文件: 保存所有文件')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
      expect(pathDialog, findsNothing);
      final focusedDraft = tester
          .widgetList<RustTextInputField>(find.byType(RustTextInputField))
          .singleWhere((field) => field.inputWindow.document.id == 21);
      expect(focusedDraft.focusNode!.hasPrimaryFocus, isTrue);
      expect(firstDraft.document.isDirty, isTrue);
      expect(secondDraft.document.isDirty, isTrue);
      expect(firstDraft.document.resync().content, 'dirty-20\n');
      expect(secondDraft.document.resync().content, 'dirty-21\n');
      expect(workspace.listSync().length, 3);
    }

    await saveFiles();
    final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
    final command = title.commands.byId(commandId);
    expect(command?.id, commandId);
    expect(command?.shortcut, isNull);
    expect(alphaFile.readAsStringSync(), 'dirty-10\n');
    expect(betaFile.readAsStringSync(), 'dirty-11\n');
    expect(gammaFile.readAsStringSync(), 'dirty-12\n');
    for (final file in [alpha, beta, gamma]) {
      expect(file.document.isDirty, isFalse);
    }
    expect(_openEditorsDoc('editor-2', 10), findsOneWidget);

    await saveFiles();
    expect(alphaFile.readAsStringSync(), 'dirty-10\n');
    expect(betaFile.readAsStringSync(), 'dirty-11\n');
    expect(gammaFile.readAsStringSync(), 'dirty-12\n');
  });

  testWidgets(
    'canonical Save As rebinds the key and keeps the File menu path',
    (tester) async {
      const canonical = 'workbench.action.files.saveAs';
      const legacy = 'file.saveAs';
      await prepareWorkspace(tester);
      await seedTwoGroups(tester);
      File('${baseOf()}/keybindings.json').writeAsStringSync(
        jsonEncode([
          {'key': 'ctrl+shift+s', 'command': '-$legacy'},
          {'key': 'f7', 'command': legacy},
        ]),
      );
      await mountPage(tester);

      final original = File('${workspace.path}/alpha.rs');
      final copy = File('${workspace.path}/copy.rs');
      final beta = File('${workspace.path}/beta.rs');
      await tester.tap(_openEditorsDoc('editor', 10));
      await tester.pumpAndSettle();
      final alpha = await editDocument(tester, 10);
      final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
      final command = title.commands.byId(canonical);
      expect(command?.id, canonical);
      expect(title.commands.byId(legacy), same(command));
      final menu = title.menus.firstWhere((entry) => entry.$1.startsWith('文件'));
      final saveAs = menu.$2.singleWhere((item) => item.commandId == canonical);
      expect(saveAs.label, contains('F7'));
      final picker = find.byKey(const ValueKey('save-as-path'));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      expect(picker, findsNothing);
      expect(original.readAsStringSync(), 'fn alpha() {}\n');
      expect(alpha.document.isDirty, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.f7);
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(picker).initialValue, original.path);
      await tester.enterText(picker, copy.path);
      await tester.tap(find.byKey(const ValueKey('save-as-confirm')));
      await tester.pumpAndSettle();
      expect(picker, findsNothing);
      expect(copy.readAsStringSync(), 'dirty-10\n');
      expect(original.readAsStringSync(), 'fn alpha() {}\n');
      expect(alpha.document.isDirty, isFalse);

      await tester.tap(_openEditorsDoc('editor-2', 11));
      await tester.pumpAndSettle();
      await tester.tap(find.text('文件(F)'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('另存为…(A)'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(picker).initialValue, beta.path);
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
      expect(picker, findsNothing);
      expect(beta.readAsStringSync(), 'fn beta() {}\n');
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
      'Open Editors Save As sequences selected paths and stops on cancel',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    await mountPage(tester);
    final alpha = await editDocument(tester, 10);
    await tester.tap(_openEditorsDoc('editor-2', 11));
    await tester.pumpAndSettle();
    final beta = await editDocument(tester, 11);
    final alphaRow = _openEditorsDoc('editor', 10);
    final betaRow = _openEditorsDoc('editor-2', 11);
    final originalAlpha = File('${workspace.path}/alpha.rs');
    final originalBeta = File('${workspace.path}/beta.rs');
    final occupied = File('${workspace.path}/occupied.rs')
      ..writeAsStringSync('already present\n');
    final copy = File('${workspace.path}/alpha-copy.rs');
    final picker = find.byKey(const ValueKey('save-as-path'));

    Future<void> selectBoth() async {
      await tester.tap(alphaRow);
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.tap(betaRow);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      expect(Focus.of(tester.element(betaRow)).hasPrimaryFocus, isTrue);
    }

    Future<void> saveAs() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
    }

    Future<void> cancelPath() async {
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
    }

    String? proposedPath() {
      expect(picker, findsOneWidget);
      return tester.widget<TextFormField>(picker).initialValue;
    }

    void checkOriginals() {
      expect(originalAlpha.readAsStringSync(), 'fn alpha() {}\n');
      expect(originalBeta.readAsStringSync(), 'fn beta() {}\n');
      expect(occupied.readAsStringSync(), 'already present\n');
    }

    await selectBoth();
    await saveAs();
    expect(proposedPath(), originalAlpha.path);
    await cancelPath();
    expect(picker, findsNothing);
    expect(alpha.document.isDirty, isTrue);
    expect(beta.document.isDirty, isTrue);
    expect(copy.existsSync(), isFalse);
    checkOriginals();

    await selectBoth();
    await saveAs();
    expect(proposedPath(), originalAlpha.path);
    await tester.enterText(picker, occupied.path);
    await tester.tap(find.byKey(const ValueKey('save-as-confirm')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save-as-overwrite-cancel')));
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(alpha.document.isDirty, isTrue);
    expect(beta.document.isDirty, isTrue);
    checkOriginals();

    await selectBoth();
    await saveAs();
    expect(proposedPath(), originalAlpha.path);
    await tester.enterText(picker, copy.path);
    await tester.tap(find.byKey(const ValueKey('save-as-confirm')));
    await tester.pumpAndSettle();
    expect(copy.readAsStringSync(), 'dirty-10\n');
    expect(proposedPath(), originalBeta.path);
    await cancelPath();
    expect(picker, findsNothing);
    expect(alpha.document.isDirty, isFalse);
    expect(beta.document.isDirty, isTrue);
    expect(beta.document.resync().content, 'dirty-11\n');
    checkOriginals();

    final focused = tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .singleWhere((field) => field.inputWindow.document.id == 11);
    expect(focused.focusNode!.hasPrimaryFocus, isTrue);
    await saveAs();
    expect(proposedPath(), originalBeta.path);
    await cancelPath();
    expect(picker, findsNothing);
    expect(copy.readAsStringSync(), 'dirty-10\n');
    checkOriginals();
  });

  testWidgets('Welcome row opens its saved step and closes through its group',
      (tester) async {
    await prepareWorkspace(tester);
    await seedTwoGroups(tester);
    final saved = sessionStore.tryLoad()!;
    final groups = saved['groups'] as List;
    (groups.first as Map)['welcomeEditor'] = {
      'index': 1,
      'active': false,
      'step': 'quick-open',
    };
    (groups.last as Map)['welcomeEditor'] = {
      'index': 1,
      'active': false,
    };
    sessionStore.save(saved);
    await mountPage(tester);
    await tester.pumpAndSettle();

    final left = find.byKey(const ValueKey('open-editors-welcome-editor'));
    final right = find.byKey(const ValueKey('open-editors-welcome-editor-2'));
    final leftClose =
        find.byKey(const ValueKey('open-editors-close-welcome-editor'));
    final beta = _openEditorsDoc('editor-2', 11);
    expect(left, findsOneWidget);
    expect(right, findsOneWidget);

    final betaFocus = Focus.of(tester.element(beta));
    betaFocus.requestFocus();
    await tester.pump();
    await tester.tap(right, buttons: kMiddleMouseButton);
    await tester.pumpAndSettle();
    expect(right, findsNothing);
    expect(left, findsOneWidget);
    expect(betaFocus.hasPrimaryFocus, isTrue);
    expect(find.byKey(const ValueKey('wb-region-editor-2')), findsOneWidget);

    await tester.tap(left);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('walkthrough-current-quick-open')),
        findsOneWidget);
    final leftFocus = Focus.of(tester.element(left));
    expect(leftFocus.hasPrimaryFocus, isTrue);
    expect(_openEditorsDirtyAction(), findsNothing);

    await tester.tap(_openEditorsDoc('editor', 10));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('walkthrough-page')), findsNothing);
    leftFocus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('walkthrough-current-quick-open')),
        findsOneWidget);
    expect(leftFocus.hasPrimaryFocus, isTrue);

    await tester.tap(leftClose);
    await tester.pumpAndSettle();
    expect(left, findsNothing);
    final editor = tester
        .widgetList<RustTextInputField>(find.byType(RustTextInputField))
        .firstWhere((field) => field.inputWindow.document.id == 10);
    expect(editor.focusNode?.hasPrimaryFocus, isTrue);
    expect(editor.inputWindow.document.resync().content, 'fn alpha() {}\n');
    expect(
        File('${workspace.path}/beta.rs').readAsStringSync(), 'fn beta() {}\n');
  });

  testWidgets('Welcome row follows tab order and non-file resource sorting',
      (tester) async {
    await prepareWorkspace(tester);
    final zeta = File('${workspace.path}/zeta.rs')..writeAsStringSync('zeta\n');
    final alpha = File('${workspace.path}/alpha.rs')
      ..writeAsStringSync('alpha\n');
    sessionStore.save({
      'v': 1,
      'openEditorsVisible': true,
      'editorTabMode': 'multiple',
      'focused': 'editor',
      'groups': [
        {
          'region': 'editor',
          'active': 10,
          'docs': [
            {'id': 10, 'path': zeta.path},
            {'id': 11, 'path': alpha.path},
            {'id': 12, 'text': ''},
          ],
          'welcomeEditor': {'index': 1, 'active': false},
        },
      ],
    });
    await mountPage(tester);
    await tester.pumpAndSettle();

    final welcome = find.byKey(const ValueKey('open-editors-welcome-editor'));
    final zetaRow = _openEditorsDoc('editor', 10);
    final alphaRow = _openEditorsDoc('editor', 11);
    final untitled = _openEditorsDoc('editor', 12);
    expect(welcome, findsOneWidget);
    double y(Finder row) => tester.getTopLeft(row).dy;
    expect(y(zetaRow), lessThan(y(welcome)));
    expect(y(welcome), lessThan(y(alphaRow)));

    final tabZeta = tester.getTopLeft(_tabIn('editor', 10));
    final tabAlpha = tester.getTopLeft(_tabIn('editor', 11));
    await tester.tap(find.byKey(const ValueKey('open-editors-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-editors-sort-fullPath')));
    await tester.pumpAndSettle();
    expect(y(untitled), lessThan(y(welcome)));
    expect(y(welcome), lessThan(y(alphaRow)));
    expect(y(alphaRow), lessThan(y(zetaRow)));
    expect(tester.getTopLeft(_tabIn('editor', 10)), tabZeta);
    expect(tester.getTopLeft(_tabIn('editor', 11)), tabAlpha);
    await tester.tap(find.byKey(const ValueKey('open-editors-sort')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('open-editors-sort-alphabetical')));
    await tester.pumpAndSettle();
    expect(welcome, findsOneWidget);
    expect(y(alphaRow), lessThan(y(zetaRow)));
    final close =
        find.byKey(const ValueKey('open-editors-close-welcome-editor'));
    expect(close, findsOneWidget);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(welcome, findsNothing);
    expect(alphaRow, findsOneWidget);
    expect(zetaRow, findsOneWidget);
  });

  testWidgets(
    'the collapse toggle persists across a session restore',
    (tester) async {
      await prepareWorkspace(tester);
      await seedTwoGroups(tester);
      await mountPage(tester);
      expect(_openEditorsDoc('editor', 10), findsOneWidget,
          reason: 'the section starts expanded');

      await tester.tap(find.byKey(const ValueKey('open-editors-header')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(_openEditorsDoc('editor', 10), findsNothing,
          reason: 'the collapsed section hides the rows');
      expect(sessionStore.tryLoad()?['openEditorsCollapsed'], isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await mountPage(tester);
      expect(_openEditorsDoc('editor', 10), findsNothing,
          reason: 'session restore reapplies the collapsed state');
      expect(sessionStore.tryLoad()?['openEditorsCollapsed'], isTrue);

      // Re-expanding shows the rows again.
      await tester.tap(find.byKey(const ValueKey('open-editors-header')));
      await tester.pumpAndSettle();
      expect(_openEditorsDoc('editor', 10), findsOneWidget);
    },
  );
}

Future<void> _deleteDirectoryWithRetry(Directory directory) async {
  for (var attempt = 0; attempt < 50; attempt++) {
    if (!directory.existsSync()) return;
    try {
      await directory.delete(recursive: true);
      return;
    } on FileSystemException {
      if (attempt == 49) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}
