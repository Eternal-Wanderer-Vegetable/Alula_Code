import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _insert = 'editor.action.insertSnippet';
const _fill = 'workbench.action.populateFileFromSnippet';
final _picker = find.byKey(const ValueKey('quick-input'));
final _editor = find.byKey(const ValueKey('rust-bounded-text-input'));

class _Workbench {
  _Workbench(this.tester) {
    mockNativeDragDrop();
    final view = tester.view;
    view.physicalSize = const Size(1440, 850);
    view.devicePixelRatio = 1;
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(directory));
    });
  }

  final WidgetTester tester;
  final directory = Directory.systemTemp.createTempSync('alula-lng-03-snip');
  late final workspace = Directory(p.join(directory.path, 'workspace'))
    ..createSync();
  late final defaults = UserDataProfile.defaultProfile(
    p.join(directory.path, 'profile'),
  );
  late final profiles = UserDataProfileStore(defaults);
  late CommandService commands;

  File write(String path, String content) {
    final file = File(path)..createSync(recursive: true);
    return file..writeAsStringSync(content);
  }

  Future<void> mount({UserDataProfile? profile}) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final session = p.join(directory.path, 'session.json');
    final window = (await tester.runAsync(
      () async {
        final previous = await WindowUserDataProfiles.load(profiles, session);
        if (profile == null) return previous;
        await previous.activate(profile.id, () async {});
        return WindowUserDataProfiles.load(profiles, session);
      },
    ))!;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        layoutStore: LayoutStore(path: '$session.layout'),
        sessionStore: SessionStore(path: session),
        keybindingsStore: KeybindingsStore(profile: window.current),
        windowProfiles: window,
        recentHistoryPath: '$session.recent',
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
  }

  TextEditingController get controller =>
      tester.widget<TextField>(_editor.first).controller!;

  String get text => tester
      .widget<RustTextInputField>(find.byType(RustTextInputField).first)
      .inputWindow
      .document
      .resync()
      .content;

  String? get language =>
      tester.widget<AlulaStatusBar>(find.byType(AlulaStatusBar)).languageLabel;

  Future<void> open(String filename, int caret) async {
    await tester.tap(find.text(filename).first);
    await tester.pumpAndSettle();
    await tester.showKeyboard(_editor.first);
    controller.selection = TextSelection.collapsed(offset: caret);
    await tester.pumpAndSettle();
  }

  Future<void> key(LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Future<void> pick(String command, [String? prefix]) async {
    unawaited(commands.execute(command));
    for (var i = 0; i < 80 && _picker.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }
    expect(_picker, findsOneWidget);
    if (prefix != null) {
      await tester.enterText(
        find.descendant(of: _picker, matching: find.byType(TextField)),
        prefix,
      );
      await tester.pumpAndSettle();
    }
  }

  Future<void> undo() async {
    expect(
        await commands.execute('editor.undo'), CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
  }
}

String _snippet(String body, {String? scope, String name = 'Same'}) =>
    jsonEncode({
      name: {
        'prefix': 'shared',
        'body': body,
        if (scope != null) 'scope': scope
      },
    });

void main() {
  test('native caret languages match pinned spans, empty lines and boundaries',
      () async {
    final cases = jsonDecode(
      File('../tools/vscode-parity/fixtures/lng-03/snippet-languages.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    final core = AlulaCore.load();
    for (final (index, row) in (cases['rows'] as List).indexed) {
      final doc = core.openDoc(31000 + index, row['source'] as String);
      try {
        for (final position in row['positions'] as List) {
          expect(
            await readSyntaxLanguageAt(
              docId: doc.id,
              version: doc.version,
              language: row['language'] as String,
              caret: position['offset'] as int,
            ),
            position['expected'],
            reason: '${row['language']} @ ${position['offset']}',
          );
        }
        expect(
          await readSyntaxLanguageAt(
            docId: doc.id,
            version: doc.version + 1,
            language: row['language'] as String,
            caret: 0,
          ),
          isNull,
        );
      } finally {
        doc.close();
      }
    }
  });

  testWidgets('picker selects embedded language for all sources and prefixes',
      (tester) async {
    final app = _Workbench(tester);
    const html = '<script>\n\nconst existing = 1;\n</script>\n'
        '<style>\n p { color: red; }\n</style>';
    const markdown = '# title\n```js\nconst fenced = 1;\n```';
    const tsx = 'const node = <div>{content}</div>;';
    app.write(p.join(app.workspace.path, 'site.html'), html);
    app.write(p.join(app.workspace.path, 'notes.md'), markdown);
    app.write(p.join(app.workspace.path, 'view.tsx'), tsx);
    app.write(
      p.join(app.defaults.snippetsDirectory, 'javascript.json'),
      _snippet(r'$LINE_COMMENT user ${1:choice}$0'),
    );
    app.write(
      p.join(app.defaults.snippetsDirectory, 'css.json'),
      _snippet('css body', name: 'Style'),
    );
    app.write(
      p.join(app.defaults.snippetsDirectory, 'typescriptreact.json'),
      _snippet('tsx body', name: 'JSX'),
    );
    app.write(
      p.join(app.workspace.path, '.vscode', 'project.code-snippets'),
      _snippet(r'/* project */ ${1:project}$0', scope: 'javascript'),
    );
    await app.mount();

    await app.open('site.html', html.indexOf('\n') + 1);
    final initial = app.controller.selection;
    await app.pick(_insert, 'shared');
    expect(find.text('shared (Same)'), findsNWidgets(2));
    expect(find.text('语言 · javascript.json'), findsOneWidget);
    final workspace = find.textContaining('/.vscode/project.code-snippets');
    expect(workspace, findsOneWidget);
    await tester.tap(workspace);
    await tester.pumpAndSettle();
    expect(app.text, contains('/* project */ project'));
    expect(app.controller.selection.textInside(app.controller.text), 'project');
    await app.undo();
    expect(app.text, html);
    expect(app.controller.selection, initial);

    await app.pick(_insert, 'shared');
    await tester.tap(find.text('语言 · javascript.json'));
    await tester.pumpAndSettle();
    expect(app.text, contains('// user choice'));
    await app.undo();
    await app.pick(_insert, 'Method Definition');
    expect(find.text('method (Method Definition)'), findsOneWidget);
    await app.key(LogicalKeyboardKey.escape);
    expect(app.text, html);

    await app.open('site.html', html.indexOf('color'));
    await app.pick(_insert, 'shared');
    expect(find.text('shared (Style)'), findsOneWidget);
    expect(find.text('shared (Same)'), findsNothing);
    await app.key(LogicalKeyboardKey.escape);

    await app.open('notes.md', markdown.indexOf('fenced'));
    await app.pick(_insert, 'shared');
    expect(find.text('shared (Same)'), findsNWidgets(2));
    await app.key(LogicalKeyboardKey.escape);

    await app.open('view.tsx', tsx.indexOf('content'));
    await app.pick(_insert, 'shared');
    expect(find.text('shared (JSX)'), findsOneWidget);
    expect(find.text('shared (Same)'), findsNothing);
    await app.key(LogicalKeyboardKey.escape);
    await app.pick(_insert, 'Private Method Definition');
    expect(find.textContaining('Private Method Definition'), findsWidgets);
    await app.key(LogicalKeyboardKey.escape);
  });

  testWidgets(
      'untitled template changes the shared mode and undo restores text',
      (tester) async {
    final app = _Workbench(tester);
    await app.mount();
    expect(await app.commands.execute('workbench.action.files.newUntitledFile'),
        CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    await tester.showKeyboard(_editor.first);
    const source = '<script>\nconst preserved = 1;\n</script>';
    await tester.enterText(_editor.first, source);
    await tester.pumpAndSettle();
    final originalSelection = app.controller.selection;
    expect(app.language, 'Plain Text');

    await app.pick(_fill, 'html doc');
    await app.key(LogicalKeyboardKey.escape);
    expect(app.language, 'Plain Text');
    expect(app.text, source);
    expect(app.controller.selection, originalSelection);

    await app.pick(_fill, 'html doc');
    await tester.tap(find.byKey(const ValueKey('qi-html doc')));
    await tester.pumpAndSettle();
    expect(app.language, 'HTML');
    expect(app.text, startsWith('<!DOCTYPE html>'));
    expect(app.controller.selection.textInside(app.controller.text), 'title');
    await app.undo();
    expect(app.text, source);
    expect(app.language, 'HTML');
    app.controller.selection =
        TextSelection.collapsed(offset: source.indexOf('preserved'));
    await tester.pumpAndSettle();
    await app.pick(_insert, 'Method Definition');
    expect(find.text('method (Method Definition)'), findsOneWidget);
    await app.key(LogicalKeyboardKey.escape);
  });

  testWidgets(
      'switching profile changes user snippets inside the same language',
      (tester) async {
    final app = _Workbench(tester);
    const source = '<script>\nlet value = 1;\n</script>';
    app.write(p.join(app.workspace.path, 'nested.html'), source);
    final custom = (await tester.runAsync(
      () => app.profiles.save(name: 'Nested JS', icon: 'code'),
    ))!;
    app.write(p.join(app.defaults.snippetsDirectory, 'javascript.json'),
        _snippet('first profile', name: 'First Profile'));
    app.write(p.join(custom.snippetsDirectory, 'javascript.json'),
        _snippet('other profile', name: 'Other Profile'));

    await app.mount();
    await app.open('nested.html', source.indexOf('value'));
    await app.pick(_insert, 'shared');
    expect(find.text('shared (First Profile)'), findsOneWidget);
    expect(find.text('shared (Other Profile)'), findsNothing);
    await app.key(LogicalKeyboardKey.escape);

    await app.mount(profile: custom);
    await app.open('nested.html', source.indexOf('value'));
    await app.pick(_insert, 'shared');
    expect(find.text('shared (Other Profile)'), findsOneWidget);
    expect(find.text('shared (First Profile)'), findsNothing);
    await app.key(LogicalKeyboardKey.escape);
  });
}
