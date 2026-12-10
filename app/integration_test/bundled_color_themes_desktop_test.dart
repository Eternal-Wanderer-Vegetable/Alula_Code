import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_01_bundled_color_themes_test.dart' as themes;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  themes.bundledColorThemeTests(packagedOnly: true);
}
