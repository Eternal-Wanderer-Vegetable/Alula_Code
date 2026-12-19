import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/breadcrumb_navigation.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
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

const _enabled = 'breadcrumbs.enabled';
const _filePath = 'breadcrumbs.filePath';
const _symbolPath = 'breadcrumbs.symbolPath';

void main() => breadcrumbSettingsTests();

void breadcrumbSettingsTests({bool native = false}) {
  if (!native) setUp(mockNativeDragDrop);

  testWidgets(
      'CFG-07 applies breadcrumb settings to segments, pickers and group focus',
      (tester) async {
    final temp =
        Directory.systemTemp.createTempSync('alula-breadcrumb-options-');
    final profile = Directory(p.join(temp.path, 'profile'))..createSync();
    final project = Directory(p.join(temp.path, 'project'))..createSync();
    final file = File(p.join(project.path, 'src', 'deep', 'main.rs'));
    file.parent.createSync(recursive: true);
    const source = '// 🦊\r\nmod outer {\r\n    mod section {\r\n'
        '        fn inner() {}\r\n    }\r\n}\r\n'
        'mod sibling { fn other() {} }\r\n';
    file.writeAsStringSync(source);
    File(p.join(file.parent.path, 'peer.rs'))
        .writeAsStringSync('fn peer() {}\n');
    final plain = File(p.join(project.path, 'notes', 'brief.txt'))
      ..createSync(recursive: true)
      ..writeAsStringSync('plain text\n');
    final settings = File(p.join(profile.path, 'settings.json'))
      ..writeAsStringSync(jsonEncode({_enabled: true}));
    final journal = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'workbench.startupEditor': 'none',
        _enabled: false,
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': file.path}
            ],
          },
          {
            'region': 'editor-2',
            'active': 11,
            'docs': [
              {'id': 11, 'path': plain.path}
            ],
          },
        ],
      });
    final keys =
        KeybindingsStore(path: p.join(profile.path, 'keybindings.json'));
    final layout = LayoutStore(path: p.join(profile.path, 'layout.json'));
    layout.save(
        defaultLayout()..splitLeaf('editor', 'editor-2', Axis.horizontal));

    tester.view.physicalSize = const Size(2300, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(temp));
    });

    late CommandService commands;
    final routeRows =
        find.byWidgetPredicate((widget) => widget is PopupMenuItem<String>);
    Finder navigation(String group) =>
        find.byKey(ValueKey('breadcrumb-navigation-$group'));
    Finder segment(String group, String label) =>
        find.descendant(of: navigation(group), matching: find.text(label));
    Finder inputFinder(int id) => find.byWidgetPredicate((widget) =>
        widget is RustTextInputField && widget.inputWindow.document.id == id);
    RustTextInputField input(int id) => tester.widget(inputFinder(id));
    List<String> segments(String group) {
      final nav = navigation(group);
      return nav.evaluate().isEmpty
          ? []
          : tester.widget<BreadcrumbNavigation>(nav).segments;
    }

    Future<void> waitFor(bool Function() ready) async {
      for (var retry = 0; retry < 80; retry++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 75));
        if (ready()) {
          await tester.pumpAndSettle();
          return;
        }
      }
      fail('Breadcrumb settings did not reach the expected state');
    }

    Future<void> mount() async {
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: project.path,
          layoutStore: layout,
          sessionStore: journal,
          keybindingsStore: keys,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await waitFor(() =>
          inputFinder(10).evaluate().isNotEmpty &&
          inputFinder(11).evaluate().isNotEmpty);
    }

    Future<void> command(String id) async {
      final execution = commands.execute(id);
      await tester.pumpAndSettle();
      expect(await execution, CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    Future<void> paths(String fileMode, String symbolMode) async {
      await tester.runAsync(() => settings.writeAsString(jsonEncode({
            _enabled: true,
            _filePath: fileMode,
            _symbolPath: symbolMode,
          })));
    }

    void expectPickerFocus(Finder label) {
      final entry = find.descendant(of: routeRows, matching: label);
      expect(entry, findsOneWidget);
      expect(Focus.of(tester.element(entry)).hasPrimaryFocus, isTrue);
    }

    Future<void> dismiss() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(routeRows, findsNothing);
    }

    await mount();
    await tester.pump(const Duration(milliseconds: 800));
    input(10).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    final editorText = finderText(tester, inputFinder(10));
    final caret =
        TextSelection.collapsed(offset: editorText.text.indexOf('inner'));
    editorText.selection = caret;
    await waitFor(() => segments('editor').contains('inner'));
    expect(commands.context['config.breadcrumbs.enabled'], isTrue);
    expect(segments('editor'),
        ['src', 'deep', 'main.rs', 'outer', 'section', 'inner']);
    expect(segments('editor-2'), ['notes', 'brief.txt']);
    await tester.tap(segment('editor', 'deep'));
    await tester.pumpAndSettle();
    expectPickerFocus(find.text('deep/'));
    await dismiss();
    expect(input(10).focusNode!.hasFocus, isTrue);

    await paths('last', 'last');
    await waitFor(() => segments('editor').join('/') == 'main.rs/inner');
    expect(segments('editor-2'), ['brief.txt']);
    await command('breadcrumbs.focusAndSelect');
    expectPickerFocus(find.textContaining(' inner'));
    await dismiss();
    expect(input(10).focusNode!.hasFocus, isTrue);
    expect(editorText.selection, caret);
    await tester.tap(segment('editor', 'main.rs'));
    await tester.pumpAndSettle();
    expectPickerFocus(find.text('main.rs'));

    await paths('off', 'last');
    await waitFor(() => segments('editor').join('/') == 'inner');
    expect(segments('editor-2'), isEmpty);
    expect(routeRows, findsNothing);
    expect(input(10).focusNode!.hasFocus, isTrue);
    expect(editorText.selection, caret);

    await paths('on', 'off');
    await waitFor(() => segments('editor').join('/') == 'src/deep/main.rs');
    await tester.tap(segment('editor-2', 'brief.txt'));
    await tester.pumpAndSettle();
    expectPickerFocus(find.text('brief.txt'));
    await dismiss();
    expect(input(11).focusNode!.hasFocus, isTrue);
    expect(input(10).focusNode!.hasFocus, isFalse);

    await paths('off', 'off');
    await waitFor(() => commands.context['breadcrumbsVisible'] == false);
    expect(segments('editor'), isEmpty);
    expect(segments('editor-2'), isEmpty);
    expect(commands.isEnabled('breadcrumbs.focusAndSelect'), isFalse);
    expect(input(11).focusNode!.hasFocus, isTrue);
    await paths('on', 'on');
    await waitFor(() => segments('editor-2').join('/') == 'notes/brief.txt');

    await command('workbench.action.openSettings2');
    await tester.enterText(
        find.byKey(const ValueKey('settings-search')), '@id:$_enabled');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-control-$_enabled')));
    await waitFor(
        () => commands.context['config.breadcrumbs.enabled'] == false);
    expect(decodeJsonc(settings.readAsStringSync()),
        containsPair(_enabled, false));
    expect(segments('editor'), isEmpty);
    await command('workbench.action.closeActiveEditor');
    expect(input(11).focusNode!.hasFocus, isTrue);
    await command('breadcrumbs.toggleToOn');
    expectPickerFocus(find.text('brief.txt'));
    await dismiss();
    expect(input(11).focusNode!.hasFocus, isTrue);
    expect(
        decodeJsonc(settings.readAsStringSync()), containsPair(_enabled, true));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(journal.tryLoad(), isNot(contains(_enabled)));
    await mount();
    expect(commands.context['config.breadcrumbs.enabled'], isTrue);
    expect(segments('editor-2'), ['notes', 'brief.txt']);
    expect(
        tester
            .state<RustTextInputFieldState>(inputFinder(10))
            .editingValue
            .selection,
        caret);
    expect(file.readAsBytesSync(), utf8.encode(source));
    expect(plain.readAsStringSync(), 'plain text\n');
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}

TextEditingController finderText(WidgetTester tester, Finder input) => tester
    .widget<TextField>(
      find.descendant(of: input, matching: find.byType(TextField)),
    )
    .controller!;
