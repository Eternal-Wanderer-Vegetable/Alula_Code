import 'search_service.dart';

typedef SearchPageCursor = ({int offset, int digest});

/// Replays a deterministic result stream, retaining one page and one lookahead.
class SearchResultPage {
  SearchResultPage({required this.size, this.cursor});

  final int size;
  final SearchPageCursor? cursor;
  var _seen = 0;
  var _digest = 0;
  int? _pageDigest;
  bool _prefixMismatch = false;

  int get offset => cursor?.offset ?? 0;
  int get _end => offset + size;
  int get remainingReads => _end + 1 - _seen;
  bool get prefixVerified => _seen >= offset && !_prefixMismatch;
  bool get acceptsContext => prefixVerified && _seen <= _end;
  SearchPageCursor? get next => prefixVerified && _seen > _end
      ? (offset: _end, digest: _pageDigest!)
      : null;

  Iterable<SearchHit> take(SearchHit hit) sync* {
    final text = hit.lineText.replaceFirst(RegExp(r'\r?\n$'), '');
    final ranges = hit.matchRanges;
    for (var index = 0; index < hit.matchCount && remainingReads > 0; index++) {
      final range = ranges.isEmpty ? null : ranges[index];
      _seen++;
      _digest = Object.hash(
        _digest,
        hit.root,
        hit.path,
        hit.line,
        text,
        range?.startUtf16,
        range?.endUtf16,
      );
      if (_seen == offset && _digest != cursor!.digest) _prefixMismatch = true;
      if (_seen == _end) _pageDigest = _digest;
      if (_seen <= offset || _seen > _end || _prefixMismatch) continue;
      yield ranges.length <= 1
          ? hit
          : SearchHit(
              root: hit.root,
              encoding: hit.encoding,
              path: hit.path,
              line: hit.line,
              lineText: hit.lineText,
              matchRanges: [range!],
            );
    }
  }
}
