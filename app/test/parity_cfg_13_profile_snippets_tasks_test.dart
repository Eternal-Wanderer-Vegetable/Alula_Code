import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';
import 'helpers/save_chord.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

String _snippet(String name, String body) => jsonEncode({
      name: {'prefix': 'shared', 'body': body},
    });

String _tasks(String command) => jsonEncode({
      'version': '2.0.0',
      'tasks': [
        {'label': 'Run build', 'type': 'shell', 'command': command},
      ],
    });

File _write(String path, String contents) => File(path)
  ..createSync(recursive: true)
  ..writeAsStringSync(contents, flush: true);

void main() => profileSnippetTasksTests();

void profileSnippetTasksTests({bool desktop = false}) {
  test('parity-cfg-15 snippet and task flags persist independently', () async {
    final temp = Directory.systemTemp.createTempSync('alula-profile-files');
    addTearDown(() => temp.deleteSync(recursive: true));
    final defaults = UserDataProfile.defaultProfile(temp.path);
    final store = UserDataProfileStore(defaults);
    final profile = await store.save(name: 'Profile A', icon: 'book');
    final sharedSnippets = await store.save(
      id: profile.id,
      name: profile.name,
      icon: profile.icon,
      resourceInheritance: {ProfileResource.snippets: true},
    );
    expect(sharedSnippets.snippetsDirectory, defaults.snippetsDirectory);
    expect(sharedSnippets.tasksPath, profile.tasksPath);
    expect(sharedSnippets.settingsPath, profile.settingsPath);

    await store.save(
      id: profile.id,
      name: profile.name,
      icon: profile.icon,
      resourceInheritance: {
        ProfileResource.snippets: false,
        ProfileResource.tasks: true,
        ProfileResource.settings: true,
      },
    );
    final loaded =
        await UserDataProfileStore(defaults).resolveProfile(profile.id);
    expect(loaded.snippetsDirectory, profile.snippetsDirectory);
    expect(loaded.tasksPath, defaults.tasksPath);
    expect(loaded.settingsPath, defaults.settingsPath);
    expect(loaded.keybindingsPath, profile.keybindingsPath);
  });

  testWidgets('parity-cfg-13 profile snippet and task sources retarget live',
      (tester) async {
    if (desktop) {
      tester.testTextInput.register();
      addTearDown(tester.testTextInput.unregister);
    } else {
      mockNativeDragDrop();
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    final temp = Directory.systemTemp.createTempSync('alula-profile-discovery');
    final root = Directory(p.join(temp.path, 'project'))..createSync();
    final sample = _write(p.join(root.path, 'file.rs'), '');
    final projectSnippet = _write(
        p.join(root.path, '.vscode', 'project.code-snippets'),
        _snippet('Project', '// project'));
    final projectTasks = _write(
        p.join(root.path, '.vscode', 'tasks.json'), _tasks('project only'));
    final defaults =
        UserDataProfile.defaultProfile(p.join(temp.path, 'config'));
    final store = UserDataProfileStore(defaults);
    final a = (await tester
        .runAsync(() => store.save(name: 'Profile A', icon: 'book')))!;
    final b = (await tester
        .runAsync(() => store.save(name: 'Profile B', icon: 'code')))!;
    final aSnippet = _write(
        p.join(a.snippetsDirectory, 'rust.json'), _snippet('Alpha', '// a'));
    final bSnippet = _write(
        p.join(b.snippetsDirectory, 'rust.json'), _snippet('Beta', '// b'));
    final sharedSnippet = _write(
        p.join(defaults.snippetsDirectory, 'rust.json'),
        _snippet('Default', '// default'));
    final sharedTask = _write(defaults.tasksPath, _tasks('default original'));
    final aTask = _write(a.tasksPath, _tasks('alpha original'));
    final bTask = _write(b.tasksPath, _tasks('beta original'));

    Future<void> unmount() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pumpAndSettle();
    }

    addTearDown(() async {
      await unmount();
      for (var attempt = 0;; attempt++) {
        try {
          if (await temp.exists()) await temp.delete(recursive: true);
          break;
        } on FileSystemException {
          if (!Platform.isWindows || attempt == 19) rethrow;
          await tester.pump(const Duration(milliseconds: 50));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
    });

    late WindowUserDataProfiles window;
    late CommandService commands;
    var sequence = 0;
    Future<void> mount(UserDataProfile profile) async {
      final path = p.join(temp.path, 'session-${++sequence}.json');
      File('$path.profile').writeAsStringSync(profile.id);
      window = (await tester
          .runAsync(() => WindowUserDataProfiles.load(store, path)))!;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          layoutStore: LayoutStore(path: '$path.layout'),
          sessionStore: SessionStore(path: path),
          keybindingsStore: KeybindingsStore(profile: window.current),
          windowProfiles: window,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await tester.pumpAndSettle();
      expect(window.current.id, profile.id);
    }

    final input = _key('rust-bounded-text-input');
    final picker = _key('quick-input');
    final sourceRow = find.text(p.basename(sample.path));
    Finder snippet(String name) => _key('qi-shared ($name)');
    RustTextInputField field() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first);
    String text() => field().inputWindow.document.resync().content;

    Future<void> waitFor(bool Function() ready, {String? reason}) async {
      for (var attempt = 0; attempt < 80; attempt++) {
        await tester.pumpAndSettle();
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
      }
      fail('The expected profile resource did not become active: '
          '$reason active=${input.evaluate().isEmpty ? null : text()} '
          'tasks=${window.current.tasksPath} '
          'dialogs=${tester.widgetList<AlertDialog>(find.byType(AlertDialog)).map((d) => d.title)}');
    }

    Future<void> showSnippets(String matching) async {
      await tester.tap(sourceRow.first);
      await tester.pumpAndSettle();
      await tester.showKeyboard(input);
      unawaited(commands.execute('editor.action.insertSnippet'));
      await waitFor(() => snippet(matching).evaluate().isNotEmpty);
      expect(snippet('Project'), findsOneWidget);
    }

    Future<void> closePicker() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(picker, findsNothing);
    }

    Future<void> openTask(String expected) async {
      unawaited(commands.execute('workbench.action.tasks.openUserTasks'));
      await waitFor(() => input.evaluate().isNotEmpty && text() == expected,
          reason: 'Open User Tasks $expected');
    }

    Future<void> changeFlags(Map<ProfileResource, bool> flags) async {
      var saved = false;
      unawaited(store
          .save(
            id: a.id,
            name: a.name,
            icon: a.icon,
            resourceInheritance: flags,
          )
          .then((_) => saved = true));
      await waitFor(() =>
          saved &&
          flags.entries.every((entry) =>
              window.current.useDefaultResources.contains(entry.key) ==
              entry.value));
    }

    Future<void> save(File target, String contents) async {
      await tester.enterText(input, contents);
      await tester.pumpAndSettle();
      await tester.showKeyboard(input);
      await sendDefaultSaveChord(tester);
      await waitFor(() => target.readAsStringSync() == contents);
    }

    Future<void> configureRust(String expected) async {
      await tester.tap(sourceRow.first);
      await tester.pumpAndSettle();
      unawaited(commands.execute('workbench.action.openSnippets'));
      final rust = _key('qi-Rust');
      await waitFor(() => rust.evaluate().isNotEmpty);
      await tester.ensureVisible(rust);
      await tester.tap(rust);
      await waitFor(() => input.evaluate().isNotEmpty && text() == expected,
          reason: 'Configure Snippets Rust $expected');
    }

    await mount(a);
    await waitFor(() => sourceRow.evaluate().isNotEmpty);
    await tester.tap(sourceRow.first);
    await waitFor(() => input.evaluate().isNotEmpty && text().isEmpty);
    await openTask(_tasks('alpha original'));
    await save(aTask, _tasks('alpha edited'));
    final ownedTaskDoc = field().inputWindow.document;
    await showSnippets('Alpha');
    expect(snippet('Default'), findsNothing);
    expect(snippet('Beta'), findsNothing);
    await changeFlags({ProfileResource.snippets: true});
    // A captured picker must never insert from the previous resource.
    await tester.tap(snippet('Alpha'));
    await waitFor(() => picker.evaluate().isEmpty);
    expect(text(), isEmpty);
    expect(window.current.tasksPath, a.tasksPath);

    await showSnippets('Default');
    expect(snippet('Alpha'), findsNothing);
    await tester.tap(snippet('Default'));
    await waitFor(() => text().contains('// default'));
    await waitFor(
        () => File(p.join(a.location, 'snippet-usage.json')).existsSync());
    expect(File(p.join(defaults.location, 'snippet-usage.json')).existsSync(),
        isFalse);
    await configureRust(_snippet('Default', '// default'));
    await save(sharedSnippet, _snippet('Default live', '// default changed'));
    sharedSnippet.writeAsStringSync(_snippet('Default external', '// external'),
        flush: true);
    await waitFor(() => text() == _snippet('Default external', '// external'));
    expect(aSnippet.readAsStringSync(), _snippet('Alpha', '// a'));

    // Use the Profiles dialog to share Tasks while Snippets are already shared.
    unawaited(commands.execute('workbench.profiles.actions.manageProfiles'));
    await waitFor(() => find.text('编辑名称和图标').evaluate().isNotEmpty);
    await tester.tap(find.text('编辑名称和图标'));
    await tester.pumpAndSettle();
    final shareTasks = _key('profile-use-default-tasks');
    await tester.ensureVisible(shareTasks);
    await tester.tap(shareTasks);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await waitFor(() => window.current.tasksPath == defaults.tasksPath);
    await waitFor(
        () => find.widgetWithText(FilledButton, '保存').evaluate().isEmpty);
    await tester.tap(_key('modal-editor-close'));
    await tester.pumpAndSettle();

    await openTask(_tasks('default original'));
    await save(sharedTask, _tasks('default edited'));
    aTask.writeAsStringSync(_tasks('alpha external'), flush: true);
    sharedTask.writeAsStringSync(_tasks('default external'), flush: true);
    await waitFor(() => text() == _tasks('default external'));
    expect(ownedTaskDoc.resync().content, _tasks('alpha edited'));

    await changeFlags(
        {ProfileResource.snippets: false, ProfileResource.settings: true});
    await showSnippets('Alpha');
    expect(snippet('Default external'), findsNothing);
    await closePicker();
    expect(window.current.tasksPath, defaults.tasksPath);
    await changeFlags({ProfileResource.tasks: false});
    expect(window.current.settingsPath, defaults.settingsPath);
    await openTask(_tasks('alpha external'));
    expect(aTask.readAsStringSync(), _tasks('alpha external'));
    expect(sharedTask.readAsStringSync(), _tasks('default external'));

    await unmount();
    await mount(b);
    await showSnippets('Beta');
    expect(snippet('Alpha'), findsNothing);
    await closePicker();
    await openTask(_tasks('beta original'));
    await save(bTask, _tasks('beta edited'));
    await configureRust(_snippet('Beta', '// b'));
    await save(bSnippet, _snippet('Beta edited', '// updated in b'));
    expect(sharedSnippet.readAsStringSync(),
        _snippet('Default external', '// external'));
    expect(aTask.readAsStringSync(), _tasks('alpha external'));
    expect(
        projectSnippet.readAsStringSync(), _snippet('Project', '// project'));
    expect(projectTasks.readAsStringSync(), _tasks('project only'));
  });
}
