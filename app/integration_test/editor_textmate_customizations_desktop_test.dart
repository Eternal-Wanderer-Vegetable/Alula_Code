import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_05_editor_textmate_customizations_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  editorTextMateCustomizationTests(native: true);
}
