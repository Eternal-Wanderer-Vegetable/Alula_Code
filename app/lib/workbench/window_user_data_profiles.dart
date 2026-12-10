import 'dart:io';

import 'user_data_profile.dart';
import 'user_data_profile_store.dart';

/// The selected profile belongs to this window's recovery journal. The
/// journal itself stays at the same path when the window changes profile.
class WindowUserDataProfiles {
  WindowUserDataProfiles._(
      this.store, this._current, this._selection, this._sessionPath);

  final UserDataProfileStore store;
  UserDataProfile _current;
  UserDataProfile get current => _current;

  /// Updates resource references without changing the window's selected ID.
  void updateCurrent(UserDataProfile profile) {
    if (profile.id == _current.id) _current = profile;
  }

  final File _selection;
  final String _sessionPath;

  static Future<WindowUserDataProfiles> load(
    UserDataProfileStore store,
    String sessionPath, {
    String? workspace,
  }) async {
    final selection = selectionFile(sessionPath);
    var profile = store.defaultProfile;
    try {
      final id = await _readSelection(selection);
      if (workspace != null) {
        profile = await store.resolveWorkspace(workspace, inheritedId: id);
      } else if (id != null && id != UserDataProfile.defaultId) {
        profile = await store.resolveProfile(id);
      }
    } on Exception {
      // A missing or damaged catalog must leave the default window usable.
      // Opening Profiles reports the catalog error and allows retry.
    }
    try {
      if (profile.isTemporary) {
        await store.reserveTemporaryWindow(profile.id, sessionPath);
      }
      await store.releaseTemporaryWindows(
        sessionPath,
        keepProfileId: profile.id,
      );
    } on Exception catch (error) {
      stderr.writeln('无法更新临时档案的窗口记录：$error');
    }
    return WindowUserDataProfiles._(store, profile, selection, sessionPath);
  }

  /// Called after the workbench saves its recovery journal. If a replacement
  /// process fails to launch, put the previous selection back for the next boot.
  Future<void> activate(
    String id,
    Future<void> Function() restart, {
    String? workspace,
  }) async {
    if (id == current.id) return;
    if (workspace != null) {
      final previous = await store.setWorkspaceProfile(workspace, id);
      try {
        await restart();
      } catch (_) {
        await store.setWorkspaceProfile(workspace, previous, ifCurrent: id);
        rethrow;
      }
      return;
    }
    if (id != UserDataProfile.defaultId &&
        (await store.resolveProfile(id)).id != id) {
      throw const FormatException('配置档案已移除。');
    }
    final previous = await _readSelection(_selection);
    await _writeSelection(id);
    try {
      await restart();
    } catch (_) {
      if (await _readSelection(_selection) == id) {
        if (previous == null) {
          await _selection.delete();
        } else {
          await _writeSelection(previous);
        }
      }
      rethrow;
    }
  }

  Future<void> closeTemporaryWindow() async {
    if (current.isTemporary) await store.releaseTemporaryWindows(_sessionPath);
  }

  static File selectionFile(String sessionPath) => File('$sessionPath.profile');

  static Future<String?> _readSelection(File file) async {
    try {
      return await file.readAsString();
    } on PathNotFoundException {
      return null;
    }
  }

  Future<void> _writeSelection(String id) async {
    final temporary = File('${_selection.path}.tmp');
    await temporary.writeAsString(id, flush: true);
    await temporary.rename(_selection.path);
  }
}
