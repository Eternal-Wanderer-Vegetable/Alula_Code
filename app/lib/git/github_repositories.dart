import 'github_auth.dart';

class GitHubRepository {
  GitHubRepository._(
      this.id, this.name, this.private, this.stars, this.description);
  final int id;
  final String name;
  final bool private;
  final int stars;
  final String description;

  factory GitHubRepository.parse(Object? raw) {
    if (raw
        case {
          'id': final int id,
          'full_name': final String fullName,
          'private': final bool hidden
        } when id > 0) {
      // Build URLs from a validated full name. Never trust a host from an API row.
      GitHubGitSettings((_) => null).remote(fullName);
      final detail = (raw as Map)['description'];
      final stars = raw['stargazers_count'];
      return GitHubRepository._(id, fullName, hidden, stars is int ? stars : 0,
          detail is String ? String.fromCharCodes(detail.runes.take(300)) : '');
    }
    throw GitHubAuthFailure.unavailable;
  }
}

/// The cache is scoped to one account picker. Keep at most one user page
/// and one search page. Never carry results across login changes.
class GitHubRepositorySearch {
  GitHubRepositorySearch(this.session);
  final GitHubGitSession session;
  List<GitHubRepository> _recent = const [];
  int _sequence = 0;
  static final _url = RegExp(
      r'^(?:https://github\.com/|git@github\.com:)([a-z0-9-]+/[a-z0-9_.-]+?)(?:\.git)?/?$',
      caseSensitive: false);

  Future<GitHubRepository> _get(String name) async {
    GitHubGitSettings((_) => null).remote(name);
    final repo = GitHubRepository.parse(await session.read('/repos/$name'));
    if (repo.name.toLowerCase() != name.toLowerCase()) {
      throw GitHubAuthFailure.notFound;
    }
    return repo;
  }

  Future<List<GitHubRepository>> find(String text) async {
    final sequence = ++_sequence;
    final q = text.trim();
    if (q.isEmpty) {
      final rows = await session
          .read('/user/repos', query: {'sort': 'updated', 'per_page': '100'});
      if (rows is! List) throw GitHubAuthFailure.unavailable;
      final page = rows.take(100).map(GitHubRepository.parse).toList();
      if (_sequence == sequence) _recent = page;
      return page;
    }
    final url = _url.firstMatch(q);
    if (url != null) return [await _get(url[1]!)];
    if (q.length > 256 ||
        q.contains('://') ||
        q.contains(RegExp(r'[@\x00-\x1f]'))) {
      throw GitHubAuthFailure.notFound;
    }
    final owner = RegExp(r'^([a-zA-Z0-9-]+)/([a-zA-Z0-9_.-]+)$').firstMatch(q);
    final search = owner == null ? q : 'user:${owner[1]} ${owner[2]}';
    final response = await session.read('/search/repositories',
        query: {'q': '$search fork:true', 'sort': 'stars'});
    if (response case {'items': final List rows}) {
      final byName = <String, GitHubRepository>{};
      for (final repo
          in rows.take(30).map(GitHubRepository.parse).followedBy(_recent)) {
        byName.putIfAbsent(repo.name.toLowerCase(), () => repo);
      }
      return byName.values.toList();
    }
    throw GitHubAuthFailure.unavailable;
  }

  Future<String> verify(
      GitHubRepository selected, GitHubGitSettings settings) async {
    final current = await _get(selected.name);
    if (current.id != selected.id || current.private != selected.private) {
      throw GitHubAuthFailure.notFound;
    }
    return settings.remote(current.name);
  }
}
