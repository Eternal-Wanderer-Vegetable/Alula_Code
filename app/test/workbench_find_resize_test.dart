import 'dart:io';

import 'package:alula_app/editor/editor_minimap.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';

Future<void> _pressChord(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _doubleTap(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the workbench vertical thumb uses the full editor viewport',
      (tester) async {
    tester.view.physicalSize = const Size(850, 750);
    tester.view.devicePixelRatio = 1.25;
    final root = Directory.systemTemp.createTempSync('alula-editor-track-');
    final base = root.path.replaceAll(r'\', '/');
    final workspace = Directory('$base/workspace')..createSync();
    File('${workspace.path}/sample.txt')
        .writeAsStringSync('Sample workspace\nSecond line\n');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    await tester.pumpWidget(AlulaApp(
      autoFolder: workspace.path,
      layoutStore: LayoutStore(path: '$base/layout.json'),
      sessionStore: SessionStore(path: '$base/session.json'),
      keybindingsStore: KeybindingsStore(path: '$base/keybindings.json'),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('sample.txt').first);
    await tester.pumpAndSettle();
    final editor = find.byType(RustTextInputField);
    final scroll = tester.widget<RustTextInputField>(editor).scrollController!;
    final height = tester.getSize(find.byKey(const ValueKey('editor-overview-track'))).height;
    expect(scroll.position.viewportDimension, closeTo(height, 0.01));
    expect(scroll.position.maxScrollExtent, closeTo(38, 0.01));
    expect(find.descendant(of: editor, matching: find.byType(Scrollbar)), findsNothing);
  });

  testWidgets('disabled overview and end scrolling keep the editor usable',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('alula-overview-');
    final base = root.path.replaceAll(r'\', '/');
    final workspace = Directory('$base/workspace')..createSync();
    final file = File('${workspace.path}/notes.txt')
      ..writeAsStringSync('one\r\ntwo\r\n');
    File('$base/settings.json').writeAsStringSync('''{
      "editor.minimap.enabled": false,
      "editor.scrollbar.vertical": "hidden",
      "editor.scrollBeyondLastLine": false
    }''');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    await tester.pumpWidget(AlulaApp(
      autoFolder: workspace.path,
      layoutStore: LayoutStore(path: '$base/layout.json'),
      sessionStore: SessionStore(path: '$base/session.json'),
      keybindingsStore: KeybindingsStore(path: '$base/keybindings.json'),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('notes.txt').first);
    await tester.pumpAndSettle();
    final editor = tester.widget<RustTextInputField>(find.byType(RustTextInputField));
    expect(find.byType(EditorMinimap), findsNothing);
    expect(find.byKey(const ValueKey('editor-overview-track')), findsNothing);
    expect(editor.scrollController!.position.maxScrollExtent, 0);
    expect(file.readAsStringSync(), 'one\r\ntwo\r\n');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Find sash resizes within editor bounds and persists without editing text',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      final temp = Directory.systemTemp.createTempSync('alula-find-resize-');
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      });

      final workspace = Directory('${temp.path}/workspace')..createSync();
      const source = 'foo bar foo';
      final file = File('${workspace.path}/notes.txt')
        ..writeAsStringSync(source);
      final base = temp.path.replaceAll(r'\', '/');
      await tester.pumpWidget(AlulaApp(
        autoFolder: workspace.path,
        layoutStore: LayoutStore(path: '$base/layout.json'),
        sessionStore: SessionStore(path: '$base/session.json'),
        keybindingsStore: KeybindingsStore(path: '$base/keybindings.json'),
      ));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('notes.txt').first);
      await tester.pump(const Duration(milliseconds: 300));

      final editorFinder = find.byType(RustTextInputField);
      final editorState = tester.state<RustTextInputFieldState>(editorFinder);
      final document = editorState.widget.inputWindow.document;
      const originalSelection = TextSelection.collapsed(offset: 0);
      editorState.setSelection(originalSelection);
      editorState.requestFocus();
      await tester.pump();
      final version = document.version;
      final diskBytes = file.readAsBytesSync();

      await _pressChord(tester, LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      final findBar = find.byKey(const ValueKey('find-bar'));
      final findInput = find.byKey(const ValueKey('find-query-input'));
      final resizeHandle = find.byKey(const ValueKey('find-bar-resize-handle'));
      final availableBounds =
          find.byKey(const ValueKey('find-bar-available-bounds'));
      expect(tester.getSize(findBar).width, 419);
      expect(tester.getRect(resizeHandle).left,
          closeTo(tester.getRect(findBar).left, 0.5));
      expect(tester.getRect(findInput).left,
          greaterThanOrEqualTo(tester.getRect(resizeHandle).right));
      final maximumWidth = tester.getSize(availableBounds).width;
      expect(maximumWidth, greaterThan(419));

      await tester.drag(resizeHandle, const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(tester.getSize(findBar).width, 519);
      await tester.drag(resizeHandle, const Offset(-10000, 0));
      await tester.pumpAndSettle();
      expect(tester.getSize(findBar).width, maximumWidth);
      expect(tester.getSize(findBar).width, lessThanOrEqualTo(maximumWidth));
      final minimap = find.byType(EditorMinimap);
      expect(minimap, findsOneWidget);
      final track = find.byKey(const ValueKey('editor-overview-track'));
      final wideMinimap = tester.getRect(minimap);
      expect(tester.getSize(track).width, 14);
      expect(wideMinimap.right, closeTo(tester.getRect(track).left, 0.01));
      expect(editorState.widget.scrollController!.position.maxScrollExtent, 0);
      expect(
        tester.getRect(findBar).right,
        lessThanOrEqualTo(tester.getRect(minimap).left),
      );

      await tester.drag(resizeHandle, const Offset(10000, 0));
      await tester.pumpAndSettle();
      expect(tester.getSize(findBar).width, 419);
      await _doubleTap(tester, resizeHandle);
      await tester.pumpAndSettle();
      expect(tester.getSize(findBar).width, maximumWidth);
      await _doubleTap(tester, resizeHandle);
      await tester.pumpAndSettle();
      expect(tester.getSize(findBar).width, 419);

      await tester.enterText(findInput, 'foo');
      editorState.requestFocus();
      await tester.pump();
      await _pressChord(tester, LogicalKeyboardKey.keyH);
      await tester.pumpAndSettle();
      final replaceInput = find.byKey(const ValueKey('replace-query-input'));
      await tester.enterText(replaceInput, 'bar');
      await tester.pumpAndSettle();
      expect(tester.getSize(findInput).width,
          closeTo(tester.getSize(replaceInput).width, 0.5));
      expect(tester.widget<TextField>(findInput).controller!.text, 'foo');
      expect(tester.widget<TextField>(replaceInput).controller!.text, 'bar');

      await tester.drag(resizeHandle, const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(tester.getSize(findBar).width, 499);
      expect(
        tester.getSize(findInput).width,
        closeTo(tester.getSize(replaceInput).width, 0.5),
      );

      tester.view.physicalSize = const Size(640, 800);
      await tester.pumpAndSettle();
      final narrowMaximumWidth = tester.getSize(availableBounds).width;
      final narrowMinimap = tester.getRect(minimap);
      expect(narrowMinimap.width, lessThan(wideMinimap.width));
      expect(narrowMinimap.right, closeTo(tester.getRect(track).left, 0.01));
      expect(tester.getRect(findBar).right, lessThanOrEqualTo(narrowMinimap.left));
      expect(
          tester.getSize(findBar).width, lessThanOrEqualTo(narrowMaximumWidth));
      expect(tester.getSize(findInput).width,
          closeTo(tester.getSize(replaceInput).width, 0.5));
      expect(find.byMaterialTooltip('下一个匹配'), findsOneWidget);
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(1600, 1000);
      await tester.pumpAndSettle();
      expect(tester.getSize(findBar).width, 499);

      editorState.requestFocus();
      await tester.pump();
      await _pressChord(tester, LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(findBar, findsNothing);
      await _pressChord(tester, LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(tester.getSize(findBar).width, 499);
      expect(tester.widget<TextField>(findInput).controller!.text, 'foo');
      expect(editorState.editingValue.selection, originalSelection);
      expect(document.version, version);
      expect(document.isDirty, isFalse);
      expect(document.resync().content, source);
      expect(file.readAsBytesSync(), diskBytes);
      expect(tester.takeException(), isNull);
    },
  );
}
