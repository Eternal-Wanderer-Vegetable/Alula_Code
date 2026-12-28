// Explicitly opted-in, read-only GitHub verification. Never print response
// bodies, command output, account inventories or credential material.
import 'dart:io';

import 'package:alula_app/git/github_auth.dart';

Future<void> main(List<String> args) async {
  if (args.length != 3 ||
      args.first != '--read-only' ||
      !RegExp(r'^[a-zA-Z0-9-]+/[a-zA-Z0-9_.-]+$').hasMatch(args.last)) {
    stderr.writeln('Usage: github_live.dart --read-only LOGIN OWNER/REPO');
    exitCode = 2;
    return;
  }
  const provider = GitHubCliAccounts();
  GitHubGitSession? session;
  try {
    final users = await provider.accounts();
    if (!users.contains(args[1])) throw GitHubAuthFailure.signedOut;
    session = await provider.authorize(args[1]);
    final repo = await session.read('/repos/${args.last}');
    if (repo
        case {
          'full_name': final String name,
          'default_branch': final String branch,
        }
        when name == args.last && branch.isNotEmpty) {
      stdout.writeln(
        'GitHub CLI selected login, GET /user, GET /repos/{owner}/{repo} and default branch verified.',
      );
    } else {
      throw GitHubAuthFailure.unavailable;
    }
  } on Object catch (e) {
    stderr.writeln(
      e is GitHubAuthFailure ? e.message : 'Read-only check failed.',
    );
    exitCode = 1;
  } finally {
    session?.close();
  }
}
