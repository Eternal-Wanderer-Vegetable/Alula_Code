import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_05_textmate_scope_themes_test.dart'
    as textmate_scope;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  textmate_scope.textMateScopeThemeTests(native: true);
}
