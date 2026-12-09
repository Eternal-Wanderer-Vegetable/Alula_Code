import 'dart:io';

import 'package:path/path.dart' as p;

/// The default profile adopts the existing user data directory in place.
class UserDataProfile {
  const UserDataProfile.defaultProfile(this.location)
      : id = defaultId,
        name = '默认',
        icon = defaultIcon,
        isTemporary = false;

  const UserDataProfile.named({
    required this.id,
    required this.name,
    required this.icon,
    required this.location,
    this.isTemporary = false,
  });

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

  bool get isDefault => id == defaultId;
  String get settingsPath => p.join(location, 'settings.json');
  String get keybindingsPath => p.join(location, 'keybindings.json');
  String get sessionPath => p.join(location, 'session.json');
}
