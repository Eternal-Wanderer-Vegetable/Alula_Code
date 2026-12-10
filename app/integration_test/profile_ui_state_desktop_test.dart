import 'package:integration_test/integration_test.dart';

import '../test/parity_cfg_15_profile_ui_state_test.dart' as state;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  state.profileUiStateTests(desktop: true);
}
