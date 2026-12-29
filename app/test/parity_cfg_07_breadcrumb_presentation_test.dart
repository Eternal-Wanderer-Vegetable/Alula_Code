import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/breadcrumb_navigation.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/editor_tab_file_icon.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/product_icon_theme.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() => breadcrumbPresentationTests();

void breadcrumbPresentationTests({bool native = false}) {
  if (!native) setUp(mockNativeDragDrop);

  testWidgets('CFG-07 applies breadcrumb presentation and copy configuration',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-crumb-display-');
    final profile = Directory(p.join(temp.path, 'profile'))..createSync();
    final project = Directory(p.join(temp.path, 'project'))..createSync();
    const dirs = [
      'long-feature-components-that-require-horizontal-space',
      'long-integration-fixtures-for-breadcrumb-overflow',
      'long-editor-group-and-focus-regression-snapshots',
    ];
    final folder = Directory(p.joinAll([project.path, ...dirs]))
      ..createSync(recursive: true);
    const fileName = 'breadcrumb_presentation.rs';
    const source = '// 🧪\r\nmod outer {\r\n    mod section {\r\n'
        '        fn inner() {}\r\n    }\r\n}\r\n';
    final sourceFile = File(p.join(folder.path, fileName))
      ..writeAsStringSync(source);
    final configFile = File(p.join(folder.path, 'keybindings.json'))
      ..writeAsStringSync('[]\n');
    final settings = File(p.join(profile.path, 'settings.json'));
    final layout = LayoutStore(path: p.join(profile.path, 'layout.json'))
      ..save(defaultLayout());
    final journal = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'workbench.startupEditor': 'none',
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': sourceFile.path},
              {'id': 11, 'path': configFile.path},
            ],
          },
        ],
      });
    final keys =
        KeybindingsStore(path: p.join(profile.path, 'keybindings.json'));
    // The widget-test font uses a full em for each glyph. At 13 px the long
    // fixture needs a wider viewport to exercise the no-scroll case.
    const wide = Size(3600, 1000);
    tester.view.physicalSize = wide;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final clipboard = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    if (!native) {
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
    }
    addTearDown(() async {
      if (!native) {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(temp));
    });

    Future<void> expectCopied(String text, {bool first = false}) async {
      if (native) {
        expect((await Clipboard.getData(Clipboard.kTextPlain))?.text, text);
      } else {
        expect(first ? clipboard.single : clipboard.last, text);
      }
    }

    late CommandService commands;
    final trail = find.byKey(const ValueKey('breadcrumb-navigation-editor'));
    final chooser = find.byKey(const ValueKey('breadcrumb-editor-type-editor'));
    Finder input(int id) => find.byWidgetPredicate((widget) =>
        widget is RustTextInputField && widget.inputWindow.document.id == id);
    Finder tab(int id) => find.byKey(ValueKey('tab-$id'));
    Finder beneath(Type type) =>
        find.descendant(of: trail, matching: find.byType(type));
    Finder segment(int index) =>
        find.byKey(ValueKey('breadcrumbs-segment-editor-$index'));
    const sourceSegments = [...dirs, fileName, 'outer', 'section', 'inner'];

    List<String> segments() =>
        tester.widget<BreadcrumbNavigation>(trail).segments;
    ScrollController scroll() => tester
        .widget<SingleChildScrollView>(beneath(SingleChildScrollView))
        .controller!;
    bool selected(int index) =>
        tester.widget<Semantics>(segment(index)).properties.selected == true;

    Future<void> waitFor(bool Function() ready) async {
      for (var attempt = 0; attempt < 80; attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 75));
        if (ready()) {
          await tester.pumpAndSettle();
          return;
        }
      }
      fail('Breadcrumb presentation did not reach its expected state');
    }

    Future<void> mount(int id) async {
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: project.path,
          layoutStore: layout,
          sessionStore: journal,
          keybindingsStore: keys,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await waitFor(() => input(id).evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
    }

    Future<void> execute(String id) async {
      final execution = commands.execute(id);
      await tester.pumpAndSettle();
      expect(await execution, CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    Future<void> write(Map<String, Object?> values) async {
      await tester.runAsync(() => settings.writeAsString(jsonEncode(values)));
    }

    void expectSegmentInView(int index) {
      final viewport = tester.getRect(beneath(SingleChildScrollView));
      final bounds = tester.getRect(segment(index));
      expect(bounds.left, greaterThanOrEqualTo(viewport.left - 1));
      expect(bounds.right, lessThanOrEqualTo(viewport.right + 1));
      expect(selected(index), isTrue);
    }

    await mount(10);
    final sourceInput = tester.widget<RustTextInputField>(input(10));
    sourceInput.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    final sourceText = tester
        .widget<EditableText>(
          find.descendant(of: input(10), matching: find.byType(EditableText)),
        )
        .controller;
    final caret =
        TextSelection.collapsed(offset: sourceText.text.indexOf('inner'));
    sourceText.selection = caret;
    await waitFor(() => segments().contains('inner'));
    expect(segments(), sourceSegments);
    expect(beneath(EditorTabFileIcon), findsOneWidget);
    expect(beneath(ProductIcon), findsNWidgets(3));
    expect(chooser, findsNothing);
    expect(scroll().position.maxScrollExtent, 0);
    await execute('breadcrumbs.copyPath');
    await expectCopied('outer.section.inner', first: true);

    tester.view.physicalSize = const Size(740, 960);
    await tester.pumpAndSettle();
    expect(scroll().position.maxScrollExtent, greaterThan(0));
    await execute('breadcrumbs.focus');
    expectSegmentInView(sourceSegments.length - 1);
    await execute('breadcrumbs.focusPrevious');
    expectSegmentInView(sourceSegments.length - 2);

    await write({
      'breadcrumbs.icons': false,
      'breadcrumbs.showEditorType': false,
      'breadcrumbs.symbolPathSeparator': '/',
      '[rust]': {'breadcrumbs.symbolPathSeparator': '::'},
    });
    await waitFor(() => beneath(ProductIcon).evaluate().isEmpty);
    expect(segments(), sourceSegments);
    expect(beneath(EditorTabFileIcon), findsNothing);
    expectSegmentInView(sourceSegments.length - 2);
    expect(tester.widget<BreadcrumbNavigation>(trail).segments.last, 'inner');
    await execute('breadcrumbs.copyPath');
    await expectCopied('outer::section::inner');
    expect(
      find.descendant(of: trail, matching: find.text(' › ')),
      findsNWidgets(sourceSegments.length - 1),
    );
    await execute('breadcrumbs.selectEditor');
    expect(tester.widget<RustTextInputField>(input(10)).focusNode!.hasFocus,
        isTrue);
    expect(sourceText.selection, caret);

    await tester.ensureVisible(tab(11));
    await tester.pumpAndSettle();
    await tester.tap(tab(11));
    await tester.pumpAndSettle();
    expect(segments(), [...dirs, 'keybindings.json']);
    expect(chooser, findsNothing);
    expect(commands.isEnabled('breadcrumbs.copyPath'), isFalse);
    await write({});
    await waitFor(() => chooser.evaluate().isNotEmpty);
    expect(segments(), [...dirs, 'keybindings.json']);
    expect(scroll().position.maxScrollExtent, greaterThan(0));
    await tester.tap(chooser);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Modal Editor'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('modal-editor-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('modal-editor-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('modal-editor-dialog')), findsNothing);
    expect(input(11), findsOneWidget);

    tester.view.physicalSize = wide;
    await tester.pumpAndSettle();
    expect(chooser, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await mount(11);
    expect(chooser, findsOneWidget);
    await tester.tap(tab(10));
    await waitFor(() => segments().contains('inner'));
    expect(segments(), sourceSegments);
    expect(beneath(EditorTabFileIcon), findsOneWidget);
    expect(beneath(ProductIcon), findsNWidgets(3));
    expect(chooser, findsNothing);
    await execute('breadcrumbs.copyPath');
    await expectCopied('outer.section.inner');
    expect(sourceFile.readAsBytesSync(), utf8.encode(source));
    expect(configFile.readAsStringSync(), '[]\n');
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
