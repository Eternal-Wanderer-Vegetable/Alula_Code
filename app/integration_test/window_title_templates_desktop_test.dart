import 'package:integration_test/integration_test.dart';
import 'package:alula_app/workbench/desktop_window.dart';

import '../test/parity_cfg_07_window_title_templates_test.dart' as title;

Future<void> main() async {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();
  title.windowTitleTemplateTests(desktop: true);
}
