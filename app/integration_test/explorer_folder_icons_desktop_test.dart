import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_07_explorer_folder_icons_test.dart' as folder_icons;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  folder_icons.explorerFolderIconTests(native: true);
}
