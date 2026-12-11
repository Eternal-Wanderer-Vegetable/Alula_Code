import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_08_default_product_icons_test.dart' as fixture;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  fixture.defaultProductIconTests(native: true);
}
