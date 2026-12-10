import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'code_profile_import.dart';
import 'profile_import_payload.dart';

class ProfileUrlRequest {
  ProfileUrlRequest(
    String address, {
    Duration timeout = const Duration(seconds: 15),
  })  : uri = _profileUri(address),
        _client = HttpClient() {
    result = _load(timeout);
  }

  final Uri uri;
  final HttpClient _client;
  late final Future<ProfileImportPayload> result;
  bool _cancelled = false;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _client.close(force: true);
  }

  Future<ProfileImportPayload> _load(Duration timeout) async {
    try {
      return await _fetch().timeout(timeout);
    } on TimeoutException {
      throw const FormatException('读取 URL 超时。');
    } on HandshakeException {
      throw const FormatException('无法验证 HTTPS 连接。');
    } on IOException {
      throw const FormatException('无法读取 URL，请核对地址与网络连接。');
    } finally {
      cancel();
    }
  }

  Future<ProfileImportPayload> _fetch() async {
    var target = uri;
    for (var hop = 0;; hop++) {
      if (_cancelled) throw const FormatException('已取消读取 URL。');
      final request = await _client.getUrl(target);
      request.followRedirects = false;
      final response = await request.close();
      if (response.statusCode == HttpStatus.ok) {
        return _readBody(response);
      }
      if (!response.isRedirect) {
        throw FormatException('服务器返回 HTTP ${response.statusCode}。');
      }

      final location = response.headers.value(HttpHeaders.locationHeader);
      if (hop == 5 || location == null || location.isEmpty) {
        throw const FormatException('档案 URL 的重定向无效或次数过多。');
      }
      final next = _profileUri(target.resolve(location).toString());
      if (target.scheme == 'https' && next.scheme != 'https') {
        throw const FormatException('HTTPS 档案 URL 跳转到了 HTTP。');
      }
      await response.listen((_) {}).cancel();
      target = next;
    }
  }

  Future<ProfileImportPayload> _readBody(HttpClientResponse response) async {
    if (response.contentLength > codeProfileMaxBytes) {
      throw const FormatException('档案文件超过 4 MiB。');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (chunk.length > codeProfileMaxBytes - bytes.length) {
        throw const FormatException('档案文件超过 4 MiB。');
      }
      bytes.add(chunk);
    }
    return parseCodeProfileBytes(bytes.takeBytes());
  }
}

Uri _profileUri(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty ||
      uri.port < 1 ||
      uri.port > 65535 ||
      uri.userInfo.isNotEmpty) {
    throw const FormatException('请输入不含账号凭据的 HTTP 或 HTTPS URL。');
  }
  return uri.removeFragment();
}
