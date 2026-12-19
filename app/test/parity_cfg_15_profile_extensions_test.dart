import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/profile_extension_state.dart';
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

const _builtIn = 'vscode.javascript';
const _local = 'demo.notes';
const _missing = {
  'identifier': {'id': 'demo.absent', 'uuid': 'test-uuid'},
  'version': '2.1.0',
  'displayName': 'Missing package',
  'preRelease': true,
  'disabled': true,
};

Finder _key(String value) => find.byKey(ValueKey(value));

File _write(String path, String contents) => File(path)
  ..createSync(recursive: true)
  ..writeAsStringSync(contents, flush: true);

void main() => profileExtensionsTests();

void profileExtensionsTests({bool desktop = false}) {
  test('parity-cfg-15 extension requirements persist and detach independently',
      () async {
    final temp = Directory.systemTemp.createTempSync('alula-extension-state');
    addTearDown(() => temp.deleteSync(recursive: true));
    final defaults = UserDataProfile.defaultProfile(temp.path);
    final store = UserDataProfileStore(defaults);
    final a = await store.save(name: 'A', icon: 'book');
    final b = await store.save(name: 'B', icon: 'code');
    const builtIn = ProfileExtensionSelection(id: _builtIn);
    const local = ProfileExtensionSelection(id: _local, version: '1.0.0');
    await store.setExtensionEnabled(a.id, builtIn, false);
    await store.setExtensionEnabled(a.id, local, true);
    expect((await store.loadExtensions(b.id)).isEnabled(_local), isFalse);
    await store.setExtensionShared(a.id, local, true);
    await store.setExtensionEnabled(a.id, local, false);
    final restarted = UserDataProfileStore(defaults);
    final bState = await restarted.loadExtensions(b.id);
    expect(bState.isEnabled(_local), isTrue);
    expect(bState.selection(_local)?.version, '1.0.0');
    expect(bState.selection(_local)?.applicationScoped, isTrue);
    final aState = await restarted.loadExtensions(a.id);
    expect(aState.isEnabled(_local), isFalse);
    expect(aState.isEnabled(_builtIn, builtIn: true), isFalse);
    expect(bState.isEnabled(_builtIn, builtIn: true), isTrue);

    await restarted.setExtensionEnabled(b.id, local, false);
    final disabledB = await store.loadExtensions(b.id);
    expect(disabledB.selection(_local)?.applicationScoped, isTrue);
    expect(disabledB.isEnabled(_local), isFalse);
    await restarted.setExtensionEnabled(b.id, local, true);
    expect((await store.loadExtensions(b.id)).isEnabled(_local), isTrue);
    await restarted.setExtensionEnabled(b.id, local, false);

    await restarted.setExtensionShared(a.id, local, false);
    expect((await store.loadExtensions(b.id)).selection(_local), isNull);
    expect((await store.loadExtensions(b.id)).ids, isNot(contains(_local)));
    expect((await store.loadExtensions(a.id)).isEnabled(_local), isFalse);
    expect((await store.loadExtensions(defaults.id)).isEnabled(_local), isTrue);
    await store.importExtensions(a.id, jsonEncode([_missing]));
    final before = (await store.loadExtensions(a.id)).toPortableJson();
    expect(jsonDecode(before), contains(equals(_missing)));
    expect(() => store.importExtensions(a.id, '[{}]'), throwsFormatException);
    expect((await store.loadExtensions(a.id)).toPortableJson(), before);
    expect(await Directory(store.localExtensionsDirectory).exists(), isFalse);
  });

  testWidgets(
      'parity-cfg-15 Profiles extension choices reach the snippet picker',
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

    final temp = Directory.systemTemp.createTempSync('alula-extensions');
    final root = Directory(p.join(temp.path, 'project'))..createSync();
    final doc = _write(p.join(root.path, 'sample.js'), '');
    final defaults =
        UserDataProfile.defaultProfile(p.join(temp.path, 'config'));
    final store = UserDataProfileStore(defaults);
    final a = (await tester
        .runAsync(() => store.save(name: 'Profile A', icon: 'book')))!;
    final b = (await tester
        .runAsync(() => store.save(name: 'Profile B', icon: 'code')))!;
    final package = p.join(store.localExtensionsDirectory, 'notes-1.0.0');
    final manifest = _write(
        p.join(package, 'package.json'),
        jsonEncode({
          'publisher': 'demo',
          'name': 'notes',
          'version': '1.0.0',
          'displayName': 'Local Notes',
          'contributes': {
            'snippets': [
              {'language': 'javascript', 'path': 'snippets/notes.json'},
            ],
          },
        }));
    final contributed = _write(
        p.join(package, 'snippets', 'notes.json'),
        jsonEncode({
          'Profile Note': {'prefix': 'labnote', 'body': '// local package'}
        }));
    final manifestBefore = manifest.readAsBytesSync();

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
    var ordinal = 0;
    var restarts = 0;
    final workspace = workspaceProfileKey(root.path, workspaceFile: false);
    Future<void> mount(UserDataProfile profile, {bool reuse = false}) async {
      if (!reuse) ordinal++;
      final journal = p.join(temp.path, 'session-$ordinal.json');
      window = (await tester.runAsync(() async {
        if (!reuse) await store.setWorkspaceProfile(workspace, profile.id);
        return WindowUserDataProfiles.load(
          UserDataProfileStore(defaults),
          journal,
          workspace: workspace,
        );
      }))!;
      expect(window.current.id, profile.id);
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          layoutStore: LayoutStore(path: '$journal.layout'),
          sessionStore: SessionStore(path: journal),
          keybindingsStore: KeybindingsStore(profile: window.current),
          windowProfiles: window,
          onCommandServiceReady: (service) => commands = service,
          restartWorkbenchWindow: () async {
            restarts++;
          },
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> waitFor(bool Function() ready, String condition) async {
      for (var attempt = 0; attempt < 150; attempt++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
      final messages = tester
          .widgetList<Text>(
            find.descendant(
                of: find.byType(AlertDialog), matching: find.byType(Text)),
          )
          .map((text) => text.data)
          .whereType<String>()
          .take(12)
          .join(' | ');
      fail('Timed out waiting for $condition. $messages');
    }

    final modal = _key('modal-editor-dialog');
    final manageExtensions = _key('profile-manage-extensions');
    final filter = _key('profile-extension-filter');
    final picker = _key('quick-input');
    final editor = _key('rust-bounded-text-input');
    final localChoice = _key('profile-extension-enabled-$_local');
    final builtInChoice = _key('profile-extension-enabled-$_builtIn');
    final importButton = _key('profile-extension-import');

    bool canImport() =>
        importButton.evaluate().isNotEmpty &&
        tester.widget<TextButton>(importButton).onPressed != null;

    Future<void> openProfiles() async {
      unawaited(commands.execute('workbench.profiles.actions.manageProfiles'));
      await waitFor(
          () =>
              manageExtensions.evaluate().isNotEmpty &&
              tester.widget<ListTile>(manageExtensions).enabled,
          'Profiles editor');
      await tester.pumpAndSettle();
    }

    Future<void> search(String id) async {
      await tester.enterText(filter, id);
      await waitFor(
          () => _key('profile-extension-$id').evaluate().isNotEmpty, id);
    }

    Future<void> openExtensions(String id) async {
      await openProfiles();
      await tester.ensureVisible(manageExtensions);
      await tester.tap(manageExtensions);
      await waitFor(canImport, 'installed extension inventory');
      await tester.pumpAndSettle();
      await search(id);
    }

    Future<void> change(Finder choice, bool value) async {
      await tester.tap(choice);
      await waitFor(() {
        final toggle = tester.widget<Switch>(choice);
        return toggle.onChanged != null && toggle.value == value;
      }, 'extension choice $value');
    }

    Future<void> share(bool value) async {
      await tester.tap(_key('profile-extension-actions-$_local'));
      await tester.pumpAndSettle();
      final action = _key('profile-extension-share-$_local');
      expect(tester.widget<CheckedPopupMenuItem<bool>>(action).checked, !value);
      await tester.tap(action);
      await waitFor(() {
        final row = find.descendant(
          of: _key('profile-extension-$_local'),
          matching: find.textContaining('所有档案'),
        );
        return tester.widget<Switch>(localChoice).onChanged != null &&
            row.evaluate().isNotEmpty == value;
      }, 'shared state $value');
    }

    Future<void> closeExtensions() async {
      final dialog =
          find.ancestor(of: filter, matching: find.byType(AlertDialog));
      await tester.tap(find.descendant(of: dialog, matching: find.text('关闭')));
      await tester.pumpAndSettle();
      if (modal.evaluate().isNotEmpty) {
        await tester.tap(_key('modal-editor-close'));
        await tester.pumpAndSettle();
      }
    }

    Future<void> snippets() async {
      await tester.tap(find.text(p.basename(doc.path)).first);
      await tester.pumpAndSettle();
      await tester.showKeyboard(editor);
      unawaited(commands.execute('editor.action.insertSnippet'));
      await waitFor(() => picker.evaluate().isNotEmpty, 'snippet picker');
      await tester.pumpAndSettle();
    }

    Future<void> filterSnippets(String value) async {
      await tester.enterText(
          find.descendant(of: picker, matching: find.byType(TextField)), value);
      await tester.pumpAndSettle();
    }

    Future<void> dismissPicker() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }

    const builtInLabel = 'method (Method Definition)';
    const localLabel = 'labnote (Profile Note)';

    await mount(a);
    await snippets();
    await filterSnippets('Method Definition');
    expect(find.text(builtInLabel), findsOneWidget);
    await dismissPicker();
    await openExtensions(_builtIn);
    expect(tester.widget<Switch>(builtInChoice).value, isTrue);
    await change(builtInChoice, false);
    await search(_local);
    expect(tester.widget<Switch>(localChoice).value, isFalse);
    await change(localChoice, true);
    await tester.tap(importButton);
    await tester.pumpAndSettle();
    await tester.enterText(
        _key('profile-extension-import-json'), jsonEncode([_missing]));
    await tester.tap(find.text('合并清单'));
    await waitFor(canImport, 'imported list');
    await search('demo.absent');
    expect(find.textContaining('本机缺失'), findsOneWidget);
    expect(find.textContaining('要求 2.1.0'), findsOneWidget);
    expect(find.textContaining('请求禁用'), findsOneWidget);
    expect(_key('profile-extension-enabled-demo.absent'), findsNothing);
    await closeExtensions();

    await snippets();
    await filterSnippets('Method Definition');
    expect(find.text(builtInLabel), findsNothing);
    await filterSnippets('labnote');
    expect(find.text(localLabel), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    String content() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document
        .resync()
        .content;
    await waitFor(
        () =>
            picker.evaluate().isEmpty && content().contains('// local package'),
        'inserted package body');

    await openExtensions(_local);
    await share(true);
    await closeExtensions();
    await openProfiles();
    await tester.tap(find.text('Profile B').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('在此窗口使用'));
    await tester.tap(find.text('在此窗口使用'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '重新加载'));
    await waitFor(() => restarts == 1, 'switch to B');
    await unmount();

    await mount(b, reuse: true);
    await openExtensions(_local);
    expect(tester.widget<Switch>(localChoice).value, isTrue);
    expect(find.textContaining('所有档案'), findsOneWidget);
    await search(_builtIn);
    expect(tester.widget<Switch>(builtInChoice).value, isTrue);
    await closeExtensions();
    await snippets();
    await filterSnippets('Method Definition');
    expect(find.text(builtInLabel), findsOneWidget);
    await filterSnippets('labnote');
    expect(find.text(localLabel), findsOneWidget);
    await dismissPicker();
    await unmount();

    await mount(a);
    await openExtensions(_local);
    await share(false);
    await closeExtensions();
    await unmount();

    await mount(b);
    await openExtensions(_local);
    expect(tester.widget<Switch>(localChoice).value, isFalse);
    await closeExtensions();
    await snippets();
    await filterSnippets('labnote');
    expect(find.text(localLabel), findsNothing);
    await dismissPicker();
    expect(manifest.readAsBytesSync(), manifestBefore);
    expect(contributed.existsSync(), isTrue);
    expect(doc.readAsStringSync(), '');
  });
}
