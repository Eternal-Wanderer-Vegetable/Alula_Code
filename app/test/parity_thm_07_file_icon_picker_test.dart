import 'dart:convert';
import 'dart:io';

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/commands.dart';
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

const _minimal = 'Minimal (Visual Studio Code)';
const _seti = 'Seti (Visual Studio Code)';
const _modern = 'VS Code Modern Icons';
const _filename = 'Readme.MD';
const _windows = TargetPlatformVariant({TargetPlatform.windows});

Finder _key(String key) => find.byKey(ValueKey(key));
final _picker = _key('quick-input');
final _input = find.descendant(of: _picker, matching: find.byType(TextField));
final _resource = find.byWidgetPredicate(
  (widget) =>
      widget is EditorTabFileIcon && p.basename(widget.fileName) == _filename,
);

void main() => fileIconPickerTests();

void fileIconPickerTests({bool native = false}) {
  if (!native) setUpAll(mockNativeDragDrop);

  test('parity-thm-07 auxiliary launch preserves None and legacy defaults', () {
    for (final id in [null, 'vs-minimal', 'vs-seti', 'vscode-modern-icons']) {
      final payload = AuxiliaryWindowPayload.forDocument(
        name: _filename,
        text: 'match all file surfaces',
        dirty: false,
        fileIconThemeId: id,
      );
      expect(payload.toMap(), contains('fileIconThemeId'));
      expect(
        AuxiliaryWindowPayload.fromArguments(payload.toArguments())
            .fileIconThemeId,
        id,
      );
    }
    final legacy = jsonEncode({
      'businessId': AuxiliaryWindowPayload.businessId,
      'name': _filename,
    });
    expect(AuxiliaryWindowPayload.fromArguments(legacy).fileIconThemeId,
        defaultFileIconThemeId);
  });

  testWidgets('parity-thm-07 previews, cancels, saves and reloads file icons',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    final temp = Directory.systemTemp.createTempSync('thm07-picker-');
    String path(String name) => p.join(temp.path, name);
    final project = Directory(path('project'))..createSync();
    final resource = File(p.join(project.path, _filename))
      ..writeAsStringSync('match all file surfaces\n');
    final settings = File(path('settings.json'));
    const initial = '\uFEFF{\r\n  // keep these settings\r\n'
        '  "workbench.colorTheme": "Dark+",\r\n  "editor.tabSize": 7,\r\n}\r\n';
    settings.writeAsStringSync(initial);
    var window = 0;
    Future<void> unmount() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
    }

    addTearDown(() async {
      await unmount();
      temp.deleteSync(recursive: true);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    Future<void> mount() async {
      if (window > 0) await unmount();
      await tester.pumpWidget(AlulaApp(
        startupFile: resource.path,
        autoFolder: project.path,
        recentHistoryPath: path('recent.json'),
        keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
        sessionStore: SessionStore(path: path('session-${window++}.json'))
          ..save({'v': 1, 'openEditorsVisible': true}),
        layoutStore: LayoutStore(path: path('layout.json')),
      ));
      await _wait(tester, () => _resource.evaluate().length == 4);
    }

    Future<void> openPicker() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await _wait(tester, () => _input.evaluate().isNotEmpty);
      await tester.enterText(_input, selectFileIconThemeCommandId);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _wait(tester, () => _key('qi-$_seti').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_input).decoration!.hintText,
          '选择文件图标主题（上下键预览）');
      final labels = ['None', _minimal, _seti, _modern];
      final y = [
        for (final label in labels) tester.getTopLeft(_key('qi-$label')).dy,
      ];
      expect(y, orderedEquals(y.toList()..sort()));
    }

    final openEditorsIcon =
        find.descendant(of: _key('open-editors-section'), matching: _resource);
    final breadcrumbIcon = find.descendant(
        of: _key('breadcrumb-editor'), matching: _resource);
    String? artwork(Element icon) {
      String? result;
      void visit(Element element) {
        final widget = element.widget;
        switch (widget) {
          case SvgPicture(:final bytesLoader)
              when bytesLoader is SvgAssetLoader:
            result = p.basename(bytesLoader.assetName);
          case Text(:final style) when style?.fontFamily == 'AlulaSeti':
            result = 'seti';
        }
        element.visitChildElements(visit);
      }

      visit(icon);
      return result;
    }

    Future<void> verify(String? expected,
        {bool quick = false, bool fallback = false}) async {
      final scopeId = switch (expected) {
        'seti' when fallback => 'unknown',
        'seti' => 'vs-seti',
        'document-dark.svg' => 'vs-minimal',
        _ => null,
      };
      final count = quick ? 5 : 4;
      await _wait(tester, () {
        final rows = _resource.evaluate().toList();
        return rows.length == count &&
            rows.every((icon) =>
                FileIconThemeScope.of(icon)?.themeId == scopeId &&
                artwork(icon) == expected);
      });
      expect(openEditorsIcon, findsOneWidget);
      expect(breadcrumbIcon, findsOneWidget);
      expect(
          _resource
              .evaluate()
              .map((item) => (item.widget as EditorTabFileIcon).fileName)
              .toSet(),
          {resource.path});
      expect(
        _resource
            .evaluate()
            .map((row) => (row.widget as EditorTabFileIcon).width),
        unorderedEquals([16.0, 16.0, 16.0, 22.0, if (quick) 22.0]),
      );
    }

    Future<void> quickOpen(String? expected, {bool fallback = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await _wait(tester, () => _input.evaluate().isNotEmpty);
      await tester.enterText(_input, _filename);
      await verify(expected, quick: true, fallback: fallback);
      expect(find.descendant(of: _picker, matching: _resource), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }

    Future<void> arrowUp() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump(const Duration(milliseconds: 220));
    }

    Future<void> dismiss(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await mount();
    await verify('seti');
    await quickOpen('seti');
    final editor = find.byType(EditableText).first;
    await tester.tap(editor);
    await tester.pumpAndSettle();
    final focus = tester.widget<EditableText>(editor).focusNode;
    expect(focus.hasPrimaryFocus, isTrue);
    await openPicker();
    await arrowUp();
    await verify('document-dark.svg');
    expect(settings.readAsBytesSync(), utf8.encode(initial));
    await dismiss(LogicalKeyboardKey.escape);
    await verify('seti');
    expect(focus.hasPrimaryFocus, isTrue);

    await openPicker();
    await arrowUp();
    await dismiss(LogicalKeyboardKey.enter);
    await verify('document-dark.svg');
    final afterMinimal = settings.readAsStringSync();
    expect(afterMinimal, contains('"workbench.iconTheme": "vs-minimal"'));
    expect(afterMinimal, contains('// keep these settings'));
    expect(afterMinimal, contains('"editor.tabSize": 7'));
    expect(settings.readAsBytesSync().take(3), [0xef, 0xbb, 0xbf]);

    await mount();
    await verify('document-dark.svg');
    await quickOpen('document-dark.svg');
    await openPicker();
    await arrowUp();
    await verify(null);
    expect(settings.readAsStringSync(), afterMinimal);
    await dismiss(LogicalKeyboardKey.escape);
    await verify('document-dark.svg');

    await openPicker();
    await arrowUp();
    await dismiss(LogicalKeyboardKey.enter);
    await verify(null);
    expect(settings.readAsStringSync(),
        afterMinimal.replaceFirst('"vs-minimal"', 'null'));
    await mount();
    await verify(null);
    await quickOpen(null);

    settings.writeAsStringSync(initial.replaceFirst(
      '"editor.tabSize": 7,',
      '"workbench.iconTheme": "unknown",\r\n  "editor.tabSize": 7,',
    ));
    await mount();
    await _wait(tester,
        () => _resource.evaluate().every((icon) => artwork(icon) == 'seti'));
    await quickOpen('seti', fallback: true);
    await openPicker();
    await dismiss(LogicalKeyboardKey.enter);
    expect(
        settings.readAsStringSync(), isNot(contains(fileIconThemeSettingKey)));
    await verify('seti');
    expect(resource.readAsStringSync(), 'match all file surfaces\n');
  }, variant: _windows);
}

Future<void> _wait(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 80 && !ready(); i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 40));
  }
  expect(ready(), isTrue);
}
