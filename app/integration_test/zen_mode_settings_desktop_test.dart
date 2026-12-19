import 'package:integration_test/integration_test.dart';
import 'package:alula_app/workbench/desktop_window.dart';

import '../test/parity_cfg_07_zen_mode_settings_test.dart' as zen;

Future<void> main() async {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();
  await windowManager.show();
  zen.zenModeSettingsTests(desktop: true);
}
