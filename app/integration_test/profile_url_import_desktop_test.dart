import 'package:integration_test/integration_test.dart';

import '../test/parity_cfg_16_profile_url_import_test.dart' as profiles;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  profiles.profileUrlImportTests(desktop: true);
}
