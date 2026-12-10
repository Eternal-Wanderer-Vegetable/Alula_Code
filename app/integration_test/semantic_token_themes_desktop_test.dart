import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_06_semantic_token_themes_test.dart'
    as semantic_theme;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  semantic_theme.semanticTokenThemeTests(native: true);
}
