import 'package:path/path.dart' as p;

import '../configuration/configuration_layers.dart';
import '../configuration/configuration_policy.dart';
import '../workspace/local_file_uri.dart';
import 'workspace_state.dart';

/// Settings read for the current workspace. Folder selection is per query.
class WorkspaceConfiguration {
  const WorkspaceConfiguration({
    required this.roots,
    this.user = const {},
    this.workspace = const {},
    this.folders = const {},
    this.workspaceTrusted = true,
    this.readPolicy = readDesktopConfigurationPolicy,
    this.sharedUserOverrides,
  });

  final WorkspaceRoots roots;
  final Map<String, Object?> user;
  final Map<String, Object?> workspace;
  final Map<String, Map<String, Object?>> folders;
  final bool workspaceTrusted;
  final ConfigurationPolicyReader readPolicy;
  final SharedUserOverrides? sharedUserOverrides;

  ConfigurationLayers forUser() => ConfigurationLayers(
        user: user,
        readPolicy: readPolicy,
        sharedUserOverrides: sharedUserOverrides,
      );

  ConfigurationLayers forResource([String? resourceUri]) {
    if (!roots.isUntitled && roots.primary != null) {
      // A directly opened folder provides the workspace layer for the window.
      return ConfigurationLayers(
        user: user,
        sharedUserOverrides: sharedUserOverrides,
        workspace: folders[roots.primary] ?? const {},
        workspaceTrusted: workspaceTrusted,
        readPolicy: readPolicy,
      );
    }

    return ConfigurationLayers(
      user: user,
      sharedUserOverrides: sharedUserOverrides,
      workspace: workspace,
      folder: folders[rootForResource(resourceUri)] ?? const {},
      workspaceTrusted: workspaceTrusted,
      readPolicy: readPolicy,
    );
  }

  String? rootForResource(String? resourceUri) {
    if (resourceUri == null) return null;
    try {
      final path = localPathFromFileUri(resourceUri);
      return p.isAbsolute(path) ? containingWorkspaceRoot(roots, path) : null;
    } on FormatException {
      return null;
    }
  }
}
