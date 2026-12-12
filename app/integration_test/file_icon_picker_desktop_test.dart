import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_07_file_icon_picker_test.dart' as fixture;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  fixture.fileIconPickerTests(native: true);
}
