import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'user_data_profile.dart';

String workspaceProfileKey(String path, {required bool workspaceFile}) =>
    '${workspaceFile ? 'workspace' : 'folder'}:${p.canonicalize(path)}';

typedef _ProfileCatalog = ({
  List<UserDataProfile> named,
  Map<String, String> workspaces,
});

class UserDataProfileStore {
  UserDataProfileStore(this.defaultProfile)
      : _file = File(p.join(defaultProfile.location, 'profiles.json')).absolute;

  static const _version = 1;
  static final _validId = RegExp(r'^[0-9a-f]{32}$');
  static final _pendingWrites = <String, Future<void>>{};
  final UserDataProfile defaultProfile;
  final File _file;

  Future<List<UserDataProfile>> load() async {
    final named = (await _readCatalog()).named;
    named.sort((a, b) => a.name.compareTo(b.name));
    return [defaultProfile, ...named];
  }

  UserDataProfile _resolve(_ProfileCatalog catalog, String? id) =>
      catalog.named.where((profile) => profile.id == id).firstOrNull ??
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
    if (inherited.isDefault) return inherited;
    return _edit((catalog) {
      final associatedId = catalog.workspaces[workspace];
      if (associatedId != null) return _resolve(catalog, associatedId);
      final profile = _resolve(catalog, inheritedId);
      if (!profile.isDefault) catalog.workspaces[workspace] = profile.id;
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
        if (profileId != UserDataProfile.defaultId &&
            _resolve(catalog, profileId).id != profileId) {
          throw const FormatException('配置档案已移除。');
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
  }) {
    final effectiveName = name.trim();
    if (effectiveName.isEmpty) {
      throw const FormatException('请输入配置档案名称。');
    }
    if (id == UserDataProfile.defaultId) {
      throw const FormatException('无法修改默认配置档案。');
    }
    return _edit((catalog) {
      final profiles = catalog.named;
      if (effectiveName == defaultProfile.name ||
          profiles.any((row) => row.id != id && row.name == effectiveName)) {
        throw FormatException('配置档案「$effectiveName」已存在。');
      }
      if (id == null) {
        final created = _named(_newId(), effectiveName, icon);
        profiles.add(created);
        return created;
      }
      final index = profiles.indexWhere((row) => row.id == id);
      if (index == -1) throw const FormatException('配置档案已移除。');
      final updated = _named(id, effectiveName, icon);
      profiles[index] = updated;
      return updated;
    });
  }

  Future<void> remove(String id) async {
    if (id == UserDataProfile.defaultId) {
      throw const FormatException('无法删除默认配置档案。');
    }
    await _edit((catalog) {
      final profiles = catalog.named;
      final index = profiles.indexWhere((row) => row.id == id);
      if (index == -1) throw const FormatException('配置档案已移除。');
      profiles.removeAt(index);
      catalog.workspaces.updateAll(
        (_, profile) => profile == id ? UserDataProfile.defaultId : profile,
      );
    });
  }

  UserDataProfile _named(String id, String name, String icon) =>
      UserDataProfile.named(
        id: id,
        name: name,
        icon: icon,
        location: p.join(defaultProfile.location, 'profiles', id),
      );

  String _newId() {
    final random = Random.secure();
    return List.generate(
            16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<_ProfileCatalog> _readCatalog() async {
    if (!await _file.exists()) {
      return (named: <UserDataProfile>[], workspaces: <String, String>{});
    }
    final data = jsonDecode(await _file.readAsString());
    if (data case {'version': _version, 'profiles': final List rows}) {
      final named = <UserDataProfile>[];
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
          named.add(_named(id, name, icon));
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
      return (named: named, workspaces: workspaces);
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
              for (final row in catalog.named)
                {'id': row.id, 'name': row.name, 'icon': row.icon},
            ],
            if (catalog.workspaces.isNotEmpty) 'workspaces': catalog.workspaces,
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
