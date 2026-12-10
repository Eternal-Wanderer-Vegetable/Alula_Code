import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../configuration/settings_metadata.dart';
import 'jsonc.dart';
import 'jsonc_edit.dart';
import 'layout_model.dart';
import 'profile_ui_state.dart';
import 'user_data_profile.dart';
import 'user_data_profile_store.dart';

const codeProfileExtension = '.code-profile';
const alulaProfileUiStorageKey = 'alula.profile.uiState';
const _maxSourceBytes = 2 * 1024 * 1024;
const _maxExportBytes = 4 * 1024 * 1024;

// The outline is a separate Alula entry and has no matching Code-OSS container.
const _portableContainers = {
  'explorer': 'workbench.view.explorer',
  'search': 'workbench.view.search',
  'git': 'workbench.view.scm',
};

Map<String, String> get codeProfileViewContainers => _portableContainers;

String codeProfileFilename(String name) {
  final safe = name
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
      .replaceFirst(RegExp(r'[. ]+$'), '');
  return '${safe.isEmpty ? 'profile' : safe}$codeProfileExtension';
}

Future<String> renderCodeProfile(
  UserDataProfileStore store,
  String id,
  Set<ProfileResource> resources,
) async {
  final selected = Set<ProfileResource>.of(resources);
  final profile = await store.resolveProfile(id);
  if (profile.id != id) throw const FormatException('配置档案已移除。');

  final reader = _ProfileExportReader();
  final template = <String, String>{
    'name': profile.name,
    'icon': profile.icon,
  };
  for (final resource in selected) {
    template[resource.name] = switch (resource) {
      ProfileResource.settings => jsonEncode({
          'settings':
              _portableSettings(await reader.read(profile.settingsPath)),
        }),
      ProfileResource.keybindings => jsonEncode({
          'platform': _platformId,
          'keybindings': await reader.read(profile.keybindingsPath),
        }),
      ProfileResource.tasks => jsonEncode({
          'tasks': await reader.read(profile.tasksPath),
        }),
      ProfileResource.snippets => jsonEncode({
          'snippets': await reader.readSnippets(profile.snippetsDirectory),
        }),
      ProfileResource.globalState => jsonEncode({
          'storage': _portableStorage(
            ProfileUiStateFile(profile.uiStatePath).read() ?? const {},
          ),
        }),
      ProfileResource.extensions =>
        (await store.loadExtensions(profile.id)).toPortableJson(),
    };
  }
  final contents = '${const JsonEncoder.withIndent('  ').convert(template)}\n';
  if (utf8.encode(contents).length > _maxExportBytes) {
    throw const FormatException('所选资源生成的档案超过 4 MiB。');
  }
  return contents;
}

// src/vs/base/common/platform.ts: Web, Mac, Linux, Windows.
int get _platformId {
  if (Platform.isMacOS) return 1;
  if (Platform.isLinux) return 2;
  if (Platform.isWindows) return 3;
  return 0;
}

String? _portableSettings(String? source) {
  if (source == null || source.trim().isEmpty) return source;
  final parsed = decodeJsonc(source);
  if (parsed is! Map<String, Object?>) {
    throw const FormatException('档案设置必须为 JSON 对象。');
  }
  var filtered = source;
  for (final key in parsed.keys) {
    final scope = settingSchema(key)['scope'];
    if (scope == 'machine' ||
        scope == 'application-machine' ||
        scope == 'machine-overridable') {
      filtered = JsoncPropertyEdit.remove([key]).apply(filtered) ?? filtered;
    }
  }
  return filtered;
}

Map<String, String> _portableStorage(Map<String, Object?> storage) {
  final result = <String, String>{};
  if (storage['workbench.panel.alignment'] case final String alignment
      when const {'left', 'center', 'right', 'justify'}.contains(alignment)) {
    result['workbench.panel.alignment'] = alignment;
  }
  if (storage['workbench.activity.showAccounts'] case final bool show) {
    result['workbench.activity.showAccounts'] = show.toString();
  }
  if (storage['workbench.activity.pinnedViewlets2']
      case final Map<String, Object?> activity) {
    final order = normalizeActivityBarViewOrder(activity['activityBarOrder'])
        .where(_portableContainers.containsKey)
        .toList();
    final pinned = normalizeActivityBarPinnedViews(
      activity['activityBarPinned'],
      order: order,
    );
    result['workbench.activity.pinnedViewlets2'] = jsonEncode([
      for (final (index, id) in order.indexed)
        {
          'id': _portableContainers[id],
          'pinned': pinned.contains(id),
          'order': index,
          'visible': pinned.contains(id),
        },
    ]);
  }
  if (storage['views.customizations'] case final Map<String, Object?> views) {
    final locations =
        normalizeSidebarViewLocations(views['sidebarViewLocations']);
    final badges =
        normalizeActivityBarBadgesDisabled(views['activityBarBadgesDisabled']);
    result['views.customizations'] = jsonEncode({
      'viewContainerLocations': {
        for (final MapEntry(:key, :value) in _portableContainers.entries)
          if (locations[key] == panelSidebarViewLocation)
            value: 1
          else if (locations[key] == secondarySidebarViewLocation)
            value: 2,
      },
      'viewLocations': const <String, String>{},
      'viewContainerBadgeEnablementStates': {
        for (final id in badges)
          if (_portableContainers[id] case final container?) container: false,
      },
    });
  }
  final alula = captureProfileUiState(applyProfileUiState(const {}, storage));
  if (alula.isNotEmpty) result[alulaProfileUiStorageKey] = jsonEncode(alula);
  return result;
}

class _ProfileExportReader {
  var _remaining = _maxSourceBytes;

  Future<String?> read(String path) async {
    final type = await FileSystemEntity.type(path);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file) {
      throw FileSystemException('所选档案资源不是普通文件', path);
    }
    final file = await File(path).open();
    try {
      final bytes = await file.read(_remaining + 1);
      if (bytes.length > _remaining) {
        throw const FormatException('所选档案资源超过 2 MiB，请减少选择后重试。');
      }
      _remaining -= bytes.length;
      final text = utf8.decode(bytes);
      final hasBom = bytes.length >= 3 &&
          bytes[0] == 0xef &&
          bytes[1] == 0xbb &&
          bytes[2] == 0xbf;
      return hasBom ? '\uFEFF$text' : text;
    } finally {
      await file.close();
    }
  }

  Future<Map<String, String>> readSnippets(String path) async {
    final type = await FileSystemEntity.type(path);
    if (type == FileSystemEntityType.notFound) return {};
    if (type != FileSystemEntityType.directory) {
      throw FileSystemException('档案片段资源不是目录', path);
    }
    final snippets = <String, String>{};
    await for (final entry in Directory(path).list(followLinks: false)) {
      if (!const {'.json', '.code-snippets'}
          .contains(p.extension(entry.path))) {
        continue;
      }
      if (snippets.length >= 256) {
        throw const FormatException('片段文件超过 256 个，无法导出。');
      }
      if (await read(entry.path) case final content?) {
        snippets[p.basename(entry.path)] = content;
      }
    }
    return {
      for (final name in snippets.keys.toList()..sort()) name: snippets[name]!
    };
  }
}
