import 'dart:io';

import 'package:alula_app/workbench/profile_import_progress.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';

import 'profile_import_recovery_fixture.dart';

Future<void> main(List<String> args) async {
  if (args.length != 3) exit(64);
  final store = UserDataProfileStore(UserDataProfile.defaultProfile(args[0]));
  final checkpoint = args[2];
  await store.importCodeProfile(
    recoveryPayload,
    name: recoveryProfileName,
    selected: selectedRecoveryResources,
    replaceId: args[1] == '-' ? null : args[1],
    onProgress: (progress) {
      final ready = checkpoint == 'committed'
          ? progress.phase == ProfileImportPhase.committed
          : progress.phase == ProfileImportPhase.write &&
              progress.resource == 'keybindings.json';
      if (ready) {
        stdout.writeln('PROFILE_IMPORT_CHECKPOINT');
        stdout.flush();
        stdin.readLineSync();
      }
    },
  );
}
