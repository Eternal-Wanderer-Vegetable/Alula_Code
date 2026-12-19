import 'dart:async';
import 'dart:io';

import 'package:alula_app/workbench/code_profile_import.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/user_data_profiles_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/profile_test_gists.dart';
import 'helpers/profile_test_https.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

void main() => profileGistImportTests();

void profileGistImportTests({bool desktop = false}) {
  testWidgets(
      'parity-cfg-16 Gist share previews, cancels and imports selected files',
      (tester) async {
    if (desktop) {
      tester.testTextInput.register();
      addTearDown(tester.testTextInput.unregister);
    }
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      final temp = await Directory.systemTemp.createTemp('alula-gist-picker-');
      final store =
          UserDataProfileStore(UserDataProfile.defaultProfile(temp.path));
      await store.save(name: 'Existing', icon: 'code');
      final original = File(store.catalogPath).readAsBytesSync();
      final received = Completer<void>();
      final respond = Completer<void>();
      final server = await ProfileTestGists.bind((request) async {
        var body = profileUrlBody;
        if (request.uri.pathSegments.last == 'abc') {
          received.complete();
          await respond.future;
          body = body.replaceFirst('HTTPS Profile', 'Cancelled source');
        }
        request.response.write(gistEnvelope({
          'first': gistFile(body),
          'second':
              gistFile(body.replaceFirst('HTTPS Profile', 'Later source')),
        }));
        await request.response.close();
      });
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        if (!respond.isCompleted) respond.complete();
        await server.close();
        await temp.delete(recursive: true);
      });

      Future<void> until(bool Function() condition, String state) async {
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 25));
          if (condition()) return;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        fail('Timed out waiting for $state');
      }

      final start = _key('profile-import-url-open');
      final address = _key('profile-import-url');
      final read = _key('profile-import-url-fetch');
      final preview = _key('profile-import-url-preview');
      final name = _key('profile-import-name');

      await HttpOverrides.runWithHttpOverrides(() async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: UserDataProfilesEditor(
              store: store,
              settingsPath: () => store.defaultProfile.settingsPath,
              keybindingsPath: () => store.defaultProfile.keybindingsPath,
              chooseExportPath: (_) async => null,
              writeExportFile: (_, __) {},
              onOpenResource: (_) {},
              onSelect: (_) {},
              activeId: store.defaultProfile.id,
              selectedId: store.defaultProfile.id,
            ),
          ),
        ));
        await until(() => tester.widget<TextButton>(start).onPressed != null,
            'profile catalog');
        await tester.tap(start);
        await tester.pumpAndSettle();

        await tester.enterText(address, 'https://gist.github.com/octocat/abc');
        await tester.tap(read);
        await until(() => received.isCompleted, 'pending Gist request');
        await tester.tap(_key('profile-import-url-cancel'));
        await tester.pumpAndSettle();
        respond.complete();
        expect(preview, findsNothing);

        await tester.enterText(address, testProfileGistShare);
        await tester.tap(read);
        await until(() => preview.evaluate().isNotEmpty, 'Gist response');
        await tester.tap(preview);
        await tester.pumpAndSettle();
        expect(
            tester.widget<TextField>(name).controller?.text, 'HTTPS Profile');
        expect(find.text('GitHub Gist'), findsOneWidget);
        expect(File(store.catalogPath).readAsBytesSync(), original);
        await tester.tap(find.widgetWithText(TextButton, '取消'));
        await tester.pumpAndSettle();
        expect(File(store.catalogPath).readAsBytesSync(), original);

        await tester.tap(preview);
        await tester.pumpAndSettle();
        await tester.tap(_key('profile-import-tasks'));
        await tester.pumpAndSettle();
        await tester.tap(_key('profile-import-apply'));
        await until(
          () =>
              name.evaluate().isEmpty &&
              find.text('HTTPS Profile').evaluate().isNotEmpty,
          'selective Gist import',
        );

        final imported = (await store.load()).singleWhere(
          (profile) => profile.name == 'HTTPS Profile',
        );
        final local = parseCodeProfile(profileUrlBody);
        expect(
          File(imported.settingsPath).readAsStringSync(),
          local.documents[ProfileResource.settings],
        );
        expect(File(imported.tasksPath).existsSync(), isFalse);
        expect(
            (await store.load())
                .where((profile) => profile.name.endsWith('source')),
            isEmpty);
      }, server);
    });
  });
}
