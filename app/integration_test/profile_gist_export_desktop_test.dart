import 'package:integration_test/integration_test.dart';

import '../test/parity_cfg_16_profile_gist_export_test.dart' as gist;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  gist.profileGistExportTests();
}
