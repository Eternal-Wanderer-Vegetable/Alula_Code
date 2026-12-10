import 'dart:io';

import 'package:path/path.dart' as p;

enum ProfileResource {
  settings('设置'),
  keybindings('键位'),
  snippets('片段'),
  tasks('任务'),
  globalState('界面状态'),
  extensions('扩展');

  const ProfileResource(this.label);

  final String label;
}

enum ProfileCopyChoice {
  copy('复制'),
  inherit('使用默认档案'),
  empty('留空');

  const ProfileCopyChoice(this.label);

  final String label;
}

/// The default profile adopts the existing user data directory in place.
class UserDataProfile {
  const UserDataProfile.defaultProfile(this.location)
      : id = defaultId,
        name = '默认',
        icon = defaultIcon,
        isTemporary = false,
        useDefaultResources = const {},
        _defaultLocation = location;

  const UserDataProfile.named({
    required this.id,
    required this.name,
    required this.icon,
    required this.location,
    String? defaultLocation,
    this.isTemporary = false,
    this.useDefaultResources = const {},
  }) : _defaultLocation = defaultLocation ?? location;

  factory UserDataProfile.currentDefault() {
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return UserDataProfile.defaultProfile('$home/.alula');
  }

  static const defaultId = '__default__profile__';
  static const defaultIcon = 'settings-view-bar-icon';
  final String id;
  final String name;
  final String icon;
  final String location;
  final bool isTemporary;
  final Set<ProfileResource> useDefaultResources;
  final String _defaultLocation;

  bool get isDefault => id == defaultId;
  String _resourceDirectory(ProfileResource resource) =>
      useDefaultResources.contains(resource) ? _defaultLocation : location;

  String get settingsPath =>
      p.join(_resourceDirectory(ProfileResource.settings), 'settings.json');
  String get keybindingsPath => p.join(
      _resourceDirectory(ProfileResource.keybindings), 'keybindings.json');
  String get snippetsDirectory =>
      p.join(_resourceDirectory(ProfileResource.snippets), 'snippets');
  String get tasksPath =>
      p.join(_resourceDirectory(ProfileResource.tasks), 'tasks.json');
  String get uiStatePath =>
      p.join(_resourceDirectory(ProfileResource.globalState), 'ui-state.json');
  String get sessionPath => p.join(location, 'session.json');
}
