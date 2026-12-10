import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../configuration/settings_metadata.dart';
import 'jsonc.dart';
import 'jsonc_edit.dart';
import 'pinned_builtin_extensions.dart';
import 'profile_extension_state.dart';
import 'profile_import_files.dart';
import 'profile_import_payload.dart';
import 'profile_import_progress.dart';
import 'profile_ui_state.dart';
import 'user_data_profile.dart';

String workspaceProfileKey(String path, {required bool workspaceFile}) =>
    '${workspaceFile ? 'workspace' : 'folder'}:${p.canonicalize(path)}';

typedef _ProfileCatalog = ({
  List<UserDataProfile> profiles,
  Map<String, String> workspaces,
  Map<String, Set<String>> temporaryWindows,
  Map<String, Map<String, ProfileExtensionSelection>> profileExtensions,
  Map<String, ProfileExtensionSelection> sharedExtensions,
  String? lastImport,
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

  File get _importMarker => File('${_file.path}.import');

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
      _checkNameAvailable(catalog, effectiveName, excludingId: id);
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

  /// Publishes the new profile only after its selected resources are ready.
  Future<UserDataProfile> copyProfile({
    required String sourceId,
    required String name,
    required String icon,
    required Map<ProfileResource, ProfileCopyChoice> choices,
  }) {
    final effectiveName = name.trim();
    if (effectiveName.isEmpty) {
      throw const FormatException('请输入配置档案名称。');
    }
    final selection = Map.of(choices);
    Directory? unpublished;
    return _edit((catalog) async {
      _checkNameAvailable(catalog, effectiveName);
      final source = _resolve(catalog, sourceId);
      if (source.id != sourceId) {
        throw const FormatException('复制来源的配置档案已移除。');
      }
      final created = _named(
        _newId(),
        effectiveName,
        icon,
        useDefaultResources: {
          for (final entry in selection.entries)
            if (entry.value == ProfileCopyChoice.inherit) entry.key,
        },
      );
      final copies = {
        for (final entry in selection.entries)
          if (entry.value == ProfileCopyChoice.copy) entry.key,
      };
      if (copies.remove(ProfileResource.extensions)) {
        final owner = _extensionOwnerId(catalog, source.id);
        final extensions = catalog.profileExtensions[owner];
        if (extensions != null && extensions.isNotEmpty) {
          catalog.profileExtensions[created.id] = Map.of(extensions);
        }
      }
      if (copies.isNotEmpty) {
        final root = Directory(p.dirname(created.location));
        await root.create(recursive: true);
        final staging = await root.createTemp('.copy-');
        unpublished = staging;
        for (final resource in copies) {
          if (resource == ProfileResource.snippets) {
            await _copyProfileSnippets(source.snippetsDirectory, staging);
          } else {
            final path = switch (resource) {
              ProfileResource.settings => source.settingsPath,
              ProfileResource.keybindings => source.keybindingsPath,
              ProfileResource.tasks => source.tasksPath,
              ProfileResource.globalState => source.uiStatePath,
              ProfileResource.snippets ||
              ProfileResource.extensions =>
                throw StateError('Expected a profile file.'),
            };
            await _copyProfileFile(path, staging);
          }
        }
        if (await FileSystemEntity.type(created.location, followLinks: false) !=
            FileSystemEntityType.notFound) {
          throw const FormatException('配置档案资源目录已存在。');
        }
        unpublished = await staging.rename(created.location);
      }
      catalog.profiles.add(created);
      return created;
    }, rollback: () async {
      if (unpublished case final directory?) {
        final root = Directory(p.join(defaultProfile.location, 'profiles'));
        final resolvedRoot = await root.resolveSymbolicLinks();
        final resolvedPath = await directory.resolveSymbolicLinks();
        if (!p.isWithin(resolvedRoot, resolvedPath) ||
            await FileSystemEntity.type(directory.path, followLinks: false) !=
                FileSystemEntityType.directory) {
          throw FileSystemException('无法清理复制中的档案资源', directory.path);
        }
        await directory.delete(recursive: true);
      }
    });
  }

  void _checkNameAvailable(
    _ProfileCatalog catalog,
    String name, {
    String? excludingId,
  }) {
    if (name == defaultProfile.name ||
        catalog.profiles
            .any((row) => row.id != excludingId && row.name == name)) {
      throw FormatException('配置档案「$name」已存在。');
    }
  }

  Future<void> _copyProfileFile(String path, Directory destination) async {
    final type = await FileSystemEntity.type(path);
    if (type == FileSystemEntityType.notFound) return;
    if (type != FileSystemEntityType.file) {
      throw FileSystemException('配置档案资源不是文件', path);
    }
    await File(path).copy(p.join(destination.path, p.basename(path)));
  }

  Future<void> _copyProfileSnippets(String path, Directory destination) async {
    final type = await FileSystemEntity.type(path);
    if (type == FileSystemEntityType.notFound) return;
    if (type != FileSystemEntityType.directory) {
      throw FileSystemException('配置档案片段资源不是目录', path);
    }
    final snippets = Directory(p.join(destination.path, p.basename(path)));
    await snippets.create();
    await for (final entry in Directory(path).list(followLinks: false)) {
      if (const {'.json', '.code-snippets'}.contains(p.extension(entry.path))) {
        await _copyProfileFile(entry.path, snippets);
      }
    }
  }

  Future<UserDataProfile> importCodeProfile(
    ProfileImportPayload payload, {
    required String name,
    required Set<ProfileResource> selected,
    String? replaceId,
    void Function(ProfileImportProgress)? onProgress,
  }) async {
    void report(ProfileImportProgress value) => onProgress?.call(value);

    report((phase: ProfileImportPhase.confirmation, resource: null));
    final effectiveName = name.trim();
    if (effectiveName.isEmpty || effectiveName.length > 256) {
      throw const FormatException('请输入有效的配置档案名称。');
    }
    final choices = selected.intersection(payload.resources);
    final token = _newId();
    ProfileImportFiles? transaction;
    return _edit(
        (catalog) async {
          UserDataProfile? existing;
          if (replaceId == null) {
            _checkNameAvailable(catalog, effectiveName);
          } else {
            existing = _resolve(catalog, replaceId);
            if (existing.id != replaceId ||
                existing.name != effectiveName ||
                existing.isDefault ||
                existing.isTemporary) {
              throw const FormatException('要更新的命名档案已变化，请重新选择。');
            }
          }
          final resourceInheritance =
              existing?.useDefaultResources ?? const <ProfileResource>{};
          final apply = choices.difference(resourceInheritance);
          if (apply.isEmpty) {
            throw const FormatException('请选择至少一项可导入的资源。');
          }
          final target = _named(
            existing?.id ?? _newId(),
            effectiveName,
            payload.icon ?? existing?.icon ?? UserDataProfile.defaultIcon,
            useDefaultResources: resourceInheritance,
          );
          final files = <String, String>{};
          if ((
            apply.contains(ProfileResource.settings),
            payload.documents[ProfileResource.settings]
          )
              case (true, final settings?)) {
            report(
                (phase: ProfileImportPhase.prepare, resource: 'settings.json'));
            files['settings.json'] =
                await _importSettings(settings, target.settingsPath);
          }
          if ((
            apply.contains(ProfileResource.keybindings),
            payload.documents[ProfileResource.keybindings]
          )
              case (true, final keybindings?)) {
            files['keybindings.json'] = keybindings;
          }
          if ((
            apply.contains(ProfileResource.tasks),
            payload.documents[ProfileResource.tasks]
          )
              case (true, final tasks?)) {
            files['tasks.json'] = tasks;
          }
          if (apply.contains(ProfileResource.snippets)) {
            for (final MapEntry(:key, :value) in payload.snippets.entries) {
              if (p.basename(key) != key) {
                throw const FormatException('导入片段路径必须使用文件名。');
              }
              files[p.join('snippets', key)] = value;
            }
          }
          if (apply.contains(ProfileResource.globalState) &&
              payload.uiState.isNotEmpty) {
            report(
                (phase: ProfileImportPhase.prepare, resource: 'ui-state.json'));
            final type = await FileSystemEntity.type(target.uiStatePath,
                followLinks: false);
            if (type != FileSystemEntityType.file &&
                type != FileSystemEntityType.notFound) {
              throw FileSystemException('档案界面状态目标不是普通文件', target.uiStatePath);
            }
            final storage =
                ProfileUiStateFile(target.uiStatePath).read() ?? const {};
            final content = jsonEncode({
              'version': 1,
              'storage': {...storage, ...payload.uiState},
            });
            if (utf8.encode(content).length > 64 * 1024) {
              throw const FormatException('档案界面状态文件超过 64 KiB。');
            }
            files['ui-state.json'] = content;
          }
          if (apply.contains(ProfileResource.extensions)) {
            report((phase: ProfileImportPhase.prepare, resource: '扩展清单'));
            _applyExtensionSelections(catalog, target.id, payload.extensions);
          }

          final pending = ProfileImportFiles(
            target.location,
            token: token,
            marker: _importMarker,
            progress: report,
          );
          transaction = pending;
          await pending.apply(files);
          if (existing == null) {
            catalog.profiles.add(target);
          } else {
            catalog.profiles[catalog.profiles
                .indexWhere((profile) => profile.id == target.id)] = target;
          }
          report((phase: ProfileImportPhase.catalog, resource: null));
          return target;
        },
        rollback: () async {
          await transaction?.rollback();
        },
        importToken: token,
        afterCommit: () async {
          report((phase: ProfileImportPhase.committed, resource: null));
          await transaction?.finish();
        });
  }

  Future<String> _importSettings(String incoming, String path) async {
    Map<String, Object?> parseSettings(String text) {
      if (text.trim().isEmpty) return {};
      final parsed = decodeJsonc(text);
      if (parsed is Map<String, Object?>) return parsed;
      throw const FormatException('档案设置正文必须为 JSON 对象。');
    }

    bool machine(String key) => const {
          'machine',
          'application-machine',
          'machine-overridable'
        }.contains(settingSchema(key)['scope']);

    var updated = incoming;
    for (final key in parseSettings(incoming).keys.where(machine)) {
      updated = JsoncPropertyEdit.remove([key]).apply(updated) ?? updated;
    }

    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return updated;
    if (type != FileSystemEntityType.file) {
      throw FileSystemException('档案设置目标不是普通文件', path);
    }
    final file = await File(path).open();
    try {
      const limit = 4 * 1024 * 1024;
      final bytes = await file.read(limit + 1);
      if (bytes.length > limit) {
        throw const FormatException('目标档案的设置文件超过 4 MiB。');
      }
      final existing = parseSettings(utf8.decode(bytes));
      for (final entry
          in existing.entries.where((entry) => machine(entry.key))) {
        updated =
            JsoncPropertyEdit.set([entry.key], entry.value).apply(updated) ??
                updated;
      }
    } finally {
      await file.close();
    }
    return updated;
  }

  String get localExtensionsDirectory =>
      p.join(defaultProfile.location, 'extensions');

  Future<ProfileExtensionState> loadExtensions(String profileId) async {
    final catalog = await _readCatalog();
    final owner = _extensionOwnerId(catalog, profileId);
    return ProfileExtensionState(
      Map.unmodifiable(catalog.profileExtensions[owner] ?? const {}),
      Map.unmodifiable(catalog.sharedExtensions),
    );
  }

  Future<void> setExtensionEnabled(
    String profileId,
    ProfileExtensionSelection extension,
    bool enabled,
  ) =>
      _edit((catalog) {
        final owner = _extensionOwnerId(catalog, profileId);
        final selections =
            catalog.profileExtensions.putIfAbsent(owner, () => {});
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
        final owner = _extensionOwnerId(catalog, profileId);
        if (pinnedBuiltinExtensionVersions.containsKey(extension.id)) {
          throw const FormatException('内置扩展已作为内置资源提供给各档案。');
        }
        final selections =
            catalog.profileExtensions.putIfAbsent(owner, () => {});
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
          for (final id in {UserDataProfile.defaultId, owner}) {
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
      _applyExtensionSelections(
          catalog, _extensionOwnerId(catalog, profileId), incoming);
    });
  }

  void _applyExtensionSelections(
    _ProfileCatalog catalog,
    String owner,
    Map<String, ProfileExtensionSelection> incoming,
  ) {
    final selections = catalog.profileExtensions.putIfAbsent(owner, () => {});
    for (final entry in incoming.values) {
      _putExtension(selections, entry.withState(applicationScoped: false));
      if (entry.applicationScoped &&
          !pinnedBuiltinExtensionVersions.containsKey(entry.id)) {
        _putExtension(
            catalog.sharedExtensions, entry.withState(disabled: false));
      }
    }
  }

  String _extensionOwnerId(_ProfileCatalog catalog, String id) {
    final profile = _resolve(catalog, id);
    if (profile.id != id) {
      throw const FormatException('配置档案已移除。');
    }
    return profile.useDefaultResources.contains(ProfileResource.extensions)
        ? UserDataProfile.defaultId
        : id;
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

  bool get _hasPendingImport =>
      FileSystemEntity.typeSync(_importMarker.path, followLinks: false) !=
      FileSystemEntityType.notFound;

  Future<_ProfileCatalog> _readCatalog() => _hasPendingImport
      ? _withCatalogLock(_readCatalogUnderLock)
      : _readCatalogFile();

  Future<_ProfileCatalog> _readCatalogUnderLock() {
    if (!_hasPendingImport) return _readCatalogFile();
    return _readCatalogFile().then((catalog) async {
      await ProfileImportFiles.recover(_importMarker,
          committed: catalog.lastImport);
      return catalog;
    });
  }

  Future<_ProfileCatalog> _readCatalogFile() async {
    if (!await _file.exists()) {
      return (
        profiles: <UserDataProfile>[],
        workspaces: <String, String>{},
        temporaryWindows: <String, Set<String>>{},
        profileExtensions: <String, Map<String, ProfileExtensionSelection>>{},
        sharedExtensions: <String, ProfileExtensionSelection>{},
        lastImport: null,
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
      final lastImport = data['lastProfileImport'];
      if (lastImport != null &&
          (lastImport is! String || !_validId.hasMatch(lastImport))) {
        throw const FormatException('档案导入提交记录格式无效。');
      }
      return (
        profiles: profiles,
        workspaces: workspaces,
        temporaryWindows: temporaryWindows,
        profileExtensions: profileExtensions,
        sharedExtensions: sharedExtensions,
        lastImport: lastImport as String?,
      );
    }
    throw const FormatException('配置档案登记表格式无效。');
  }

  Future<T> _edit<T>(
    FutureOr<T> Function(_ProfileCatalog) change, {
    Future<void> Function()? rollback,
    String? importToken,
    Future<void> Function()? afterCommit,
  }) =>
      _withCatalogLock(() async {
        final catalog = await _readCatalogUnderLock();
        final lastImport = importToken ?? catalog.lastImport;
        final T result;
        try {
          result = await change(catalog);
          final temporary = File('${_file.path}.tmp');
          await temporary.writeAsString(
            jsonEncode({
              'version': _version,
              if (lastImport != null) 'lastProfileImport': lastImport,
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
              if (catalog.workspaces.isNotEmpty)
                'workspaces': catalog.workspaces,
              if (catalog.temporaryWindows.isNotEmpty)
                'temporaryWindows': {
                  for (final entry in catalog.temporaryWindows.entries)
                    entry.key: entry.value.toList(),
                },
            }),
            flush: true,
          );
          await temporary.rename(_file.path);
        } catch (_) {
          await rollback?.call();
          rethrow;
        }
        if (afterCommit != null) await afterCommit();
        return result;
      });

  Future<T> _withCatalogLock<T>(Future<T> Function() action) async {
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
        return await action();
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
