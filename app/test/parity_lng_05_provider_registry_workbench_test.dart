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
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:alula_app/workbench/desktop_window.dart';

import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets('hierarchy menus reflect the attached provider, mode and trust',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-provider-menu');
    final profile = p.join(scratch.path, 'profile');
    final left = Directory(p.join(scratch.path, 'left'))..createSync();
    final right = Directory(p.join(scratch.path, 'right'))..createSync();
    final source = File(p.join(left.path, 'alpha.rs'))
      ..writeAsStringSync('fn rootHere() {}\n');
    File(p.join(right.path, 'beta.rs')).writeAsStringSync('fn beta() {}\n');
    final manifest = File(p.join(scratch.path, 'example.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': 'left'},
          {'path': 'right'},
        ],
      }));
    final store = WorkspaceTrustStore(applicationDataDirectory: profile);
    final session = SessionStore(path: p.join(profile, 'session.json'));
    session.save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      scratch.deleteSync(recursive: true);
    });

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: manifest.path,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(profile, 'layout.json')),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: p.join(profile, 'keys.json')),
        recentHistoryPath: p.join(profile, 'recent.json'),
        workspaceTrustStore: store,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();

    Future<void> open(String name) async {
      await tester.tap(find.text(name).first);
      await tester.pumpAndSettle();
    }

    Future<void> until(bool Function() reached) async {
      for (var attempt = 0; attempt < 100 && !reached(); attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(reached(), isTrue);
    }

    bool commandAvailable() =>
        commands.context['editorHasCallHierarchyProvider'] == true;

    List<String?> menuLabels() {
      final editable = find.descendant(
        of: find.byType(RustTextInputField),
        matching: find.byType(EditableText),
      );
      final state = tester.state<EditableTextState>(editable);
      final menu = state.widget.contextMenuBuilder!(state.context, state)
          as AdaptiveTextSelectionToolbar;
      return menu.buttonItems!.map((item) => item.label).toList();
    }

    await open('alpha.rs');
    await commands.execute('workbench.action.pinEditor');
    await tester.pumpAndSettle();
    const callMenu = '速览调用层级';
    const typeMenu = '速览类型层级';
    expect(commandAvailable(), false);
    expect(menuLabels(), isNot(contains(callMenu)));
    final document = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField))
        .inputWindow
        .document;
    final lsp = document.core.lsp;
    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    lsp.start(document.id, left.path, [
      File.fromUri(Directory.current.parent.uri.resolve('target/debug/$binary'))
          .path,
      p.join(scratch.path, 'wire.log'),
      '0',
      'hierarchy',
      left.uri.toString(),
    ]);
    lsp.setUri(document.id, source.uri.toString());
    lsp.didOpen(document.id);
    addTearDown(() => lsp.shutdownWorkspace(left.path));
    await until(
        () => lsp.hasHierarchyProvider(document.id, HierarchyKind.call));
    expect(commandAvailable(), false);
    expect(menuLabels(), isNot(contains(callMenu)));

    final window = tester.state(find.byType(WorkbenchPage)) as WindowListener;
    Future<void> changeTrust(Future<void> Function() change) async {
      window.onWindowBlur();
      await tester.runAsync(change);
      window.onWindowFocus();
    }

    await changeTrust(
      () => store.setTrustForPaths(
        [left.path, right.path, manifest.path],
        trusted: true,
      ),
    );
    await until(commandAvailable);
    expect(menuLabels(), containsAll([callMenu, typeMenu]));

    await commands.execute('workbench.action.editor.changeLanguageMode',
        arguments: 'plaintext');
    await tester.pumpAndSettle();
    expect(commandAvailable(), false);
    expect(menuLabels(), isNot(contains(callMenu)));
    await commands.execute('workbench.action.editor.changeLanguageMode',
        arguments: 'rust');
    await tester.pumpAndSettle();
    expect(commandAvailable(), true);

    await open('beta.rs');
    expect(commandAvailable(), false);
    expect(menuLabels(), isNot(contains(callMenu)));
    await commands.execute('workbench.action.files.newUntitledFile');
    await tester.pumpAndSettle();
    await commands.execute('workbench.action.editor.changeLanguageMode',
        arguments: 'rust');
    await tester.pumpAndSettle();
    expect(commandAvailable(), false);
    expect(menuLabels(), isNot(contains(callMenu)));

    await open('alpha.rs');
    expect(commandAvailable(), true);
    await changeTrust(() => store.setTrust(right.path, trusted: false));
    await until(() => !commandAvailable());
    expect(menuLabels(), isNot(contains(callMenu)));
    expect(lsp.hasHierarchyProvider(document.id, HierarchyKind.call), true);
  });
}
