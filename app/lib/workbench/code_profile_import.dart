import 'dart:convert';
import 'dart:io';

import 'code_profile_export.dart';
import 'jsonc.dart';
import 'layout_model.dart';
import 'profile_extension_state.dart';
import 'profile_import_payload.dart';
import 'profile_ui_state.dart';
import 'user_data_profile.dart';

const codeProfileMaxBytes = 4 * 1024 * 1024;
final _snippetFilename = RegExp(
  r'^[^<>:"/\\|?*\x00-\x1f]+[.](?:json|code-snippets)$',
  caseSensitive: false,
);
final _reservedFilename = RegExp(
  r'^(?:aux|con|nul|prn|com[1-9¹²³]|lpt[1-9¹²³])(?:[ .]|$)',
  caseSensitive: false,
);

Future<ProfileImportPayload> readCodeProfile(String path) async {
  final file = File(path);
  if (await FileSystemEntity.type(path) != FileSystemEntityType.file) {
    throw FileSystemException('请选择可读取的 .code-profile 文件', path);
  }
  final input = await file.open();
  try {
    return parseCodeProfileBytes(await input.read(codeProfileMaxBytes + 1));
  } finally {
    await input.close();
  }
}

ProfileImportPayload parseCodeProfileBytes(List<int> bytes) {
  if (bytes.length > codeProfileMaxBytes) {
    throw const FormatException('档案文件超过 4 MiB。');
  }
  return parseCodeProfile(utf8.decode(bytes));
}

ProfileImportPayload parseCodeProfile(String contents) {
  if (contents.length > codeProfileMaxBytes) {
    throw const FormatException('档案文件超过 4 MiB。');
  }
  final source = _object(jsonDecode(contents), '档案');
  final rawName = source['name'];
  final icon = source['icon'];
  if (rawName is! String || rawName.trim().isEmpty || rawName.length > 256) {
    throw const FormatException('档案文件缺少有效的名称。');
  }
  if (source.containsKey('icon') && (icon is! String || icon.length > 128)) {
    throw const FormatException('档案文件的图标字段无效。');
  }

  final resources = ProfileResource.values
      .where((resource) => source.containsKey(resource.name))
      .toSet();
  final documents = <ProfileResource, String?>{};
  var snippets = <String, String>{};
  var uiState = <String, Object?>{};
  var extensions = <String, ProfileExtensionSelection>{};

  for (final resource in resources) {
    final encoded = source[resource.name];
    if (encoded is! String) {
      throw FormatException('${resource.label}资源必须为 JSON 字符串。');
    }
    final decoded = jsonDecode(encoded);
    switch (resource) {
      case ProfileResource.settings:
      case ProfileResource.keybindings:
      case ProfileResource.tasks:
        documents[resource] =
            _readDocument(_object(decoded, resource.label), resource);
      case ProfileResource.snippets:
        snippets = _readSnippets(_object(decoded, resource.label)['snippets']);
      case ProfileResource.globalState:
        final state = _object(decoded, resource.label);
        uiState = _readUiState(_object(state['storage'], '档案界面存储'));
      case ProfileResource.extensions:
        extensions = parseProfileExtensionSelections(decoded);
    }
  }

  final known = {
    'name',
    'icon',
    ...ProfileResource.values.map((resource) => resource.name)
  };
  return ProfileImportPayload(
    name: rawName.trim(),
    icon: icon as String?,
    resources: Set.unmodifiable(resources),
    documents: Map.unmodifiable(documents),
    snippets: Map.unmodifiable(snippets),
    uiState: Map.unmodifiable(uiState),
    extensions: Map.unmodifiable(extensions),
    unknownFields:
        List.unmodifiable(source.keys.where((key) => !known.contains(key))),
  );
}

Map<String, Object?> _object(Object? value, String label) {
  if (value is Map<String, Object?>) return value;
  throw FormatException('$label 必须为 JSON 对象。');
}

String? _readDocument(Map<String, Object?> wrapper, ProfileResource resource) {
  final data = wrapper[resource.name];
  if (resource == ProfileResource.keybindings) {
    final platform = wrapper['platform'];
    if (platform is! int || platform < 0 || platform > 3) {
      throw const FormatException('键位资源缺少有效的来源平台。');
    }
  }
  if (wrapper.containsKey(resource.name) && data == null) return null;
  if (data is! String || data.contains('\u0000')) {
    throw FormatException('${resource.label}资源缺少有效的正文。');
  }
  if (data.trim().isNotEmpty) {
    final parsed = decodeJsonc(data);
    final compatible = resource == ProfileResource.keybindings
        ? parsed is List
        : parsed is Map<String, Object?>;
    if (!compatible) {
      throw FormatException('${resource.label}正文的 JSON 类型无效。');
    }
  }
  return data;
}

bool isCodeProfileSnippetName(String name) =>
    name.length <= 240 &&
    _snippetFilename.hasMatch(name) &&
    !_reservedFilename.hasMatch(name);

Map<String, String> _readSnippets(Object? raw) {
  final files = _object(raw, '片段');
  if (files.length > 256) throw const FormatException('片段文件超过 256 个。');
  final names = <String>{};
  final snippets = <String, String>{};
  for (final MapEntry(:key, :value) in files.entries) {
    if (!isCodeProfileSnippetName(key) || !names.add(key.toLowerCase())) {
      throw const FormatException('片段文件名无效或重复。');
    }
    if (value is! String ||
        value.contains('\u0000') ||
        (value.trim().isNotEmpty && decodeJsonc(value) is! Map)) {
      throw FormatException('片段文件「$key」正文无效。');
    }
    snippets[key] = value;
  }
  return snippets;
}

Map<String, Object?> _readUiState(Map<String, Object?> storage) {
  if (storage.values.any((value) => value is! String)) {
    throw const FormatException('档案界面存储值必须为字符串。');
  }
  final alula = storage[alulaProfileUiStorageKey] as String?;
  if (alula != null) {
    return captureProfileUiState(
      applyProfileUiState(const {}, _object(jsonDecode(alula), 'Alula 界面状态')),
    );
  }

  final layout = <String, Object?>{};
  final alignment = storage['workbench.panel.alignment'];
  if (const {'left', 'center', 'right', 'justify'}.contains(alignment)) {
    layout['panelAlignment'] = alignment;
  }
  final accounts = storage['workbench.activity.showAccounts'];
  if (accounts == 'true' || accounts == 'false') {
    layout['activityBarAccountsVisible'] = accounts == 'true';
  }

  final localIds =
      codeProfileViewContainers.map((key, value) => MapEntry(value, key));
  final rawPins = storage['workbench.activity.pinnedViewlets2'] as String?;
  if (rawPins != null) {
    final pins = jsonDecode(rawPins);
    if (pins is! List) throw const FormatException('活动栏固定项必须为数组。');
    final known = <({String id, int order, bool pinned})>[];
    final seen = <String>{};
    for (final (index, entry) in pins.indexed) {
      if (entry
          case {'id': final String portableId, 'pinned': final bool pinned}) {
        final id = localIds[portableId];
        if (id != null && seen.add(id)) {
          final order = entry['order'];
          known.add(
              (id: id, order: order is int ? order : index, pinned: pinned));
        }
      }
    }
    if (known.isNotEmpty) {
      known.sort((a, b) => a.order.compareTo(b.order));
      layout['activityBarOrder'] = normalizeActivityBarViewOrder(
        known.map((entry) => entry.id).toList(),
      );
      layout['activityBarPinned'] = normalizeActivityBarPinnedViews(
        known.where((entry) => entry.pinned).map((entry) => entry.id).toList(),
        order: layout['activityBarOrder'],
      );
    }
  }

  final rawViews = storage['views.customizations'] as String?;
  if (rawViews != null) {
    final views = _object(jsonDecode(rawViews), '视图自定义');
    if (views['viewContainerLocations'] case final Map locations) {
      final projected = <String, String>{};
      for (final MapEntry(:key, :value) in locations.entries) {
        final local = localIds[key];
        final location = switch (value) {
          0 => primarySidebarViewLocation,
          1 => panelSidebarViewLocation,
          2 => secondarySidebarViewLocation,
          _ => null,
        };
        if (local != null && location != null) projected[local] = location;
      }
      layout['sidebarViewLocations'] = projected;
    }
    if (views['viewContainerBadgeEnablementStates'] case final Map badges) {
      final disabled = [
        for (final MapEntry(:key, :value) in badges.entries)
          if (value == false)
            if (localIds[key] case final local?) local,
      ];
      layout['activityBarBadgesDisabled'] = disabled;
    }
  }
  return captureProfileUiState(layout);
}
