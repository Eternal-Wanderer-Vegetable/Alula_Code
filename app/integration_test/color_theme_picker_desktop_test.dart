import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_02_color_theme_picker_test.dart' as theme_picker;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  theme_picker.colorThemePickerTests(native: true);
}
