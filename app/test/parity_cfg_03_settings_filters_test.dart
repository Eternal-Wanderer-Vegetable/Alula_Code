import 'dart:io';

import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/workbench/settings_editor.dart';
import 'package:alula_app/workbench/settings_filters.dart';
import 'package:alula_app/workbench/settings_search.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

Finder _key(String key) => find.byKey(ValueKey(key));

void main() {
  final cases = <(String, String, String)>[
    (
      '@id:"editor.fontSize,editor.tabSize"',
      'editor.fontSize',
      'editor.suggestFontSize'
    ),
    ('@id:editor.tab*', 'editor.tabSize', 'editor.fontSize'),
    ('@lang:rust,markdown', 'editor.tabSize', 'window.zoomLevel'),
    ('@tag:accessibility', 'editor.accessibilitySupport', 'editor.fontSize'),
    ('@tag:notebookLayout', 'notebook.cellFocusIndicator', 'editor.fontSize'),
    (
      '@tag:notebookOutputLayout',
      'notebook.output.fontFamily',
      'editor.fontSize'
    ),
    (
      '@tag:requireTrustedWorkspace',
      'editor.renderControlCharacters',
      'editor.fontSize'
    ),
    (
      '@tag:workspaceTrust',
      'security.workspace.trust.enabled',
      'editor.fontSize'
    ),
    ('@tag:usesOnlineServices', 'extensions.autoUpdate', 'editor.fontSize'),
    ('@tag:telemetry', 'telemetry.telemetryLevel', 'editor.fontSize'),
    ('@tag:preview', 'editor.occurrencesHighlightDelay', 'editor.fontSize'),
    ('@tag:experimental', 'breadcrumbs.showEditorType', 'editor.fontSize'),
    ('@tag:advanced', 'extensions.requestTimeout', 'editor.fontSize'),
    (
      '@tag:advanced @tag:usesOnlineServices',
      'extensions.requestTimeout',
      'extensions.autoUpdate'
    ),
    ('@feature:scm', 'scm.alwaysShowActions', 'git.enabled'),
    ('@feature:explorer,search', 'explorer.compactFolders', 'git.enabled'),
    ('@feature:explorer,search', 'search.actionsPosition', 'git.enabled'),
    ('@feature:debug', 'debug.allowBreakpointsEverywhere', 'editor.fontSize'),
    ('@feature:extensions', 'extensions.autoUpdate', 'editor.fontSize'),
    ('@feature:terminal', 'terminal.explorerKind', 'editor.fontSize'),
    ('@feature:task', 'task.autoDetect', 'editor.fontSize'),
    ('@feature:problems', 'problems.autoReveal', 'editor.fontSize'),
    ('@feature:output', 'output.smartScroll.enabled', 'editor.fontSize'),
    ('@feature:comments', 'comments.openPanel', 'editor.fontSize'),
    ('@feature:remote', 'remote.autoForwardPorts', 'editor.fontSize'),
    ('@feature:timeline', 'timeline.pageSize', 'editor.fontSize'),
    ('@feature:notebook', 'notebook.cellFocusIndicator', 'editor.fontSize'),
    (
      '@feature:chat',
      'accessibility.signals.chatResponseReceived',
      'editor.fontSize'
    ),
    ('@feature:mergeEditor', 'mergeEditor.diffAlgorithm', 'editor.fontSize'),
    (
      '@feature:testing',
      'testing.alwaysRevealTestOnStateChange',
      'editor.fontSize'
    ),
    (
      '@feature:accessibility',
      'accessibility.dimUnfocused.enabled',
      'editor.fontSize'
    ),
    (
      '@feature:accessibilitySignals',
      'accessibility.signals.chatResponseReceived',
      'editor.fontSize'
    ),
    ('@ext:VSCODE.GIT', 'git.enabled', 'scm.alwaysShowActions'),
    ('@stable', 'editor.fontSize', 'editor.occurrencesHighlightDelay'),
    ('@hasPolicy', 'extensions.autoUpdate', 'editor.fontSize'),
    ('@modified', 'editor.fontSize', 'extensions.autoUpdate'),
    ('@modified @lang:rust', 'editor.tabSize', 'editor.fontSize'),
    ('@id:editor.fontSize font', 'editor.fontSize', 'editor.tabSize'),
    (
      '@tag:"usesOnlineServices" @feature:extensions update',
      'extensions.autoUpdate',
      'editor.fontSize'
    ),
  ];
  final layers = ConfigurationLayers(
    user: const {
      'editor.fontSize': 14,
      'extensions.autoUpdate': false,
      '[rust][markdown]': {'editor.tabSize': 7},
    },
    readPolicy: (key) => key == 'extensions.autoUpdate'
        ? (name: 'ExtensionsAutoUpdate', location: 'fixture', value: true)
        : null,
  );

  List<String> match(String input, List<String> keys) {
    final query = SettingsFilterQuery(input);
    return searchSettings(
      query.matchingKeys(keys, layers, ConfigurationLayer.user),
      query.text,
    ).map((match) => match.key).toList();
  }

  for (final (query, hit, miss) in cases) {
    test('parity-cfg-03-filters $query yields $hit and excludes $miss', () {
      expect(match(query, [hit, miss]), [hit]);
    });
  }

  test('parity-cfg-03-filters unknown operators and empty operands', () {
    expect(
        SettingsFilterQuery('@odd:word @id:editor.fontSize').text, '@odd:word');
    expect(
        match('@odd:word @id:editor.fontSize', ['editor.fontSize']), isEmpty);
    expect(match('@feature:unknown @id:editor.fontSize', ['editor.fontSize']),
        isEmpty);
    expect(
        match('@lang:unknown @id:editor.tabSize', ['editor.tabSize']), isEmpty);
    expect(match('@modified @lang:python', ['editor.tabSize']), isEmpty);
    expect(
        match('@hasPolicy @modified',
            ['extensions.autoUpdate', 'editor.fontSize']),
        isEmpty);
    for (final tag in [
      'sync',
      'agentMerge',
      'chatPermissions',
      'expassigned',
      'override:agentsWindow'
    ]) {
      expect(match('@tag:$tag', ['editor.fontSize']), isEmpty);
    }
    expect(SettingsFilterQuery('@override:agentsWindow').tokens.single.label,
        '@override:agentsWindow');
    expect(
        SettingsFilterQuery('@lang: @id: @ext: @feature:').isActive, isFalse);
  });

  final rootA = p.join(Directory.systemTemp.path, 'cfg03-root-a');
  final rootB = p.join(Directory.systemTemp.path, 'cfg03-root-b');
  final roots = WorkspaceRoots.untitled([rootA, rootB]);

  Future<void> launch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 790);
    tester.view.devicePixelRatio = 1;
    final focus = FocusNode();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      focus.dispose();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SettingsEditor(
          configuration: WorkspaceConfiguration(
            roots: roots,
            user: const {
              'editor.fontSize': 19,
              '[rust]': {'editor.tabSize': 7}
            },
            workspace: const {
              'editor.wordWrap': 'off',
              '[rust][markdown]': {'editor.insertSpaces': false},
            },
            folders: {
              rootA: const {
                '[rust]': {'editor.tabSize': 3}
              },
              rootB: const {
                '[markdown]': {'editor.tabSize': 6}
              },
            },
            readPolicy: (_) => null,
          ),
          focusNode: focus,
          workspaceWritable: true,
          write: (_) async => null,
          restorePosition: () => null,
          openJson: (_, __) async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String query) async {
    await tester.enterText(_key('settings-search'), query);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'parity-cfg-03-filter-targets follows user, workspace and both roots',
      (tester) async {
    await launch(tester);
    await type(tester, '@modified');
    expect(_key('settings-row-editor.fontSize'), findsOneWidget);
    expect(_key('settings-row-editor.wordWrap'), findsNothing);
    await tap(tester, _key('settings-target-workspace'));
    expect(_key('settings-row-editor.fontSize'), findsNothing);
    expect(_key('settings-row-editor.wordWrap'), findsOneWidget);

    await type(tester, '@lang:rust @modified');
    expect(_key('settings-row-editor.wordWrap'), findsNothing);
    expect(_key('settings-row-editor.insertSpaces'), findsOneWidget);
    expect(_key('settings-row-editor.tabSize'), findsNothing);
    await tap(tester, _key('settings-target-user'));
    expect(_key('settings-row-editor.tabSize'), findsOneWidget);
    expect(_key('settings-row-editor.insertSpaces'), findsNothing);
    expect(find.text('有效值 · 7'), findsOneWidget);
    expect(find.text('来源 · 用户'), findsOneWidget);

    await tap(tester, _key('settings-target-folder'));
    await tap(tester, _key('settings-root-$rootA'));
    expect(_key('settings-row-editor.tabSize'), findsOneWidget);
    expect(find.text('有效值 · 3'), findsOneWidget);
    expect(find.text('来源 · 文件夹'), findsOneWidget);

    await tap(tester, _key('settings-target-folder'));
    await tap(tester, _key('settings-root-$rootB'));
    expect(_key('settings-search-empty'), findsOneWidget);
    await type(tester, '@lang:markdown @modified');
    expect(_key('settings-row-editor.tabSize'), findsOneWidget);
    expect(find.text('有效值 · 6'), findsOneWidget);
    expect(find.text('来源 · 文件夹'), findsOneWidget);
  });

  testWidgets(
      'parity-cfg-03-filter-keyboard applies a hint and clears one term',
      (tester) async {
    await launch(tester);
    await tap(tester, _key('settings-search-filters'));
    expect(find.text('@modified'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(_key('settings-search'));
    expect(field.controller!.text, '@tag:notebookLayout ');

    await type(tester, '@modified @lang:ru');
    expect(find.text('@lang:rust'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(field.controller!.text, '@modified @lang:rust ');
    expect(_key('settings-row-editor.tabSize'), findsOneWidget);

    await type(tester, 'font @modified @lang:rust');
    expect(_key('settings-search-empty'), findsOneWidget);
    await tap(tester, find.byMaterialTooltip('移除筛选 @lang:rust'));
    expect(field.controller!.text, 'font @modified');
    expect(_key('settings-row-editor.fontSize'), findsOneWidget);

    await type(tester, '@lang:ru');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field.controller!.text, '@lang:ru');
    expect(find.text('@lang:rust'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field.controller!.text, isEmpty);
  }, variant: TargetPlatformVariant({TargetPlatform.windows}));
}
