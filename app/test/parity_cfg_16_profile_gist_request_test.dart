import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/code_profile_import.dart';
import 'package:alula_app/workbench/profile_gist_import.dart';
import 'package:alula_app/workbench/profile_url_request.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/profile_test_gists.dart';
import 'helpers/profile_test_https.dart';

Matcher _failure(String message) => throwsA(isA<FormatException>()
    .having((error) => error.message, 'message', contains(message)));

void main() {
  test(
      'parity-cfg-16 GitHub Gist links and share identifiers read the first file',
      () async {
    final observed = <(String, String, String?, String?)>[];
    final server = await ProfileTestGists.bind((request) async {
      observed.add((
        request.method,
        request.uri.path,
        request.headers.value(HttpHeaders.authorizationHeader),
        request.headers.value(HttpHeaders.acceptHeader),
      ));
      request.response.write(gistEnvelope({
        'z-first': gistFile(profileUrlBody),
        'a-second': gistFile(
            profileUrlBody.replaceFirst('HTTPS Profile', 'Later file')),
      }));
      await request.response.close();
    });
    addTearDown(server.close);
    final inputs = [
      testProfileGistUrl,
      'https://gist.github.com/$testProfileGistId',
      testProfileGistShare,
      'https://vscode.dev/profile/github/$testProfileGistId',
      'code-oss://profile/github/$testProfileGistId',
      'vscode://profile-github/$testProfileGistUrl',
      testProfileGistId,
    ];
    final local = parseCodeProfile(profileUrlBody);
    await HttpOverrides.runWithHttpOverrides(() async {
      for (final address in inputs) {
        final payload = await ProfileUrlRequest(address).result;
        expect(payload.name, local.name, reason: address);
        expect(payload.documents, local.documents);
      }
    }, server);
    expect(
      observed,
      List.filled(inputs.length, (
        'GET',
        '/gists/$testProfileGistId',
        null,
        'application/vnd.github+json'
      )),
    );
  });

  test('parity-cfg-16 Gist numeric file names follow the fixed handler order',
      () {
    final first = parseGitHubGistProfile(utf8.encode(gistEnvelope({
      'z-first':
          gistFile(profileUrlBody.replaceFirst('HTTPS Profile', 'Text name')),
      '10': gistFile(profileUrlBody.replaceFirst('HTTPS Profile', 'Ten')),
      '2': gistFile(profileUrlBody),
    })));
    expect(first.name, 'HTTPS Profile');
  });

  test('parity-cfg-16 GitHub Gist errors never fall through to another file',
      () async {
    final server = await ProfileTestGists.bind((request) async {
      final response = request.response;
      switch (request.uri.pathSegments.last) {
        case '01':
          response.statusCode = HttpStatus.notFound;
        case '02':
          response.write(gistEnvelope({}));
        case '03':
          response.write(gistEnvelope({
            'binary': gistFile(profileUrlBody, encoding: 'base64'),
            'profile': gistFile(profileUrlBody),
          }));
        case '04':
          response.write(gistEnvelope({
            'partial': gistFile(profileUrlBody, truncated: true),
            'profile': gistFile(profileUrlBody),
          }));
        case '05':
          response
            ..statusCode = HttpStatus.forbidden
            ..headers.set('x-ratelimit-remaining', '0');
        case '06':
          response.statusCode = HttpStatus.tooManyRequests;
        case '07':
          response
            ..statusCode = HttpStatus.temporaryRedirect
            ..headers.set(HttpHeaders.locationHeader, 'https://example.test/');
        case '08':
          response.write(gistEnvelope({
            'first': gistFile('{}'),
            'profile': gistFile(profileUrlBody),
          }));
      }
      await response.close();
    });
    addTearDown(server.close);
    await HttpOverrides.runWithHttpOverrides(() async {
      for (final (id, message) in [
        ('01', '无法找到'),
        ('02', '没有文件'),
        ('03', '二进制'),
        ('04', '已截断'),
        ('05', '速率限制'),
        ('06', '速率限制'),
        ('07', '其他站点'),
        ('08', '缺少有效的名称'),
      ]) {
        await expectLater(ProfileUrlRequest(id).result, _failure(message));
      }
    }, server);
    for (final input in [
      'https://gist.github.com/octocat/not-an-id',
      'https://user@gist.github.com/octocat/$testProfileGistId',
      'code-oss://profile/github/../bad',
    ]) {
      expect(() => ProfileUrlRequest(input), throwsFormatException);
    }
  });

  test('parity-cfg-16 cancelling a Gist request drops its late response',
      () async {
    final received = Completer<void>();
    final respond = Completer<void>();
    final server = await ProfileTestGists.bind((request) async {
      received.complete();
      await respond.future;
      request.response
          .write(gistEnvelope({'profile': gistFile(profileUrlBody)}));
      await request.response.close();
    });
    addTearDown(() async {
      if (!respond.isCompleted) respond.complete();
      await server.close();
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      final request = ProfileUrlRequest(testProfileGistShare);
      final result = expectLater(request.result, throwsFormatException);
      await received.future.timeout(const Duration(seconds: 5));
      request.cancel();
      respond.complete();
      await result;
    }, server);
  });

  if (Platform.environment['ALULA_CFG16_LIVE_GIST'] case final url?) {
    test('parity-cfg-16 published Gist and share link read anonymously',
        () async {
      final id = Uri.parse(url).pathSegments.last;
      final link = await ProfileUrlRequest(url).result;
      final share =
          await ProfileUrlRequest('https://vscode.dev/profile/github/$id')
              .result;
      expect(link.name, share.name);
      expect(link.resources, contains(ProfileResource.settings));
      expect(link.resources, share.resources);
      expect(link.documents, share.documents);
      final temp = await Directory.systemTemp.createTemp('alula-live-gist-');
      addTearDown(() => temp.delete(recursive: true));
      final store =
          UserDataProfileStore(UserDataProfile.defaultProfile(temp.path));
      final imported = await store.importCodeProfile(
        share,
        name: share.name,
        selected: {ProfileResource.settings},
      );
      expect(await File(imported.settingsPath).length(), greaterThan(0));
      expect(await File(imported.keybindingsPath).exists(), isFalse);
      expect(await File(imported.uiStatePath).exists(), isFalse);
      stdout.writeln(
          'GitHub API anonymous Gist and share matched: ${link.name} '
          '(${link.resources.map((resource) => resource.name).join(', ')})');
    });
  }
}
