import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_09_generate_color_theme_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  generateColorThemeTests(native: true);
}
