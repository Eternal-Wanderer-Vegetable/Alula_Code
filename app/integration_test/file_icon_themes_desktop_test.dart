import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_07_file_icon_themes_test.dart' as file_icon_theme;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  file_icon_theme.fileIconThemeTests(native: true);
}
