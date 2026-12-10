import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'pinned_builtin_extensions.dart';
import 'profile_extension_state.dart';
import 'user_data_profile.dart';

String workspaceProfileKey(String path, {required bool workspaceFile}) =>
    '${workspaceFile ? 'workspace' : 'folder'}:${p.canonicalize(path)}';

typedef _ProfileCatalog = ({
  List<UserDataProfile> profiles,
  Map<String, String> workspaces,
  Map<String, Set<String>> temporaryWindows,
  Map<String, Map<String, ProfileExtensionSelection>> profileExtensions,
  Map<String, ProfileExtensionSelection> sharedExtensions,
});

class UserDataProfileStore {
  UserDataProfileStore(this.defaultProfile)
      : _file = File(p.join(defaultProfile.location, 'profiles.json')).absolute;

  static const _version = 1;
  static final _validId = RegExp(r'^[0-9a-f]{32}$');
  static final _pendingWrites = <String, Future<void>>{};
  final UserDataProfile defaultProfile;
  final File _file;

  String get catalogPath => _file.path;

  Future<List<UserDataProfile>> load({String? activeTemporaryId}) async {
    final catalog = await _readCatalog();
    final profiles = catalog.profiles
        .where(
          (profile) =>
              !profile.isTemporary ||
              (profile.id == activeTemporaryId &&
                  catalog.temporaryWindows[profile.id]?.isNotEmpty == true),
        )
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return [defaultProfile, ...profiles];
  }

  Future<UserDataProfile> resolveProfile(String? id) async =>
      _resolve(await _readCatalog(), id);

  UserDataProfile _resolve(_ProfileCatalog catalog, String? id) =>
      catalog.profiles
          .where(
            (profile) =>
                profile.id == id &&
                (!profile.isTemporary ||
                    catalog.temporaryWindows[id]?.isNotEmpty == true),
          )
          .firstOrNull ??
      defaultProfile;

  /// A saved folder or workspace file keeps its association across window
  /// launches. A new association can inherit the opening window's profile.
  Future<UserDataProfile> resolveWorkspace(
    String workspace, {
    String? inheritedId,
  }) async {
    final catalog = await _readCatalog();
    if (catalog.workspaces[workspace] case final id?) {
      return _resolve(catalog, id);
    }
    final inherited = _resolve(catalog, inheritedId);
    if (inherited.isDefault || inherited.isTemporary) return inherited;
    return _edit((catalog) {
      final associatedId = catalog.workspaces[workspace];
      if (associatedId != null) return _resolve(catalog, associatedId);
      final profile = _resolve(catalog, inheritedId);
      if (!profile.isDefault && !profile.isTemporary) {
        catalog.workspaces[workspace] = profile.id;
      }
      return profile;
    });
  }

  /// Returns the previous association. The optional comparison keeps a
  /// failed window launch from rolling back another window's selection.
  Future<String?> setWorkspaceProfile(
    String workspace,
    String? profileId, {
    String? ifCurrent,
  }) {
    return _edit((catalog) {
      final previous = catalog.workspaces[workspace];
      if (ifCurrent != null && previous != ifCurrent) return previous;
      if (profileId == null) {
        catalog.workspaces.remove(workspace);
      } else {
        final profile = _resolve(catalog, profileId);
        if (profile.id != profileId || profile.isTemporary) {
          throw const FormatException('请选择已保留的配置档案。');
        }
        catalog.workspaces[workspace] = profileId;
      }
      return previous;
    });
  }

  Future<UserDataProfile> save({
    String? id,
    required String name,
    required String icon,
    bool retainTemporary = false,
    String? workspace,
    Map<ProfileResource, bool> resourceInheritance = const {},
  }) {
    final effectiveName = name.trim();
    if (effectiveName.isEmpty) {
      throw const FormatException('请输入配置档案名称。');
    }
    if (id == UserDataProfile.defaultId) {
      throw const FormatException('无法修改默认配置档案。');
    }
    return _edit((catalog) {
      final profiles = catalog.profiles;
      if (effectiveName == defaultProfile.name ||
          profiles.any((row) => row.id != id && row.name == effectiveName)) {
        throw FormatException('配置档案「$effectiveName」已存在。');
      }
      if (id == null) {
        final created = _named(
          _newId(),
          effectiveName,
          icon,
          useDefaultResources: {
            for (final entry in resourceInheritance.entries)
              if (entry.value) entry.key,
          },
        );
        profiles.add(created);
        return created;
      }
      final index = profiles.indexWhere((row) => row.id == id);
      if (index == -1 || _resolve(catalog, id).id != id) {
        throw const FormatException('配置档案已移除。');
      }
      final temporary = profiles[index].isTemporary;
      if (retainTemporary && temporary) {
        catalog.temporaryWindows.remove(id);
        if (workspace != null) catalog.workspaces[workspace] = id;
      }
      final updated = _named(
        id,
        effectiveName,
        icon,
        isTemporary: temporary && !retainTemporary,
        useDefaultResources: {
          for (final resource in ProfileResource.values)
            if (resourceInheritance[resource] ??
                profiles[index].useDefaultResources.contains(resource))
              resource,
        },
      );
      profiles[index] = updated;
      return updated;
    });
  }

  String get localExtensionsDirectory =>
      p.join(defaultProfile.location, 'extensions');

  Future<ProfileExtensionState> loadExtensions(String profileId) async {
    final catalog = await _readCatalog();
    _requireExtensionProfile(catalog, profileId);
    return ProfileExtensionState(
      Map.unmodifiable(catalog.profileExtensions[profileId] ?? const {}),
      Map.unmodifiable(catalog.sharedExtensions),
    );
  }

  Future<void> setExtensionEnabled(
    String profileId,
    ProfileExtensionSelection extension,
    bool enabled,
  ) =>
      _edit((catalog) {
        _requireExtensionProfile(catalog, profileId);
        final selections =
            catalog.profileExtensions.putIfAbsent(profileId, () => {});
        final own = selections[extension.id];
        final inherited = catalog.sharedExtensions.containsKey(extension.id) &&
            (own == null || own.enablementOnly);
        if (inherited && enabled) {
          selections.remove(extension.id);
          return;
        }
        final current = own?.enablementOnly == false ? own! : extension;
        _putExtension(
            selections,
            current.withState(
              disabled: !enabled,
              applicationScoped: false,
              enablementOnly: inherited,
            ));
      });

  Future<void> setExtensionShared(
    String profileId,
    ProfileExtensionSelection extension,
    bool shared,
  ) =>
      _edit((catalog) {
        _requireExtensionProfile(catalog, profileId);
        if (pinnedBuiltinExtensionVersions.containsKey(extension.id)) {
          throw const FormatException('内置扩展已作为内置资源提供给各档案。');
        }
        final selections =
            catalog.profileExtensions.putIfAbsent(profileId, () => {});
        final own = selections[extension.id];
        if (shared) {
          final chosen = (own ?? extension).withState(enablementOnly: false);
          _putExtension(selections, chosen.withState(applicationScoped: false));
          _putExtension(
              catalog.sharedExtensions,
              chosen.withState(
                applicationScoped: true,
                disabled: false,
              ));
        } else if (catalog.sharedExtensions.remove(extension.id)
            case final previous?) {
          final independent = previous.withState(applicationScoped: false);
          for (final id in {UserDataProfile.defaultId, profileId}) {
            final target = catalog.profileExtensions.putIfAbsent(id, () => {});
            final own = target[extension.id];
            if (own == null || own.enablementOnly) {
              _putExtension(
                  target, independent.withState(disabled: own?.disabled));
            }
          }
        }
      });

  /// Retain portable requirements for packages that are absent from this machine.
  Future<void> importExtensions(String profileId, String contents) {
    if (contents.length > 256 * 1024) {
      throw const FormatException('扩展清单超过 256 KiB。');
    }
    final incoming = parseProfileExtensionSelections(jsonDecode(contents));
    return _edit((catalog) {
      _requireExtensionProfile(catalog, profileId);
      final selections =
          catalog.profileExtensions.putIfAbsent(profileId, () => {});
      for (final entry in incoming.values) {
        _putExtension(selections, entry.withState(applicationScoped: false));
        if (entry.applicationScoped &&
            !pinnedBuiltinExtensionVersions.containsKey(entry.id)) {
          _putExtension(
              catalog.sharedExtensions, entry.withState(disabled: false));
        }
      }
    });
  }

  void _requireExtensionProfile(_ProfileCatalog catalog, String id) {
    if (_resolve(catalog, id).id != id) {
      throw const FormatException('配置档案已移除。');
    }
  }

  void _putExtension(
    Map<String, ProfileExtensionSelection> selections,
    ProfileExtensionSelection extension,
  ) {
    if (selections.length >= maxProfileExtensionSelections &&
        !selections.containsKey(extension.id)) {
      throw const FormatException('档案扩展清单已达上限。');
    }
    selections[extension.id] = extension;
  }

  Future<void> remove(String id) async {
    if (id == UserDataProfile.defaultId) {
      throw const FormatException('无法删除默认配置档案。');
    }
    await _edit((catalog) {
      final profiles = catalog.profiles;
      final index = profiles.indexWhere((row) => row.id == id);
      if (index == -1) throw const FormatException('配置档案已移除。');
      if (profiles[index].isTemporary) {
        throw const FormatException('请关闭使用该临时档案的窗口。');
      }
      profiles.removeAt(index);
      catalog.profileExtensions.remove(id);
      catalog.workspaces.updateAll(
        (_, profile) => profile == id ? UserDataProfile.defaultId : profile,
      );
    });
  }

  Future<UserDataProfile> createTemporary(String sessionPath) =>
      _edit((catalog) {
        final suffix = RegExp(r'^Temp (\d+)$');
        var last = 0;
        for (final profile in catalog.profiles) {
          final match = suffix.firstMatch(profile.name);
          if (match != null) last = max(last, int.tryParse(match[1]!) ?? 0);
        }
        final profile = _named(
          _newId(),
          'Temp ${last + 1}',
          UserDataProfile.defaultIcon,
          isTemporary: true,
        );
        catalog.profiles.add(profile);
        catalog.temporaryWindows[profile.id] = {p.canonicalize(sessionPath)};
        return profile;
      });

  /// Reserve an inherited temporary profile before launching its next owner.
  Future<void> reserveTemporaryWindow(String id, String sessionPath) async {
    if (id == UserDataProfile.defaultId) return;
    final owner = p.canonicalize(sessionPath);
    final owners = (await _readCatalog()).temporaryWindows[id];
    if (owners == null || owners.isEmpty || owners.contains(owner)) return;
    await _edit((catalog) {
      final windows = catalog.temporaryWindows[id];
      if (windows != null && windows.isNotEmpty) windows.add(owner);
    });
  }

  /// Retire unowned profiles before touching their files. Empty owner records
  /// remain available for cleanup retries if deleting a directory fails.
  Future<void> releaseTemporaryWindows(
    String sessionPath, {
    String? keepProfileId,
  }) async {
    final owner = p.canonicalize(sessionPath);
    final current = (await _readCatalog()).temporaryWindows;
    if (!current.entries.any((entry) =>
        entry.value.isEmpty ||
        (entry.key != keepProfileId && entry.value.contains(owner)))) {
      return;
    }
    final retired = await _edit((catalog) {
      for (final entry in catalog.temporaryWindows.entries) {
        if (entry.key != keepProfileId) entry.value.remove(owner);
      }
      return [
        for (final entry in catalog.temporaryWindows.entries)
          if (entry.value.isEmpty) entry.key,
      ];
    });
    for (final id in retired) {
      await _deleteTemporaryResources(id);
      await _edit((catalog) {
        catalog.profiles.removeWhere((profile) => profile.id == id);
        catalog.temporaryWindows.remove(id);
        catalog.profileExtensions.remove(id);
      });
    }
  }

  Future<void> _deleteTemporaryResources(String id) async {
    final root = Directory(p.join(defaultProfile.location, 'profiles'));
    final resource = Directory(p.join(root.path, id));
    try {
      final type =
          await FileSystemEntity.type(resource.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) return;
      final resolvedRoot = await root.resolveSymbolicLinks();
      final resolvedPath = await resource.resolveSymbolicLinks();
      if (!_validId.hasMatch(id) ||
          type != FileSystemEntityType.directory ||
          !p.isWithin(resolvedRoot, resolvedPath)) {
        throw FileSystemException('无法清理临时配置档案的资源目录', resource.path);
      }
      await resource.delete(recursive: true);
    } on PathNotFoundException {
      // Another window may already have cleaned up this retired directory.
    }
  }

  UserDataProfile _named(
    String id,
    String name,
    String icon, {
    bool isTemporary = false,
    Set<ProfileResource> useDefaultResources = const {},
  }) =>
      UserDataProfile.named(
        id: id,
        name: name,
        icon: icon,
        location: p.join(defaultProfile.location, 'profiles', id),
        defaultLocation: defaultProfile.location,
        isTemporary: isTemporary,
        useDefaultResources: Set.unmodifiable(useDefaultResources),
      );

  String _newId() {
    final random = Random.secure();
    return List.generate(
            16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<_ProfileCatalog> _readCatalog() async {
    if (!await _file.exists()) {
      return (
        profiles: <UserDataProfile>[],
        workspaces: <String, String>{},
        temporaryWindows: <String, Set<String>>{},
        profileExtensions: <String, Map<String, ProfileExtensionSelection>>{},
        sharedExtensions: <String, ProfileExtensionSelection>{},
      );
    }
    final data = jsonDecode(await _file.readAsString());
    if (data case {'version': _version, 'profiles': final List rows}) {
      final profiles = <UserDataProfile>[];
      final ids = <String>{};
      final names = {defaultProfile.name};
      for (final row in rows) {
        if (row
            case {
              'id': final String id,
              'name': final String name,
              'icon': final String icon
            }
            when _validId.hasMatch(id) &&
                name.trim().isNotEmpty &&
                ids.add(id) &&
                names.add(name)) {
          final flags = row['useDefaultFlags'];
          if (flags != null && flags is! Map<String, dynamic>) {
            throw const FormatException('配置档案资源共享标记格式无效。');
          }
          final resources = <ProfileResource>{};
          if (flags is Map<String, dynamic>) {
            for (final resource in ProfileResource.values) {
              final flag = flags[resource.name];
              if (flag == true) {
                resources.add(resource);
              } else if (flag != null && flag != false) {
                throw const FormatException('配置档案资源共享标记必须为布尔值。');
              }
            }
          }
          profiles.add(_named(
            id,
            name,
            icon,
            isTemporary: row['temporary'] == true,
            useDefaultResources: resources,
          ));
        } else {
          throw const FormatException('配置档案登记表包含无效或重复的档案。');
        }
      }
      final workspaces = <String, String>{};
      final raw = data['workspaces'];
      if (raw != null) {
        if (raw is! Map<String, dynamic>) {
          throw const FormatException('工作区配置档案关联格式无效。');
        }
        for (final entry in raw.entries) {
          if (entry.value case final String id
              when id == UserDataProfile.defaultId || _validId.hasMatch(id)) {
            workspaces[entry.key] = id;
          } else {
            throw const FormatException('工作区配置档案关联格式无效。');
          }
        }
      }
      final temporaryWindows = <String, Set<String>>{};
      final rawWindows = data['temporaryWindows'];
      if (rawWindows != null) {
        if (rawWindows is! Map<String, dynamic>) {
          throw const FormatException('临时配置档案窗口格式无效。');
        }
        for (final entry in rawWindows.entries) {
          if (entry.value case final List values
              when values.every((value) => value is String)) {
            temporaryWindows[entry.key] = values.cast<String>().toSet();
          } else {
            throw const FormatException('临时配置档案窗口格式无效。');
          }
        }
      }
      final temporaryIds = {
        for (final profile in profiles)
          if (profile.isTemporary) profile.id,
      };
      if (temporaryIds.length != temporaryWindows.length ||
          !temporaryIds.containsAll(temporaryWindows.keys)) {
        throw const FormatException('临时配置档案与所属窗口不一致。');
      }
      final profileExtensions =
          <String, Map<String, ProfileExtensionSelection>>{};
      final sharedExtensions = <String, ProfileExtensionSelection>{};
      final extensions = data['profileExtensions'];
      if (extensions != null) {
        if (extensions is! Map<String, Object?>) {
          throw const FormatException('档案扩展登记格式无效。');
        }
        final byProfile = extensions['byProfile'];
        if (byProfile != null) {
          if (byProfile is! Map<String, Object?>) {
            throw const FormatException('档案扩展登记格式无效。');
          }
          for (final entry in byProfile.entries) {
            if (entry.key == UserDataProfile.defaultId ||
                ids.contains(entry.key)) {
              profileExtensions[entry.key] =
                  parseProfileExtensionSelections(entry.value, catalog: true);
            }
          }
        }
        if (extensions['shared'] case final Object shared) {
          sharedExtensions.addAll(parseProfileExtensionSelections(shared));
        }
      }
      return (
        profiles: profiles,
        workspaces: workspaces,
        temporaryWindows: temporaryWindows,
        profileExtensions: profileExtensions,
        sharedExtensions: sharedExtensions,
      );
    }
    throw const FormatException('配置档案登记表格式无效。');
  }

  Future<T> _edit<T>(T Function(_ProfileCatalog) change) async {
    final key = _file.path;
    final previous = _pendingWrites[key];
    final completed = Completer<void>();
    _pendingWrites[key] = completed.future;
    try {
      await previous;
      await _file.parent.create(recursive: true);
      final lock = await File('$key.lock').open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.blockingExclusive);
        final catalog = await _readCatalog();
        final result = change(catalog);
        final temporary = File('$key.tmp');
        await temporary.writeAsString(
          jsonEncode({
            'version': _version,
            'profiles': [
              for (final row in catalog.profiles)
                {
                  'id': row.id,
                  'name': row.name,
                  'icon': row.icon,
                  if (row.isTemporary) 'temporary': true,
                  if (row.useDefaultResources.isNotEmpty)
                    'useDefaultFlags': {
                      for (final resource in ProfileResource.values)
                        if (row.useDefaultResources.contains(resource))
                          resource.name: true,
                    },
                },
            ],
            if (catalog.profileExtensions.isNotEmpty ||
                catalog.sharedExtensions.isNotEmpty)
              'profileExtensions': {
                'byProfile': {
                  for (final entry in catalog.profileExtensions.entries)
                    if (entry.value.isNotEmpty)
                      entry.key: entry.value.values
                          .map((row) => row.toJson(catalog: true))
                          .toList(),
                },
                'shared': catalog.sharedExtensions.values
                    .map((row) => row.toJson())
                    .toList(),
              },
            if (catalog.workspaces.isNotEmpty) 'workspaces': catalog.workspaces,
            if (catalog.temporaryWindows.isNotEmpty)
              'temporaryWindows': {
                for (final entry in catalog.temporaryWindows.entries)
                  entry.key: entry.value.toList(),
              },
          }),
          flush: true,
        );
        await temporary.rename(key);
        return result;
      } finally {
        await lock.close();
      }
    } finally {
      completed.complete();
      if (identical(_pendingWrites[key], completed.future)) {
        _pendingWrites.remove(key);
      }
    }
  }
}
