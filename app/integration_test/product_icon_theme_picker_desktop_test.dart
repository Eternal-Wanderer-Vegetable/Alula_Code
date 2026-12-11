import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_08_product_icon_theme_picker_test.dart' as fixture;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  fixture.productIconThemeTests(native: true);
}
