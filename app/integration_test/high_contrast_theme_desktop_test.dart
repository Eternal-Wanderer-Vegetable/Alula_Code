import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_03_high_contrast_theme_test.dart' as theme;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  theme.highContrastThemeTests(native: true);
}
