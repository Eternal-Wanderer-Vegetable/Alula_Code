import 'dart:async';
import 'dart:io';

import 'package:alula_app/workbench/code_profile_import.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';
import 'helpers/profile_test_https.dart';

Finder _key(String value) => find.byKey(ValueKey(value));

void main() => profileUrlImportTests();

void profileUrlImportTests({bool desktop = false}) {
  testWidgets(
      'parity-cfg-16 URL retrieval leaves the editor usable and confirms only the latest preview',
      (tester) async {
    if (desktop) {
      tester.testTextInput.register();
      addTearDown(tester.testTextInput.unregister);
    } else {
      mockNativeDragDrop();
    }
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      final temp = await Directory.systemTemp.createTemp('alula-url-editor-');
      final root = await Directory(p.join(temp.path, 'workspace')).create();
      final note = File(p.join(root.path, 'note.txt'))
        ..writeAsStringSync('original workspace file');
      final defaultProfile =
          UserDataProfile.defaultProfile(p.join(temp.path, 'config'));
      final store = UserDataProfileStore(defaultProfile);
      await store.save(name: 'Existing', icon: 'code');
      final catalogBefore = File(store.catalogPath).readAsBytesSync();
      final journal = p.join(temp.path, 'session.json');
      final profiles = await WindowUserDataProfiles.load(store, journal);
      final delayed = {
        for (final route in ['/slow-edit', '/slow-cancel', '/slow-change'])
          route: (received: Completer<void>(), respond: Completer<void>()),
      };
      final server = await ProfileTestHttps.bind((request) async {
        final response = request.response;
        switch (request.uri.path) {
          case '/unavailable':
            response.statusCode = HttpStatus.serviceUnavailable;
          case '/bad':
            response.write('{incomplete');
          default:
            if (delayed[request.uri.path] case final step?) {
              step.received.complete();
              await step.respond.future;
              response.write(
                  profileUrlBody.replaceFirst('HTTPS Profile', 'Stale source'));
            } else {
              response.write(profileUrlBody);
            }
        }
        await response.close();
      });

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        for (final step in delayed.values) {
          if (!step.respond.isCompleted) step.respond.complete();
        }
        await server.close();
        for (var attempt = 0;; attempt++) {
          try {
            await temp.delete(recursive: true);
            break;
          } on FileSystemException {
            if (!Platform.isWindows || attempt == 19) rethrow;
            await tester.pump(const Duration(milliseconds: 50));
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        }
      });

      Future<void> waitFor(bool Function() ready, String reason) async {
        for (var attempt = 0; attempt < 150; attempt++) {
          await tester.pump(const Duration(milliseconds: 25));
          if (ready()) return;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        fail('Timed out waiting for $reason');
      }

      final open = _key('profile-import-url-open');
      final field = _key('profile-import-url');
      final fetch = _key('profile-import-url-fetch');
      final cancel = _key('profile-import-url-cancel');
      final ready = _key('profile-import-url-preview');
      final error = _key('profile-import-url-error');
      final previewName = _key('profile-import-name');
      final apply = _key('profile-import-apply');
      late CommandService commands;

      Future<void> openUrlPicker() async {
        unawaited(
            commands.execute('workbench.profiles.actions.manageProfiles'));
        await waitFor(
          () =>
              field.evaluate().isNotEmpty ||
              (open.evaluate().isNotEmpty &&
                  tester.widget<TextButton>(open).onPressed != null),
          'Profiles URL source',
        );
        if (field.evaluate().isEmpty) await tester.tap(open);
        await tester.pumpAndSettle();
      }

      Future<void> get(String route) async {
        await tester.enterText(field, server.url(route));
        await tester.tap(fetch);
        await tester.pump();
      }

      await HttpOverrides.runWithHttpOverrides(() async {
        await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
            autoFolder: root.path,
            layoutStore: LayoutStore(path: '$journal.layout'),
            sessionStore: SessionStore(path: journal),
            keybindingsStore: KeybindingsStore(profile: profiles.current),
            windowProfiles: profiles,
            onCommandServiceReady: (service) => commands = service,
          ),
        ));
        await tester.pumpAndSettle();
        await openUrlPicker();

        await get('/unavailable');
        await waitFor(() => error.evaluate().isNotEmpty, 'HTTP error');
        expect(tester.widget<Text>(error).data, contains('HTTP 503'));
        await get('/bad');
        await waitFor(() => error.evaluate().isNotEmpty, 'invalid JSON');
        expect(tester.widget<Text>(error).data, isNot(contains('HTTP 503')));
        expect(ready, findsNothing);
        expect(File(store.catalogPath).readAsBytesSync(), catalogBefore);

        await get('/slow-edit');
        await waitFor(() => delayed['/slow-edit']!.received.isCompleted,
            'pending HTTPS request');
        unawaited(commands.execute('workbench.action.files.newUntitledFile'));
        final editor = _key('rust-bounded-text-input');
        await waitFor(() => editor.evaluate().isNotEmpty, 'workspace editor');
        await tester.enterText(
            editor, 'editing while the server is waiting 😀');
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<EditableText>(find.descendant(
                of: editor,
                matching: find.byType(EditableText),
              ))
              .controller
              .text,
          'editing while the server is waiting 😀',
        );
        delayed['/slow-edit']!.respond.complete();
        expect(note.readAsStringSync(), 'original workspace file');
        await openUrlPicker();

        await get('/slow-cancel');
        await waitFor(() => delayed['/slow-cancel']!.received.isCompleted,
            'request to cancel');
        await tester.tap(cancel);
        await tester.pumpAndSettle();
        delayed['/slow-cancel']!.respond.complete();
        expect(ready, findsNothing);

        await get('/slow-change');
        await waitFor(() => delayed['/slow-change']!.received.isCompleted,
            'request to supersede');
        await get('/good');
        await waitFor(() => ready.evaluate().isNotEmpty, 'latest URL response');
        delayed['/slow-change']!.respond.complete();
        await tester.tap(ready);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(previewName).controller?.text,
            'HTTPS Profile');
        expect(File(store.catalogPath).readAsBytesSync(), catalogBefore);

        final tasks = _key('profile-import-tasks');
        await tester.ensureVisible(tasks);
        await tester.tap(tasks);
        await tester.pumpAndSettle();
        await tester.tap(apply);
        await waitFor(
          () =>
              previewName.evaluate().isEmpty &&
              find.text('HTTPS Profile').evaluate().isNotEmpty,
          'selective URL import',
        );
        final imported =
            (await store.load()).singleWhere((p) => p.name == 'HTTPS Profile');
        final localFile = await File(p.join(temp.path, 'local.code-profile'))
            .writeAsString(profileUrlBody, flush: true);
        final separate = UserDataProfileStore(
            UserDataProfile.defaultProfile(p.join(temp.path, 'local')));
        final local = await separate.importCodeProfile(
          await readCodeProfile(localFile.path),
          name: imported.name,
          selected: {ProfileResource.settings},
        );
        expect(File(imported.settingsPath).readAsBytesSync(),
            File(local.settingsPath).readAsBytesSync());
        expect(File(imported.tasksPath).existsSync(), isFalse);
        expect((await store.load()).where((p) => p.name == 'Stale source'),
            isEmpty);
        expect(profiles.current.id, defaultProfile.id);
      }, server);
    });
  });
}
