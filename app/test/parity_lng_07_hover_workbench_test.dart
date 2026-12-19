import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/editor_hover.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:flutter/gestures.dart'
    show PointerScrollEvent, PointerDeviceKind;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  test('hover links use only editor file and supported web URI forms', () {
    const source = 'file:///workspace/source.rs';
    expect(editorHoverLink('./target.rs#L2', source)?.toString(),
        'file:///workspace/target.rs#L2');
    expect(editorHoverLink('#L2', source)?.toString(),
        'file:///workspace/source.rs#L2');
    expect(editorHoverLink('https://example.com/docs', source)?.host,
        'example.com');
    for (final target in [
      'command:editor.action.formatDocument',
      'javascript:unsafe',
      'file://server/share/file.rs',
      'file:////server/share/file.rs',
      '//server/find',
      'https://user@example.com',
      'data:text/plain,no',
      'file:///broken\u0000name',
    ]) {
      expect(editorHoverLink(target, source), isNull, reason: target);
    }
    expect(editorHoverLink('./target.rs', null), isNull);
  });

  testWidgets('Hover stays inside a narrow viewport at the far edge',
      (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final text = 'long_code_token' * 50;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 255,
          height: 170,
          child: EditorHoverPopup(
            anchor: const Rect.fromLTWH(250, 147, 2, 16),
            preferAbove: false,
            pinned: false,
            loading: false,
            parts: [
              EditorHoverPart((start: 0, end: 2),
                  [HoverContent(HoverFormat.markdown, '~~~rust\n$text\n~~~')]),
            ],
            focusNode: focus,
            onEnter: () {},
            onExit: () {},
            onPin: () {},
            onClose: () {},
            openLink: (_) => null,
          ),
        ),
      ),
    ));
    final viewport = tester.getRect(find.byType(EditorHoverPopup));
    final popup =
        tester.getRect(find.byKey(const ValueKey('editor-hover-popup')));
    expect(viewport.contains(popup.topLeft), isTrue);
    expect(viewport.contains(popup.bottomRight), isTrue);
    expect(popup.bottom, lessThan(viewport.top + 147));
    final code = find.byKey(const ValueKey('hover-documentation-code'));
    expect(tester.widget<Text>(code).softWrap, isTrue);
    expect(tester.getSize(code).height, greaterThan(90));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final mouseEnabled in [true, false]) {
    testWidgets(
        mouseEnabled
            ? 'Hover merges diagnostics and cancels stale language replies'
            : 'Disabling mouse hover leaves keyboard hover available',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-lng-07-hover');
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      final workspace = Directory(p.join(scratch.path, 'workspace'))
        ..createSync();
      final sourceText = '😀alpha beta\n${'// filler\n' * 75}';
      final source = File(p.join(workspace.path, 'source.rs'))
        ..writeAsStringSync(sourceText);
      final target = File(p.join(workspace.path, 'target.rs'))
        ..writeAsStringSync('// first\n// target line\n');
      File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
        'editor.hover.enabled': mouseEnabled ? 'on' : 'off',
        'editor.hover.delay': 200,
        'editor.hover.hidingDelay': 120,
        'editor.quickSuggestions': false,
      }));
      final trace = File(p.join(scratch.path, 'hover.log'));
      final release = File(p.join(scratch.path, 'hover.hover-release'));
      final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
      await tester
          .runAsync(() => trust.setTrust(workspace.path, trusted: true));
      final binary = Platform.isWindows
          ? 'async_completion_fake_lsp.exe'
          : 'async_completion_fake_lsp';
      final fixture = File.fromUri(
        Directory.current.parent.uri.resolve('target/debug/$binary'),
      );
      final session = SessionStore(path: p.join(profile.path, 'session.json'))
        ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
      tester.view.physicalSize = const Size(1240, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(() => deleteWatchedFixture(scratch));
      });

      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: workspace.path,
          autoLsp: true,
          languageServerCommand: [fixture.path, trace.path, '0', 'hover-list'],
          useDesktopStartupEditor: true,
          layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
          sessionStore: session,
          keybindingsStore:
              KeybindingsStore(path: p.join(profile.path, 'keys.json')),
          recentHistoryPath: p.join(profile.path, 'recent.json'),
          workspaceTrustStore: trust,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));

      List<String> events() =>
          trace.existsSync() ? trace.readAsLinesSync() : [];
      Iterable<String> requests() =>
          events().where((line) => line.startsWith('textDocument/hover '));
      Future<void> until(bool Function() ready) async {
        for (var i = 0; i < 180 && !ready(); i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 12)));
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(ready(), isTrue, reason: events().join('\n'));
      }

      final tree = explorerFileNode(source.path);
      await until(() => tree.evaluate().isNotEmpty);
      await tester.tap(tree);
      final input = find.byType(RustTextInputField);
      final editable =
          find.descendant(of: input, matching: find.byType(EditableText));
      await until(() =>
          editable.evaluate().isNotEmpty &&
          commands.context['lspReady'] == true);
      final state = tester.state<EditableTextState>(editable);
      final focus = tester.widget<EditableText>(editable).focusNode;
      final rust =
          tester.widget<RustTextInputField>(input).inputWindow.document;
      final editor = tester.state<RustTextInputFieldState>(input);
      focus.requestFocus();
      editor.setSelection(const TextSelection.collapsed(offset: 4));
      await tester.pumpAndSettle();

      Offset positionAt(int utf16) {
        final object = state.renderEditable;
        final rect = object.getLocalRectForCaret(TextPosition(offset: utf16));
        return object.localToGlobal(Offset(rect.left + 1, rect.center.dy));
      }

      final popup = find.byKey(const ValueKey('editor-hover-popup'));
      final alpha = positionAt(4);
      final beta = positionAt(9);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(5, 5));
      addTearDown(mouse.removePointer);
      if (!mouseEnabled) {
        await mouse.moveTo(alpha);
        await tester.pump(const Duration(milliseconds: 500));
        expect(requests(), isEmpty);
        release.createSync();
        final modifier = defaultTargetPlatform == TargetPlatform.macOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft;
        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
        await tester.sendKeyUpEvent(modifier);
        await until(
            () => find.text('Alpha documentation').evaluate().isNotEmpty);
        await commands.execute('editor.action.showHover');
        await tester.pump();
        expect(focus.hasFocus, isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(popup, findsNothing);
        expect(focus.hasFocus, isTrue);
        editor.setSelection(const TextSelection.collapsed(offset: 15));
        await commands.execute('editor.action.showHover');
        await until(() => requests().length == 2);
        await tester.pump(const Duration(milliseconds: 300));
        expect(popup, findsNothing);
        return;
      }
      await mouse.moveTo(alpha);
      await tester.pump(const Duration(milliseconds: 85));
      expect(requests(), isEmpty);
      expect(popup, findsNothing);
      await until(() => requests().length == 1);
      await until(() => find.text('Alpha diagnostic').evaluate().isNotEmpty);
      expect(focus.hasFocus, isTrue);

      await mouse.moveTo(beta);
      await until(() => find.text('Beta documentation').evaluate().isNotEmpty);
      release.createSync();
      await until(() => events().contains('hover alpha sent'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Alpha documentation'), findsNothing);
      expect(find.text('Beta documentation'), findsOneWidget);
      expect(events(), contains(r'$/cancelRequest'));

      await mouse.moveTo(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 130));
      expect(popup, findsNothing);
      await mouse.moveTo(beta);
      await until(() => find.text('Beta documentation').evaluate().isNotEmpty);
      await tester.tap(find.byKey(const ValueKey('editor-hover-pin')));
      await tester.pump();
      await mouse.moveTo(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Beta documentation'), findsOneWidget);
      await tester.sendEventToBinding(PointerScrollEvent(
        position: beta,
        kind: PointerDeviceKind.mouse,
        scrollDelta: const Offset(0, 180),
      ));
      await until(() => popup.evaluate().isEmpty);
      state.bringIntoView(const TextPosition(offset: 4));
      await tester.pumpAndSettle();
      editor.setSelection(const TextSelection.collapsed(offset: 4));
      await tester.pumpAndSettle();
      await commands.execute('editor.action.showHover');
      await until(() => find.text('Alpha documentation').evaluate().isNotEmpty);
      expect(find.text('Alpha diagnostic'), findsOneWidget);
      final code = find.byKey(const ValueKey('editor-hover-code'));
      expect(tester.widget<Text>(code).softWrap, isTrue);
      final bounds = tester.getRect(popup);
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(1240));
      expect(bounds.top, greaterThanOrEqualTo(0));
      expect(bounds.bottom, lessThanOrEqualTo(900));
      expect(focus.hasFocus, isTrue);

      expect(
          find.byKey(
              const ValueKey('hover-link-command:workbench.action.files.save')),
          findsNothing);
      final openFile = find.byKey(const ValueKey('hover-link-./target.rs#L2'));
      expect(openFile, findsOneWidget);
      await tester.tap(openFile);
      await until(() =>
          tester.widget<EditableText>(editable).controller.text ==
          '// first\n// target line\n');
      await tester.pumpAndSettle();
      expect(popup, findsNothing);
      expect(
          tester
              .widget<EditableText>(editable)
              .controller
              .selection
              .extentOffset,
          '// first\n'.length);
      expect(rust.resync().content, sourceText);
      expect(target.readAsStringSync(), '// first\n// target line\n');

      await tester.tap(tree);
      await until(() => tester
          .widget<EditableText>(editable)
          .controller
          .text
          .startsWith('😀alpha beta'));
      release.deleteSync();
      final originalRequests = requests().length;
      final returnedBeforeEdit =
          events().where((line) => line == 'hover alpha sent').length;
      final sourceEditor = tester.state<RustTextInputFieldState>(input);
      sourceEditor.setSelection(const TextSelection.collapsed(offset: 4));
      sourceEditor.requestFocus();
      await tester.pumpAndSettle();
      await commands.execute('editor.action.showHover');
      await until(() => requests().length == originalRequests + 1);
      final inserted = '#$sourceText';
      tester.testTextInput.updateEditingValue(TextEditingValue(
        text: inserted,
        selection: const TextSelection.collapsed(offset: 1),
      ));
      await tester.pump();
      release.createSync();
      await until(() =>
          events().where((line) => line == 'hover alpha sent').length >
          returnedBeforeEdit);
      await tester.pump(const Duration(milliseconds: 100));
      expect(popup, findsNothing);
      expect(rust.resync().content, inserted);
      expect(source.readAsStringSync(), sourceText);
    });
  }
}
