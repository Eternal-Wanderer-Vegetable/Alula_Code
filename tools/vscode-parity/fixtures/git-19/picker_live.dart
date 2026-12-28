// Explicit read-only check. Use only public examples and never log API data.
import 'dart:io';

import 'package:alula_app/git/github_auth.dart';
import 'package:alula_app/git/github_repositories.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2 || args.first != '--read-only') {
    stderr.writeln('Usage: picker_live.dart --read-only LOGIN');
    exitCode = 2;
    return;
  }
  GitHubGitSession? session;
  try {
    session = await const GitHubCliAccounts().authorize(args.last);
    final search = GitHubRepositorySearch(session);
    const full = 'octocat/Hello-World';
    final selected = (await search.find('https://github.com/$full.git')).single;
    final results = await search.find(full);
    if (selected.private || !results.any((row) => row.id == selected.id)) {
      throw GitHubAuthFailure.notFound;
    }
    for (final protocol in ['https', 'ssh']) {
      final setting = GitHubGitSettings(
        (key) => key == 'github.gitProtocol' ? protocol : null,
      );
      final url = await search.verify(selected, setting);
      if (url != setting.remote(full)) throw GitHubAuthFailure.notFound;
      stdout.writeln(
        'Verified public repository by URL, search and ID. Selected $url',
      );
    }
  } on Object catch (e) {
    stderr.writeln(
      e is GitHubAuthFailure ? e.message : 'Read-only selection failed.',
    );
    exitCode = 1;
  } finally {
    session?.close();
  }
}
