import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_09_token_scope_inspector_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  tokenScopeInspectorTests(native: true);
}
