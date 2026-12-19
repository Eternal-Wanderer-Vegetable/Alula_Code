import 'dart:io';

import 'package:integration_test/integration_test.dart';
import 'package:alula_app/workbench/desktop_window.dart';

import '../test/parity_cfg_07_menu_keyboard_settings_test.dart' as menu;

Future<void> main() async {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (Platform.isMacOS) {
    await windowManager.ensureInitialized();
    await windowManager.show();
  }
  menu.menuKeyboardSettingsTests(desktop: true);
}
