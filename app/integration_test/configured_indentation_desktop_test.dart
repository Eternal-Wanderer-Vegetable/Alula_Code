import 'package:integration_test/integration_test.dart';

import '../test/parity_cfg_07_document_indentation_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  documentIndentationTests(native: true);
}
