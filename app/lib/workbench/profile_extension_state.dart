import 'dart:convert';

const maxProfileExtensionSelections = 256;

final _extensionId = RegExp(r'^[a-z0-9][a-z0-9-]*\.[a-z0-9][a-z0-9-]*$');

String profileExtensionId(String value) {
  final id = value.trim().toLowerCase();
  if (id.length > 160 || !_extensionId.hasMatch(id)) {
    throw const FormatException('扩展标识必须为发布者.名称。');
  }
  return id;
}

/// A portable extension reference. Local availability is resolved separately.
class ProfileExtensionSelection {
  const ProfileExtensionSelection({
    required this.id,
    this.uuid,
    this.displayName,
    this.version,
    this.preRelease = false,
    this.applicationScoped = false,
    this.disabled = false,
    this.enablementOnly = false,
  });

  final String id;
  final String? uuid;
  final String? displayName;
  final String? version;
  final bool preRelease;
  final bool applicationScoped;
  final bool disabled;

  /// Local preference for a shared extension without local membership.
  final bool enablementOnly;

  factory ProfileExtensionSelection.fromJson(
    Object? value, {
    bool catalog = false,
  }) {
    if (value case {'identifier': final Map<String, Object?> identifier}
        when value is Map<String, Object?> && identifier['id'] is String) {
      return ProfileExtensionSelection(
        id: profileExtensionId(identifier['id'] as String),
        uuid: _string(identifier['uuid'], 128),
        displayName: _string(value['displayName'], 256),
        version: _string(value['version'], 128),
        preRelease: _bool(value['preRelease']),
        applicationScoped: _bool(value['applicationScoped']),
        disabled: _bool(value['disabled']),
        enablementOnly: catalog && _bool(value['enablementOnly']),
      );
    }
    throw const FormatException('扩展清单条目缺少有效标识。');
  }

  static String? _string(Object? value, int maxLength) {
    if (value == null) return null;
    if (value is String && value.isNotEmpty && value.length <= maxLength) {
      return value;
    }
    throw const FormatException('扩展清单包含无效的文本字段。');
  }

  static bool _bool(Object? value) {
    if (value == null) return false;
    if (value is bool) return value;
    throw const FormatException('扩展清单的状态字段必须为布尔值。');
  }

  ProfileExtensionSelection withState({
    bool? applicationScoped,
    bool? disabled,
    bool? enablementOnly,
  }) =>
      ProfileExtensionSelection(
        id: id,
        uuid: uuid,
        displayName: displayName,
        version: version,
        preRelease: preRelease,
        applicationScoped: applicationScoped ?? this.applicationScoped,
        disabled: disabled ?? this.disabled,
        enablementOnly: enablementOnly ?? this.enablementOnly,
      );

  Map<String, Object?> toJson({bool catalog = false}) => {
        'identifier': {'id': id, if (uuid != null) 'uuid': uuid},
        if (displayName != null) 'displayName': displayName,
        if (version != null) 'version': version,
        if (preRelease) 'preRelease': true,
        if (applicationScoped) 'applicationScoped': true,
        if (disabled) 'disabled': true,
        if (catalog && enablementOnly) 'enablementOnly': true,
      };
}

Map<String, ProfileExtensionSelection> parseProfileExtensionSelections(
  Object? raw, {
  bool catalog = false,
}) {
  if (raw is! List || raw.length > maxProfileExtensionSelections) {
    throw const FormatException('扩展清单必须是有界的 JSON 数组。');
  }
  final selections = <String, ProfileExtensionSelection>{};
  for (final value in raw) {
    final selection =
        ProfileExtensionSelection.fromJson(value, catalog: catalog);
    if (selections.containsKey(selection.id)) {
      throw FormatException('扩展标识重复：${selection.id}');
    }
    selections[selection.id] = selection;
  }
  return selections;
}

class ProfileExtensionState {
  const ProfileExtensionState(this.local, this.shared);

  final Map<String, ProfileExtensionSelection> local;
  final Map<String, ProfileExtensionSelection> shared;

  Set<String> get ids => {
        ...shared.keys,
        for (final entry in local.entries)
          if (!entry.value.enablementOnly) entry.key,
      };

  ProfileExtensionSelection? selection(String id) {
    final own = local[id];
    final global = shared[id];
    return global?.withState(disabled: own?.disabled ?? false) ??
        (own?.enablementOnly == true ? null : own);
  }

  bool isEnabled(String id, {bool builtIn = false}) {
    final own = local[id];
    return own?.disabled != true &&
        (builtIn || own?.enablementOnly == false || shared.containsKey(id));
  }

  String toPortableJson() {
    final ordered = ids.toList()..sort();
    return const JsonEncoder.withIndent('  ').convert([
      for (final id in ordered) selection(id)!.toJson(),
    ]);
  }
}
