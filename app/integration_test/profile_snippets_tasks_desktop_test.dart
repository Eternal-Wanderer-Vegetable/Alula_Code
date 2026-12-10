import 'package:integration_test/integration_test.dart';

import '../test/parity_cfg_13_profile_snippets_tasks_test.dart' as resources;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  resources.profileSnippetTasksTests(desktop: true);
}
