import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import 'configuration_defaults.dart';

part 'configuration_policy_macos.dart';

/// The registered policy name, platform location and decoded value.
typedef ConfigurationPolicy = ({String name, String location, Object value});

typedef ConfigurationPolicyReader = ConfigurationPolicy? Function(String key);

const _linuxPolicyFile = '/etc/alula-code/policy.json';
const _windowsPolicyKey = r'Software\Policies\AlulaCode';
const _macPolicyDomain = 'com.alula.alula-app';
const _maxPolicyBytes = 1024 * 1024;

// The intersection of the CFG-01 product inventory and the pinned Windows
// and Linux policy registrations. The parity runner checks this mapping.
const _policyNames = {
  'dictation.enabled': 'DictationEnabled',
  'dictation.experimental.llmCleanup': 'DictationLLMCleanup',
  'dictation.model': 'DictationModel',
  'extensions.allowed': 'AllowedExtensions',
  'extensions.autoUpdate': 'ExtensionsAutoUpdate',
  'extensions.autoUpdateDelay': 'ExtensionsAutoUpdateDelay',
  'telemetry.feedback.enabled': 'EnableFeedback',
  'telemetry.telemetryLevel': 'TelemetryLevel',
  'update.mode': 'UpdateMode',
  'workbench.browser.enableChatTools': 'BrowserChatTools',
};

typedef _RawPolicy = ({String location, Object value});

/// Reads only the requested policy. Ordinary settings do no platform I/O.
/// Optional locations let tests exercise the same readers in isolated stores.
ConfigurationPolicy? readDesktopConfigurationPolicy(
  String key, {
  String linuxFile = _linuxPolicyFile,
  String windowsKey = _windowsPolicyKey,
  String macDomain = _macPolicyDomain,
}) {
  final name = _policyNames[key];
  if (name == null) return null;
  final type = ConfigurationDefaults.current.lookup(key)?.type;
  if (type is! String) return null;

  final raw = switch (Platform.operatingSystem) {
    'windows' => _readWindowsPolicy(windowsKey, name, type),
    'macos' => _readMacPolicy(macDomain, name, type),
    'linux' => _readFilePolicy(linuxFile, name),
    _ => null,
  };
  if (raw == null) return null;
  final value = _decodePolicy(raw.value, type);
  return value == null
      ? null
      : (name: name, location: raw.location, value: value);
}

String configurationPolicyLockReason(ConfigurationPolicy policy) =>
    '由组织策略 ${policy.name} 管理（${policy.location}）';

Object? _decodePolicy(Object input, String type) {
  Object? value = input;
  if (type == 'object' && value is String) {
    try {
      value = jsonDecode(value);
    } on FormatException {
      return null;
    }
  }
  return switch (type) {
    'boolean' when value is bool => value,
    'number' when value is num && value.isFinite => value,
    'string' when value is String => value,
    'object' when value is Map<String, Object?> => value,
    _ => null,
  };
}

_RawPolicy? _readFilePolicy(String path, String name) {
  try {
    final file = File(path).openSync();
    try {
      final bytes = file.readSync(_maxPolicyBytes + 1);
      if (bytes.length > _maxPolicyBytes) return null;
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, Object?>) return null;
      final value = decoded[name];
      return value == null ? null : (location: path, value: value);
    } finally {
      file.closeSync();
    }
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

_RawPolicy? _readWindowsPolicy(String path, String name, String type) =>
    using((arena) {
      final subkey = path.toNativeUtf16(allocator: arena);
      final valueName = name.toNativeUtf16(allocator: arena);
      final kind = arena<DWORD>();
      final size = arena<DWORD>();
      final flags = switch (type) {
        'boolean' => RRF_RT_REG_DWORD,
        'number' => RRF_RT_REG_DWORD | RRF_RT_REG_QWORD,
        _ => RRF_RT_REG_SZ | RRF_RT_REG_MULTI_SZ,
      };
      for (final (hive, label) in [
        (HKEY_LOCAL_MACHINE, 'HKLM'),
        (HKEY_CURRENT_USER, 'HKCU'),
      ]) {
        size.value = 0;
        if (RegGetValue(hive, subkey, valueName, flags, kind, nullptr, size) !=
                ERROR_SUCCESS ||
            size.value == 0 ||
            size.value > _maxPolicyBytes) {
          continue;
        }
        final data = arena<BYTE>(size.value);
        if (RegGetValue(hive, subkey, valueName, flags, kind, data, size) !=
            ERROR_SUCCESS) {
          continue;
        }
        final value = switch (kind.value) {
          REG_DWORD when size.value == sizeOf<Uint32>() => type == 'boolean'
              ? data.cast<Uint32>().value != 0
              : data.cast<Uint32>().value,
          REG_QWORD when size.value == sizeOf<Uint64>() =>
            data.cast<Uint64>().value,
          REG_SZ when size.value >= 2 && size.value.isEven =>
            data.cast<Utf16>().toDartString(length: size.value ~/ 2 - 1),
          REG_MULTI_SZ when size.value >= 4 && size.value.isEven => data
              .cast<Utf16>()
              .toDartString(length: size.value ~/ 2 - 2)
              .replaceAll('\u0000', '\n'),
          _ => null,
        };
        if (value != null) return (location: '$label\\$path', value: value);
      }
      return null;
    });
