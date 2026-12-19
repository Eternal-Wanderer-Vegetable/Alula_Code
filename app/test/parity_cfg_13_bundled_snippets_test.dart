import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/bundled_snippets.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_language_snippets.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

class _BundleWithoutSwift extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    if (key == '$bundledSnippetDirectory/swift.code-snippets') {
      throw FlutterError('Missing $key');
    }
    return rootBundle.load(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('parity-cfg-13: all pinned contributions load from the offline bundle',
      () async {
    final raw = jsonDecode(await rootBundle.loadString(bundledSnippetCatalog))
        as Map<String, Object?>;
    expect(raw['sourceRef'], '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
    final entries = (raw['contributions'] as List).cast<Map<String, Object?>>();
    expect(entries.length, 17);
    expect(entries.map((entry) => entry['asset']).toSet().length, 15);
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final packaged = manifest.listAssets();
    expect(packaged, contains('$bundledSnippetDirectory/LICENSE.txt'));
    final reader = BundledSnippets(rootBundle);
    for (final entry in entries) {
      final id = entry['language'] as String;
      expect(UserLanguageSnippets.languages, contains(id));
      expect(packaged, contains('$bundledSnippetDirectory/${entry['asset']}'));
      final result = await reader.read(language: id, resourcePath: 'untitled');
      expect(result.missingAsset, isNull, reason: id);
      expect(result.candidates, isNotEmpty, reason: id);
      expect(result.candidates.every((candidate) => candidate.language == id),
          isTrue);
      expect(
        result.candidates
            .any((candidate) => candidate.extension == entry['extension']),
        isTrue,
      );
    }
    for (final (file, language) in [
      ('index.HTML', 'html'),
      ('Widget.jsx', 'javascriptreact'),
      ('Widget.tsx', 'typescriptreact'),
      ('header.hpp.in', 'cpp'),
      ('Jenkinsfile', 'groovy'),
      ('jakefile', 'javascript'),
      ('final.vba', 'vb'),
      ('scratch.RS', 'rust'),
    ]) {
      expect(snippetLanguageId(file), language, reason: file);
    }

    final templates = await reader.read(
        language: null, resourcePath: 'untitled', fileTemplatesOnly: true);
    expect(templates.missingAsset, isNull);
    expect(templates.candidates.map((candidate) => candidate.language), [
      'html',
      'javascript',
      'javascriptreact',
      'typescript',
      'typescriptreact'
    ]);
    expect(
        templates.candidates
            .every((candidate) => candidate.snippet.isFileTemplate),
        isTrue);
    final javaScript =
        await reader.read(language: 'javascript', resourcePath: 'a.js');
    expect(
        javaScript.candidates
            .any((candidate) => candidate.snippet.name == 'Method Definition'),
        isTrue);
    expect(
        javaScript.candidates
            .any((candidate) => candidate.snippet.name == 'Class Definition'),
        isTrue);
  });

  test(
      'parity-cfg-13: missing resource names the failed file and preserves others',
      () async {
    final reader = BundledSnippets(_BundleWithoutSwift());
    final result = await reader.read(language: null, resourcePath: 'untitled');
    expect(result.missingAsset, '$bundledSnippetDirectory/swift.code-snippets');
    expect(
        result.candidates
            .any((candidate) => candidate.language == 'typescriptreact'),
        isTrue);
    expect(result.candidates.any((candidate) => candidate.language == 'swift'),
        isFalse);
  });

  testWidgets(
      'parity-cfg-13: ordinary insertion and whole-file fill undo in a single edit',
      (tester) async {
    mockNativeDragDrop();
    final temp = Directory.systemTemp.createTempSync('alula-bundled-snippets');
    final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
    final js = File(p.join(workspace.path, 'demo.js'))..writeAsStringSync('');
    final source = List.filled(5600, 'existing 😀\r\n').join();
    final original = File(p.join(workspace.path, 'original.html'))
      ..writeAsStringSync('\uFEFF$source');
    final diskBytes = original.readAsBytesSync();
    late CommandService commands;
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      temp.deleteSync(recursive: true);
    });

    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(temp.path, 'keys.json')),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();

    const insert = 'editor.action.insertSnippet';
    const fill = 'workbench.action.populateFileFromSnippet';
    final picker = find.byKey(const ValueKey('quick-input'));
    final input = find.descendant(of: picker, matching: find.byType(TextField));
    final editor = find.byKey(const ValueKey('rust-bounded-text-input'));

    String text() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document
        .resync()
        .content;
    TextSelection selection() =>
        tester.widget<TextField>(editor).controller!.selection;

    Future<void> open(File file) async {
      await tester.tap(find.text(p.basename(file.path)).first);
      await tester.pumpAndSettle();
      await tester.showKeyboard(editor);
      await tester.pumpAndSettle();
    }

    Future<void> pick(String command, [String? query]) async {
      unawaited(commands.execute(command));
      for (var i = 0; i < 50 && picker.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
      }
      expect(picker, findsOneWidget);
      if (query != null) {
        await tester.enterText(input, query);
        await tester.pumpAndSettle();
      }
    }

    Future<void> key(LogicalKeyboardKey value) async {
      await tester.sendKeyEvent(value);
      await tester.pumpAndSettle();
    }

    Future<void> undo() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await key(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }

    await open(js);
    await pick(insert, 'Method Definition');
    expect(find.text('method (Method Definition)'), findsOneWidget);
    await key(LogicalKeyboardKey.enter);
    expect(text(), contains('name() {'));
    expect(selection().textInside(text()), 'name');
    await key(LogicalKeyboardKey.escape);
    await undo();
    expect(text(), '');

    await pick(fill, 'Method Definition');
    expect(find.text('method (Method Definition)'), findsNothing);
    await tester.enterText(input, 'JavaScript JSX');
    await tester.pumpAndSettle();
    expect(find.text('class (Class Definition)'), findsOneWidget);
    await key(LogicalKeyboardKey.enter);
    expect(text(), contains('class name'));
    expect(selection().textInside(text()), 'name');
    await key(LogicalKeyboardKey.tab);
    expect(selection().textInside(text()), 'parameters');
    await key(LogicalKeyboardKey.escape);
    await undo();
    expect(text(), '');

    await open(original);
    final before = text();
    expect(before, contains('existing 😀'));
    expect(before.length, greaterThan(64 * 1024));
    final beforeSelection = selection();
    await pick(fill, 'html doc');
    await key(LogicalKeyboardKey.escape);
    expect(text(), before);
    expect(selection(), beforeSelection);
    await pick(fill, 'html doc');
    expect(find.byKey(const ValueKey('qi-html doc')), findsOneWidget);
    await key(LogicalKeyboardKey.enter);
    expect(text(), startsWith('<!DOCTYPE html>'));
    expect(text(), contains('<title>title</title>'));
    expect(selection().textInside(text()), 'title');
    await key(LogicalKeyboardKey.tab);
    expect(selection().isCollapsed, isTrue);
    expect(text().substring(selection().extentOffset), startsWith('\n</body>'));
    await undo();
    expect(text(), before);
    expect(original.readAsBytesSync(), diskBytes);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
