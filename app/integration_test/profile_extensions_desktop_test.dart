import 'package:integration_test/integration_test.dart';

import '../test/parity_cfg_15_profile_extensions_test.dart' as extensions;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  extensions.profileExtensionsTests(desktop: true);
}
