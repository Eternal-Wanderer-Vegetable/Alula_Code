import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/code_profile_export.dart';
import 'package:alula_app/workbench/profile_export_dialog.dart';
import 'package:alula_app/workbench/profile_gist_export.dart';
import 'package:alula_app/workbench/profile_url_request.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/profile_test_gists.dart';
import 'helpers/profile_test_https.dart';

const _token = 'fixture-gist-token';
const _filename = 'Example.code-profile';
const _login = 'alula-test-account';

Finder _key(String key) => find.byKey(ValueKey(key));

Matcher _failure(String message) => throwsA(isA<FormatException>()
    .having((error) => error.message, 'message', contains(message)));

class _ExportFixture extends HttpOverrides {
  _ExportFixture._(this._https, this.posts, this.requests);
  final ProfileTestHttps _https;
  final List<Map<String, Object?>> posts;
  final List<(String, String, String?)> requests;

  static Future<_ExportFixture> bind({
    String scopes = 'gist, user:email',
    int authorizeStatus = HttpStatus.ok,
    int createStatus = HttpStatus.created,
    bool public = false,
    Future<void> Function()? waitForAuthorization,
  }) async {
    final posts = <Map<String, Object?>>[];
    final requests = <(String, String, String?)>[];
    final server = await ProfileTestHttps.bind((request) async {
      final response = request.response;
      final path = request.uri.path;
      requests.add((
        request.method,
        path,
        request.headers.value(HttpHeaders.authorizationHeader)
      ));
      if (path == '/user') {
        await waitForAuthorization?.call();
        response.statusCode = authorizeStatus;
        response.headers.set('x-oauth-scopes', scopes);
        response.write(jsonEncode({'login': _login}));
      } else if (path == '/gists') {
        final body = jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, Object?>;
        posts.add(body);
        response.statusCode = createStatus;
        response.write(jsonEncode({
          'id': testProfileGistId,
          'html_url': testProfileGistUrl,
          'public': public,
        }));
      } else {
        final files = posts.single['files'] as Map<String, dynamic>;
        response.write(gistEnvelope({
          for (final entry in files.entries)
            entry.key: gistFile(entry.value['content'] as String),
        }));
      }
      await response.close();
    });
    return _ExportFixture._(server, posts, requests);
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _ExportClient(_https, _https.createHttpClient(context));

  Future<void> close() => _https.close();
}

class _ExportClient implements HttpClient {
  _ExportClient(this._https, this._client);
  final ProfileTestHttps _https;
  final HttpClient _client;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    if (url.origin != 'https://api.github.com') {
      throw StateError('Unexpected Gist endpoint: $url');
    }
    return _client.openUrl(method, Uri.parse(_https.url(url.path)));
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  void close({bool force = false}) => _client.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProfileGistExporter _exporter() =>
    ProfileGistExporter(readToken: () async => _token);

void main() {
  test('parity-cfg-16 export requires a session and the pinned scopes',
      () async {
    final absent = ProfileGistExporter(readToken: () async => null);
    addTearDown(absent.close);
    await expectLater(absent.authorize(), _failure('没有可用'));

    for (final (scope, status, message) in [
      ('gist', HttpStatus.ok, 'user:email'),
      ('user:email', HttpStatus.ok, 'gist'),
      ('gist, user:email', HttpStatus.unauthorized, '授权被拒绝'),
      ('gist, user:email', HttpStatus.forbidden, '拒绝验证'),
    ]) {
      final fixture =
          await _ExportFixture.bind(scopes: scope, authorizeStatus: status);
      addTearDown(fixture.close);
      await HttpOverrides.runWithHttpOverrides(() async {
        final exporter = _exporter();
        addTearDown(exporter.close);
        await expectLater(exporter.authorize(), _failure(message));
        await expectLater(
            exporter.create(_filename, profileUrlBody), _failure('请先验证'));
      }, fixture);
      expect(fixture.posts, isEmpty);
    }
  });

  test(
      'parity-cfg-16 export reports create failures and sends at most one request',
      () async {
    for (final (status, public, message) in [
      (HttpStatus.forbidden, false, 'HTTP 403'),
      (HttpStatus.internalServerError, false, '无法确认'),
      (HttpStatus.created, true, '无法确认'),
    ]) {
      final fixture = await _ExportFixture.bind(
        scopes: 'gist, user',
        createStatus: status,
        public: public,
      );
      addTearDown(fixture.close);
      await HttpOverrides.runWithHttpOverrides(() async {
        final exporter = _exporter();
        addTearDown(exporter.close);
        expect(await exporter.authorize(), _login);
        await expectLater(
            exporter.create(_filename, profileUrlBody), _failure(message));
        await expectLater(
            exporter.create(_filename, profileUrlBody), _failure('请先验证'));
      }, fixture);
      expect(fixture.posts, hasLength(1));
    }
  });

  test('parity-cfg-16 export cancellation closes a pending authorization',
      () async {
    final began = Completer<void>();
    final release = Completer<void>();
    final fixture = await _ExportFixture.bind(waitForAuthorization: () async {
      began.complete();
      await release.future;
    });
    addTearDown(() async {
      release.complete();
      await fixture.close();
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      final exporter = _exporter();
      final authorization =
          expectLater(exporter.authorize(), throwsFormatException);
      await began.future.timeout(const Duration(seconds: 5));
      exporter.close();
      await authorization;
      await expectLater(
          exporter.create(_filename, profileUrlBody), _failure('请先验证'));
    }, fixture);
    expect(fixture.posts, isEmpty);
  });

  profileGistExportTests();
}

void profileGistExportTests() {
  testWidgets(
      'parity-cfg-16 reviewed Gist export creates a secret and reads it back',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      final temp = await Directory.systemTemp.createTemp('alula-gist-export-');
      final store =
          UserDataProfileStore(UserDataProfile.defaultProfile(temp.path));
      final profile = await store.save(name: 'Example', icon: 'book');
      File(profile.settingsPath)
        ..createSync(recursive: true)
        ..writeAsStringSync(
            '{\r\n  // 测试 😀\r\n  "editor.fontSize": 21\r\n}\r\n');
      File(profile.tasksPath)
          .writeAsStringSync('{"version":"2.0.0","tasks":[]}');
      final catalog = File(store.catalogPath).readAsBytesSync();
      final fixture = await _ExportFixture.bind();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await fixture.close();
        await temp.delete(recursive: true);
      });

      Future<void> waitFor(Finder finder) async {
        for (var attempt = 0; attempt < 100; attempt++) {
          await tester.pump(const Duration(milliseconds: 25));
          if (finder.evaluate().isNotEmpty) return;
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        fail('Missing widget: $finder');
      }

      await HttpOverrides.runWithHttpOverrides(() async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => ProfileExportDialog(
                    store: store,
                    profile: profile,
                    choosePath: (_) async =>
                        fail('Gist export opens no file dialog'),
                    writeFile: (_, __) =>
                        fail('Gist export writes no local file'),
                    createGistExporter: _exporter,
                  ),
                ),
                child: const Text('Open export'),
              ),
            ),
          ),
        ));
        await tester.tap(find.text('Open export'));
        await tester.pumpAndSettle();
        await tester.tap(_key('profile-export-all'));
        await tester.pumpAndSettle();
        await tester.tap(_key('profile-export-settings'));
        await tester.pumpAndSettle();
        await tester.tap(_key('profile-export-prepare'));
        final preview = _key('profile-export-preview');
        await waitFor(preview);
        final expected = await renderCodeProfile(
            store, profile.id, {ProfileResource.settings});
        expect(tester.widget<SelectableText>(preview).data, expected);
        final openGist = _key('profile-export-gist');
        await tester.tap(openGist);
        final account = _key('profile-gist-export-account');
        await waitFor(account);
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(account).data, contains('@$_login'));
        final confirm =
            find.ancestor(of: account, matching: find.byType(AlertDialog));
        await tester.tap(find.descendant(
            of: confirm, matching: find.widgetWithText(TextButton, '取消')));
        await tester.pumpAndSettle();
        expect(fixture.posts, isEmpty);
        expect(preview, findsOneWidget);

        await tester.tap(openGist);
        await waitFor(account);
        await tester.pumpAndSettle();
        await tester.tap(_key('profile-gist-export-submit'));
        final link = _key('profile-gist-export-link');
        await waitFor(link);
        expect(fixture.posts, [
          {
            'public': false,
            'files': {
              _filename: {'content': expected},
            },
          },
        ]);
        final share = tester.widget<SelectableText>(link).data!;
        expect(share, 'https://vscode.dev/profile/github/$testProfileGistId');
        expect(
            tester.widget<SelectableText>(_key('profile-gist-export-id')).data,
            contains(testProfileGistId));
        final readBack = await ProfileUrlRequest(share).result;
        expect(readBack.resources, {ProfileResource.settings});
        expect(readBack.documents[ProfileResource.settings], contains('测试 😀'));
        expect(fixture.requests, [
          ('GET', '/user', 'Bearer $_token'),
          ('GET', '/user', 'Bearer $_token'),
          ('POST', '/gists', 'Bearer $_token'),
          ('GET', '/gists/$testProfileGistId', null),
        ]);
        expect(File(store.catalogPath).readAsBytesSync(), catalog);
      }, fixture);
    });
  });
}
