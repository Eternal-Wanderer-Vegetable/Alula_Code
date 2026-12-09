import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'user_data_profile.dart';

class UserDataProfileStore {
  UserDataProfileStore(this.defaultProfile)
      : _file = File(p.join(defaultProfile.location, 'profiles.json')).absolute;

  static const _version = 1;
  static final _validId = RegExp(r'^[0-9a-f]{32}$');
  static final _pendingWrites = <String, Future<void>>{};
  final UserDataProfile defaultProfile;
  final File _file;

  Future<List<UserDataProfile>> load() async {
    final named = await _readNamed();
    named.sort((a, b) => a.name.compareTo(b.name));
    return [defaultProfile, ...named];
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
    return _edit((profiles) {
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
    await _edit((profiles) {
      final index = profiles.indexWhere((row) => row.id == id);
      if (index == -1) throw const FormatException('配置档案已移除。');
      profiles.removeAt(index);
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

  Future<List<UserDataProfile>> _readNamed() async {
    if (!await _file.exists()) return [];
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
      return named;
    }
    throw const FormatException('配置档案登记表格式无效。');
  }

  Future<T> _edit<T>(T Function(List<UserDataProfile>) change) async {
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
        final named = await _readNamed();
        final result = change(named);
        final temporary = File('$key.tmp');
        await temporary.writeAsString(
          jsonEncode({
            'version': _version,
            'profiles': [
              for (final row in named)
                {'id': row.id, 'name': row.name, 'icon': row.icon},
            ],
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
