import 'package:integration_test/integration_test.dart';

import '../test/parity_cfg_07_menu_keyboard_settings_test.dart' as menu;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  menu.menuKeyboardSettingsTests(desktop: true);
}
