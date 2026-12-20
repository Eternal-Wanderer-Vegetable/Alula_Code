import 'dart:io';

import 'package:flutter/foundation.dart';

import '../bridge/alula_core.dart';

class GitInstallation {
  const GitInstallation(this.status,
      {this.path,
      this.version,
      this.fallback = false,
      this.optionalLocks = false});

  factory GitInstallation.fromJson(Map<String, Object?> data) =>
      GitInstallation(
        data['status'] as String,
        path: data['path'] as String?,
        version: data['version'] as String?,
        fallback: data['fallback'] == true,
        optionalLocks: data['optionalLocks'] == true,
      );

  final String status;
  final String? path;
  final String? version;
  final bool fallback;
  final bool optionalLocks;

  String get executable => path ?? (throw GitUnavailable(message));

  String get message => switch (status) {
        'disabled' => 'Git 已禁用。请在设置中启用 git.enabled。',
        'missing' => '未找到 Git。请安装 Git 或配置 git.path。',
        'unusable' => '无法执行 Git 或读取版本。请检查 git.path 和执行权限。',
        'timeout' => '检测 Git 超时。请检查 git.path 后重试。',
        'cancelled' => '已取消 Git 检测。',
        'legacy' => 'Git $version 版本过低，建议升级到 Git 2 或更高版本。',
        'windowsWarning' => 'Git $version 存在已知问题，建议升级到 Git 2.27 或更高版本。',
        _ => 'Git $version',
      };

  String get details => [
        if (fallback) 'git.path 不可用，已回退到系统 Git。',
        message,
        if (path != null) path!,
      ].join('\n');
}

class GitUnavailable extends ProcessException {
  GitUnavailable(String message) : super('git', const [], message);
}

/// A single active configuration per workbench, shared across SCM, Timeline
/// and search. Failures are cached until an explicit retry or a settings change.
class GitDiscovery {
  GitDiscovery(AlulaCore core) : _probe = AlulaGitProbe(core);

  final AlulaGitProbe _probe;
  List<String> _paths = const [];
  List<String> _excluded = const [];
  Future<GitInstallation>? _pending;
  int _generation = 0;

  bool configure(Object? value, List<String> excluded) {
    final paths = switch (value) {
      String path when path.isNotEmpty => [path],
      List values => values.whereType<String>().take(32).toList(),
      _ => const <String>[],
    };
    if (listEquals(paths, _paths) && listEquals(_excluded, excluded)) {
      return false;
    }
    invalidate();
    _paths = paths;
    _excluded = List.unmodifiable(excluded);
    return true;
  }

  Future<GitInstallation> resolve() => _pending ??= _detect();

  Future<GitInstallation> _detect() async {
    final generation = _generation;
    try {
      final result = await _probe.run(
        enabled: true,
        paths: _paths,
        excludedRoots: _excluded,
      );
      if (generation != _generation) return const GitInstallation('cancelled');
      return GitInstallation.fromJson(result);
    } on Exception {
      return const GitInstallation('unusable');
    }
  }

  void invalidate() {
    _generation++;
    _pending = null;
    _probe.cancel();
  }
}
