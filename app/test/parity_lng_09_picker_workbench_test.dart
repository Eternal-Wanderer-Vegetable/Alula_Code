import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:alula_app/editor/editor_document_colors.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _picker = ValueKey('editor-color-picker');
const _format = ValueKey('editor-color-format');
const _apply = ValueKey('editor-color-apply');
const _alpha = ValueKey('editor-color-alpha');
const _presentation = 'textDocument/colorPresentation';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets(
      'provider picker updates only the selected range and one undo restores both edits',
      (tester) async {
    const disk = '\uFEFF// 😀 #33669980 #33669980\r\n// old-marker\r\n';
    const original = '// 😀 #33669980 #33669980\n// old-marker\n';
    final fixture = await _ColorFixture.mount(tester, disk);
    await fixture.until(() => fixture.swatches.evaluate().length == 2);
    expect(fixture.events(), contains('documentColor.static'));
    expect(fixture.text(), original);
    final color = tester.widget<EditorColorSwatch>(fixture.swatches.first);
    expect(color.item.value.a, closeTo(128 / 255, 0.000001));

    final target = fixture.swatches.at(1);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(target));
    await mouse.moveTo(tester.getCenter(target));
    await fixture.until(() => fixture.label() == '#33669980');
    final anchor = tester.getRect(target);
    final popup = tester.getRect(find.byKey(_picker));
    expect(popup.left, closeTo(anchor.left, 20));
    expect(popup.top, closeTo(anchor.bottom, 12));
    expect((fixture.requests(_presentation).last['range'] as Map)['start'],
        {'line': 0, 'character': 18});
    expect(fixture.text(), original);
    await mouse.moveTo(popup.center);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(_picker), findsOneWidget);
    await mouse.removePointer();

    // Drag opacity, then use keyboard activation to select the next representation.
    final opacity = find.byKey(_alpha);
    await tester.dragFrom(tester.getCenter(opacity), const Offset(-46, 0));
    await fixture.until(() =>
        fixture.label().startsWith('#336699') &&
        fixture.label() != '#33669980');
    final exact =
        (fixture.requests(_presentation).last['color'] as Map)['alpha'] as num;
    expect(exact, lessThan(0.5));
    final format = tester.widget<TextButton>(find.byKey(_format));
    expect(format.enabled, isTrue);
    format.focusNode!.requestFocus();
    await tester.pump();
    expect(find.byKey(_picker), findsOneWidget);
    expect(format.focusNode!.hasPrimaryFocus, isTrue,
        reason: FocusManager.instance.primaryFocus?.toString());
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(fixture.label(), 'rgba(51, 102, 153, ${exact.toStringAsFixed(2)})',
        reason: 'Current document: ${fixture.text()}');
    final rgba = fixture.label();

    tester.widget<FilledButton>(find.byKey(_apply)).focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await fixture.until(() => fixture.text().contains('new-marker'));
    expect(fixture.text(), '// 😀 #33669980 $rgba\n// new-marker\n');
    expect(fixture.source.readAsBytesSync(), utf8.encode(disk));
    await fixture.commands.execute('editor.undo');
    await fixture.until(() => fixture.text() == original);

    await fixture.commands.execute('workbench.action.splitEditorRight');
    await fixture.until(() => fixture.swatches.evaluate().length == 4);
    await tester.tap(fixture.swatches.last);
    await fixture.until(() => fixture.label() == '#33669980');
    await tester.tap(find.byKey(_format));
    await tester.pump();
    await tester.tap(find.byKey(_apply));
    await fixture.until(() =>
        fixture.text().contains('new-marker') &&
        fixture.swatches.evaluate().length == 4 &&
        fixture.controllerTexts().every((text) => text == fixture.text()));
    expect(fixture.controllerTexts(), everyElement(fixture.text()));
  });

  testWidgets(
      'cancellation, stale responses, disabled and read-only indicators keep text intact',
      (tester) async {
    const original = '// 😀 #33669980 #33669980 adjacent\n// old-marker\n';
    final fixture = await _ColorFixture.mount(tester, original, settings: {
      'editor.colorDecoratorsActivatedOn': 'click',
    });
    await fixture.until(() => fixture.swatches.evaluate().length == 2);
    await tester.tap(fixture.swatches.first);
    await fixture.until(() => fixture.label() == '#33669980');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await fixture.until(() => find.byKey(_picker).evaluate().isEmpty);
    expect(fixture.text(), original);

    await tester.tap(fixture.swatches.first);
    await fixture.until(() => fixture.label() == '#33669980');
    await tester.tap(find.byKey(_format));
    await tester.pump();
    await tester.tap(find.byKey(_format));
    await tester.pump();
    expect(fixture.label(), 'invalid adjacent target');
    await tester.tap(find.byKey(_apply));
    await fixture.until(() => find.byKey(_picker).evaluate().isEmpty);
    expect(fixture.text(), original);

    final held = '$original// hold presentation\n';
    await fixture.input(held);
    await fixture.until(() =>
        fixture.swatches.evaluate().length == 2 &&
        fixture.requests('textDocument/didChange').isNotEmpty);
    final before = fixture.requests(_presentation).length;
    await tester.tap(fixture.swatches.first);
    await fixture.until(() => fixture.requests(_presentation).length > before);
    expect(tester.widget<FilledButton>(find.byKey(_apply)).enabled, isFalse);
    final changed = '$held// 😀 insert\n';
    await fixture.input(changed);
    await fixture.until(() => find.byKey(_picker).evaluate().isEmpty);
    fixture.release.writeAsStringSync('release');
    await fixture
        .until(() => fixture.events().contains('late color presentation'));
    expect(fixture.events(), contains(r'$/cancelRequest'));
    expect(fixture.text(), changed);

    fixture.settings
        .writeAsStringSync(jsonEncode({'editor.colorDecorators': false}));
    await fixture.until(() => fixture.swatches.evaluate().isEmpty);
    expect(fixture.text(), changed);
  });

  testWidgets(
      'built-in representations work without a server, and read-only swatches stay closed',
      (tester) async {
    const original = '// 😀 #33669980 rgba(51, 102, 153, 0.50)\n';
    final fixture = await _ColorFixture.mount(tester, original,
        withServer: false, readOnly: true);
    await fixture.until(() => fixture.swatches.evaluate().length == 2);
    final items =
        tester.widgetList<EditorColorSwatch>(fixture.swatches).toList();
    expect(items.map((item) => item.item.fromServer), everyElement(isFalse));
    final options = defaultColorPresentations(items.first.item.value);
    expect(options.map((item) => item.label),
        ['#33669980', startsWith('rgba('), startsWith('hsla(')]);
    await tester.tap(fixture.swatches.first);
    await fixture.until(() => fixture.label() == '#33669980');
    await tester.tap(find.byKey(_format));
    await tester.pump();
    await tester.tap(find.byKey(_apply));
    expect(fixture.text(), original);

    final changed = '$original// edit\n';
    await fixture.input(changed);
    unawaited(fixture.commands.execute(saveFileCommandId));
    await fixture.until(() {
      final swatches = tester.widgetList<EditorColorSwatch>(fixture.swatches);
      return swatches.length == 2 &&
          swatches.every((swatch) => swatch.provider.source.readOnly);
    });
    await tester.tap(fixture.swatches.first);
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byKey(_picker), findsNothing);
    expect(fixture.text(), changed);
    expect(fixture.source.readAsStringSync(), original);
  });

  testWidgets('built-in colors apply in an unsaved editor', (tester) async {
    final fixture = await _ColorFixture.mount(tester, '', withServer: false);
    await fixture.commands.execute('workbench.action.files.newUntitledFile');
    await fixture
        .until(() => find.textContaining('未命名-').evaluate().isNotEmpty);
    const original = '#1234';
    await fixture.input(original);
    await fixture.until(() => fixture.swatches.evaluate().length == 1);
    await tester.tap(fixture.swatches.first);
    await fixture.until(() => fixture.label() == '#11223344');
    await tester.tap(find.byKey(_format));
    await tester.pump();
    final rgba = fixture.label();
    expect(rgba, startsWith('rgba(17, 34, 51, '));
    await tester.tap(find.byKey(_apply));
    await fixture.until(() => fixture.text() == rgba);
    await fixture.commands.execute('editor.undo');
    await fixture.until(() => fixture.text() == original);
  });
}

class _ColorFixture {
  _ColorFixture(this.tester, this.source, this.trace, this.settings);

  final WidgetTester tester;
  final File source;
  final File trace;
  final File settings;
  late CommandService commands;

  static Future<_ColorFixture> mount(
    WidgetTester tester,
    String content, {
    bool withServer = true,
    bool readOnly = false,
    Map<String, Object?> settings = const {},
  }) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-09-picker');
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final source = File(p.join(workspace.path, 'source.rs'))
      ..writeAsStringSync(content);
    void permissions(bool readOnly) {
      final result = Platform.isWindows
          ? Process.runSync('attrib.exe', [readOnly ? '+R' : '-R', source.path])
          : Process.runSync('chmod', [readOnly ? 'a-w' : 'u+w', source.path]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }

    if (readOnly) permissions(true);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      if (readOnly) permissions(false);
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final fixture = _ColorFixture(
      tester,
      source,
      File(p.join(scratch.path, 'colors.log')),
      File(p.join(profile.path, 'settings.json'))
        ..writeAsStringSync(jsonEncode(settings)),
    );
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final server = File.fromUri(
        Directory.current.parent.uri.resolve('target/debug/$binary'));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 12,
            'docs': [
              {'id': 12, 'path': source.path}
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.windows),
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: withServer,
        languageServerCommand: [
          server.path,
          fixture.trace.path,
          '0',
          'document-colors'
        ],
        onCommandServiceReady: (commands) => fixture.commands = commands,
        workspaceTrustStore: trust,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));
    await fixture.until(() =>
        find.byType(RustTextInputField).evaluate().isNotEmpty &&
        (!withServer || fixture.requests('textDocument/didOpen').isNotEmpty));
    return fixture;
  }

  Finder get swatches => find.byType(EditorColorSwatch);
  File get release => File(p.setExtension(trace.path, '.color-release'));

  String text() => tester
      .widget<RustTextInputField>(
        find.byType(RustTextInputField).first,
      )
      .inputWindow
      .document
      .resync()
      .content;

  Finder get editors => find.descendant(
        of: find.byType(RustTextInputField),
        matching: find.byType(EditableText),
      );

  List<String> controllerTexts() => tester
      .widgetList<EditableText>(editors)
      .map((editable) => editable.controller.text)
      .toList();

  String label() {
    final labels =
        find.descendant(of: find.byKey(_format), matching: find.byType(Text));
    return labels.evaluate().isEmpty
        ? ''
        : tester.widget<Text>(labels.first).data ?? '';
  }

  List<String> events() => trace.existsSync() ? trace.readAsLinesSync() : [];

  List<Map<String, Object?>> requests(String method) => [
        for (final line in events())
          if (line.startsWith('$method '))
            jsonDecode(line.substring(method.length + 1))
                as Map<String, Object?>,
      ];

  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 200 && !condition(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)));
      await tester.pump(const Duration(milliseconds: 12));
    }
    expect(condition(), isTrue, reason: events().take(20).join('\n'));
  }

  Future<void> input(String text) async {
    tester.widget<EditableText>(editors.first).focusNode.requestFocus();
    await tester.pump();
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ));
    await tester.pump();
  }
}
