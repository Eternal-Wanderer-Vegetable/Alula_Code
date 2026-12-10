import 'package:integration_test/integration_test.dart';

import '../test/parity_cfg_15_shared_profile_setting_test.dart' as profile;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  profile.profileSettingsTests(desktop: true);
}
