import 'dart:convert';

import '../configuration/configuration_defaults.dart';
import '../configuration/settings_metadata.dart';
import 'jsonc.dart';
import 'settings_jsonc_tree.dart';
import 'theme_settings_diagnostics.dart';

enum SettingsDocumentScope { user, workspace, folder, workspaceFile }

typedef SettingsDiagnostic = ({
  String code,
  String message,
  int severity,
  int start,
  int end,
});

typedef SettingsCompletion = ({
  String label,
  String text,
  int start,
  int end,
  int caret,
});

const settingsJsonMaxLength = 4 * 1024 * 1024;
const _maxDiagnostics = 200;
final _overrideKey = RegExp(r'^(?:\[[^\[\]]+\])+$');
final _whitespace = RegExp(r'^[\s\uFEFF]*$');

typedef _Schema = Map<String, Object?>;

const _workspaceProperties = <String, _Schema>{
  'folders': {'type': 'array', 'default': <Object?>[]},
  'settings': {'type': 'object', 'default': <String, Object?>{}},
  'extensions': {'type': 'object', 'default': <String, Object?>{}},
  'tasks': {
    'type': 'object',
    'default': {'version': '2.0.0', 'tasks': <Object?>[]},
  },
  'launch': {
    'type': 'object',
    'default': {'configurations': <Object?>[], 'compounds': <Object?>[]},
  },
  'remoteAuthority': {'type': 'string', 'doNotSuggest': true},
  'transient': {'type': 'boolean', 'doNotSuggest': true},
  r'$schema': {'type': 'string', 'default': 'vscode://schemas/workspaceConfig'},
};

class SettingsJsonSchema {
  const SettingsJsonSchema(this.scope, this.defaults,
      {this.sharedProfileKeys = const {}, this.contributed = const {}});

  final SettingsDocumentScope scope;
  final ConfigurationDefaults defaults;
  final Set<String> sharedProfileKeys;
  final Map<String, Map<String, Object?>> contributed;

  Iterable<String> get _keys => defaults.keys.followedBy(
      contributed.keys.where((key) => defaults.lookup(key) == null));

  ConfigurationSetting? _lookup(String key) =>
      defaults.lookup(key) ??
      (switch (contributed[key]) {
        final schema? => (type: schema['type'], value: schema['default']),
        null => null,
      });

  String? _scopeError(String key, {required bool override}) {
    final scopeName = _schemaFor(key)['scope'];
    if (override && scopeName != 'language-overridable') {
      return '此设置未注册为语言覆盖设置。';
    }
    if (scope == SettingsDocumentScope.user) return null;
    return switch (scopeName) {
      'application' || 'application-machine' => '此应用程序设置只能写入默认配置文件的用户设置。',
      'machine' => '此计算机设置只能写入用户设置。',
      'window' when scope == SettingsDocumentScope.folder =>
        '此窗口设置只能写入用户或工作区设置。',
      _ => null,
    };
  }

  _Schema _schemaFor(String key) => defaults.lookup(key) != null
      ? settingSchema(key)
      : contributed[key] ?? const {};

  Map<String, Object?> nativeSchema() {
    Map<String, Object?> properties({bool override = false}) => {
          for (final key in _keys)
            if (!_overrideKey.hasMatch(key) &&
                _scopeError(key, override: override) == null)
              key: _nativeSetting(key),
        };
    final settings = {
      'type': 'object',
      'properties': {
        ...properties(),
        for (final key in defaults.keys.where(_overrideKey.hasMatch))
          key: {r'$ref': '#/definitions/languageOverrides'},
      },
      'patternProperties': {
        _overrideKey.pattern: {r'$ref': '#/definitions/languageOverrides'},
      },
    };
    final definitions = {
      'languageOverrides': {
        'type': 'object',
        'properties': properties(override: true)
      },
    };
    if (scope != SettingsDocumentScope.workspaceFile) {
      return {
        ...settings,
        'definitions': definitions,
        'allowComments': true,
        'allowTrailingCommas': true,
      };
    }
    const stringArray = {
      'type': 'array',
      'items': {'type': 'string'}
    };
    return {
      'type': 'object',
      'allowComments': true,
      'allowTrailingCommas': true,
      'definitions': definitions,
      'required': ['folders'],
      'properties': {
        ..._workspaceProperties,
        'folders': {
          'type': 'array',
          'uniqueItems': true,
          'items': {
            'type': 'object',
            'properties': {
              'path': {'type': 'string'},
              'uri': {'type': 'string'},
              'name': {'type': 'string'},
            },
            'oneOf': [
              {
                'required': ['path']
              },
              {
                'required': ['uri']
              },
            ],
          },
        },
        'settings': settings,
        'extensions': {
          'type': 'object',
          'properties': {
            'recommendations': stringArray,
            'unwantedRecommendations': stringArray,
          },
        },
        'tasks': {
          ..._workspaceProperties['tasks']!,
          'properties': {
            'version': {'type': 'string'},
            'tasks': {
              'type': 'array',
              'items': {'type': 'object'}
            },
          },
        },
        'launch': {
          ..._workspaceProperties['launch']!,
          'properties': {
            'configurations': {
              'type': 'array',
              'items': {'type': 'object'}
            },
            'compounds': {
              'type': 'array',
              'items': {'type': 'object'}
            },
          },
        },
      },
    };
  }

  // The capture-time list is useful for completions. Profile names can be
  // defined in another layer or discovered on this machine after capture.
  _Schema _validationSchema(String key) {
    final metadata = _schemaFor(key);
    if (key != 'terminal.integrated.defaultProfile.windows') return metadata;
    return {...metadata}..remove('enum');
  }

  _Schema _nativeSetting(String key) {
    final metadata = _validationSchema(key);
    final entry = _lookup(key)!;
    return {
      ...metadata,
      if (entry.type != null) 'type': entry.type,
      'default': entry.value,
      if (metadata.containsKey('deprecationMessage')) 'doNotSuggest': true,
    }..remove('deprecationMessage');
  }

  List<SettingsDiagnostic> diagnostics(String source) {
    if (source.length > settingsJsonMaxLength) return const [];
    final findings = <SettingsDiagnostic>[];

    void report(String code, String message, int severity, int start, int end) {
      if (findings.length >= _maxDiagnostics) return;
      findings.add((
        code: code,
        message: message,
        severity: severity,
        start: start,
        end: end,
      ));
    }

    try {
      // A fresh empty settings file (including a comment-only draft) is usable.
      final masked = maskJsonc(source);
      if (_whitespace.hasMatch(masked)) return const [];
      jsonDecode(masked);
    } on FormatException catch (error) {
      final offset = error.offset ?? 0;
      final start = offset < source.length ? offset : source.length - 1;
      if (start >= 0) {
        // Keep the underline off the middle of a surrogate pair.
        final unit = source.codeUnitAt(start);
        final low = unit >= 0xDC00 && unit <= 0xDFFF;
        final high = unit >= 0xD800 && unit <= 0xDBFF;
        report(
            'syntax',
            'JSONC 语法错误：${error.message}',
            1,
            low && start > 0 ? start - 1 : start,
            high && start + 1 < source.length ? start + 2 : start + 1);
      }
      return findings;
    }

    void validate(_Schema schema, SettingsJsonNode node) {
      final error = _validationError(schema, node);
      if (error != null) report(error.$1, error.$2, 2, node.start, node.end);
    }

    void settings(SettingsJsonNode node, {bool override = false}) {
      for (final property in node.properties) {
        if (findings.length >= _maxDiagnostics) break;
        final key = property.key.scalar;
        final value = property.value;
        if (key is! String || value == null || key == r'$schema') continue;
        if (!override && _overrideKey.hasMatch(key)) {
          if (value.kind == '{') {
            settings(value, override: true);
          } else {
            validate(const {'type': 'object'}, value);
          }
          continue;
        }
        final entry = _lookup(key);
        if (entry == null || _overrideKey.hasMatch(key)) {
          report('unknown', '未知配置项 $key', 4, property.key.start, value.end);
          continue;
        }
        if (sharedProfileKeys.contains(key)) {
          report(
            'shared-profile',
            '此设置应用于所有配置档案，使用默认档案中的值。',
            4,
            property.key.start,
            value.end,
          );
        }
        final scopeError = _scopeError(key, override: override);
        if (scopeError != null) {
          report('scope', scopeError, 4, property.key.start, value.end);
          continue;
        }
        final schema = _validationSchema(key);
        if (schema['deprecationMessage'] case final String message) {
          report('deprecated', message, 2, property.key.start, value.end);
        }
        if (diagnoseThemeCustomization(key, value, (code, message, node) {
          report(code, message, 2, node.start, node.end);
        })) {
          continue;
        }
        validate(
            {...schema, if (entry.type != null) 'type': entry.type}, value);
      }
    }

    final root = SettingsJsonTree(source).root;
    if (root == null) return findings;
    if (root.kind != '{') {
      validate(const {'type': 'object'}, root);
    } else if (scope == SettingsDocumentScope.workspaceFile) {
      for (final property in root.properties) {
        final key = property.key.scalar;
        final value = property.value;
        if (value == null) continue;
        final schema = _workspaceProperties[key];
        if (schema == null) {
          report('workspaceProperty', '未知工作区配置属性 $key', 2, property.key.start,
              value.end);
        } else {
          validate(schema, value);
          if (key == 'settings' && value.kind == '{') settings(value);
        }
      }
    } else {
      settings(root);
    }
    return findings;
  }

  List<SettingsCompletion> complete(String source, int offset) {
    if (source.length > settingsJsonMaxLength ||
        offset < 0 ||
        offset > source.length) {
      return const [];
    }
    final tree = SettingsJsonTree(source);
    if (tree.comments.any((comment) =>
        offset > comment.start &&
        (offset < comment.end ||
            offset == comment.end && !comment.text!.endsWith('*/')))) {
      return const [];
    }
    final root = tree.root;
    if (root == null) {
      try {
        if (!_whitespace.hasMatch(maskJsonc(source))) return const [];
      } on FormatException {
        return const [];
      }
      return _completeObject(
          source, offset, SettingsJsonNode('{', offset, offset),
          wrap: true,
          workspaceRoot: scope == SettingsDocumentScope.workspaceFile);
    }
    if (root.kind != '{') return const [];
    return _completeObject(source, offset, root,
        workspaceRoot: scope == SettingsDocumentScope.workspaceFile);
  }

  List<SettingsCompletion> _completeObject(
    String source,
    int offset,
    SettingsJsonNode node, {
    bool workspaceRoot = false,
    bool override = false,
    bool wrap = false,
  }) {
    if (!wrap &&
        (offset <= node.start ||
            offset > node.end &&
                !_whitespace.hasMatch(source.substring(node.end, offset)) ||
            offset >= node.end && node.closed)) {
      return const [];
    }

    SettingsJsonProperty? current;
    for (final property in node.properties) {
      if (offset < property.key.start) break;
      if (offset <= property.key.end) {
        current = property;
        break;
      }
      final colonEnd = property.colonEnd;
      final value = property.value;
      final valueEnd = value?.end ??
          property.commaStart ??
          (node.closed ? node.end - 1 : source.length);
      if (colonEnd != null && offset >= colonEnd && offset <= valueEnd) {
        if (offset == property.commaStart &&
            value != null &&
            offset > value.end) {
          return const [];
        }
        final key = property.key.scalar;
        final insideObject = value?.kind == '{' && offset > value!.start;
        if (workspaceRoot && key == 'settings' && insideObject) {
          return _completeObject(source, offset, value);
        }
        if (!workspaceRoot &&
            !override &&
            key is String &&
            _overrideKey.hasMatch(key) &&
            insideObject) {
          return _completeObject(source, offset, value, override: true);
        }
        return _completeValue(
            source, offset, property, workspaceRoot, override);
      }
      if (offset < (colonEnd ?? property.key.end)) return const [];
    }

    final token = current?.key;
    final start = token?.start ?? offset;
    final end = token?.end ?? offset;
    final prefix = token == null ? '' : _prefix(source, token, offset);
    final occupied = {
      for (final property in node.properties)
        if (property != current) property.key.scalar,
    };
    final previous = node.properties
        .where((property) => property.key.start < start)
        .lastOrNull;
    final next = node.properties
        .where((property) =>
            property.key.start > start ||
            token == null && property.key.start == start)
        .firstOrNull;
    final leadingComma =
        token == null && previous != null && previous.commaStart == null;
    final trailingComma = next != null &&
        current?.commaStart == null &&
        current?.colonEnd == null;

    final keys = workspaceRoot
        ? _workspaceProperties.keys
        : _keys.where((key) => _overrideKey.hasMatch(key)
            ? !override
            : _scopeError(key, override: override) == null &&
                _schemaFor(key)['deprecationMessage'] == null);
    final items = <SettingsCompletion>[];
    for (final key in keys) {
      if (occupied.contains(key) ||
          !key.toLowerCase().startsWith(prefix.toLowerCase()) ||
          workspaceRoot && _workspaceProperties[key]?['doNotSuggest'] == true) {
        continue;
      }
      final keyText = jsonEncode(key);
      final value = switch ((workspaceRoot, _overrideKey.hasMatch(key))) {
        (true, _) => _workspaceProperties[key]?['default'],
        (false, true) => const <String, Object?>{},
        (false, false) => _lookup(key)?.value,
      };
      final valueText = jsonEncode(value);
      final before = wrap
          ? '{'
          : leadingComma
              ? ', '
              : '';
      final body = current?.colonEnd != null ? keyText : '$keyText: $valueText';
      final after = wrap
          ? '}'
          : trailingComma
              ? ', '
              : '';
      final caret = current?.colonEnd == null && valueText == '{}'
          ? before.length + body.length - 1
          : before.length + body.length;
      items.add((
        label: key,
        text: '$before$body$after',
        start: start,
        end: end,
        caret: start + caret
      ));
    }
    // Allow Quick Input to filter the whole pinned catalog after opening.
    return items;
  }

  List<SettingsCompletion> _completeValue(String source, int offset,
      SettingsJsonProperty property, bool workspaceRoot, bool override) {
    final key = property.key.scalar;
    final value = property.value;
    if (key is! String ||
        value != null && (value.kind == '{' || value.kind == '[')) {
      return const [];
    }
    final entry = _lookup(key);
    if (!workspaceRoot &&
        (entry == null || _scopeError(key, override: override) != null)) {
      return const [];
    }
    final schema =
        workspaceRoot ? _workspaceProperties[key] ?? const {} : _schemaFor(key);
    final type = workspaceRoot ? schema['type'] : entry?.type;
    final choices = <Object?>[
      ..._enumValues(schema),
      if (type == 'boolean' || type is List && type.contains('boolean')) ...[
        true,
        false
      ],
    ];
    if (choices.isEmpty && !workspaceRoot) choices.add(entry?.value);
    if (choices.isEmpty && schema.containsKey('default')) {
      choices.add(schema['default']);
    }
    final inValue = value != null && offset >= value.start;
    final start = value?.start ?? offset;
    final end = value?.end ?? offset;
    final encodedChoices = choices.map(jsonEncode).toSet();
    final prefix = inValue && !encodedChoices.contains(value.text)
        ? _prefix(source, value, offset)
        : '';
    final space = value == null && start == property.colonEnd ? ' ' : '';
    return [
      for (final encoded in encodedChoices)
        if ((encoded.startsWith('"') ? encoded.substring(1) : encoded)
            .toLowerCase()
            .startsWith(prefix.toLowerCase()))
          (
            label: encoded,
            text: '$space$encoded',
            start: start,
            end: end,
            caret: start + space.length + encoded.length
          ),
    ];
  }
}

String _prefix(String source, SettingsJsonNode token, int offset) {
  final start = token.start + (token.kind == 'string' ? 1 : 0);
  if (offset <= start) return '';
  final prefix = source.substring(start, offset);
  if (token.kind != 'string') return prefix;
  if (token.scalar case final String decoded when offset == token.end) {
    return decoded;
  }
  try {
    return jsonDecode('"$prefix"') as String;
  } on FormatException {
    return prefix;
  }
}

Iterable<Object?> _enumValues(_Schema schema) sync* {
  if (schema['enum'] case final List<Object?> values) yield* values;
  if (schema.containsKey('const')) yield schema['const'];
  for (final operator in ['anyOf', 'oneOf']) {
    if (schema[operator] case final List<Object?> branches) {
      for (final branch in branches.whereType<_Schema>()) {
        yield* _enumValues(branch);
      }
    }
  }
}

/// Uses the same registry rules as diagnostics for a value entered in Settings.
String? settingsValueError(
  Object? type,
  Map<String, Object?> schema,
  Object? value,
) {
  final node = SettingsJsonTree(jsonEncode(value)).root!;
  return _validationError({...schema, if (type != null) 'type': type}, node)
      ?.$2;
}

(String, String)? _validationError(_Schema schema, SettingsJsonNode node) {
  final type = schema['type'];
  bool matches(Object? type) => switch (type) {
        'object' => node.kind == '{',
        'array' => node.kind == '[',
        'integer' => node.kind == 'number' &&
            node.scalar is num &&
            (node.scalar as num) % 1 == 0,
        _ => type == node.kind,
      };
  if (type != null && !(type is List ? type.any(matches) : matches(type))) {
    return ('type', '类型错误，应为 ${type is List ? type.join(' / ') : type}。');
  }
  if (schema['enum'] case final List<Object?> choices) {
    if (!choices.any((choice) => _sameValue(choice, node))) {
      return ('enum', '值应为 ${choices.map(jsonEncode).join('、')} 之一。');
    }
  }
  if (schema.containsKey('const') && !_sameValue(schema['const'], node)) {
    return ('enum', '值应为 ${jsonEncode(schema['const'])}。');
  }
  for (final operator in ['anyOf', 'oneOf', 'allOf']) {
    if (schema[operator] case final List<Object?> rawBranches) {
      final branches = rawBranches.whereType<_Schema>().toList();
      final matching = branches
          .where((branch) => _validationError(branch, node) == null)
          .length;
      final valid = switch (operator) {
        'allOf' => matching == branches.length,
        'oneOf' => matching == 1,
        _ => matching > 0,
      };
      if (!valid) return ('schema', '值与设置允许的类型或取值不匹配。');
    }
  }
  if (node.scalar case final num value) {
    if (schema['minimum'] case final num min when value < min) {
      return ('range', '值应大于或等于 $min。');
    }
    if (schema['maximum'] case final num max when value > max) {
      return ('range', '值应小于或等于 $max。');
    }
  }
  if (schema['items'] case final _Schema itemSchema) {
    for (final item in node.items) {
      final error = _validationError(itemSchema, item);
      if (error != null) return error;
    }
  }
  if (node.kind == '{') {
    final properties = schema['properties'];
    for (final property in node.properties) {
      if (property.value case final value?) {
        final known =
            properties is Map ? properties[property.key.scalar] : null;
        final childSchema = known ?? schema['additionalProperties'];
        if (childSchema is _Schema) {
          final error = _validationError(childSchema, value);
          if (error != null) return error;
        }
      }
    }
  }
  return null;
}

bool _sameValue(Object? candidate, SettingsJsonNode node) {
  if (candidate is List) {
    return node.kind == '[' &&
        candidate.length == node.items.length &&
        candidate.indexed
            .every((item) => _sameValue(item.$2, node.items[item.$1]));
  }
  if (candidate is Map) {
    final entries = {
      for (final property in node.properties)
        property.key.scalar: property.value
    };
    return node.kind == '{' &&
        entries.length == candidate.length &&
        candidate.entries.every((entry) {
          final value = entries[entry.key];
          return value != null && _sameValue(entry.value, value);
        });
  }
  return node.kind != '{' && node.kind != '[' && candidate == node.scalar;
}
