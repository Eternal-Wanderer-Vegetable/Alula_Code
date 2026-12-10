import 'package:alula_app/workbench/profile_import_payload.dart';
import 'package:alula_app/workbench/user_data_profile.dart';

const recoveryProfileName = 'Recoverable Import';
const incomingSettings = '{"editor.fontSize":27}';
const incomingKeys =
    '[{"key":"f8","command":"editor.action.insertFinalNewLine"}]';
const incomingTasks = '{"version":"2.0.0","tasks":[{"label":"imported"}]}';
const selectedRecoveryResources = {
  ProfileResource.settings,
  ProfileResource.keybindings,
};

const recoveryPayload = ProfileImportPayload(
  name: recoveryProfileName,
  icon: 'book',
  resources: {
    ProfileResource.settings,
    ProfileResource.keybindings,
    ProfileResource.tasks,
  },
  documents: {
    ProfileResource.settings: incomingSettings,
    ProfileResource.keybindings: incomingKeys,
    ProfileResource.tasks: incomingTasks,
  },
  snippets: {},
  uiState: {},
  extensions: {},
  unknownFields: [],
);
