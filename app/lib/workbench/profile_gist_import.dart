import 'dart:convert';
import 'dart:io';

import 'code_profile_import.dart';
import 'profile_import_payload.dart';

final _gistId = RegExp(r'^[0-9a-fA-F]{1,64}$');
const _profileWebHosts = {'vscode.dev', 'insiders.vscode.dev'};
const _profileSchemes = {'vscode', 'vscode-insiders', 'code-oss'};

String? githubProfileGistId(String address) {
  final value = address.trim();
  if (_gistId.hasMatch(value)) return value.toLowerCase();

  final uri = Uri.tryParse(value);
  if (uri == null) return null;
  final isWeb = uri.scheme == 'http' || uri.scheme == 'https';
  if (isWeb && uri.host == 'gist.github.com') return _idFromGistUrl(uri);

  final segments = uri.pathSegments.where((part) => part.isNotEmpty).toList();
  if (isWeb && _profileWebHosts.contains(uri.host)) {
    return switch (segments) {
      ['profile', 'github', final id] ||
      ['editor', 'profile', 'github', final id] =>
        _checkedId(id, uri),
      _ => null,
    };
  }
  if (!_profileSchemes.contains(uri.scheme)) return null;

  if (segments case ['github', final id] when uri.host == 'profile') {
    return _checkedId(id, uri);
  }
  if (uri.host == 'profile-github') {
    final nested = Uri.tryParse(uri.pathSegments.join('/'));
    if (uri.userInfo.isEmpty &&
        nested != null &&
        (nested.scheme == 'https' || nested.scheme == 'http') &&
        nested.host == 'gist.github.com') {
      return _idFromGistUrl(nested);
    }
    throw const FormatException('GitHub Profile 分享地址无效。');
  }
  return null;
}

String _idFromGistUrl(Uri uri) {
  final parts = uri.pathSegments.where((part) => part.isNotEmpty).toList();
  final id = switch (parts) {
    [final id] || [_, final id] => id,
    _ => '',
  };
  return _checkedId(id, uri);
}

String _checkedId(String id, Uri uri) {
  if (uri.userInfo.isNotEmpty || !_gistId.hasMatch(id)) {
    throw const FormatException('GitHub Gist 链接或分享标识无效。');
  }
  return id.toLowerCase();
}

ProfileImportPayload parseGitHubGistProfile(List<int> bytes) {
  final envelope = jsonDecode(utf8.decode(bytes));
  if (envelope case {'files': final Map<String, Object?> files}) {
    if (files.isEmpty) throw const FormatException('GitHub Gist 中没有文件。');
    // Match the pinned handler's Object.values order, including numeric names.
    // Keep the first file even when a later file could be imported.
    var first = files.values.first;
    var firstIndex = 0xffffffff;
    for (final MapEntry(:key, :value) in files.entries) {
      final index = int.tryParse(key);
      if (index != null &&
          index >= 0 &&
          index < firstIndex &&
          '$index' == key) {
        firstIndex = index;
        first = value;
      }
    }
    if (first case {'truncated': true}) {
      throw const FormatException('GitHub Gist 的首个文件已截断。');
    }
    if (first case {'encoding': 'base64'}) {
      throw const FormatException('GitHub Gist 的首个文件是二进制。');
    }
    if (first
        case {
          'truncated': false,
          'content': final String content,
        }) {
      final encoding = (first as Map)['encoding'];
      if (encoding == null || encoding == 'utf-8') {
        return parseCodeProfile(content);
      }
    }
  }
  throw const FormatException('GitHub Gist 响应中的文件信息无效。');
}

FormatException githubGistResponseError(HttpClientResponse response) {
  final status = response.statusCode;
  if (status == HttpStatus.tooManyRequests ||
      (status == HttpStatus.forbidden &&
          (response.headers.value('x-ratelimit-remaining') == '0' ||
              response.headers.value(HttpHeaders.retryAfterHeader) != null))) {
    return const FormatException('GitHub Gist 请求达到速率限制，请稍后重试。');
  }
  if (status == HttpStatus.notFound) {
    return const FormatException('无法找到或读取该 GitHub Gist。');
  }
  return FormatException('GitHub Gist 返回 HTTP $status。');
}
