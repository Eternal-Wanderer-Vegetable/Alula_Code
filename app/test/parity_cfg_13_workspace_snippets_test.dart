import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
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

Map<String, Object> _snippet(
  String body, {
  String? scope,
  Object? include,
  Object? exclude,
}) =>
    {
      'prefix': 'shared',
      'body': body,
      if (scope != null) 'scope': scope,
      if (include != null) 'include': include,
      if (exclude != null) 'exclude': exclude,
    };

File _write(String directory, String name, Object payload) =>
    File(p.join(directory, name))
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(payload));

void main() {
  test('parity-cfg-13: absolute glob matching does not rebase to a root', () {
    for (final (pattern, path, expected) in [
      ('*.rs', '/project/src/Hello.RS', true),
      ('Hello.RS', '/project/src/hello.rs', true),
      ('src/*.rs', '/project/src/hello.rs', false),
      ('/project/src/*.rs', '/project/src/hello.rs', true),
      ('**/src/**/*.{rs,py}', '/project/src/hello.rs', true),
      ('**/{src,lib}/[!0-9]*.rs', '/project/lib/a.rs', true),
      ('**/{src,lib}/[!0-9]*.rs', '/project/src/8.rs', false),
      ('**/src/*', '/project/src/a #%.rs', true),
      ('**/other/**', '/project/src/hello.rs', false),
      ('**/src/**/*.rs', r'C:\project\src\nested\hello.rs', true),
      ('C:/project/src/*.rs', r'C:\project\src\HELLO.RS', true),
      ('[[]hello[]].rs', '/project/[hello].rs', true),
    ]) {
      final snippet = UserLanguageSnippet(
        name: 'Filter',
        prefix: 'match',
        body: '',
        include: [pattern],
      );
      expect(snippet.appliesTo('rust', path, languageFile: false), expected,
          reason: '$pattern against $path');
    }
  });

  test('parity-cfg-13: all current roots contribute, filtered at each URI',
      () async {
    final temp = Directory.systemTemp.createTempSync('alula-snippet-discovery');
    addTearDown(() => temp.deleteSync(recursive: true));
    final profile = p.join(temp.path, 'profile', 'snippets');
    final alpha = p.join(temp.path, 'alpha');
    final beta = p.join(temp.path, 'beta');
    final alphaSources = p.join(alpha, '.vscode');
    final betaSources = p.join(beta, '.vscode');
    final current = UserLanguageSnippets(profile);
    _write(profile, 'rust.json', {
      'Language': _snippet('language', scope: 'python', include: '*.rs'),
    });
    final global = _write(profile, 'global.code-snippets', {
      'Global': _snippet('global',
          scope: ' rust, python ',
          include: ['**/src/*.{rs,py}'],
          exclude: '*-private.rs'),
      'Never': _snippet('never', include: []),
    });
    _write(alphaSources, 'alpha.code-snippets', {
      'Alpha Broad': _snippet('alpha broad', scope: 'rust'),
      'Alpha Only': _snippet('alpha only',
          scope: 'rust',
          include: '**/alpha/src/*.rs',
          exclude: ['*-private.rs']),
    });
    _write(betaSources, 'beta.code-snippets', {
      'Beta Rust': _snippet('beta rust', include: '**/beta/src/*.rs'),
      'Beta Python': _snippet('beta python', scope: 'python'),
    });
    _write(betaSources, 'rust.json', {'Ignored': _snippet('ignored')});
    _write(p.join(betaSources, 'nested'), 'nested.code-snippets',
        {'Ignored': _snippet('ignored')});

    Future<UserSnippetRead> read(
      String path, {
      List<String>? roots,
      UserLanguageSnippets? catalog,
    }) =>
        (catalog ?? current).read(
          language: snippetLanguageId(path),
          resourcePath: path,
          workspaceRoots: roots ?? [alpha, beta],
        );
    List<String> names(UserSnippetRead result) =>
        result.candidates.map((candidate) => candidate.snippet.name).toList();

    final alphaFile = p.join(alpha, 'src', 'Hello #%.RS');
    final betaFile = p.join(beta, 'src', 'demo.rs');
    final first = await read(alphaFile);
    expect(first.failure, isNull);
    expect(names(first), ['Global', 'Language', 'Alpha Broad', 'Alpha Only']);
    expect(first.candidates.map((row) => row.source), [
      UserSnippetSource.userGlobal,
      UserSnippetSource.userLanguage,
      UserSnippetSource.workspace,
      UserSnippetSource.workspace,
    ]);
    expect(first.candidates.last.workspaceRoot, alpha);
    expect(first.candidates.last.snippet.body, 'alpha only');
    expect(names(await read(betaFile)),
        ['Global', 'Language', 'Alpha Broad', 'Beta Rust']);
    expect(names(await read(p.join(alpha, 'src', 'demo-private.rs'))),
        ['Language', 'Alpha Broad']);
    expect(names(await read(p.join(beta, 'src', 'demo.py'))),
        ['Global', 'Beta Python']);
    expect(names(await read(p.join(temp.path, 'outside.rs'))),
        ['Language', 'Alpha Broad']);

    await Future.wait([
      current.recordUse(first.candidates[1]),
      current.recordUse(first.candidates.last),
    ]);
    expect(names(await read(alphaFile, catalog: UserLanguageSnippets(profile))),
        ['Language', 'Global', 'Alpha Only', 'Alpha Broad']);

    global.writeAsStringSync('{damaged');
    final broken = await read(betaFile);
    expect(broken.failure?.path, global.path);
    expect(names(broken), ['Language', 'Alpha Broad', 'Beta Rust']);
    global.deleteSync();

    expect(
        names(await read(betaFile, roots: [beta])), ['Language', 'Beta Rust']);
    expect(names(await read(betaFile, roots: [])), ['Language']);
    _write(betaSources, 'beta.code-snippets', {
      'Updated': _snippet('new external body', scope: 'rust'),
    });
    final reopened = await read(betaFile, roots: [beta]);
    expect(reopened.candidates.last.snippet.body, 'new external body');
    expect(names(await read(betaFile)), ['Language', 'Alpha Broad', 'Updated']);

    final profileDirectory = Directory(p.dirname(profile));
    profileDirectory.deleteSync(recursive: true);
    await current.recordUse(first.candidates[1]);
    expect(profileDirectory.existsSync(), isFalse);
  });

  testWidgets('parity-cfg-13: picker shows sources and follows a root removal',
      (tester) async {
    mockNativeDragDrop();
    final temp = Directory.systemTemp.createTempSync('alula-snippet-picker');
    final profile = p.join(temp.path, 'profile');
    final alpha = p.join(temp.path, 'Alpha');
    final beta = p.join(temp.path, 'Beta');
    final source = File(p.join(alpha, 'entry.rs'))
      ..createSync(recursive: true)
      ..writeAsStringSync('');
    final betaFile = File(p.join(beta, 'entry.py'))
      ..createSync(recursive: true)
      ..writeAsStringSync('');
    final snippets = p.join(profile, 'snippets');
    _write(snippets, 'rust.json', {'Language': _snippet('language')});
    _write(snippets, 'global.code-snippets', {
      'Global': _snippet('global', scope: 'rust, python'),
    });
    _write(p.join(alpha, '.vscode'), 'alpha.code-snippets', {
      'First project': _snippet('alpha', scope: 'rust'),
    });
    _write(p.join(beta, '.vscode'), 'beta.code-snippets', {
      'Second project': _snippet(r'beta ${1:first} ${2:next}$0'),
    });
    late CommandService commands;
    final session = SessionStore(path: p.join(temp.path, 'session.json'));
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> unmount() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }

    addTearDown(() async {
      await unmount();
      temp.deleteSync(recursive: true);
    });

    Future<void> mount([String? folder]) async {
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: folder,
          layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
          sessionStore: session,
          keybindingsStore:
              KeybindingsStore(path: p.join(profile, 'keys.json')),
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await tester.pumpAndSettle();
    }

    final picker = find.byKey(const ValueKey('quick-input'));
    final query = find.descendant(of: picker, matching: find.byType(TextField));
    final field = find.byKey(const ValueKey('rust-bounded-text-input'));
    Finder row(String label) => find.byKey(ValueKey('qi-shared ($label)'));
    String text() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document
        .resync()
        .content;

    Future<void> open(Finder row) async {
      await tester.tap(row.first);
      await tester.pumpAndSettle();
      await tester.showKeyboard(field);
      await tester.pumpAndSettle();
    }

    Future<void> pick() async {
      unawaited(commands.execute('editor.action.insertSnippet'));
      for (var i = 0; i < 50 && picker.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
      }
      expect(picker, findsOneWidget);
    }

    Future<void> cancel() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }

    await mount(alpha);
    final add = commands.execute('workbench.action.addRootFolder');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        beta);
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await tester.pumpAndSettle();
    await add;

    await open(find.byKey(ValueKey((alpha, source.path))));
    await pick();
    expect(find.text('全局 · global.code-snippets'), findsOneWidget);
    expect(find.text('语言 · rust.json'), findsOneWidget);
    expect(find.text('Alpha/.vscode/alpha.code-snippets'), findsOneWidget);
    expect(find.text('Beta/.vscode/beta.code-snippets'), findsOneWidget);
    expect(tester.getTopLeft(row('Global')).dy,
        lessThan(tester.getTopLeft(row('Language')).dy));
    expect(tester.getTopLeft(row('Language')).dy,
        lessThan(tester.getTopLeft(row('First project')).dy));
    await tester.enterText(query, 'Second project');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(text(), 'beta first next');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final selection = tester.widget<TextField>(field).controller!.selection;
    expect(selection.textInside(text()), 'next');
    await cancel();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(text(), '');

    await open(find.byKey(ValueKey((beta, betaFile.path))));
    await pick();
    expect(row('Language'), findsNothing);
    expect(row('First project'), findsNothing);
    expect(row('Second project'), findsOneWidget);
    await cancel();

    final remove = commands.execute('workbench.action.removeRootFolder');
    await tester.pumpAndSettle();
    await tester.enterText(query, 'Beta');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await remove;

    await open(find.text('entry.rs'));
    await pick();
    expect(row('Second project'), findsNothing);
    expect(row('First project'), findsOneWidget);
    await cancel();
    await unmount();
    await mount();
    await open(find.text('entry.rs'));
    await pick();
    expect(row('First project'), findsOneWidget);
    expect(row('Second project'), findsNothing);
    await cancel();
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
