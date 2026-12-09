import 'dart:io';

import 'package:path/path.dart' as p;

/// The default profile adopts the existing user data directory in place.
class UserDataProfile {
  const UserDataProfile.defaultProfile(this.location);

  factory UserDataProfile.currentDefault() {
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return UserDataProfile.defaultProfile('$home/.alula');
  }

  static const defaultId = '__default__profile__';
  final String location;

  String get settingsPath => p.join(location, 'settings.json');
  String get keybindingsPath => p.join(location, 'keybindings.json');
  String get sessionPath => p.join(location, 'session.json');
}
