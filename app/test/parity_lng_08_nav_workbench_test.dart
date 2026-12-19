import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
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

void main() {
  setUp(mockNativeDragDrop);

  testWidgets(
      'Live symbol providers preserve ranges, history and target versions',
      (tester) async {
    final scratch =
        Directory.systemTemp.createTempSync('alula-lng-08-navigation');
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    File fixture(String name, String text) =>
        File(p.join(workspace.path, name))..writeAsStringSync(text);
    final source = fixture('source.rs', '😀same();\n😀same();\n');
    final definition = fixture('definition.rs',
        "\uFEFF${'// definition context\r\n' * 43}// 😀 same definition\r\n${'// after definition\r\n' * 31}");
    final declaration = fixture('declaration.rs',
        '// declaration context\n// filler\n// 😀 same declaration\n// tail\n');
    final first = fixture('first_impl.rs',
        "// impl extent begins\n${'// impl body\n' * 5}// 😀 same first\n// after first\n// finish\n");
    final second = fixture('second_impl.rs',
        "// second context\n${'// filler\n' * 2}// 😀 same second\n// tail\n");
    final type = fixture('type.rs',
        "// type context\n${'// filler\n' * 2}// 😀 same type\n// tail\n");
    final unrelated = fixture('unrelated.rs', '// 😀 same unrelated\n');
    final files = [
      source,
      definition,
      declaration,
      first,
      second,
      type,
      unrelated
    ];
    final before = [for (final file in files) file.readAsBytesSync()];
    void readOnly(bool value) {
      final result = Platform.isWindows
          ? Process.runSync('attrib', [value ? '+R' : '-R', type.path])
          : Process.runSync('chmod', [value ? 'a-w' : 'u+w', type.path]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }

    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    final trace = File(p.join(scratch.path, 'navigation.log'));
    final release = File(p.join(scratch.path, 'navigation.navigation-release'));
    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final server = File.fromUri(
        Directory.current.parent.uri.resolve('target/debug/$binary'));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    tester.view.physicalSize = const Size(1220, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      readOnly(false);
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    readOnly(true);

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: true,
        languageServerCommand: [
          server.path,
          trace.path,
          '0',
          'navigation-list'
        ],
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

    List<String> events() => trace.existsSync() ? trace.readAsLinesSync() : [];
    Future<void> until(bool Function() ready) async {
      for (var i = 0; i < 200 && !ready(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 24));
      }
      expect(ready(), isTrue, reason: events().join('\n'));
    }

    final fields = find.byType(RustTextInputField);
    final editable =
        find.descendant(of: fields, matching: find.byType(EditableText));
    EditableText? active() => tester
        .widgetList<EditableText>(editable)
        .where((widget) => widget.focusNode.hasFocus)
        .firstOrNull;
    String? activeText() => active()?.controller.text;
    Future<void> openViaExplorer(File file) async {
      final node = explorerFileNode(file.path);
      await until(() => node.evaluate().isNotEmpty);
      await tester.tap(node);
      await tester.pumpAndSettle();
    }

    void command(String id) => unawaited(commands.execute(id));
    Future<void> returnToSource(TextSelection selection) async {
      command(navigateBackCommandId);
      await until(() => activeText() == source.readAsStringSync());
      expect(active()?.controller.selection, selection);
    }

    await openViaExplorer(source);
    await until(() => fields.evaluate().isNotEmpty);
    tester.state<RustTextInputFieldState>(fields).requestFocus();
    await tester.pumpAndSettle();
    await until(
        () => commands.context['lspReady'] == true && activeText() != null);
    const original = TextSelection(baseOffset: 3, extentOffset: 4);
    final sourceDoc =
        tester.widget<RustTextInputField>(fields).inputWindow.document;
    active()!.controller.selection = original;
    await tester.pumpAndSettle();
    command('editor.action.revealDefinition');
    await until(() => activeText()?.contains('same definition') == true);
    final target = tester.widget<RustTextInputField>(fields);
    final rust = target.inputWindow.document;
    final definitionOffset = activeText()!.indexOf('same definition');
    expect(active()?.controller.selection.extentOffset, definitionOffset);
    await until(() =>
        target.scrollController?.positions
            .any((position) => position.pixels > 0) ==
        true);
    final wire = events()
        .firstWhere((line) => line.startsWith('textDocument/definition {'));
    expect(
      (jsonDecode(wire.substring('textDocument/definition '.length))
          as Map)['position'],
      {'line': 0, 'character': 6},
    );
    await returnToSource(original);

    command('editor.action.revealDefinitionAside');
    await until(() =>
        fields.evaluate().length == 2 &&
        activeText()?.contains('same definition') == true);
    expect(active()?.controller.selection.extentOffset, definitionOffset);
    final service = active()!;
    expect(service.focusNode.hasFocus, isTrue);
    await returnToSource(original);

    command('editor.action.revealDeclaration');
    await until(() => activeText()?.contains('same declaration') == true);
    expect(active()?.controller.selection.extentOffset,
        activeText()!.indexOf('same declaration'));
    await returnToSource(original);

    final typeLocation =
        await tester.runAsync(() => sourceDoc.core.lsp.definition(
              sourceDoc.id,
              original.extentOffset,
              kind: SymbolLocationKind.typeDefinition,
            ));
    expect(typeLocation?.character, 6);
    expect(typeLocation?.endCharacter, 10);
    expect(typeLocation?.targetRange?.endLine, 3);
    expect(typeLocation?.targetRange?.endCharacter, 15);
    command('editor.action.goToTypeDefinition');
    await until(() => activeText()?.contains('same type') == true);
    expect(active()?.controller.selection.extentOffset,
        activeText()!.indexOf('same type'));
    await returnToSource(original);

    command('editor.action.goToImplementation');
    final peek = find.byKey(const ValueKey('implementation-peek'));
    await until(() => peek.evaluate().isNotEmpty);
    Future<void> selectImplementation(File file) async {
      final header =
          find.descendant(of: peek, matching: find.text(p.basename(file.path)));
      expect(header, findsOneWidget);
      await tester.tap(header);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
    }

    await selectImplementation(first);
    final extentText =
        find.textContaining('impl extent begins', findRichText: true);
    await until(() => extentText.evaluate().isNotEmpty);
    expect(
      find.descendant(of: peek, matching: find.text('unrelated.rs')),
      findsNothing,
    );
    await selectImplementation(second);
    final secondResult = find.byKey(const ValueKey('peek-result:1'));
    await until(() => secondResult.evaluate().isNotEmpty);
    await tester.ensureVisible(secondResult);
    await tester.tap(secondResult);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(secondResult);
    await tester.pumpAndSettle();
    await until(() =>
        activeText()?.contains('same second') == true &&
        peek.evaluate().isEmpty);
    final selectedOffset = activeText()!.indexOf('same second');
    expect(
        active()?.controller.selection,
        TextSelection(
            baseOffset: selectedOffset, extentOffset: selectedOffset + 4));
    await returnToSource(original);

    final sourceText = source.readAsStringSync();
    active()!.controller.selection = const TextSelection.collapsed(offset: 0);
    await tester.pumpAndSettle();
    command('editor.action.goToTypeDefinition');
    await until(() => find.text('没有类型定义位置').evaluate().isNotEmpty);
    expect(activeText(), sourceText);
    expect(active()?.controller.selection.extentOffset, 0);

    final slowOffset = sourceText.lastIndexOf('same') + 1;
    active()!.controller.selection =
        TextSelection.collapsed(offset: slowOffset);
    await tester.pumpAndSettle();
    command('editor.action.revealDefinition');
    await until(() => events().any((line) =>
        line.startsWith('textDocument/definition {') &&
        line.contains('"line":1')));
    final pendingTarget = rust.resync().content;
    rust.apply([TextOp.insert(pendingTarget.length, '// unsaved tail\n')]);
    release.createSync();
    await until(() => find.text('目标文档已更改，请重新请求定义位置').evaluate().isNotEmpty);
    expect(events(), contains('navigation delayed reply'));
    expect(activeText(), sourceText);
    expect(active()?.controller.selection.extentOffset, slowOffset);

    command('editor.action.revealDefinition');
    await until(() => activeText()?.contains('same definition') == true);
    expect(active()?.controller.selection.extentOffset, definitionOffset);
    expect(rust.resync().content, '$pendingTarget// unsaved tail\n');
    expect(
        events().where((line) => line.startsWith('textDocument/declaration {')),
        hasLength(1));
    expect(
        events()
            .where((line) => line.startsWith('textDocument/implementation {')),
        hasLength(1));
    expect(
        events()
            .where((line) => line.startsWith('textDocument/typeDefinition {')),
        isNotEmpty);
    expect([for (final file in files) file.readAsBytesSync()], before);
  });
}
