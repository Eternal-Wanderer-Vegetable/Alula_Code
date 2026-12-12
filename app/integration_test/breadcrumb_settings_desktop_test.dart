import 'package:integration_test/integration_test.dart';

import '../test/parity_cfg_07_breadcrumb_presentation_test.dart';
import '../test/parity_cfg_07_breadcrumb_settings_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  breadcrumbSettingsTests(native: true);
  breadcrumbPresentationTests(native: true);
}
