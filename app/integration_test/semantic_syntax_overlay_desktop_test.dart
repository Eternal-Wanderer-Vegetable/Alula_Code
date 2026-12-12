import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_06_semantic_syntax_overlay_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  semanticSyntaxOverlayTests(native: true);
}
