import 'package:integration_test/integration_test.dart';

import '../test/parity_cfg_14_profile_copy_test.dart' as profile_copy;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  profile_copy.profileCopyTests(desktop: true);
}
