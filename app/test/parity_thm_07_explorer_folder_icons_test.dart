import 'dart:convert';
import 'dart:io';

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/editor_tab_file_icon.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() => explorerFolderIconTests();

const _fixturePath = String.fromEnvironment(
  'FOLDER_ICON_THEME_FIXTURE',
  defaultValue: 'test/fixtures/folder_icon_themes.json',
);

List<Object?>? _style(EditorTabFileIconData? icon) {
  if (icon == null) return null;
  if (icon.imageAsset case final asset?) {
    return ['image', p.posix.basename(asset), icon.usesCurrentColor];
  }
  final color = icon.color;
  return [
    'glyph',
    icon.glyph!.runes.first,
    color == null
        ? null
        : '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}',
  ];
}

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 80 && !ready(); i++) {
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 20),
        ));
    await tester.pump(const Duration(milliseconds: 40));
  }
  expect(ready(), isTrue);
}

void explorerFolderIconTests({bool native = false}) {
  if (!native) setUpAll(mockNativeDragDrop);

  test('parity-thm-07 matches pinned root and folder CSS', () async {
    final catalog = await FileIconThemeCatalog.read();
    final fixture = jsonDecode(File(_fixturePath).readAsStringSync()) as Map;
    expect(catalog.sourceRef, fixture['sourceRef']);
    final themes = {
      for (final id in catalog.entries.keys) id: await catalog.load(id),
      'prototype': EditorTabFileIconTheme.fromJson(
        jsonEncode(fixture['synthetic']),
      ),
    };
    for (final [id, mode, path, root, opened, expected]
        in fixture['cases'] as List) {
      final appearance = switch (mode) {
        'vs' => FileIconAppearance.light,
        'hc-black' || 'hc-light' => FileIconAppearance.highContrast,
        _ => FileIconAppearance.dark,
      };
      final icon = themes[id]!.lookupFolder(
        path: path as String,
        workspaceRoot: root as bool,
        expanded: opened as bool,
        appearance: appearance,
      );
      expect(_style(icon), expected,
          reason: '$id / $mode / $path / root=$root / open=$opened');
    }
  });

  testWidgets('parity-thm-07 overlapping root and nested Explorer rows',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('thm07-folders-');
    String path(String name) => p.join(temp.path, name);
    final primary = Directory(path('outer'))..createSync();
    final shared = Directory(p.join(primary.path, 'Shared'))..createSync();
    File(p.join(shared.path, 'sample.txt')).writeAsStringSync('folder icon\n');
    final workspace = File(path('overlap.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': primary.path},
          {'path': shared.path, 'name': 'Shared root'},
        ],
      }));
    final settings = File(path('settings.json'));
    void write(String theme) {
      settings.writeAsStringSync(
          jsonEncode({
            fileIconThemeSettingKey: theme,
            'workbench.colorTheme': 'Dark+',
            'explorer.compactFolders': false,
          }),
          flush: true);
    }

    write('vs-minimal');
    tester.view.physicalSize = const Size(1300, 790);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      temp.deleteSync(recursive: true);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(AlulaApp(
      autoFolder: workspace.path,
      recentHistoryPath: path('recent.json'),
      keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
      sessionStore: SessionStore(path: path('session.json')),
      layoutStore: LayoutStore(path: path('layout.json')),
    ));
    final parentRoot = find.byKey(ValueKey('workspace-root:${primary.path}'));
    final root = find.byKey(ValueKey('workspace-root:${shared.path}'));
    final nested = find.byKey(ValueKey((primary.path, shared.path)));
    await _waitFor(tester, () => parentRoot.evaluate().isNotEmpty);
    if (nested.evaluate().isEmpty) {
      await tester.tap(parentRoot);
      await tester.pumpAndSettle();
    }
    expect(root, findsOneWidget);
    expect(nested, findsOneWidget);

    Finder slot(Finder row) =>
        find.descendant(of: row, matching: find.byType(ExplorerFolderIcon));
    Finder svg(Finder row) =>
        find.descendant(of: slot(row), matching: find.byType(SvgPicture));
    Finder arrow(Finder row) => find.descendant(
        of: row, matching: find.byKey(const ValueKey('explorer-folder-arrow')));
    Finder label(Finder row, String text) =>
        find.descendant(of: row, matching: find.text(text));
    Semantics state(Finder row) => tester
        .widgetList<Semantics>(
          find.descendant(of: row, matching: find.byType(Semantics)),
        )
        .firstWhere((item) => item.properties.expanded != null);
    expect(tester.widget<ExplorerFolderIcon>(slot(root)).path,
        tester.widget<ExplorerFolderIcon>(slot(nested)).path);
    expect(tester.widget<ExplorerFolderIcon>(slot(root)).workspaceRoot, isTrue);
    expect(
        tester.widget<ExplorerFolderIcon>(slot(nested)).workspaceRoot, isFalse);
    final initialRootIndent = tester.getTopLeft(label(root, 'Shared root')).dx;
    final initialNestedIndent = tester.getTopLeft(label(nested, 'Shared')).dx;
    expect(initialNestedIndent - initialRootIndent, 14);
    expect(tester.getSize(slot(root)), const Size(16, 16));
    expect(tester.getSize(slot(nested)), const Size(16, 16));

    Future<void> check(Finder row, bool opened, String? file) async {
      await _waitFor(tester, () {
        if (svg(row).evaluate().isEmpty) return file == null;
        return file != null &&
            (tester.widget<SvgPicture>(svg(row)).bytesLoader as SvgAssetLoader)
                .assetName
                .endsWith('/$file');
      });
      expect(state(row).properties.expanded, opened);
      expect(tester.widget<Icon>(arrow(row)).icon,
          opened ? Icons.expand_more : Icons.chevron_right);
    }

    await check(root, true, 'root-folder-open-dark.svg');
    await check(nested, false, 'folder-dark.svg');
    await tester.tap(root);
    await tester.pumpAndSettle();
    await check(root, false, 'root-folder-dark.svg');
    expect(state(root).properties.selected, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await check(root, true, 'root-folder-open-dark.svg');
    await check(nested, false, 'folder-dark.svg');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    await check(root, false, 'root-folder-dark.svg');

    await tester.tap(nested);
    await tester.pumpAndSettle();
    await check(nested, true, 'folder-open-dark.svg');
    await check(root, false, 'root-folder-dark.svg');
    expect(state(nested).properties.selected, isTrue);
    expect(state(nested).properties.focused, isTrue);

    write('vs-seti');
    await _waitFor(
        tester,
        () =>
            FileIconThemeScope.of(tester.element(slot(nested)))?.themeId ==
            'vs-seti');
    await tester.runAsync(() => EditorTabFileIconTheme.load('vs-seti'));
    await tester.pumpAndSettle();
    await check(root, false, null);
    await check(nested, true, null);
    expect(tester.getSize(slot(root)), const Size(16, 16));
    expect(tester.getSize(slot(nested)), const Size(16, 16));
    expect(tester.getTopLeft(label(root, 'Shared root')).dx, initialRootIndent);
    expect(tester.getTopLeft(label(nested, 'Shared')).dx, initialNestedIndent);
    expect(state(nested).properties.selected, isTrue);
    expect(state(nested).properties.focused, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    await check(nested, false, null);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await check(nested, true, null);
    await check(root, false, null);
    expect(state(nested).properties.selected, isTrue);
    debugPrint(
        'parity-thm-07 overlapping folders verified root/nested open and closed, empty slots and keyboard');
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
