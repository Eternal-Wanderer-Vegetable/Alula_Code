import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_defaults.dart';
import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/breadcrumb_navigation.dart';
import 'package:alula_app/workbench/breadcrumb_symbol_settings.dart';
import 'package:alula_app/workbench/document_symbols.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  test('CFG-07 every registered breadcrumb kind has an independent filter', () {
    const kinds = {
      'file': 'Files',
      'module': 'Modules',
      'namespace': 'Namespaces',
      'package': 'Packages',
      'class': 'Classes',
      'method': 'Methods',
      'property': 'Properties',
      'field': 'Fields',
      'constructor': 'Constructors',
      'enum': 'Enums',
      'interface': 'Interfaces',
      'function': 'Functions',
      'variable': 'Variables',
      'constant': 'Constants',
      'string': 'Strings',
      'number': 'Numbers',
      'boolean': 'Booleans',
      'array': 'Arrays',
      'object': 'Objects',
      'key': 'Keys',
      'null': 'Null',
      'enummember': 'EnumMembers',
      'struct': 'Structs',
      'event': 'Events',
      'operator': 'Operators',
      'typeparameter': 'TypeParameters',
    };
    final defaults = ConfigurationDefaults.current;
    expect(
      defaults.keys.where((key) =>
          key.startsWith('breadcrumbs.show') &&
          key != 'breadcrumbs.showEditorType'),
      unorderedEquals(kinds.values.map((suffix) => 'breadcrumbs.show$suffix')),
    );
    final symbols = [
      for (final kind in kinds.keys)
        DocumentSymbolNode(
            kind: kind, name: kind, startUtf16: 0, line: 1, endLine: 1),
    ];
    for (final entry in kinds.entries) {
      final key = 'breadcrumbs.show${entry.value}';
      expect(defaults.lookup(key)?.value, isTrue, reason: key);
      final layers = ConfigurationLayers(folder: {
        '[rust]': {key: false},
      });
      final settings = BreadcrumbSymbolSettings('type', layers, 'rust');
      expect(settings.ordered(symbols).map((symbol) => symbol.kind),
          kinds.keys.where((kind) => kind != entry.key),
          reason: key);
      expect(breadcrumbSymbolVisible(layers, entry.key, 'rust'), isFalse);
      expect(breadcrumbSymbolVisible(layers, entry.key, 'plaintext'), isTrue);
    }
    final aliases = BreadcrumbSymbolSettings(
        'type',
        const ConfigurationLayers(user: {
          'breadcrumbs.showModules': false,
          'breadcrumbs.showClasses': false,
          'breadcrumbs.showInterfaces': false,
          'breadcrumbs.showFunctions': false,
          'breadcrumbs.showVariables': false,
          'breadcrumbs.showConstants': false,
          'breadcrumbs.showTypeParameters': false,
        }),
        'rust');
    expect(
        aliases.ordered([
          for (final kind in [
            'mod',
            'impl',
            'trait',
            'macro',
            'static',
            'const',
            'type'
          ])
            DocumentSymbolNode(
                kind: kind, name: kind, startUtf16: 0, line: 1, endLine: 1),
        ]),
        isEmpty);
  });

  testWidgets(
      'CFG-07 sorts and filters both resources and preserves picker focus',
      (tester) async {
    final temp =
        Directory.systemTemp.createTempSync('alula-breadcrumb-symbols-');
    const source = '// 🧪\r\n'
        'fn zebra() {}\r\n'
        'const alpha: u32 = 1;\r\n'
        'mod group {\r\n'
        '    fn same() {}\r\n'
        '    const inside: u32 = 1;\r\n'
        '    fn beta() {}\r\n'
        '}\r\n'
        'struct beta;\r\n'
        'fn same() {}\r\n'
        'enum gamma { A }\r\n';
    File write(String relative, String text) =>
        File(p.join(temp.path, relative))
          ..createSync(recursive: true)
          ..writeAsStringSync(text);
    final left = write('left/one.rs', source);
    final right = write('right/two.rs', source);
    write('left/.vscode/settings.json', '{"breadcrumbs.showStructs":false}');
    final rightSettings = write('right/.vscode/settings.json',
        '{"[rust]":{"breadcrumbs.showEnums":false}}');
    final workspace = write(
        'project.code-workspace',
        jsonEncode({
          'folders': [
            {'path': 'left'},
            {'path': 'right'}
          ],
        }));
    final settings = write('profile/settings.json', '{}');
    final layout = LayoutStore(
        path: p.join(temp.path, 'profile', 'layout.json'))
      ..save(defaultLayout()..splitLeaf('editor', 'editor-2', Axis.horizontal));
    final journal =
        SessionStore(path: p.join(temp.path, 'profile', 'session.json'))
          ..save({
            'v': 1,
            'focused': 'editor',
            'workbench.editor.useModal': 'off',
            'groups': [
              {
                'region': 'editor',
                'active': 10,
                'docs': [
                  {'id': 10, 'path': left.path}
                ],
              },
              {
                'region': 'editor-2',
                'active': 11,
                'docs': [
                  {'id': 11, 'path': right.path}
                ],
              },
            ],
          });
    final keys = KeybindingsStore(
      path: p.join(temp.path, 'profile', 'keybindings.json'),
    );
    tester.view.physicalSize = const Size(2300, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(temp));
    });

    Finder input(int id) => find.byWidgetPredicate((widget) =>
        widget is RustTextInputField && widget.inputWindow.document.id == id);
    Finder crumb(String group, String name) => find.descendant(
          of: find.byKey(ValueKey('breadcrumb-navigation-$group')),
          matching: find.text(name),
        );
    final rows = find.byType(BreadcrumbMenuEntry);
    Finder title(String label) =>
        find.descendant(of: rows, matching: find.text(label));
    RustTextInputField editor(int id) => tester.widget(input(id));
    TextEditingController controller(int id) => tester
        .widget<EditableText>(
          find.descendant(of: input(id), matching: find.byType(EditableText)),
        )
        .controller;

    List<String> order({bool rootsOnly = true}) => [
          for (final entry in tester.widgetList<BreadcrumbMenuEntry>(rows))
            if ((!rootsOnly || entry.depth == 0) &&
                entry.item is BreadcrumbSymbolMenuItem)
              (entry.item as BreadcrumbSymbolMenuItem).navigationLabel,
        ];
    Future<void> waitFor(bool Function() ready) async {
      for (var attempt = 0; attempt < 90; attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 75));
        if (ready()) {
          await tester.pumpAndSettle();
          return;
        }
      }
      fail('The breadcrumb picker did not reach the expected state');
    }

    Future<void> set(File file, Map<String, Object?> values) =>
        tester.runAsync(() => file.writeAsString(jsonEncode(values)));

    Future<void> open(String group, [String label = '…']) async {
      await waitFor(() => crumb(group, label).evaluate().isNotEmpty);
      await tester.ensureVisible(crumb(group, label));
      await tester.pumpAndSettle();
      await tester.tap(crumb(group, label));
      await tester.pumpAndSettle();
      expect(rows, findsWidgets);
    }

    Future<void> dismiss(int id) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(rows, findsNothing);
      expect(editor(id).focusNode!.hasFocus, isTrue);
    }

    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        layoutStore: layout,
        sessionStore: journal,
        keybindingsStore: keys,
      ),
    ));
    await open('editor');
    expect(order(), ['zebra', 'alpha', 'group', 'same', 'gamma']);
    await set(settings, {'breadcrumbs.symbolSortOrder': 'name'});
    await waitFor(() => rows.evaluate().isEmpty);
    await open('editor');
    expect(order(), ['alpha', 'gamma', 'group', 'same', 'zebra']);
    final before = controller(10).selection;
    await set(settings, {'breadcrumbs.symbolSortOrder': 'type'});
    await waitFor(() => rows.evaluate().isEmpty);
    expect(editor(10).focusNode!.hasFocus, isTrue);
    expect(controller(10).selection, before);
    await open('editor');
    expect(order(), ['group', 'gamma', 'same', 'zebra', 'alpha']);
    await dismiss(10);

    final nested = controller(10).text.indexOf('fn same');
    controller(10).selection = TextSelection.collapsed(offset: nested + 4);
    await tester.pumpAndSettle();
    await open('editor', 'same');
    expect(order(rootsOnly: false),
        ['group', 'beta', 'same', 'inside', 'gamma', 'same', 'zebra', 'alpha']);
    expect(title('fn same'), findsNWidgets(2));
    expect(Focus.of(tester.element(title('fn same').first)).hasPrimaryFocus,
        isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(rows, findsNothing);
    expect(controller(10).selection, TextSelection.collapsed(offset: nested));
    expect(editor(10).focusNode!.hasFocus, isTrue);

    await open('editor-2');
    expect(order(), ['group', 'same', 'zebra', 'alpha', 'beta']);
    await set(rightSettings, {
      '[rust]': {
        for (final kind in [
          'Enums',
          'Modules',
          'Functions',
          'Constants',
          'Structs'
        ])
          'breadcrumbs.show$kind': false,
      },
    });
    await waitFor(() => rows.evaluate().isEmpty);
    await open('editor-2');
    expect(order(), isEmpty);
    expect(find.text('无可用符号'), findsOneWidget);
    final secondSelection = controller(11).selection;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller(11).selection, secondSelection);
    await set(rightSettings, {'breadcrumbs.showModules': false});
    await waitFor(() => rows.evaluate().isEmpty);
    expect(editor(11).focusNode!.hasFocus, isTrue);
    final inside = controller(11).text.indexOf('fn same');
    controller(11).selection = TextSelection.collapsed(offset: inside + 4);
    await tester.pumpAndSettle();
    await open('editor-2');
    expect(order(), ['gamma', 'same', 'zebra', 'alpha', 'beta']);
    expect(title('fn same'), findsOneWidget);
    expect(title('fn beta'), findsNothing);
    await set(settings, {});
    await waitFor(() => rows.evaluate().isEmpty);
    await open('editor-2');
    expect(order(), ['zebra', 'alpha', 'beta', 'same', 'gamma']);
    await set(rightSettings, {});
    await waitFor(() => rows.evaluate().isEmpty);
    await open('editor-2', 'same');
    expect(order(), ['zebra', 'alpha', 'group', 'beta', 'same', 'gamma']);
    await dismiss(11);
    expect(left.readAsBytesSync(), utf8.encode(source));
    expect(right.readAsBytesSync(), utf8.encode(source));
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
