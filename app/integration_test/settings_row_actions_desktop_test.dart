import 'package:integration_test/integration_test.dart';

import '../test/parity_cfg_02_settings_row_actions_test.dart' as row_actions;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  row_actions.settingsRowActionsTests(nativeClipboard: true);
}
