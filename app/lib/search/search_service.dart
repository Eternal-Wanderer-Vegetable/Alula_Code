/// 项目搜索服务（docs/09 W4「搜索视图」）。
///
/// 后端选择（探测顺序）：
/// 1. **ripgrep**（`rg --json`，流式 JSON 行，最快）；
/// 2. **git grep**（仓库内必有 git，速度足够）；
/// 3. 都不可用 → [detectBackend] 返回 null，UI 提示不可用。
///
/// search() 返回流式命中；取消订阅即终止子进程（防无界消耗）。
/// 解析函数独立导出（纯函数可单测）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../bridge/alula_core.dart';
import '../process/process_lifecycle.dart';
import 'search_path_filter.dart';
import 'search_pattern.dart';

/// A matching block or a context line from a workspace search.
sealed class SearchResultLine {
  const SearchResultLine({
    required this.path,
    required this.line,
    required this.lineText,
    this.root,
    this.encoding,
  });

  /// Workspace-relative path.
  final String path;

  /// The filesystem root that produced this result. Raw parser results omit it.
  final String? root;
  final TextEncoding? encoding;

  /// 1-based starting line.
  final int line;

  /// Text without the final line ending, except when a match includes it.
  /// Embedded line endings retain their original width.
  final String lineText;
}

class SearchHit extends SearchResultLine {
  const SearchHit({
    required super.path,
    required super.line,
    required super.lineText,
    super.root,
    super.encoding,
    this.matchRanges = const [],
  });

  /// git grep reports matching lines and leaves these offsets empty.
  final List<SearchHitRange> matchRanges;

  int get matchCount => matchRanges.isEmpty ? 1 : matchRanges.length;
}

class SearchContextLine extends SearchResultLine {
  const SearchContextLine({
    required super.path,
    required super.line,
    required super.lineText,
    super.root,
    super.encoding,
  });
}

/// A half-open UTF-16 match range relative to the first line of a [SearchHit].
class SearchHitRange {
  const SearchHitRange({required this.startUtf16, required this.endUtf16});

  final int startUtf16;
  final int endUtf16;
}

SearchHit? parseRgJsonLine(String line) {
  final result = _parseRgResult(line, maxRanges: 500);
  return result is SearchHit ? result : null;
}

SearchResultLine? _parseRgResult(
  String line, {
  required int maxRanges,
  String? root,
  TextEncoding? encoding,
}) {
  Object? decoded;
  try {
    decoded = jsonDecode(line);
  } on FormatException {
    return null;
  }
  if (decoded is! Map) return null;
  final type = decoded['type'];
  if (type != 'match' && type != 'context') return null;
  final data = decoded['data'];
  if (data is! Map) return null;
  final pathObj = data['path'];
  final linesObj = data['lines'];
  final lineNum = data['line_number'];
  if (linesObj is! Map) return null;
  final text = linesObj['text'];
  final List<int>? rawBytes;
  final String rawText;
  if (text is String) {
    rawText = text;
    rawBytes = null;
  } else if (linesObj['bytes'] case final String encoded) {
    try {
      rawBytes = base64Decode(encoded);
      rawText = utf8.decode(rawBytes, allowMalformed: true);
    } on FormatException {
      return null;
    }
  } else {
    return null;
  }
  final rawPath = pathObj is Map ? pathObj['text'] : null;
  if (rawPath is! String || lineNum is! int) return null;

  final path = _searchRelativePath(rawPath);
  final endOfContent = rawText.endsWith('\r\n')
      ? rawText.length - 2
      : (rawText.endsWith('\n') ? rawText.length - 1 : rawText.length);
  if (type == 'context') {
    return SearchContextLine(
      root: root,
      encoding: encoding,
      path: path,
      line: lineNum,
      lineText: rawText.substring(0, endOfContent),
    );
  }

  final byteRanges = <(int, int)>[];
  final submatches = data['submatches'];
  if (submatches is List) {
    for (final submatch in submatches) {
      if (byteRanges.length >= maxRanges) break;
      if (submatch is! Map) continue;
      final start = submatch['start'];
      final end = submatch['end'];
      if (start is int && end is int && start >= 0 && end >= start) {
        byteRanges.add((start, end));
      }
    }
  }
  final boundaries = {
    for (final (start, end) in byteRanges) ...[start, end],
  };
  final offsets = rawBytes == null
      ? _utf16OffsetsAtUtf8Bytes(rawText, boundaries)
      : _utf16OffsetsAtRawBytes(rawBytes, boundaries);
  final ranges = <SearchHitRange>[];
  var textEnd = endOfContent;
  for (final (startByte, endByte) in byteRanges) {
    final start = offsets[startByte];
    final end = offsets[endByte];
    if (start == null || end == null || end > rawText.length) continue;
    ranges.add(SearchHitRange(startUtf16: start, endUtf16: end));
    if (end > textEnd) textEnd = end;
  }
  return SearchHit(
    root: root,
    encoding: encoding,
    path: path,
    line: lineNum,
    lineText: rawText.substring(0, textEnd),
    matchRanges: List.unmodifiable(ranges),
  );
}

Map<int, int> _utf16OffsetsAtRawBytes(List<int> bytes, Set<int> boundaries) {
  final ordered = boundaries.where((offset) => offset <= bytes.length).toList()
    ..sort();
  final offsets = <int, int>{};
  const decoder = Utf8Decoder(allowMalformed: true);
  var previous = 0;
  var offset = 0;
  for (final boundary in ordered) {
    offset += decoder.convert(bytes, previous, boundary).length;
    offsets[boundary] = offset;
    previous = boundary;
  }
  return offsets;
}

/// Converts only requested UTF-8 boundaries into offsets, in one pass.
/// Byte indices inside a UTF-8 code point have no entry in the result.
Map<int, int> _utf16OffsetsAtUtf8Bytes(String text, Set<int> boundaries) {
  final offsets = <int, int>{};
  var bytes = 0;
  var utf16 = 0;
  for (final rune in text.runes) {
    if (boundaries.contains(bytes)) offsets[bytes] = utf16;
    if (offsets.length == boundaries.length) return offsets;
    bytes += rune <= 0x7f
        ? 1
        : rune <= 0x7ff
        ? 2
        : rune <= 0xffff
        ? 3
        : 4;
    utf16 += rune > 0xffff ? 2 : 1;
  }
  if (boundaries.contains(bytes)) offsets[bytes] = utf16;
  return offsets;
}

/// 解析 `git grep -n` 输出行（path:line:text；路径内含冒号按前三段切）。
SearchHit? parseGitGrepLine(String line, {String? root}) {
  if (line.isEmpty) return null;
  final first = line.indexOf(':');
  if (first < 0) return null;
  final second = line.indexOf(':', first + 1);
  if (second < 0) return null;
  final path = line.substring(0, first);
  final lineNum = int.tryParse(line.substring(first + 1, second));
  if (lineNum == null) return null;
  return SearchHit(
    root: root,
    path: root == null ? path : _searchRelativePath(path),
    line: lineNum,
    lineText: line.substring(second + 1),
  );
}

String _searchRelativePath(String rawPath) {
  final path = Platform.isWindows ? rawPath.replaceAll(r'\', '/') : rawPath;
  return path.startsWith('./') ? path.substring(2) : path;
}

/// 进程启动器（与 Process.start 对齐，测试可注入）。
typedef StreamProcessStarter = Future<Process> Function(
  String executable,
  List<String> args, {
  String? workingDirectory,
});

/// 搜索后端。
enum SearchBackend { ripgrep, gitGrep }

class SearchService {
  SearchService({
    required this.root,
    this.starter = Process.start,
    this.maxHits = 500,
    this.defaultBackend,
    this.registerProcess,
    this.unregisterProcess,
  });

  final String root;
  final StreamProcessStarter starter;

  /// 单次搜索的命中上限（低内存纪律：结果列表有界）。
  final int maxHits;

  /// 固定后端（测试用）；null = 自动探测。
  final SearchBackend? defaultBackend;

  final ProcessRegistrar? registerProcess;
  final ProcessUnregistrar? unregisterProcess;

  Future<Process> _startTracked(
    String executable,
    List<String> args, {
    required String label,
    String? workingRoot,
  }) async {
    final directory = workingRoot ?? root;
    final process = await starter(
      executable,
      args,
      workingDirectory: directory,
    );
    try {
      registerProcess?.call(process.pid, 'search', label, directory);
    } catch (_) {
      process.kill();
      rethrow;
    }
    unawaited(
      process.exitCode.then(
        (_) {
          try {
            unregisterProcess?.call(process.pid);
          } catch (_) {}
        },
        onError: (Object _) {
          try {
            unregisterProcess?.call(process.pid);
          } catch (_) {}
        },
      ),
    );
    return process;
  }

  /// 探测可用后端；都不可用返回 null。
  Future<SearchBackend?> detectBackend() =>
      _detectBackend((executable, args) async {
        final process = await _startTracked(
          executable,
          args,
          label: '$executable ${args.first}',
        );
        return _probeSucceeded(process);
      });

  static Future<SearchBackend?> _detectBackend(
    Future<bool?> Function(String executable, List<String> args) probe,
  ) async {
    bool? rg = false;
    try {
      rg = await probe('rg', ['--version']);
    } on Exception {
      // rg 不存在或不可用，尝试 Git。
    }
    if (rg == true) return SearchBackend.ripgrep;
    if (rg == null) return null;
    try {
      if (await probe('git', ['rev-parse', '--is-inside-work-tree']) == true) {
        return SearchBackend.gitGrep;
      }
    } on Exception {
      // Git 不存在或当前目录不在工作树中。
    }
    return null;
  }

  static Future<bool> _probeSucceeded(Process process) async {
    final exitCode = await Future.wait<int>([
      process.exitCode,
      process.stdout.drain<int>(0),
      process.stderr.drain<int>(0),
    ]);
    return exitCode.first == 0;
  }

  /// 流式搜索。取消订阅会等待正在启动或运行的子进程退出。
  /// [paths] selects roots and filters for a workspace search. Omitting it
  /// searches [root] with no path conditions. The hit limit spans all roots.
  /// [onBackend] reports each available backend before its search, or null
  /// when no selected root has a backend.
  Stream<SearchHit> search(
    String query, {
    bool caseSensitive = false,
    bool wholeWord = false,
    bool isRegExp = false,
    int contextLines = 0,
    SearchBackend? backend,
    Map<String, SearchPathFilter>? paths,
    bool Function(String root, String path)? omitPath,
    void Function(SearchBackend?)? onBackend,
    void Function(SearchContextLine)? onContext,
    bool deterministicOrder = false,
  }) {
    late final StreamController<SearchResultLine> controller;
    Future<void>? running;
    Process? activeProcess;
    var cancelled = false;

    Future<Process?> start(
      String searchRoot,
      String executable,
      List<String> args, {
      required String label,
    }) async {
      if (cancelled) return null;
      final process = await _startTracked(
        executable,
        args,
        label: label,
        workingRoot: searchRoot,
      );
      if (cancelled) {
        process.kill();
        await process.exitCode;
        return null;
      }
      activeProcess = process;
      return process;
    }

    Future<bool?> probe(
      String searchRoot,
      String executable,
      List<String> args,
    ) async {
      final process = await start(
        searchRoot,
        executable,
        args,
        label: '$executable ${args.first}',
      );
      if (process == null) return null;
      final result = await _probeSucceeded(process);
      activeProcess = null;
      return cancelled ? null : result;
    }

    var count = 0;

    Future<void> searchRoot(
      String directory,
      SearchPathFilter filter,
      SearchBackend resolved,
      ({String pattern, bool isRegExp, bool multiline}) pattern, {
      required bool followSymlinks,
      Map<String, int>? skipResults,
    }) async {
      final isRipgrep = resolved == SearchBackend.ripgrep;
      final executable = isRipgrep ? 'rg' : 'git';
      if (!isRipgrep &&
          filter.encoding != null &&
          filter.encoding != TextEncoding.utf8) {
        throw UnsupportedError('按指定编码搜索需要 ripgrep。');
      }
      if (!isRipgrep && (pattern.multiline || wholeWord || contextLines > 0)) {
        throw UnsupportedError('全词、跨行和上下文搜索需要 ripgrep。');
      }
      final args = isRipgrep
          ? [
              '--json',
              '--no-config',
              '--crlf',
              if (deterministicOrder) ...['--sort', 'path'],
              if (followSymlinks) '--follow',
              ...filter.ripgrepArguments,
              caseSensitive ? '--case-sensitive' : '--ignore-case',
              if (pattern.isRegExp) ...[
                '--engine',
                'auto',
              ] else
                '--fixed-strings',
              if (pattern.multiline) '--multiline',
              if (contextLines > 0) ...['--context', '$contextLines'],
              '--regexp',
              pattern.pattern,
              '--',
              '.',
            ]
          : [
              if (filter.useGlobalIgnoreFiles == false) ...[
                '-c',
                'core.excludesFile=',
              ],
              'grep',
              '-n',
              '-I',
              '--untracked',
              if (filter.useIgnoreFiles == false) '--no-exclude-standard',
              if (!caseSensitive) '-i',
              isRegExp ? '-E' : '-F',
              '-e',
              query,
              '--',
              '.',
            ];
      final process = await start(
        directory,
        executable,
        args,
        label: isRipgrep ? 'rg search' : 'git grep',
      );
      if (process == null) return;

      final errors = StringBuffer();
      const errorLimit = 2048;
      const maxSymlinkLoops = 1000;
      final reported = followSymlinks ? <String, int>{} : null;
      var loopCount = 0;
      var retryWithoutLinks = false;
      var hitLimit = false;
      String? lastPath;
      var allowed = false;
      final stdout = process.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .forEach((line) {
        if (cancelled || hitLimit || retryWithoutLinks) return;
        final encoding = filter.encoding;
        final result = isRipgrep
            ? _parseRgResult(
                line,
                maxRanges: maxHits - count,
                root: directory,
                encoding: encoding == TextEncoding.utf8 ? null : encoding,
              )
            : parseGitGrepLine(line, root: directory);
        if (result == null) return;
        if (result.path != lastPath) {
          lastPath = result.path;
          allowed = !(omitPath?.call(directory, result.path) ?? false) &&
              filter.allows(result.path, ripgrep: isRipgrep);
        }
        if (!allowed) return;
        if (skipResults?[result.path] case final remaining?
            when remaining > 0) {
          skipResults![result.path] = remaining - 1;
          return;
        }
        reported?.update(result.path, (count) => count + 1, ifAbsent: () => 1);
        if (result is SearchContextLine) {
          if (onContext != null) controller.add(result);
          return;
        }
        count += (result as SearchHit).matchCount;
        controller.add(result);
        if (count >= maxHits) {
          hitLimit = true;
          process.kill();
        }
      });
      final stderr = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .forEach((line) {
        if (followSymlinks && line.contains('File system loop found')) {
          loopCount++;
          if (!cancelled &&
              !hitLimit &&
              !retryWithoutLinks &&
              loopCount > maxSymlinkLoops) {
            retryWithoutLinks = true;
            process.kill();
          }
        } else if (errors.length < errorLimit) {
          errors.writeln(line.substring(
              0, line.length.clamp(0, errorLimit - errors.length)));
        }
      });

      await Future.wait<void>([stdout, stderr], eagerError: true);
      final exitCode = await process.exitCode;
      activeProcess = null;
      if (cancelled || hitLimit) return;
      if (retryWithoutLinks) {
        await searchRoot(directory, filter, resolved, pattern,
            followSymlinks: false, skipResults: reported);
        return;
      }
      // Both backends use exit code 1 for a successful search with no hits.
      if (exitCode != 0 &&
          exitCode != 1 &&
          !(loopCount > 0 && errors.isEmpty)) {
        throw ProcessException(
            executable, const [], isRipgrep ? errors.toString().trim() :
                'Git 搜索失败，原始消息已隐藏。', exitCode);
      }
    }

    Future<void> run() async {
      try {
        if (query.trim().isEmpty || maxHits < 1) return;
        if (isRegExp) RegExp(query, unicode: true);
        RangeError.checkValueInInterval(contextLines, 0, 20, 'contextLines');
        final pattern = ripgrepPattern(
          query,
          isRegExp: isRegExp,
          wholeWord: wholeWord,
        );
        final backends = <SearchBackend>{};
        final selected = paths ?? {root: const SearchPathFilter.all()};
        for (final MapEntry(key: directory, value: filter)
            in selected.entries) {
          if (cancelled || count >= maxHits) return;
          final resolved =
              backend ??
              defaultBackend ??
              (backends.contains(SearchBackend.ripgrep)
                  ? SearchBackend.ripgrep
                  : await _detectBackend(
                      (executable, args) => probe(directory, executable, args),
                    ));
          if (cancelled) return;
          if (resolved == null) continue;
          if (backends.add(resolved)) onBackend?.call(resolved);
          await searchRoot(directory, filter, resolved, pattern,
              followSymlinks:
                  resolved == SearchBackend.ripgrep && filter.followSymlinks);
        }
        if (!cancelled && backends.isEmpty) onBackend?.call(null);
      } catch (error, stack) {
        if (!cancelled) controller.addError(error, stack);
      } finally {
        final process = activeProcess;
        if (process != null) {
          process.kill();
          await process.exitCode;
        }
        unawaited(controller.close());
      }
    }

    controller = StreamController<SearchResultLine>(
      onListen: () => running = run(),
      onCancel: () async {
        cancelled = true;
        activeProcess?.kill();
        await running;
      },
    );
    return controller.stream.where((result) {
      if (result is SearchContextLine) {
        onContext?.call(result);
        return false;
      }
      return true;
    }).cast<SearchHit>();
  }
}
