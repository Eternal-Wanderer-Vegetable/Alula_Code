import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notification_widgets.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_editor.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _settingsUi = 'workbench.action.openSettings2';
const _fontSize = 'editor.fontSize';
const _tabSize = 'editor.tabSize';
const _userSettings = 'profile/nested/settings.json';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets(
      'parity-cfg-07 user UI and external saves update the open consumer',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount();
    await fixture.command(_settingsUi);
    expect(fixture.configuration.user, isEmpty);
    await fixture.external(_userSettings, 'write', [
      jsonEncode({_fontSize: 15})
    ]);
    await fixture.until(() => fixture.value(_fontSize) == 15);

    final control =
        find.byKey(const ValueKey('settings-control-editor.fontSize'));
    await tester.enterText(control, '19');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(fixture.value(_fontSize), 19);
    expect(
        jsonDecode(fixture.file(_userSettings).readAsStringSync())[_fontSize],
        19);

    await fixture.external(_userSettings, 'write', [
      jsonEncode({_fontSize: 24}),
      jsonEncode({_fontSize: 26, _tabSize: 6}),
    ]);
    await fixture.until(
      () => fixture.value(_fontSize) == 26,
      check: () => expect(fixture.value(_fontSize), isIn([19, 26])),
    );
    expect(tester.widget<TextField>(control).controller!.text, '26');

    await fixture.external(_userSettings, 'write', [
      '\uFEFF{\r\n  // 😀\r\n  "editor.fontSize": 28,\r\n  "editor.tabSize": }'
    ]);
    await fixture.until(() => fixture.value(_fontSize) == 28);
    final problem = find.byKey(const ValueKey('settings-file-problem'));
    expect(
        find.descendant(
            of: problem, matching: find.textContaining('JSONC 语法错误')),
        findsOneWidget);
    expect(fixture.configuration.user, {_fontSize: 28});
    await tester.tap(find.widgetWithText(TextButton, '打开设置 JSON'));
    await tester.pumpAndSettle();
    final editor = find.byType(RustTextInputField);
    expect(editor, findsOneWidget);
    expect(
        tester
            .widget<RustTextInputField>(editor)
            .rangeDecorations
            .where((decoration) => decoration.underlineColor != null),
        hasLength(1));

    await fixture.external(_userSettings, 'write', [
      jsonEncode({_fontSize: 'large', _tabSize: 5})
    ]);
    final document =
        tester.widget<RustTextInputField>(editor).inputWindow.document;
    await fixture.until(() => document.resync().content.contains('"large"'));
    await fixture.command('workbench.actions.view.toggleProblems');
    expect(find.textContaining('类型错误，应为 number'), findsOneWidget);
    await fixture.command(_settingsUi);
    await fixture.until(() => fixture.value(_tabSize) == 5);
    expect(fixture.value(_fontSize), 'large');
    expect(problem, findsNothing);

    await fixture.external(_userSettings, 'write', [
      jsonEncode({_fontSize: 31, _tabSize: 5})
    ]);
    await fixture.until(() =>
        fixture.value(_fontSize) == 31 &&
        document.resync().content.contains('31'));
    expect(find.textContaining('类型错误，应为 number'), findsNothing);

    await fixture.external(_userSettings, 'delete');
    await fixture.until(() => fixture.configuration.user.isEmpty);
    await fixture.external(_userSettings, 'replace', [
      jsonEncode({_fontSize: 32})
    ]);
    await fixture.until(() => fixture.value(_fontSize) == 32);
    expect(problem, findsNothing);
  });

  testWidgets(
      'parity-cfg-07 dirty settings compare, read-only recovery and atomic retry',
      (tester) async {
    final fixture = _Fixture(tester);
    final file = fixture.file(_userSettings);
    const original =
        '\uFEFF{\r\n  // 基线 😀\r\n  "editor.fontSize": 15\r\n}\r\n';
    const draft = '{\n  // 本地 😀\n  "editor.fontSize": 19\n}\n';
    const external =
        '\uFEFF{\r\n  // 外部 😀\r\n  "editor.fontSize": 25\r\n}\r\n';
    final expected = utf8.encode('\uFEFF${draft.replaceAll('\n', '\r\n')}');
    file
      ..createSync(recursive: true)
      ..writeAsStringSync(original);

    var failWrite = false;
    await fixture.mount(beforeDocumentWrite: (path) async {
      if (localFilePathKey(path) == localFilePathKey(file.path) && failWrite) {
        failWrite = false;
        throw AlulaException('SaveFailed', 'fixture atomic write failure');
      }
    });
    await fixture.command('workbench.action.openSettingsJson');
    tester.testTextInput.enterText(draft);
    await tester.pumpAndSettle();
    expect(file.readAsBytesSync(), utf8.encode(original));

    await fixture.external(_userSettings, 'write', [external]);
    final compare = find.byKey(const ValueKey('external-compare'));
    await fixture.until(() => compare.evaluate().isNotEmpty);
    await tester.tap(compare);
    final preview = find.byKey(const ValueKey('saved-compare-preview'));
    await fixture.until(() => preview.evaluate().isNotEmpty);
    expect(file.readAsBytesSync(), utf8.encode(external));
    await tester.tap(find.byKey(const ValueKey('saved-compare-close')));
    await tester.pumpAndSettle();
    expect(fixture.editorText, draft);

    void expectBoth() {
      expect(file.readAsBytesSync(), utf8.encode(external));
      expect(fixture.editorText, draft);
    }

    Future<void> permissions(bool readOnly) async {
      final result = await tester.runAsync(() => Platform.isWindows
          ? Process.run('attrib', [readOnly ? '+R' : '-R', file.path])
          : Process.run('chmod', [readOnly ? 'a-w' : 'u+w', file.path]));
      expect(result?.exitCode, 0, reason: '${result?.stderr}');
    }

    final overwrite =
        find.byKey(const ValueKey('external-conflict-confirm-overwrite'));
    Future<void> confirmOverwrite() async {
      await tester.tap(overwrite);
      await tester.pumpAndSettle();
    }

    await permissions(true);
    try {
      unawaited(fixture.commands.execute(saveFileCommandId));
      await tester.pumpAndSettle();
      await confirmOverwrite();
      expect(find.byKey(const ValueKey('external-retry-save')), findsOneWidget);
      expectBoth();
    } finally {
      await permissions(false);
    }

    // The read-only retry must require a new confirmation for the disk version.
    await tester.tap(find.byKey(const ValueKey('external-retry-save')));
    await tester.pumpAndSettle();
    failWrite = true;
    await confirmOverwrite();
    expect(find.textContaining('SaveFailed'), findsWidgets);
    expectBoth();

    final toasts = tester.widget<WorkbenchNotificationToasts>(
        find.byType(WorkbenchNotificationToasts));
    final failure = toasts.center.items.firstWhere(
        (item) => item.message.contains('fixture atomic write failure'));
    final retry =
        find.byKey(ValueKey('notification-toast-action-${failure.id}-0'));
    expect(tester.widget<FilledButton>(retry).child, isA<Text>());
    await tester.tap(retry);
    await tester.pumpAndSettle();
    await confirmOverwrite();
    expect(file.readAsBytesSync(), expected);
    expect(fixture.editorText, draft);
    expect(compare, findsNothing);
    await fixture.command(_settingsUi);
    expect(fixture.value(_fontSize), 19);
  });

  testWidgets('parity-cfg-07 newer bytes invalidate overwrite confirmation',
      (tester) async {
    final fixture = _Fixture(tester);
    final file = fixture.file(_userSettings);
    const draft = '{"editor.fontSize":18}';
    const latest = '\uFEFF{\r\n  // 最新 😀\r\n  "editor.fontSize": 29\r\n}';
    fixture.write(_userSettings, {_fontSize: 12});
    var replaceBeforeWrite = false;
    await fixture.mount(beforeDocumentWrite: (path) async {
      if (localFilePathKey(path) == localFilePathKey(file.path) &&
          replaceBeforeWrite) {
        replaceBeforeWrite = false;
        file.writeAsStringSync(latest);
      }
    });
    await fixture.command('workbench.action.openSettingsJson');
    tester.testTextInput.enterText(draft);
    await tester.pump();
    file.writeAsStringSync('{"editor.fontSize":23}');
    unawaited(fixture.commands.execute(saveFileCommandId));
    await tester.pumpAndSettle();
    final overwrite =
        find.byKey(const ValueKey('external-conflict-confirm-overwrite'));
    expect(overwrite, findsOneWidget);
    replaceBeforeWrite = true;
    await tester.tap(overwrite);
    await tester.pumpAndSettle();
    expect(file.readAsBytesSync(), utf8.encode(latest));
    expect(fixture.editorText, draft);
    expect(find.byKey(const ValueKey('external-compare')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('external-reload')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '还原'));
    await tester.pumpAndSettle();
    expect(file.readAsBytesSync(), utf8.encode(latest));
    expect(fixture.editorText, latest.substring(1).replaceAll('\r\n', '\n'));
  });

  testWidgets(
      'parity-cfg-07 consecutive normal JSON saves publish the final workspace value',
      (tester) async {
    final fixture = _Fixture(tester);
    fixture.write('project/.vscode/settings.json', {_tabSize: 3});
    await fixture.mount(workspace: 'project');
    await fixture.command(_settingsUi);
    expect(fixture.value(_tabSize), 3);
    await fixture.command('workbench.action.openWorkspaceSettingsFile');

    for (final size in [5, 7]) {
      tester.testTextInput.enterText(jsonEncode({_tabSize: size}));
      await tester.pump();
      await fixture.command(saveFileCommandId, settle: false);
    }
    await fixture.command(_settingsUi);
    expect(fixture.value(_tabSize), 7);
    expect(
      jsonDecode(fixture
          .file('project/.vscode/settings.json')
          .readAsStringSync())[_tabSize],
      7,
    );
  });

  testWidgets(
      'parity-cfg-07 Explorer reloads window and folder settings with two roots',
      (tester) async {
    final fixture = _Fixture(tester);
    const manifest = 'first/project.code-workspace';
    const leftSettings = 'left/.vscode/settings.json';
    const rightSettings = 'right/.vscode/settings.json';
    const enabled = 'explorer.fileNesting.enabled';
    const expand = 'explorer.fileNesting.expand';
    const patterns = 'explorer.fileNesting.patterns';
    const sort = 'explorer.sortOrder';
    const compact = 'explorer.compactFolders';
    const reveal = 'explorer.autoReveal';
    const exclude = 'files.exclude';
    const ignored = 'explorer.excludeGitIgnore';
    final user = <String, Object?>{
      sort: 'default',
      compact: true,
      reveal: false,
      enabled: false,
      expand: true,
      exclude: {'shared.hide': true, 'workspace.hide': true},
    };
    final workspace = <String, Object?>{
      sort: 'filesFirst',
      compact: false,
      reveal: true,
      enabled: true,
      expand: false,
      patterns: {'*.ts': 'shared.js'},
      exclude: {'shared.hide': false},
    };
    final left = <String, Object?>{
      sort: 'default',
      compact: true,
      reveal: false,
      expand: true,
      patterns: {'*.ts': 'left.out'},
      exclude: {'shared.hide': true},
      ignored: true,
    };
    final right = <String, Object?>{enabled: false, expand: true};
    fixture.write(_userSettings, user);
    fixture.write(leftSettings, left);
    fixture.write(rightSettings, right);
    final contents = fixture.manifest(manifest, ['left', 'right'], 4);
    fixture.write(manifest, {...contents, 'settings': workspace});
    for (final root in ['left', 'right']) {
      for (final name in [
        'shared.ts',
        'shared.js',
        'left.out',
        'shared.hide',
        'workspace.hide',
        'ignored.txt',
        'alpha/beta/note.txt',
      ]) {
        fixture.file('$root/$name')
          ..createSync(recursive: true)
          ..writeAsStringSync('$root/$name');
      }
      Directory(fixture.file('$root/sort-dir').path).createSync();
      fixture.file('$root/.gitignore').writeAsStringSync('ignored.txt\n');
    }
    await fixture.mount(workspace: manifest);

    String path(String name) => p.normalize(fixture.file(name).path);
    Finder node(String root, String name) =>
        find.byKey(ValueKey((path(root), path('$root/$name'))));
    Finder nest(String root) =>
        find.byKey(ValueKey('explorer-file-nest:${path('$root/shared.ts')}'));
    Finder segment(String root) =>
        find.byKey(ValueKey('explorer-compact-segment:${path('$root/alpha')}'));
    bool selected(String root, String name) => find
        .descendant(of: node(root, name), matching: find.byType(Semantics))
        .evaluate()
        .any((element) =>
            (element.widget as Semantics).properties.selected == true);
    Future<void> open(String root, String name) async {
      final pending =
          fixture.commands.execute('workbench.action.files.openFile');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        path('$root/$name'),
      );
      await tester.tap(find.widgetWithText(FilledButton, '打开'));
      await tester.pumpAndSettle();
      expect(await pending, CommandExecutionStatus.executed);
    }

    Future<void> replace(String path, Object data) =>
        fixture.external(path, 'replace', [jsonEncode(data)]);
    bool filesFirst(String root) =>
        tester.getTopLeft(node(root, 'shared.ts')).dy <
        tester.getTopLeft(node(root, 'sort-dir')).dy;
    double indent(String root, String name) {
      final contents =
          tester.widget<InkWell>(node(root, name)).child! as Container;
      return (contents.padding! as EdgeInsets).left;
    }

    TextSelection editorSelection() => tester
        .state<RustTextInputFieldState>(find.byType(RustTextInputField))
        .editingValue
        .selection;

    expect(filesFirst('left'), isTrue);
    expect(filesFirst('right'), isTrue);
    expect(segment('left'), findsNothing);
    expect(node('left', 'shared.hide'), findsNothing);
    expect(node('right', 'shared.hide'), findsOneWidget);
    expect(node('left', 'workspace.hide'), findsNothing);
    expect(node('right', 'workspace.hide'), findsNothing);
    expect(node('left', 'ignored.txt'), findsNothing);
    expect(node('right', 'ignored.txt'), findsOneWidget);
    expect(nest('left'), findsOneWidget);
    expect(nest('right'), findsNothing);
    expect(node('left', 'left.out'), findsNothing);
    expect(node('left', 'shared.js'), findsOneWidget);
    expect(node('right', 'left.out'), findsOneWidget);

    await tester.tap(node('left', 'alpha'));
    await tester.pumpAndSettle();
    await open('left', 'left.out');
    expect(selected('left', 'left.out'), isTrue);
    expect(indent('left', 'left.out'), indent('left', 'shared.ts') + 14);
    const draft = '未保存的左根内容 😀';
    const selection = TextSelection(baseOffset: 2, extentOffset: draft.length);
    tester.testTextInput.updateEditingValue(
        const TextEditingValue(text: draft, selection: selection));
    await tester.pumpAndSettle();

    await replace(rightSettings, {...right, enabled: true});
    await fixture.until(() => nest('right').evaluate().isNotEmpty);
    expect(node('right', 'shared.js'), findsNothing);
    expect(selected('left', 'left.out'), isTrue);
    expect(fixture.editorText, draft);
    expect(editorSelection(), selection);

    await replace(manifest, {
      ...contents,
      'settings': {
        ...workspace,
        sort: 'default',
        compact: true,
        reveal: false,
        expand: true,
      },
    });
    await fixture.until(() => !filesFirst('right'));
    expect(filesFirst('left'), isFalse);
    expect(segment('left'), findsOneWidget);
    expect(node('right', 'shared.js'), findsNothing);
    expect(selected('left', 'left.out'), isTrue);
    expect(fixture.editorText, draft);
    expect(editorSelection(), selection);

    await open('right', 'left.out');
    expect(selected('right', 'left.out'), isFalse);
    expect(selected('left', 'left.out'), isTrue);
    expect(fixture.editorText, 'right/left.out');

    await replace(leftSettings, {
      ...left,
      patterns: <String, Object?>{},
      exclude: {'shared.hide': false},
      ignored: false
    });
    await fixture
        .until(() => node('left', 'shared.hide').evaluate().isNotEmpty);
    expect(node('left', 'ignored.txt'), findsOneWidget);
    expect(nest('left'), findsOneWidget);
    expect(indent('left', 'left.out'), indent('left', 'shared.ts'));
    expect(indent('left', 'shared.js'), indent('left', 'shared.ts') + 14);
    expect(selected('left', 'left.out'), isTrue);
    expect(selected('right', 'left.out'), isFalse);

    await fixture.external(manifest, 'delete');
    await fixture.until(() =>
        nest('right').evaluate().isNotEmpty &&
        node('right', 'shared.hide').evaluate().isEmpty);
    expect(nest('left'), findsNothing);
    expect(filesFirst('right'), isFalse);
    expect(segment('left'), findsOneWidget);
    await open('left', 'left.out');
    expect(fixture.editorText, draft);
    expect(fixture.file('left/left.out').readAsStringSync(), 'left/left.out');

    await replace(_userSettings, {
      ...user,
      sort: 'filesFirst',
      reveal: true,
      'explorer.autoRevealExclude': {'left.out': true},
    });
    await fixture.until(() => filesFirst('left') && filesFirst('right'));
    await open('right', 'left.out');
    expect(selected('right', 'left.out'), isFalse);
    expect(selected('left', 'left.out'), isTrue);
    await open('right', 'ignored.txt');
    expect(selected('right', 'ignored.txt'), isTrue);
  });

  testWidgets(
      'parity-cfg-07 external root changes stay scoped across workspace replacement',
      (tester) async {
    final fixture = _Fixture(tester);
    fixture.write('left/.vscode/settings.json', {_tabSize: 5});
    fixture.write('right/.vscode/settings.json', {_tabSize: 8});
    fixture.file('left/left-only.txt').writeAsStringSync('left');
    fixture.file('right/right-only.txt').writeAsStringSync('right');
    final first =
        fixture.manifest('first/project.code-workspace', ['left', 'right'], 4);
    final second =
        fixture.manifest('second/project.code-workspace', ['right'], 10);
    await fixture.mount(workspace: 'first/project.code-workspace');
    await fixture.command(_settingsUi);

    final left = localFileUri(fixture.file('left/left-only.txt').path);
    final right = localFileUri(fixture.file('right/right-only.txt').path);
    expect(fixture.value(_tabSize, left), 5);
    expect(fixture.value(_tabSize, right), 8);
    expect(find.text('left-only.txt'), findsOneWidget);
    expect(find.text('right-only.txt'), findsOneWidget);

    await fixture.external('left/.vscode/settings.json', 'replace', [
      jsonEncode({
        _tabSize: 9,
        'files.exclude': {'left-only.txt': true}
      })
    ]);
    await fixture.until(
      () => fixture.value(_tabSize, left) == 9,
      check: () => expect(fixture.value(_tabSize, right), 8),
    );
    expect(find.text('left-only.txt'), findsNothing);
    expect(find.text('right-only.txt'), findsOneWidget);
    await fixture.external('left/.vscode/settings.json', 'delete');
    await fixture.until(() => fixture.value(_tabSize, left) == 4);
    expect(find.text('left-only.txt'), findsOneWidget);

    await fixture.external('first/project.code-workspace', 'replace', [
      jsonEncode({
        ...first,
        'settings': {_tabSize: 6}
      }),
    ]);
    await fixture.until(() => fixture.value(_tabSize, left) == 6);
    await fixture.external('first/project.code-workspace', 'delete');
    await fixture.until(() => fixture.configuration.workspace.isEmpty);
    expect(fixture.value(_tabSize, right), 8);
    await fixture.external(
        'first/project.code-workspace', 'replace', [jsonEncode(first)]);
    await fixture.until(() => fixture.value(_tabSize, left) == 4);

    // Leave a change queued on the old root before opening another workspace.
    await fixture.external('left/.vscode/settings.json', 'replace', [
      jsonEncode({_tabSize: 77})
    ]);
    final opening = fixture.commands.execute('workbench.action.openWorkspace');
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '.code-workspace 路径'),
        fixture.file('second/project.code-workspace').path);
    await tester.tap(find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
    expect(await opening, CommandExecutionStatus.executed);
    await fixture.command(_settingsUi);
    expect(fixture.value(_tabSize, left), 10);
    expect(fixture.value(_tabSize, right), 8);

    await fixture.external('first/project.code-workspace', 'replace', [
      jsonEncode({
        ...first,
        'settings': {_tabSize: 99}
      }),
    ]);
    await fixture.external('second/project.code-workspace', 'replace', [
      jsonEncode({
        ...second,
        'settings': {_tabSize: 11}
      }),
    ]);
    await fixture.until(
      () => fixture.value(_tabSize, left) == 11,
      check: () {
        expect(fixture.value(_tabSize, left), isIn([10, 11]));
        expect(fixture.value(_tabSize, right), 8);
      },
    );
    expect(fixture.configuration.rootForResource(left), isNull);
  });
}

class _Fixture {
  _Fixture(this.tester) {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await deleteWatchedFixture(directory);
    });
    file('write.dart').writeAsStringSync(r'''
import 'dart:io';

void main(List<String> args) {
  final file = File(args[0]);
  switch (args[1]) {
    case 'write':
      file.parent.createSync(recursive: true);
      for (final value in args.skip(2)) {
        file.writeAsStringSync(value, flush: true);
      }
    case 'replace':
      File('${file.path}.replacement')
        ..writeAsStringSync(args[2], flush: true)
        ..renameSync(file.path);
    case 'delete':
      file.deleteSync();
  }
}
''');
  }

  final WidgetTester tester;
  final directory = Directory.systemTemp.createTempSync('alula-cfg07-');
  late CommandService commands;

  File file(String name) => File(p.join(directory.path, name));

  void write(String name, Object contents) {
    file(name)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(contents));
  }

  Map<String, Object> manifest(String name, List<String> roots, int size) {
    final contents = <String, Object>{
      'folders': [
        for (final root in roots) {'path': '../$root'}
      ],
      'settings': {_tabSize: size},
    };
    write(name, contents);
    return contents;
  }

  Future<void> mount({
    String? workspace,
    Future<void> Function(String)? beforeDocumentWrite,
  }) async {
    final session = SessionStore(path: file('session.json').path);
    session.save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace == null ? null : file(workspace).path,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: file('layout.json').path),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: file('profile/nested/keys.json').path),
        recentHistoryPath: file('recent.json').path,
        onCommandServiceReady: (service) => commands = service,
        beforeDocumentWrite: beforeDocumentWrite,
      ),
    ));
    await tester.pumpAndSettle();
  }

  WorkspaceConfiguration get configuration =>
      tester.widget<SettingsEditor>(find.byType(SettingsEditor)).configuration;

  Object? value(String key, [String? resource]) =>
      configuration.forResource(resource).getValue(key);

  Future<void> command(String id, {bool settle = true}) async {
    expect(await commands.execute(id), CommandExecutionStatus.executed);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> external(String path, String operation,
      [List<String> values = const []]) async {
    final flutter = Platform.environment['FLUTTER_ROOT'];
    final dart = flutter == null
        ? 'dart'
        : p.join(flutter, 'bin', 'cache', 'dart-sdk', 'bin',
            Platform.isWindows ? 'dart.exe' : 'dart');
    final result = await tester.runAsync(() => Process.run(
          dart,
          [file('write.dart').path, file(path).path, operation, ...values],
        ));
    expect(result?.exitCode, 0, reason: '${result?.stderr}');
  }

  String get editorText => tester
      .widgetList<RustTextInputField>(find.byType(RustTextInputField))
      .last
      .inputWindow
      .document
      .resync()
      .content;

  Future<void> until(bool Function() done, {void Function()? check}) async {
    for (var i = 0; i < 150; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
      check?.call();
      if (done()) return;
    }
    fail(
        'The open Settings editor did not receive the expected configuration.');
  }
}
