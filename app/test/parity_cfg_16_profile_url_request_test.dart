import 'dart:async';
import 'dart:io';

import 'package:alula_app/workbench/code_profile_import.dart';
import 'package:alula_app/workbench/profile_url_request.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/profile_test_https.dart';

Matcher _message(String text) => throwsA(isA<FormatException>()
    .having((error) => error.message, 'message', contains(text)));

void main() {
  test('parity-cfg-16 URL reads a valid HTTPS response like the same file',
      () async {
    final temp = await Directory.systemTemp.createTemp('alula-url-match-');
    addTearDown(() => temp.delete(recursive: true));
    final file = await File('${temp.path}/input.code-profile')
        .writeAsString(profileUrlBody, flush: true);
    final server = await ProfileTestHttps.bind((request) async {
      if (request.uri.path == '/redirect') {
        request.response
          ..statusCode = HttpStatus.temporaryRedirect
          ..headers.set(HttpHeaders.locationHeader, '/profile');
      } else {
        request.response.write(profileUrlBody);
      }
      await request.response.close();
    });
    addTearDown(server.close);

    final local = await readCodeProfile(file.path);
    final fetched = await HttpOverrides.runWithHttpOverrides(
      () => ProfileUrlRequest(server.url('/redirect')).result,
      server,
    );
    expect(fetched.name, local.name);
    expect(
        fetched.resources, {ProfileResource.settings, ProfileResource.tasks});
    expect(fetched.documents, local.documents);
    expect(await file.readAsString(), profileUrlBody);
  });

  test(
      'parity-cfg-16 URL rejects non-success, invalid JSON and oversized bodies',
      () async {
    final server = await ProfileTestHttps.bind((request) async {
      final response = request.response;
      switch (request.uri.path) {
        case '/unavailable':
          response.statusCode = HttpStatus.serviceUnavailable;
        case '/bad':
          response.write('{incomplete');
        case '/large':
          response.contentLength = codeProfileMaxBytes + 1;
          response.bufferOutput = false;
          response.add(List<int>.filled(codeProfileMaxBytes + 1, 0));
        case '/chunked':
          response.bufferOutput = false;
          final chunk = List<int>.filled(1024 * 1024, 0);
          for (var i = 0; i < 5; i++) {
            response.add(chunk);
            await response.flush();
          }
        case '/downgrade':
          response
            ..statusCode = HttpStatus.temporaryRedirect
            ..headers.set(HttpHeaders.locationHeader, 'http://127.0.0.1:1');
        case '/loop':
          response
            ..statusCode = HttpStatus.temporaryRedirect
            ..headers.set(HttpHeaders.locationHeader, '/loop');
      }
      await response.close();
    });
    addTearDown(server.close);
    await HttpOverrides.runWithHttpOverrides(() async {
      await expectLater(ProfileUrlRequest(server.url('/unavailable')).result,
          _message('HTTP 503'));
      await expectLater(
          ProfileUrlRequest(server.url('/bad')).result, throwsFormatException);
      for (final route in ['/large', '/chunked']) {
        await expectLater(
            ProfileUrlRequest(server.url(route)).result, _message('4 MiB'));
      }
      await expectLater(ProfileUrlRequest(server.url('/downgrade')).result,
          _message('HTTPS 档案 URL 跳转到了 HTTP'));
      await expectLater(
          ProfileUrlRequest(server.url('/loop')).result, _message('重定向'));
    }, server);
    for (final url in [
      'file:///tmp/profile.code-profile',
      'https://user:secret@127.0.0.1/profile',
      'https://127.0.0.1:99999/profile',
    ]) {
      expect(() => ProfileUrlRequest(url), throwsFormatException);
    }
  });

  test('parity-cfg-16 URL timeout bounds a stalled response body', () async {
    final began = Completer<void>();
    final release = Completer<void>();
    final server = await ProfileTestHttps.bind((request) async {
      request.response.bufferOutput = false;
      request.response.write('{"name":');
      await request.response.flush();
      began.complete();
      await release.future;
      await request.response.close();
    });
    addTearDown(() async {
      release.complete();
      await server.close();
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      final request = ProfileUrlRequest(
        server.url('/slow-body'),
        timeout: const Duration(seconds: 1),
      );
      final result = expectLater(request.result, _message('超时'));
      await began.future.timeout(const Duration(seconds: 5));
      await result;
    }, server);
  });
}
