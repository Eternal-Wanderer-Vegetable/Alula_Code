/// Alula 核心的语义封装：TextOp 模型、版本管理、同步协议（docs/02 §2）。
///
/// 协议要点：
/// - 本地编辑先行（UI 不等待 FFI），随后以增量 op + baseVersion 提交；
/// - Rust 侧版本不符抛 [SyncMismatchException]，调用方应 [resync] 重建；
/// - 所有 offset 为 UTF-16 code unit（Dart String 与 LSP 的天然口径）。
library;

export 'alula_merge.dart'
    show
        AlulaMergeApi,
        AlulaMergeConflict,
        AlulaMergeException,
        AlulaMergeProjection,
        AlulaMergeSide;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io' show File, Platform, ProcessException;
import 'dart:isolate';
import 'dart:typed_data';

import 'alula_ffi.dart';
import 'alula_merge.dart';

part 'alula_tsserver.dart';
part 'alula_tsserver_navigation.dart';
part 'alula_tsserver_completion.dart';
part 'alula_tsserver_code_actions.dart';
part 'alula_tsserver_organize_imports.dart';
part 'alula_tsserver_rename.dart';
part 'alula_html.dart';
part 'alula_php_lint.dart';
part 'alula_emmet.dart';
part 'alula_git.dart';
part 'alula_git_askpass.dart';

/// ABI/协议版本，与 crates/editor-core/src/ffi.rs 的 ALULA_ABI_VERSION 对应，
/// 加载时校验，防止 Rust 与 Dart 协议错位。
const int expectedAbiVersion = 133;

enum WorkspaceLspFamily { standard, html, stylesheet, json, markdown, php }

WorkspaceLspFamily _workspaceLspFamily(WorkspaceLspFamily? family, bool html) =>
    family ?? (html ? WorkspaceLspFamily.html : WorkspaceLspFamily.standard);

String _scopedWorkspaceRequest(
  AlulaFfi ffi,
  WorkspaceLspFamily family,
  int id,
  String root,
  String request,
) =>
    switch (family) {
      WorkspaceLspFamily.html => ffi.htmlWorkspaceJson(id, root, request),
      WorkspaceLspFamily.stylesheet =>
        ffi.stylesheetWorkspaceJson(id, root, request),
      WorkspaceLspFamily.json => ffi.jsonWorkspaceJson(id, root, request),
      WorkspaceLspFamily.markdown =>
        ffi.markdownWorkspaceJson(id, root, request),
      WorkspaceLspFamily.php => ffi.phpWorkspaceJson(id, root, request),
      WorkspaceLspFamily.standard =>
        throw ArgumentError.value(family, 'family', 'Expected a scoped service'),
    };

Future<bool> startWorkspaceLanguageService(
  int documentId,
  String root,
  List<String> command, {
  bool html = false,
  WorkspaceLspFamily? family,
}) =>
    Isolate.run(() {
      final ffi = AlulaFfi(loadAlulaCore());
      AlulaCore.validateAbiVersion(ffi.abiVersion());
      final service = _workspaceLspFamily(family, html);
      final result = service == WorkspaceLspFamily.standard
          ? ffi.lspStartJson(documentId, root, jsonEncode(command))
          : _scopedWorkspaceRequest(ffi, service, documentId, root,
              jsonEncode({'action': 'start', 'command': command}));
      _check(result);
      return (jsonDecode(result) as Map<String, Object?>)['attached'] == true;
    });

Future<void> stopWorkspaceLanguageService(
  String root, {
  bool html = false,
  WorkspaceLspFamily? family,
}) =>
    Isolate.run(() {
      final ffi = AlulaFfi(loadAlulaCore());
      AlulaCore.validateAbiVersion(ffi.abiVersion());
      final service = _workspaceLspFamily(family, html);
      _check(service == WorkspaceLspFamily.standard
          ? ffi.lspShutdownWorkspaceJson(root)
          : _scopedWorkspaceRequest(ffi, service, 0, root, '{"action":"shutdown"}'));
    });

typedef SyntaxViewRequest = ({
  int docId,
  int version,
  String language,
  int startUtf16,
  int endUtf16,
});

/// Borrow a registry document on a worker isolate without mirroring its text.
/// The owner keeps the handle. A closed or edited document invalidates the job.
Future<T?> readDocumentSnapshot<T, P>(
  int id,
  int version,
  P parameters,
  T Function(AlulaDoc, P) read,
) => Isolate.run(() {
  final doc = AlulaDoc._(AlulaCore.load(), id, version, readOnly: true);
  try {
    if (doc.readRange(0, maxLenUtf16: 0).version != version) return null;
    final result = read(doc, parameters);
    return doc.readRange(0, maxLenUtf16: 0).version == version ? result : null;
  } on AlulaException {
    return null;
  }
});

/// Native tokenization and JSON decoding run off the Flutter UI isolate.
Future<List<Map<String, Object?>>?> readSyntaxView(SyntaxViewRequest request) =>
    Isolate.run(() {
      final ffi = AlulaFfi(loadAlulaCore());
      AlulaCore.validateAbiVersion(ffi.abiVersion());
      final result = jsonDecode(ffi.syntaxForViewJson(
        request.docId,
        request.version,
        request.language,
        request.startUtf16,
        request.endUtf16,
      )) as Map<String, Object?>;
      if (result['ok'] != true || result['version'] != request.version) {
        return null;
      }
      return (result['tokens'] as List).cast<Map<String, Object?>>();
    });

Future<String?> readSyntaxLanguageAt({
  required int docId,
  required int version,
  required String language,
  required int caret,
}) =>
    Isolate.run(() {
      final ffi = AlulaFfi(loadAlulaCore());
      AlulaCore.validateAbiVersion(ffi.abiVersion());
      final result = jsonDecode(
        ffi.syntaxLanguageAtJson(docId, version, language, caret),
      ) as Map<String, Object?>;
      if (result['ok'] != true || result['version'] != version) return null;
      return result['language'] as String?;
    });

Future<List<String>> detectLocalLanguageCandidates(String sample, Uint8List weights) =>
    Isolate.run(() {
      final ffi = AlulaFfi(loadAlulaCore());
      AlulaCore.validateAbiVersion(ffi.abiVersion());
      final result = jsonDecode(ffi.detectLocalLanguagesJson(sample, weights))
          as Map<String, Object?>;
      if (result['ok'] != true) return const <String>[];
      return (result['candidates'] as List).cast<String>();
    });

const int maxDocMinimapSampleLines = 512;
const int maxDocMinimapLineSampleUtf16 = 48;
const int maxDocReadRangeUtf16 = 64 * 1024;
const int maxDocReadLines = 256;
const int maxDocColumnSelections = 10000;
const int maxDocWordDeleteCarets = 10000;
const int maxDocLineDeleteSelections = 10000;
const int maxDocLineCommentSelections = 10000;
const int maxDocBlockCommentSelections = 10000;
const int maxDocTrailingWhitespaceEdits = 10000;
const int maxDocIndentationConversionEdits = 10000;
const int maxDocIndentationConversionPayloadUtf16 = 2000000;
const int maxDocTransposeCarets = 10000;
const int maxDocOvertypePasteSelections = 10000;
const int maxNumberAdjustmentWindowUtf16 = 1000;

enum TextEncoding { utf8, utf16Le, utf16Be, gbk }

extension TextEncodingInfo on TextEncoding {
  String get id => switch (this) {
        TextEncoding.utf8 => 'utf-8',
        TextEncoding.utf16Le => 'utf-16le',
        TextEncoding.utf16Be => 'utf-16be',
        TextEncoding.gbk => 'gbk',
      };

  String label({required bool bom}) => switch (this) {
        TextEncoding.utf8 => bom ? 'UTF-8 with BOM' : 'UTF-8',
        TextEncoding.utf16Le => 'UTF-16 LE${bom ? '' : ' (no BOM)'}',
        TextEncoding.utf16Be => 'UTF-16 BE${bom ? '' : ' (no BOM)'}',
        TextEncoding.gbk => 'GBK',
      };

  static TextEncoding? fromId(String? id) => switch (id?.toLowerCase()) {
        'utf-8' || 'utf8' => TextEncoding.utf8,
        'utf-16le' || 'utf16le' => TextEncoding.utf16Le,
        'utf-16be' || 'utf16be' => TextEncoding.utf16Be,
        'gbk' || 'gb2312' => TextEncoding.gbk,
        _ => null,
      };
}

enum TextLineEnding { lf, crlf }

extension TextLineEndingInfo on TextLineEnding {
  String get id => this == TextLineEnding.crlf ? 'crlf' : 'lf';
  String get label => this == TextLineEnding.crlf ? 'CRLF' : 'LF';

  static TextLineEnding? fromId(String? id) => switch (id?.toLowerCase()) {
        'lf' => TextLineEnding.lf,
        'crlf' => TextLineEnding.crlf,
        _ => null,
      };
}

class TextFileOptions {
  const TextFileOptions({
    required this.encoding,
    required this.bom,
    required this.lineEnding,
  });

  static const defaults = TextFileOptions(
    encoding: TextEncoding.utf8,
    bom: false,
    lineEnding: TextLineEnding.lf,
  );

  final TextEncoding encoding;
  final bool bom;
  final TextLineEnding lineEnding;

  TextFileOptions copyWith({
    TextEncoding? encoding,
    bool? bom,
    TextLineEnding? lineEnding,
  }) =>
      TextFileOptions(
        encoding: encoding ?? this.encoding,
        bom: bom ?? this.bom,
        lineEnding: lineEnding ?? this.lineEnding,
      );

  factory TextFileOptions.fromJson(Map<String, Object?> json) {
    return TextFileOptions(
      encoding: TextEncodingInfo.fromId(json['encoding'] as String?) ??
          TextEncoding.utf8,
      bom: json['bom'] == true,
      lineEnding: TextLineEndingInfo.fromId(json['lineEnding'] as String?) ??
          TextLineEnding.lf,
    );
  }

  Map<String, Object?> toJson() => {
        'encoding': encoding.id,
        'bom': bom,
        'lineEnding': lineEnding.id,
      };

  String get label => encoding.label(bom: bom);

  String get statusLabel => switch (encoding) {
        TextEncoding.utf8 => bom ? 'UTF-8 BOM' : 'UTF-8',
        TextEncoding.utf16Le => bom ? 'UTF-16 LE BOM' : 'UTF-16 LE',
        TextEncoding.utf16Be => bom ? 'UTF-16 BE BOM' : 'UTF-16 BE',
        TextEncoding.gbk => 'GBK',
      };

  @override
  bool operator ==(Object other) =>
      other is TextFileOptions &&
      other.encoding == encoding &&
      other.bom == bom &&
      other.lineEnding == lineEnding;

  @override
  int get hashCode => Object.hash(encoding, bom, lineEnding);
}

class DecodedTextFile {
  const DecodedTextFile({required this.content, required this.options});

  final String content;
  final TextFileOptions options;
}

enum OpType { insert, delete }

/// 单个增量编辑操作（与 Rust editor_buffer::TextOp 的 JSON 序列化一一对应）。
class TextOp {
  final OpType type;
  final int offsetUtf16;
  final String? text; // insert
  final int? lenUtf16; // delete

  const TextOp.insert(this.offsetUtf16, this.text)
      : type = OpType.insert,
        lenUtf16 = null;

  const TextOp.delete(this.offsetUtf16, this.lenUtf16)
      : type = OpType.delete,
        text = null;

  Map<String, Object?> toJson() => switch (type) {
        OpType.insert => {
            'type': 'insert',
            'offset_utf16': offsetUtf16,
            'text': text,
          },
        OpType.delete => {
            'type': 'delete',
            'offset_utf16': offsetUtf16,
            'len_utf16': lenUtf16,
          },
      };
}

/// A single document's operation batch inside an atomic workspace transaction.
class AlulaWorkspaceEditDocument {
  const AlulaWorkspaceEditDocument({
    required this.id,
    required this.baseVersion,
    required this.ops,
  });

  final int id;
  final int baseVersion;
  final List<TextOp> ops;

  Map<String, Object?> toJson() => {
        'id': id,
        'base_version': baseVersion,
        'ops': ops.map((op) => op.toJson()).toList(),
      };
}

class SyncMismatchException implements Exception {
  /// Rust 侧当前版本，resync 前可用来判断落后程度。
  final int current;

  SyncMismatchException(this.current);

  @override
  String toString() => 'SyncMismatchException(Rust 侧版本已到 v$current)';
}

class AlulaException implements Exception {
  final String code;
  final String detail;

  AlulaException(this.code, this.detail);

  @override
  String toString() => 'AlulaException($code): $detail';
}

class ResyncResult {
  final int version;
  final String content;

  const ResyncResult(this.version, this.content);
}

/// A bounded snapshot from the Rust-authoritative document.
class TextRangeRead {
  final int version;
  final int totalUtf16Length;
  final int lineCount;
  final int startUtf16;
  final int endUtf16;
  final int startLine;
  final int startCharacter;
  final String text;

  const TextRangeRead({
    required this.version,
    required this.totalUtf16Length,
    required this.lineCount,
    required this.startUtf16,
    required this.endUtf16,
    required this.startLine,
    required this.startCharacter,
    required this.text,
  });
}

/// UTF-16 absolute start for a zero-based Rust document line.
class DocumentLineOffset {
  final int version;
  final int totalUtf16Length;
  final int lineCount;
  final int line;
  final int offsetUtf16;

  const DocumentLineOffset({
    required this.version,
    required this.totalUtf16Length,
    required this.lineCount,
    required this.line,
    required this.offsetUtf16,
  });
}

/// Rust-owned UTF-16 targets for Home/End on one logical document line.
class DocumentLineBoundary {
  final int version;
  final int line;
  final int startUtf16;
  final int firstNonWhitespaceUtf16;
  final int endUtf16;

  const DocumentLineBoundary({
    required this.version,
    required this.line,
    required this.startUtf16,
    required this.firstNonWhitespaceUtf16,
    required this.endUtf16,
  });
}

/// A detected link and its absolute UTF-16 range in one document version.
class DocumentLink {
  final int version;
  final String uri;
  final bool isWeb;
  final int startUtf16;
  final int endUtf16;

  const DocumentLink({
    required this.version,
    required this.uri,
    required this.isWeb,
    required this.startUtf16,
    required this.endUtf16,
  });
}

/// Absolute UTF-16 ranges for a bounded document-wide rectangular selection.
class DocumentColumnSelection {
  final int line;
  final int baseOffsetUtf16;
  final int extentOffsetUtf16;

  const DocumentColumnSelection({
    required this.line,
    required this.baseOffsetUtf16,
    required this.extentOffsetUtf16,
  });
}

class DocumentColumnSelections {
  final int version;
  final List<DocumentColumnSelection> selections;

  const DocumentColumnSelections({
    required this.version,
    required this.selections,
  });
}

/// One absolute UTF-16 deletion range from a Rust document snapshot.
class DocumentDeleteRange {
  final int startUtf16;
  final int endUtf16;

  const DocumentDeleteRange({
    required this.startUtf16,
    required this.endUtf16,
  });
}

/// A bounded batch of word-delete ranges resolved against one document version.
class DocumentDeleteRanges {
  final int version;
  final List<DocumentDeleteRange> ranges;

  const DocumentDeleteRanges({required this.version, required this.ranges});
}

/// One leading-whitespace replacement from a Rust indentation plan.
class DocumentIndentationEdit {
  final int startUtf16;
  final int endUtf16;
  final String removedText;
  final String insertedText;

  const DocumentIndentationEdit({
    required this.startUtf16,
    required this.endUtf16,
    required this.removedText,
    required this.insertedText,
  });
}

/// Bounded full-document indentation conversion for one Rust snapshot.
class DocumentIndentationPlan {
  final int version;
  final bool insertSpaces;
  final int tabSize;
  final List<DocumentIndentationEdit> edits;

  const DocumentIndentationPlan({
    required this.version,
    required this.insertSpaces,
    required this.tabSize,
    required this.edits,
  });
}

/// One Code-OSS transpose replacement resolved against a Rust document version.
class DocumentTransposePlan {
  final int startUtf16;
  final int endUtf16;
  final String removedText;
  final String insertedText;

  const DocumentTransposePlan({
    required this.startUtf16,
    required this.endUtf16,
    required this.removedText,
    required this.insertedText,
  });
}

/// A bounded batch of transpose plans; null entries are edge no-ops.
class DocumentTransposePlans {
  final int version;
  final List<DocumentTransposePlan?> plans;

  const DocumentTransposePlans({required this.version, required this.plans});
}

/// One Code-OSS line-comment edit resolved by the Rust UTF-16 planner.
class DocumentLineCommentEdit {
  final int startUtf16;
  final int endUtf16;
  final String removedText;
  final String insertedText;

  const DocumentLineCommentEdit({
    required this.startUtf16,
    required this.endUtf16,
    required this.removedText,
    required this.insertedText,
  });
}

/// A bounded set of line-comment edits tied to one Rust document version.
class DocumentLineCommentPlan {
  final int version;
  final List<DocumentLineCommentEdit> edits;

  const DocumentLineCommentPlan({required this.version, required this.edits});
}

/// One Code-OSS block-comment edit resolved by the Rust UTF-16 planner.
class DocumentBlockCommentEdit {
  final int startUtf16;
  final int endUtf16;
  final String removedText;
  final String insertedText;

  const DocumentBlockCommentEdit({
    required this.startUtf16,
    required this.endUtf16,
    required this.removedText,
    required this.insertedText,
  });
}

/// One mapped selection returned by the Rust block-comment planner.
class DocumentBlockCommentSelection {
  final int startUtf16;
  final int endUtf16;

  const DocumentBlockCommentSelection({
    required this.startUtf16,
    required this.endUtf16,
  });
}

/// Block-comment edits and mapped selections tied to one Rust document version.
class DocumentBlockCommentPlan {
  final int version;
  final List<DocumentBlockCommentEdit> edits;
  final List<DocumentBlockCommentSelection> selections;

  const DocumentBlockCommentPlan({
    required this.version,
    required this.edits,
    required this.selections,
  });
}

/// One Emmet numeric edit resolved by the Rust UTF-16 planner.
class TextNumberAdjustmentPlan {
  final int startUtf16;
  final int endUtf16;
  final String removedText;
  final String insertedText;

  const TextNumberAdjustmentPlan({
    required this.startUtf16,
    required this.endUtf16,
    required this.removedText,
    required this.insertedText,
  });
}

/// One absolute UTF-16 selection and the inserted paste length used to query
/// the Rust overtype-paste replacement range.
class DocumentOvertypePasteSelection {
  final int startUtf16;
  final int endUtf16;
  final int insertedUtf16;

  const DocumentOvertypePasteSelection({
    required this.startUtf16,
    required this.endUtf16,
    required this.insertedUtf16,
  });

  List<int> toJson() => [startUtf16, endUtf16, insertedUtf16];
}

/// A bounded batch of paste-overwrite ranges resolved against one Rust version.
class DocumentOvertypePasteRanges {
  final int version;
  final List<DocumentDeleteRange> ranges;

  const DocumentOvertypePasteRanges({
    required this.version,
    required this.ranges,
  });
}

/// Absolute Rust-document UTF-16 offset resolved from an LSP position.
class DocumentPosition {
  final int version;
  final int line;
  final int character;
  final int offsetUtf16;

  const DocumentPosition({
    required this.version,
    required this.line,
    required this.character,
    required this.offsetUtf16,
  });
}

/// One horizontal UTF-16 window from a line in the Rust document.
class DocumentLineWindow {
  final int line;
  final int startUtf16;
  final int endUtf16;
  final String text;

  const DocumentLineWindow({
    required this.line,
    required this.startUtf16,
    required this.endUtf16,
    required this.text,
  });
}

/// Bounded line windows and metadata from one Rust document snapshot.
class DocumentLinesRead {
  final int version;
  final int totalUtf16Length;
  final int lineCount;
  final int firstLine;
  final List<DocumentLineWindow> lines;

  const DocumentLinesRead({
    required this.version,
    required this.totalUtf16Length,
    required this.lineCount,
    required this.firstLine,
    required this.lines,
  });
}

/// A fixed-budget overview sample; line text contains only a bounded prefix.
class DocumentMinimapSample {
  final int version;
  final int totalUtf16Length;
  final int lineCount;
  final List<DocumentMinimapLineSample> lines;

  const DocumentMinimapSample({
    required this.version,
    required this.totalUtf16Length,
    required this.lineCount,
    required this.lines,
  });
}

class DocumentMinimapLineSample {
  final int line;
  final int startUtf16;
  final int utf16Length;
  final String text;

  const DocumentMinimapLineSample({
    required this.line,
    required this.startUtf16,
    required this.utf16Length,
    required this.text,
  });
}

enum CompletionTriggerKind {
  invoked(1),
  character(2),
  incomplete(3);

  const CompletionTriggerKind(this.wireValue);
  final int wireValue;
}

class LspCompletionCandidate {
  const LspCompletionCandidate(this.label, this.insertText, this.metadata);
  final String label;
  final String insertText;
  final Map<String, Object?> metadata;
}

class CompletionResult {
  const CompletionResult(
    this.version,
    this.items, {
    this.candidates = const [],
    this.isIncomplete = false,
    this.languageGeneration,
    this.canResolve = false,
  });

  final int version;
  final List<String> items;
  final List<LspCompletionCandidate> candidates;
  final bool isIncomplete;
  final int? languageGeneration;
  final bool canResolve;
}

class CompletionDetails {
  const CompletionDetails({
    this.detail,
    this.documentation,
    this.markdown = false,
  });

  final String? detail;
  final String? documentation;
  final bool markdown;
}

enum SignatureHelpTrigger { invoked, character, contentChange }

typedef SignatureHelpProvider = ({
  bool supported,
  List<String> triggers,
  List<String> retriggers,
});

class SignatureParameter {
  SignatureParameter.fromJson(Map<String, Object?> json)
    : label = json['label'] is List
          ? List<int>.unmodifiable((json['label'] as List).cast<int>())
          : json['label'] as String,
      documentation = _signatureDocumentation(json['documentation']);

  /// A substring or a UTF-16 range within the signature label.
  final Object label;
  final HoverContent? documentation;
}

class SignatureInformation {
  SignatureInformation.fromJson(Map<String, Object?> value)
    : label = value['label'] as String,
      documentation = _signatureDocumentation(value['documentation']),
      activeParameter = value['activeParameter'] as int?,
      parameters = List.unmodifiable(
        (value['parameters'] as List).cast<Map<String, Object?>>().map(
          SignatureParameter.fromJson,
        ),
      );

  final String label;
  final HoverContent? documentation;
  final int? activeParameter;
  final List<SignatureParameter> parameters;
}

class SignatureHelpSnapshot {
  SignatureHelpSnapshot._(this.version, Map<String, Object?> value)
    : _wire = Map.unmodifiable(value),
      activeSignature = value['activeSignature'] as int,
      activeParameter = value['activeParameter'] as int?,
      signatures = List.unmodifiable(
        (value['signatures'] as List).cast<Map<String, Object?>>().map(
          SignatureInformation.fromJson,
        ),
      );

  final Map<String, Object?> _wire;
  final int version;
  final int activeSignature;
  final int? activeParameter;
  final List<SignatureInformation> signatures;

  Map<String, Object?> _withSelection(int index) => {
    ..._wire,
    'activeSignature': index,
  };
}

HoverContent? _signatureDocumentation(Object? document) => switch (document) {
  {'kind': final String kind, 'value': final String text} => HoverContent(
    kind == 'markdown' ? HoverFormat.markdown : HoverFormat.plaintext,
    text,
  ),
  _ => null,
};

enum HoverFormat { plaintext, markdown, code }

class HoverContent {
  const HoverContent(this.format, this.text, {this.language});

  final HoverFormat format;
  final String text;
  final String? language;
}

class HoverResult {
  const HoverResult(this.version, this.contents, this.range);

  final int version;
  final List<HoverContent> contents;
  final ({int start, int end})? range;
}

/// The enclosing UTF-16 range returned alongside a LocationLink selection.
class DefinitionTargetRange {
  const DefinitionTargetRange(
    this.line,
    this.character,
    this.endLine,
    this.endCharacter,
  );

  final int line;
  final int character;
  final int endLine;
  final int endCharacter;

  DefinitionTargetRange._fromJson(Map<String, Object?> json)
    : line = json['line'] as int,
      character = json['character'] as int,
      endLine = json['endLine'] as int,
      endCharacter = json['endCharacter'] as int;
}

/// The identifier range returned for one semantic definition target.
class DefinitionTarget {
  final String uri;
  final int line;
  final int character;
  final int? endLine;
  final int? endCharacter;
  final DefinitionTargetRange? targetRange;

  const DefinitionTarget({
    required this.uri,
    required this.line,
    required this.character,
    this.endLine,
    this.endCharacter,
    this.targetRange,
  });

  DefinitionTarget._fromJson(Map<String, Object?> json)
    : uri = json['uri'] as String,
      line = json['line'] as int,
      character = json['character'] as int,
      endLine = json['endLine'] as int,
      endCharacter = json['endCharacter'] as int,
      targetRange = switch (json['targetRange']) {
        final Map<String, Object?> range => DefinitionTargetRange._fromJson(
          range,
        ),
        _ => null,
      };
}

class DefinitionResult extends DefinitionTarget {
  final int version;
  final List<DefinitionTarget> alternatives;

  const DefinitionResult({
    required this.version,
    required super.uri,
    required super.line,
    required super.character,
    super.endLine,
    super.endCharacter,
    super.targetRange,
    this.alternatives = const [],
  });

  Iterable<DefinitionTarget> get targets sync* {
    yield this;
    yield* alternatives;
  }
}

class SemanticTokensResult {
  final int version;
  final List<Map<String, Object?>> tokens;

  const SemanticTokensResult(this.version, this.tokens);
}

/// Provider locations and the version of the reference query's source.
class ReferencesResult {
  const ReferencesResult({
    required this.version,
    required this.targets,
    this.unavailableCount = 0,
  });

  final int version;
  final int unavailableCount;

  /// References and definitions both use zero-based UTF-16 location ranges.
  final List<DefinitionTarget> targets;
}

/// Location providers that use the versioned definition result shape.
enum SymbolLocationKind {
  declaration(1),
  implementation(2),
  typeDefinition(3);

  const SymbolLocationKind(this.nativeValue);

  final int nativeValue;
}

enum HierarchyKind {
  call(1),
  type(2);

  const HierarchyKind(this.nativeValue);
  final int nativeValue;
}

enum HierarchyDirection {
  incoming(1),
  outgoing(2),
  supertypes(3),
  subtypes(4);

  const HierarchyDirection(this.nativeValue);
  final int nativeValue;
}

class HierarchyPosition {
  final int line;
  final int character;

  HierarchyPosition._fromJson(Map<String, Object?> json)
    : line = json['line'] as int,
      character = json['character'] as int;
}

class HierarchyRange {
  final HierarchyPosition start;
  final HierarchyPosition end;

  HierarchyRange._fromJson(Map<String, Object?> json)
    : start = HierarchyPosition._fromJson(
        json['start'] as Map<String, Object?>,
      ),
      end = HierarchyPosition._fromJson(json['end'] as Map<String, Object?>);
}

class HierarchyItem {
  final Map<String, Object?> _providerItem;
  final String name;
  final String uri;
  final int kind;
  final String? detail;
  final HierarchyRange range;
  final HierarchyRange selectionRange;

  HierarchyItem._fromJson(Map<String, Object?> json)
    : _providerItem = Map.unmodifiable(json),
      name = json['name'] as String,
      uri = json['uri'] as String,
      kind = json['kind'] as int,
      detail = json['detail'] is String ? json['detail'] as String : null,
      range = HierarchyRange._fromJson(json['range'] as Map<String, Object?>),
      selectionRange = HierarchyRange._fromJson(
        json['selectionRange'] as Map<String, Object?>,
      );
}

class HierarchyEntry {
  final HierarchyItem item;
  final List<HierarchyRange> fromRanges;

  HierarchyEntry._fromJson(Map<String, Object?> json)
    : item = HierarchyItem._fromJson(json['item'] as Map<String, Object?>),
      fromRanges = List.unmodifiable(
        (json['fromRanges'] as List<Object?>).cast<Map<String, Object?>>().map(
          HierarchyRange._fromJson,
        ),
      );
}

class HierarchyResult {
  final int? version;
  final List<HierarchyEntry> entries;

  bool get supported => version != null;

  const HierarchyResult._unsupported() : version = null, entries = const [];

  HierarchyResult._fromJson(Map<String, Object?> json)
    : version = json['version'] as int,
      entries = List.unmodifiable(
        (json['entries'] as List<Object?>).cast<Map<String, Object?>>().map(
          HierarchyEntry._fromJson,
        ),
      );
}

/// One unopened diagnostic and its workspace count information.
typedef WorkspaceDiagnosticCandidate = ({
  String uri,
  bool wrapped,
  Map<String, Object?> diagnostic,
  int unopenedTotal,
  int unopenedBeforeFile,
  int fileTotal,
});

/// A workspace diagnostic subscription and its native callback.
class LspDiagnosticSubscription {
  LspDiagnosticSubscription._(this._ffi, this._handle, this._callback);

  final AlulaFfi _ffi;
  Pointer<Void> _handle;
  final NativeCallable<LspDiagnosticsChangedNative> _callback;

  void resume() {
    if (_handle != nullptr) _ffi.lspDiagnosticsResume(_handle);
  }

  void close() {
    if (_handle == nullptr) return;
    _ffi.lspDiagnosticsUnsubscribe(_handle);
    _handle = nullptr;
    _callback.close();
  }
}

/// Symbols and ranges from a single version of the Rust document.
typedef DocumentSymbolSnapshot = ({
  int version,
  List<Map<String, Object?>> symbols,
});

enum _CodeActionOperation { list, prepare, execute }

enum CodeLensOperation { list, resolve, execute }
enum InlayHintOperation { list, resolve, execute }

enum DocumentColorOperation { list, present }

/// LSP / 语法能力的语义封装，见 docs/02 §2.2。
class AlulaLsp {
  final AlulaCore _core;

  AlulaLsp._(this._core);

  static AlulaLsp of(AlulaCore core) => AlulaLsp._(core);

  /// 启动语言服务器并挂接到文档。
  void start(int id, String workspaceRoot, List<String> cmd) {
    _check(_core._ffi.lspStartJson(id, workspaceRoot, jsonEncode(cmd)));
  }

  /// Detach one document and keep the workspace process available to peers.
  void stop(int id) => _check(_core._ffi.lspStopJson(id));

  /// 关闭工作区服务及其所有关联文档。
  void shutdownWorkspace(String workspaceRoot) {
    _check(_core._ffi.lspShutdownWorkspaceJson(workspaceRoot));
  }

  bool attachRunning(
    int id,
    String root, {
    bool html = false,
    WorkspaceLspFamily? family,
  }) {
    final service = _workspaceLspFamily(family, html);
    final result = service == WorkspaceLspFamily.standard
        ? _core._ffi.lspAttachRunningJson(id, root)
        : _scopedWorkspaceRequest(
            _core._ffi, service, id, root, '{"action":"attach"}');
    _check(result);
    return (jsonDecode(result) as Map<String, Object?>)['attached'] == true;
  }

  ({String state, int retryAfterMs}) workspaceStatus(
    String root, {
    bool html = false,
    WorkspaceLspFamily? family,
  }) {
    final selected = _workspaceLspFamily(family, html);
    final result = selected == WorkspaceLspFamily.standard
        ? _core._ffi.lspWorkspaceStatusJson(root)
        : _scopedWorkspaceRequest(
            _core._ffi, selected, 0, root, '{"action":"status"}');
    _check(result);
    final service = (jsonDecode(result) as Map<String, Object?>)['service']!
        as Map<String, Object?>;
    return (
      state: service['state']! as String,
      retryAfterMs: service['retryAfterMs']! as int,
    );
  }

  /// 声明文档 URI（file:/// 形式）。
  void setUri(int id, String uri) {
    _check(_core._ffi.docSetUriJson(id, uri));
  }

  /// 以当前全文发送 didOpen。
  void didOpen(int id, {String languageId = 'rust'}) {
    _check(_core._ffi.lspDidOpenJson(id, languageId));
  }

  /// 发送 didClose，但保留文档缓冲区以便 URI 改变后重新打开。
  void didClose(int id) {
    _check(_core._ffi.lspDidCloseJson(id));
  }

  /// Resolve a symbol through the requested versioned location provider.
  /// Returns null when the provider is unavailable, no target exists, the
  /// document changed, or the request timed out.
  Future<DefinitionResult?> definition(
    int id,
    int offsetUtf16, {
    SymbolLocationKind? kind,
    int timeoutMs = 8000,
    Future<void>? cancelSignal,
  }) async {
    final ffi = _core._ffi;
    final startJson = kind == null
        ? ffi.definitionStartJson(id, offsetUtf16, timeoutMs)
        : ffi.symbolLocationStartJson(
            id, offsetUtf16, kind.nativeValue, timeoutMs);
    _check(startJson);
    final start = jsonDecode(startJson) as Map<String, Object?>;
    if (start['supported'] == false) return null;
    final requestId = start['requestId'] as int;
    var cancelled = false;
    if (cancelSignal != null) {
      unawaited(cancelSignal.then((_) {
        cancelled = true;
      }));
    }
    try {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (cancelled) return null;
        final pollJson = _core._ffi.definitionPollJson(requestId);
        _check(pollJson);
        final poll = jsonDecode(pollJson) as Map<String, Object?>;
        switch (poll['status']) {
          case 'pending':
            continue;
          case 'completed':
            final targets = (poll['definitions'] as List<Object?>)
                .cast<Map<String, Object?>>();
            if (targets.isEmpty) return null;
            final primary = DefinitionTarget._fromJson(targets.first);
            return DefinitionResult(
              version: poll['version'] as int,
              uri: primary.uri,
              line: primary.line,
              character: primary.character,
              endLine: primary.endLine,
              endCharacter: primary.endCharacter,
              targetRange: primary.targetRange,
              alternatives: List.unmodifiable(
                targets.skip(1).map(DefinitionTarget._fromJson),
              ),
            );
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return null;
          default:
            throw StateError('未知定义请求状态：${poll['status']}');
        }
      }
    } finally {
      _core._ffi.definitionCancelJson(requestId);
    }
  }

  /// Query the attached reference provider at a UTF-16 document offset.
  /// Null means unavailable, cancelled, stale or timed out. A completed
  /// response can contain no references.
  Future<ReferencesResult?> references(
    int id,
    int offsetUtf16, {
    bool includeDeclaration = true,
    bool markdownFile = false,
    int timeoutMs = 8000,
    Future<void>? cancelSignal,
  }) async {
    final ffi = _core._ffi;
    final startJson = markdownFile
        ? ffi.markdownFileReferencesStartJson(id, timeoutMs)
        : ffi.referencesStartJson(
            id, offsetUtf16, includeDeclaration, timeoutMs);
    _check(startJson);
    final start = jsonDecode(startJson) as Map<String, Object?>;
    if (start['supported'] != true) return null;
    final requestId = start['requestId'] as int;
    var finished = false;
    if (cancelSignal != null) {
      unawaited(cancelSignal.then((_) {
        if (!finished) ffi.referencesCancelJson(requestId);
      }));
    }
    try {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final pollJson = ffi.referencesPollJson(requestId);
        _check(pollJson);
        final poll = jsonDecode(pollJson) as Map<String, Object?>;
        switch (poll['status']) {
          case 'pending':
            continue;
          case 'completed':
            final targets =
                (poll['references'] as List).cast<Map<String, Object?>>();
            return ReferencesResult(
              version: poll['version'] as int,
              unavailableCount: poll['unavailableCount'] as int? ?? 0,
              targets:
                  List.unmodifiable(targets.map(DefinitionTarget._fromJson)),
            );
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return null;
          default:
            throw StateError('未知引用请求状态：${poll['status']}');
        }
      }
    } finally {
      finished = true;
      ffi.referencesCancelJson(requestId);
    }
  }

  ({bool document, bool selection}) formattingProvider(int id) {
    final flags = _core._ffi.formattingProvider(id);
    return (document: flags & 1 != 0, selection: flags & 2 != 0);
  }

  List<String> formattingTriggers(int id) {
    final result = _core._ffi.formattingTriggersJson(id);
    _check(result);
    final reply = jsonDecode(result) as Map<String, Object?>;
    return (reply['triggers'] as List<Object?>).cast<String>();
  }

  Future<Map<String, Object?>?> format(
    int id,
    int version,
    Map<String, Object> options, {
    (int, int)? range,
    ({int offset, String character})? onType,
    int? timeoutMs,
    int? generation,
    required Future<void> cancelSignal,
  }) async {
    final ffi = _core._ffi;
    final raw = ffi.formattingStartJson(
      id,
      jsonEncode({
        'version': version,
        'generation': generation,
        'range': range == null ? null : [range.$1, range.$2],
        if (onType != null)
          'onType': {'offset': onType.offset, 'character': onType.character},
        'timeoutMs': timeoutMs,
        'options': options,
      }),
    );
    _check(raw);
    final start = jsonDecode(raw) as Map<String, Object?>;
    final request = start['requestId'];
    if (request is! int) return null;
    var finished = false;
    unawaited(
      cancelSignal.then((_) {
        if (!finished) ffi.cancelFormatting(request);
      }),
    );
    try {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final raw = ffi.formattingPollJson(request);
        _check(raw);
        final reply = jsonDecode(raw) as Map<String, Object?>;
        switch (reply['status']) {
          case 'pending':
            continue;
          case 'completed':
            return reply;
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return null;
          default:
            throw StateError('未知格式化请求状态');
        }
      }
    } finally {
      finished = true;
      ffi.cancelFormatting(request);
    }
  }

  ({int generation, int revision, bool resolve})? codeLensStatus(int id) {
    final raw = _core._ffi.codeLensStatusJson(id);
    _check(raw);
    final reply = jsonDecode(raw) as Map<String, Object?>;
    final source = reply['source'] as Map<String, Object?>?;
    if (source == null) return null;
    return (
      generation: source['generation'] as int,
      revision: source['revision'] as int,
      resolve: source['resolve'] as bool,
    );
  }

  Future<Map<String, Object?>?> codeLensRequest(
    int id,
    CodeLensOperation operation, {
    required int version,
    required int generation,
    required int revision,
    required Future<void> cancelSignal,
    Map<String, Object?>? item,
  }) async {
    final ffi = _core._ffi;
    final raw = ffi.codeLensStartJson(
      id,
      jsonEncode({
        'operation': operation.name,
        'version': version,
        'generation': generation,
        'revision': revision,
        if (operation == CodeLensOperation.resolve) 'item': item,
        if (operation == CodeLensOperation.execute) ...{
          'command': item?['command'],
          'arguments': item?['arguments'] ?? const [],
        },
      }),
    );
    return _pollInlineLanguageRequest(
      raw,
      (request) => ffi.codeLensPollJson(request, operation.index),
      (request) => ffi.cancelCodeLens(request, operation.index),
      cancelSignal,
    );
  }

  ({int generation, int revision, bool resolve})? inlayHintStatus(int id) {
    final raw = _core._ffi.inlayHintStatusJson(id);
    _check(raw);
    final reply = jsonDecode(raw) as Map<String, Object?>;
    final source = reply['source'] as Map<String, Object?>?;
    if (source == null) return null;
    return (
      generation: source['generation'] as int,
      revision: source['revision'] as int,
      resolve: source['resolve'] as bool,
    );
  }

  Future<Map<String, Object?>?> inlayHintRequest(
    int id,
    InlayHintOperation operation, {
    required int version,
    required int generation,
    required int revision,
    required Future<void> cancelSignal,
    required Map<String, Object?> arguments,
  }) {
    final ffi = _core._ffi;
    final raw = ffi.inlayHintStartJson(
      id,
      jsonEncode({
        'operation': operation.name,
        'version': version,
        'generation': generation,
        'revision': revision,
        ...arguments,
      }),
    );
    return _pollInlineLanguageRequest(
      raw,
      (request) => ffi.inlayHintPollJson(request, operation.index),
      (request) => ffi.cancelInlayHint(request, operation.index),
      cancelSignal,
    );
  }

  int? documentColorGeneration(int id) {
    final raw = _core._ffi.documentColorGenerationJson(id);
    _check(raw);
    return (jsonDecode(raw) as Map<String, Object?>)['generation'] as int?;
  }

  List<Object?>? defaultDocumentColors(int id, int version) {
    final raw = _core._ffi.defaultDocumentColorsJson(id, version);
    _check(raw);
    return (jsonDecode(raw) as Map<String, Object?>)['colors'] as List<Object?>?;
  }

  Future<Map<String, Object?>?> documentColorRequest(
    int id,
    DocumentColorOperation operation, {
    required int version,
    required int generation,
    required Future<void> cancelSignal,
    Map<String, Object?> arguments = const {},
  }) {
    final ffi = _core._ffi;
    final raw = ffi.documentColorStartJson(
      id,
      jsonEncode({
        'operation': operation.name,
        'version': version,
        'generation': generation,
        ...arguments,
      }),
    );
    return _pollInlineLanguageRequest(
      raw,
      (request) => ffi.documentColorPollJson(request, operation.index),
      (request) => ffi.cancelDocumentColor(request, operation.index),
      cancelSignal,
    );
  }

  Future<Map<String, Object?>?> _pollInlineLanguageRequest(
    String raw,
    String Function(int) poll,
    void Function(int) cancel,
    Future<void> cancelSignal,
  ) async {
    _check(raw);
    final start = jsonDecode(raw) as Map<String, Object?>;
    final request = start['requestId'];
    if (request is! int) return null;
    final completed = Completer<Map<String, Object?>?>();
    final timer = Timer.periodic(const Duration(milliseconds: 20), (timer) {
      try {
        final raw = poll(request);
        _check(raw);
        final reply = jsonDecode(raw) as Map<String, Object?>;
        switch (reply['status']) {
          case 'pending':
            return;
          case 'completed':
            completed.complete(reply);
          case 'stale' || 'timeout' || 'cancelled':
            completed.complete(null);
          default:
            throw StateError('未知行内语言服务请求状态');
        }
      } catch (error, stack) {
        completed.completeError(error, stack);
      }
      timer.cancel();
    });
    unawaited(
      cancelSignal.then((_) {
        if (!completed.isCompleted) {
          timer.cancel();
          completed.complete(null);
        }
      }),
    );
    try {
      return await completed.future;
    } finally {
      timer.cancel();
      cancel(request);
    }
  }

  bool hasCodeActionProvider(int id) =>
      _core._ffi.codeActionHasProvider(id) != 0;

  Future<Map<String, Object?>?> codeActions(
    int id,
    int start,
    int end, {
    String? only,
    bool automatic = false,
    required Future<void> cancelSignal,
  }) => _codeActionRequest(id, _CodeActionOperation.list, {
    'start': start,
    'end': end,
    'only': only,
    'automatic': automatic,
  }, cancelSignal);

  Future<Map<String, Object?>?> prepareCodeAction(
    int id,
    int version,
    int generation,
    String action, {
    required Future<void> cancelSignal,
  }) => _codeActionRequest(id, _CodeActionOperation.prepare, {
    'version': version,
    'generation': generation,
    'action': action,
  }, cancelSignal);

  Future<bool> executeCodeActionCommand(
    int id,
    int version,
    int generation,
    String command,
    List<Object?> arguments, {
    required Future<void> cancelSignal,
  }) async =>
      await _codeActionRequest(id, _CodeActionOperation.execute, {
        'version': version,
        'generation': generation,
        'command': command,
        'arguments': arguments,
      }, cancelSignal) !=
      null;

  Future<Map<String, Object?>?> _codeActionRequest(
    int id,
    _CodeActionOperation operation,
    Map<String, Object?> payload,
    Future<void> cancelSignal,
  ) async {
    final ffi = _core._ffi;
    final raw = ffi.codeActionStartJson(
      id,
      jsonEncode({'operation': operation.name, ...payload}),
    );
    _check(raw);
    final start = jsonDecode(raw) as Map<String, Object?>;
    if (start['status'] == 'completed') return start;
    final request = start['requestId'];
    if (request is! int) return null;
    var finished = false;
    unawaited(
      cancelSignal.then((_) {
        if (!finished) ffi.cancelCodeAction(request, operation.index);
      }),
    );
    try {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final raw = ffi.codeActionPollJson(request, operation.index);
        _check(raw);
        final reply = jsonDecode(raw) as Map<String, Object?>;
        switch (reply['status']) {
          case 'pending':
            continue;
          case 'completed':
            return reply;
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return null;
          default:
            throw StateError('未知代码操作请求状态');
        }
      }
    } finally {
      finished = true;
      ffi.cancelCodeAction(request, operation.index);
    }
  }

  bool hasRenameProvider(int id) => _core._ffi.renameHasProvider(id) != 0;

  /// A completed prepare can reject the location. A null reply means the
  /// provider is absent, the request was cancelled or its version expired.
  Future<Map<String, Object?>?> prepareRename(
    int id,
    int offsetUtf16, {
    Future<void>? cancelSignal,
  }) =>
      _requestRename(id, offsetUtf16, null, cancelSignal);

  Future<Map<String, Object?>?> renameSymbol(
    int id,
    int offsetUtf16,
    String newName, {
    Future<void>? cancelSignal,
  }) =>
      _requestRename(id, offsetUtf16, newName, cancelSignal);

  Future<Map<String, Object?>?> _requestRename(
    int id,
    int offset,
    String? newName,
    Future<void>? cancelSignal,
  ) =>
      _pollRename(
        _core._ffi.renameStartJson(id, offset, newName, 8000),
        newName == null,
        cancelSignal,
      );

  Future<Map<String, Object?>?> planMarkdownFileMoves(
    int workspaceDoc,
    String options, {
    required Future<void> cancelSignal,
  }) =>
      _pollRename(
        _core._ffi.markdownMoveStartJson(workspaceDoc, options, 12000),
        false,
        cancelSignal,
      );

  Future<Map<String, Object?>?> _pollRename(
    String reply,
    bool prepare,
    Future<void>? cancelSignal,
  ) async {
    final ffi = _core._ffi;
    _check(reply);
    final start = jsonDecode(reply) as Map<String, Object?>;
    if (start['status'] == 'completed') return start;
    final request = start['requestId'] as int?;
    if (request == null) return null;
    var finished = false;
    if (cancelSignal != null) {
      unawaited(cancelSignal.then((_) {
        if (!finished) ffi.renameCancelJson(request, prepare);
      }));
    }
    try {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final raw = ffi.renamePollJson(request, prepare);
        _check(raw);
        final reply = jsonDecode(raw) as Map<String, Object?>;
        switch (reply['status']) {
          case 'pending':
            continue;
          case 'completed':
            return reply;
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return null;
          default:
            throw StateError('未知改名请求状态：${reply['status']}');
        }
      }
    } finally {
      finished = true;
      ffi.renameCancelJson(request, prepare);
    }
  }

  /// Read the attached provider capability without requesting hierarchy data.
  bool hasHierarchyProvider(int id, HierarchyKind kind) =>
      _core._ffi.hierarchyHasProvider(id, kind.nativeValue) != 0;

  /// Prepare a hierarchy. A completed result may contain no items.
  /// Null means the request was cancelled, stale, or timed out.
  Future<HierarchyResult?> prepareHierarchy(
    int id,
    int offsetUtf16,
    HierarchyKind kind, {
    int timeoutMs = 8000,
    Future<void>? cancelSignal,
  }) => _pollHierarchy(
    _core._ffi.hierarchyPrepareStartJson(
      id,
      offsetUtf16,
      kind.nativeValue,
      timeoutMs,
    ),
    cancelSignal,
  );

  /// Expand a provider item from the same source document version.
  Future<HierarchyResult?> expandHierarchy(
    int id,
    int sourceVersion,
    HierarchyDirection direction,
    HierarchyItem item, {
    int timeoutMs = 8000,
    Future<void>? cancelSignal,
  }) => _pollHierarchy(
    _core._ffi.hierarchyExpandStartJson(
      id,
      sourceVersion,
      direction.nativeValue,
      jsonEncode(item._providerItem),
      timeoutMs,
    ),
    cancelSignal,
  );

  Future<HierarchyResult?> _pollHierarchy(
    String startJson,
    Future<void>? cancelSignal,
  ) async {
    _check(startJson);
    final start = jsonDecode(startJson) as Map<String, Object?>;
    if (start['supported'] == false) {
      return const HierarchyResult._unsupported();
    }
    if (start['status'] == 'stale') return null;

    final ffi = _core._ffi;
    final requestId = start['requestId'] as int;
    var cancelled = false;
    var finished = false;
    if (cancelSignal != null) {
      unawaited(
        cancelSignal.then((_) {
          cancelled = true;
          if (!finished) ffi.hierarchyCancelJson(requestId);
        }),
      );
    }
    try {
      while (!cancelled) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (cancelled) return null;
        final pollJson = ffi.hierarchyPollJson(requestId);
        _check(pollJson);
        final poll = jsonDecode(pollJson) as Map<String, Object?>;
        switch (poll['status']) {
          case 'pending':
            continue;
          case 'completed':
            return HierarchyResult._fromJson(poll);
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return null;
          default:
            throw StateError('未知层级请求状态：${poll['status']}');
        }
      }
      return null;
    } finally {
      finished = true;
      ffi.hierarchyCancelJson(requestId);
    }
  }

  /// Query the attached workspace provider. A null result means unsupported,
  /// cancelled, stale, or timed out; an empty list is a completed empty result.
  Future<List<Map<String, Object?>>?> workspaceSymbols(
    int id,
    String query, {
    int timeoutMs = 8000,
    Future<void>? cancelSignal,
  }) async =>
      _workspaceSymbolResults(
        _core._ffi.workspaceSymbolsStartJson(id, query, timeoutMs),
        cancelSignal,
      );

  Future<Map<String, Object?>?> resolveWorkspaceSymbol(
    int id,
    int providerGeneration,
    String item, {
    int timeoutMs = 8000,
    Future<void>? cancelSignal,
  }) async {
    final result = await _workspaceSymbolResults(
      _core._ffi.workspaceSymbolResolveStartJson(
        id,
        providerGeneration,
        item,
        timeoutMs,
      ),
      cancelSignal,
    );
    return result?.firstOrNull;
  }

  Future<List<Map<String, Object?>>?> _workspaceSymbolResults(
    String startJson,
    Future<void>? cancelSignal,
  ) async {
    _check(startJson);
    final start = jsonDecode(startJson) as Map<String, Object?>;
    final requestId = start['requestId'] as int?;
    if (requestId == null) return null;
    var cancelled = false;
    var finished = false;
    if (cancelSignal != null) {
      unawaited(cancelSignal.then((_) {
        cancelled = true;
        if (!finished) _core._ffi.workspaceSymbolsCancelJson(requestId);
      }));
    }
    try {
      while (!cancelled) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (cancelled) return null;
        final pollJson = _core._ffi.workspaceSymbolsPollJson(requestId);
        _check(pollJson);
        final poll = jsonDecode(pollJson) as Map<String, Object?>;
        switch (poll['status']) {
          case 'pending':
            continue;
          case 'completed':
            return (poll['symbols'] as List).cast<Map<String, Object?>>();
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return null;
          default:
            throw StateError('未知工作区符号请求状态：${poll['status']}');
        }
      }
      return null;
    } finally {
      finished = true;
      _core._ffi.workspaceSymbolsCancelJson(requestId);
    }
  }

  /// 最新诊断快照：{severity, line, character, message, source} 列表。
  List<Map<String, Object?>> diagnostics(int id) {
    final r =
        jsonDecode(_core._ffi.diagnosticsJson(id)) as Map<String, Object?>;
    if (r['ok'] != true) return const [];
    return (r['items'] as List).cast<Map<String, Object?>>();
  }

  /// Return one directional candidate from the live workspace diagnostics.
  /// Its provider version can be absent until the file is opened.
  WorkspaceDiagnosticCandidate? nextUnopenedDiagnostic(
    int id, {
    required String? cursorUri,
    required Iterable<String> openUris,
    Iterable<int> ownerDocumentIds = const [],
    bool forward = true,
    bool byPosition = false,
  }) {
    final raw = _core._ffi.lspNextUnopenedDiagnosticJson(id, jsonEncode({
      'cursorUri': cursorUri,
      'openUris': openUris.toList(growable: false),
      'ownerDocumentIds': ownerDocumentIds.toList(growable: false),
      'forward': forward,
      'sortOrder': byPosition ? 'position' : 'severity',
    }));
    _check(raw);
    final result = jsonDecode(raw) as Map<String, Object?>;
    final candidate = result['candidate'] as Map<String, Object?>?;
    if (candidate == null) return null;
    return (
      uri: candidate['uri'] as String,
      wrapped: candidate['wrapped'] as bool,
      diagnostic: candidate['diagnostic'] as Map<String, Object?>,
      unopenedTotal: candidate['unopenedTotal'] as int,
      unopenedBeforeFile: candidate['unopenedBeforeFile'] as int,
      fileTotal: candidate['fileTotal'] as int,
    );
  }

  /// Returns one page, an unchanged snapshot, or a stale continuation.
  /// A continuation must use the same open URI set as the first page.
  Map<String, Object?> unopenedDiagnosticsPage(
    int id, {
    required Iterable<String> openUris,
    Map<String, int> openVersions = const {},
    Iterable<int> ownerDocumentIds = const [],
    int limit = 128,
    Map<String, Object?>? cursor,
    String? knownSnapshot,
    bool? tableMode,
    int Function(String, String)? comparePaths,
  }) {
    final resume = cursor == null ? null : {...cursor};
    final order = resume?.remove('resourceOrder');
    final request = <String, Object?>{
      'openUris': openUris.toList(growable: false),
      'openVersions': openVersions,
      'ownerDocumentIds': ownerDocumentIds.toList(growable: false),
      'limit': limit,
      if (tableMode != null) 'tableMode': tableMode,
      if (resume != null) 'cursor': resume,
      if (knownSnapshot != null) 'knownSnapshot': knownSnapshot,
      if (order != null) ...{
        'resourceOrder': order,
        'orderSnapshot': resume!['snapshot'],
      },
    };
    Map<String, Object?> read() {
      final raw = _core._ffi.lspUnopenedDiagnosticsPageJson(id, jsonEncode(request));
      _check(raw);
      final result = jsonDecode(raw) as Map<String, Object?>;
      return result['page'] as Map<String, Object?>;
    }

    var page = read();
    if (page['status'] == 'resourceOrder') {
      // Return integer ranks for this snapshot only. Continuations reuse the
      // same permutation without sorting or shipping URI strings again.
      final resources = (page['resources'] as List).cast<String>();
      final paths = resources.map((uri) {
        try {
          return Uri.parse(uri).toFilePath();
        } on FormatException {
          return uri;
        } on UnsupportedError {
          return uri;
        }
      }).toList();
      final indices = List.generate(paths.length, (i) => i)..sort((a, b) {
        final order = comparePaths?.call(paths[a], paths[b]) ??
            paths[a].compareTo(paths[b]);
        return order == 0 ? a.compareTo(b) : order;
      });
      request['resourceOrder'] = indices;
      request['orderSnapshot'] = page['snapshot'];
      page = read();
    }
    final next = page['nextCursor'];
    if (next is Map<String, Object?> && request['resourceOrder'] != null) {
      next['resourceOrder'] = request['resourceOrder'];
    }
    return page;
  }

  LspDiagnosticSubscription? subscribeDiagnostics(
    int id,
    void Function() onChange,
  ) {
    final callback = NativeCallable<LspDiagnosticsChangedNative>.listener(onChange)
      ..keepIsolateAlive = false;
    try {
      final handle =
          _core._ffi.lspDiagnosticsSubscribe(id, callback.nativeFunction);
      if (handle != nullptr) {
        return LspDiagnosticSubscription._(_core._ffi, handle, callback);
      }
    } catch (_) {
      callback.close();
      rethrow;
    }
    callback.close();
    return null;
  }

  ({bool full, bool range, int generation, int revision})? semanticTokensStatus(
    int id,
  ) {
    final raw = _core._ffi.semanticTokensStatusJson(id);
    _check(raw);
    final reply = jsonDecode(raw) as Map<String, Object?>;
    final provider = reply['source'] as Map<String, Object?>?;
    if (provider == null) return null;
    return (
      full: provider['full'] as bool,
      range: provider['range'] as bool,
      generation: provider['generation'] as int,
      revision: provider['revision'] as int,
    );
  }

  void clearSemanticTokens(int id) => _core._ffi.clearSemanticTokens(id);

  /// Fetch versioned semantic tokens, allowing one full retry after a bad delta.
  Future<SemanticTokensResult?> semanticTokens(
    int id, {
    int timeoutMs = 8000,
    (int, int)? window,
    bool Function()? isCurrent,
  }) async {
    final ffi = _core._ffi;
    final watch = Stopwatch()..start();
    for (var attempt = 0; attempt < 2; attempt++) {
      final remaining = timeoutMs - watch.elapsedMilliseconds;
      if (remaining <= 0 || isCurrent?.call() == false) return null;
      final startJson = window == null
          ? ffi.semanticTokensStartJson(id, remaining)
          : ffi.semanticTokensViewStartJson(
              id,
              window.$1,
              window.$2,
              remaining,
            );
      _check(startJson);
      final start = jsonDecode(startJson) as Map<String, Object?>;
      final requestId = start['requestId'];
      if (requestId is! int) return null;
      try {
        pollRequest:
        while (true) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          if (isCurrent?.call() == false) return null;
          final pollJson = ffi.semanticTokensPollJson(requestId);
          _check(pollJson);
          final poll = jsonDecode(pollJson) as Map<String, Object?>;
          switch (poll['status']) {
            case 'pending':
              continue;
            case 'completed':
              return SemanticTokensResult(
                poll['version'] as int,
                (poll['tokens'] as List).cast<Map<String, Object?>>(),
              );
            case 'retryFull':
              break pollRequest;
            case 'stale' || 'timeout' || 'cancelled':
              return null;
            default:
              throw StateError('未知语义令牌请求状态：${poll['status']}');
          }
        }
      } finally {
        ffi.semanticTokensCancelJson(requestId);
      }
    }
    return null;
  }

  /// 异步补全；仅在请求进行时每 20ms 检查一次，取消/过期/超时返回 null。
  Future<CompletionResult?> completion(
    int id,
    int offsetUtf16, {
    int timeoutMs = 8000,
    bool Function()? isCurrent,
    CompletionTriggerKind trigger = CompletionTriggerKind.invoked,
    String? triggerCharacter,
  }) async {
    if (isCurrent?.call() == false) return null;
    final startJson = _core._ffi.completionStartContextJson(
      id,
      offsetUtf16,
      timeoutMs,
      trigger.wireValue,
      triggerCharacter,
    );
    _check(startJson);
    final start = jsonDecode(startJson) as Map<String, Object?>;
    final requestId = start['requestId'] as int?;
    if (requestId == null) return null;
    try {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (isCurrent?.call() == false) return null;
        final pollJson = _core._ffi.completionPollJson(requestId);
        _check(pollJson);
        final poll = jsonDecode(pollJson) as Map<String, Object?>;
        switch (poll['status']) {
          case 'pending':
            continue;
          case 'completed':
            return CompletionResult(
              poll['version'] as int,
              (poll['items'] as List).cast<String>(),
              candidates: [
                for (final item in (poll['candidates'] as List).cast<Map<String, Object?>>())
                  LspCompletionCandidate(
                    item['label']! as String,
                    item['insertText']! as String,
                    item['metadata']! as Map<String, Object?>,
                  ),
              ],
              isIncomplete: poll['isIncomplete'] == true,
              languageGeneration: poll['languageGeneration'] as int?,
              canResolve: poll['canResolve'] == true,
            );
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return null;
          default:
            throw StateError('未知补全请求状态：${poll['status']}');
        }
      }
    } finally {
      _core._ffi.completionCancelJson(requestId);
    }
  }

  Future<CompletionDetails?> resolveCompletion(
    int id,
    int version,
    int languageGeneration,
    Map<String, Object?> item, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) return null;
    final start = _core._ffi.completionResolveStartJson(
      id, version, languageGeneration, jsonEncode(item),
    );
    _check(start);
    final request = (jsonDecode(start) as Map<String, Object?>)['requestId'];
    if (request is! int) return null;
    try {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (!isCurrent()) return null;
        final raw = _core._ffi.completionPollJson(request);
        _check(raw);
        final poll = jsonDecode(raw) as Map<String, Object?>;
        switch (poll['status']) {
          case 'pending':
            continue;
          case 'completed':
            return CompletionDetails(
              detail: poll['detail'] as String?,
              documentation: poll['documentation'] as String?,
              markdown: poll['markdown'] == true,
            );
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return null;
          default:
            throw StateError('未知补全详情请求状态：${poll['status']}');
        }
      }
    } finally {
      _core._ffi.completionCancelJson(request);
    }
  }

  Future<bool> executeCompletionCommand(
    int id,
    int version,
    int languageGeneration,
    String command,
    List<Object?> arguments,
  ) async {
    final start = _core._ffi.completionCommandStartJson(
      id,
      version,
      languageGeneration,
      jsonEncode({'command': command, 'arguments': arguments}),
    );
    _check(start);
    final request = (jsonDecode(start) as Map<String, Object?>)['requestId'];
    if (request is! int) return false;
    try {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final poll = _core._ffi.completionPollJson(request);
        _check(poll);
        switch ((jsonDecode(poll) as Map<String, Object?>)['status']) {
          case 'pending':
            continue;
          case 'completed':
            return true;
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return false;
          default:
            throw StateError('未知补全命令状态');
        }
      }
    } finally {
      _core._ffi.completionCancelJson(request);
    }
  }

  ({bool supported, List<String> characters}) completionProvider(int id) {
    final result = _core._ffi.completionTriggersJson(id);
    _check(result);
    final payload = jsonDecode(result) as Map<String, Object?>;
    return (
      supported: payload['supported'] == true,
      characters: (payload['characters']! as List).cast<String>(),
    );
  }

  /// 同步兼容入口；工作台使用上面的异步方法。
  List<String> completionBlocking(int id, int offsetUtf16,
      {int timeoutMs = 8000}) {
    final r = jsonDecode(_core._ffi.completionJson(id, offsetUtf16, timeoutMs))
        as Map<String, Object?>;
    if (r['ok'] != true) return const [];
    return (r['items'] as List).cast<String>();
  }

  SignatureHelpProvider signatureHelpProvider(int id) {
    final raw = _core._ffi.signatureHelpProviderJson(id);
    _check(raw);
    final value = jsonDecode(raw) as Map<String, Object?>;
    return (
      supported: value['supported'] == true,
      triggers: List.unmodifiable((value['triggers'] as List).cast<String>()),
      retriggers: List.unmodifiable(
        (value['retriggers'] as List).cast<String>(),
      ),
    );
  }

  Future<SignatureHelpSnapshot?> signatureHelp(
    int id,
    int offsetUtf16, {
    required SignatureHelpTrigger trigger,
    String? character,
    required bool retrigger,
    SignatureHelpSnapshot? previous,
    int? previousSelection,
    int timeoutMs = 4000,
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) return null;
    final context = {
      'triggerKind': trigger.index + 1,
      if (character != null) 'triggerCharacter': character,
      'isRetrigger': retrigger,
      if (previous != null)
        'activeSignatureHelp': previous._withSelection(
          previousSelection ?? previous.activeSignature,
        ),
    };
    final raw = _core._ffi.signatureHelpStartJson(
      id,
      offsetUtf16,
      timeoutMs,
      jsonEncode(context),
    );
    _check(raw);
    final request = (jsonDecode(raw) as Map<String, Object?>)['requestId'];
    if (request is! int) return null;
    try {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (!isCurrent()) return null;
        final raw = _core._ffi.signatureHelpPollJson(request);
        _check(raw);
        final value = jsonDecode(raw) as Map<String, Object?>;
        switch (value['status']) {
          case 'pending':
            continue;
          case 'completed':
            final result = value['signatureHelp'] as Map<String, Object?>?;
            return result == null
                ? null
                : SignatureHelpSnapshot._(value['version'] as int, result);
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return null;
          default:
            throw StateError('未知 Signature Help 状态：${value['status']}');
        }
      }
    } finally {
      _core._ffi.signatureHelpCancelJson(request);
    }
  }

  /// Read Hover content for the requested position while the editor still
  /// owns it. A null result also covers an empty provider response.
  Future<HoverResult?> hover(
    int id,
    int offsetUtf16, {
    int timeoutMs = 4000,
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) return null;
    final raw = _core._ffi.hoverStartJson(id, offsetUtf16, timeoutMs);
    _check(raw);
    final start = jsonDecode(raw) as Map<String, Object?>;
    final requestId = start['requestId'];
    if (requestId is! int) return null;
    try {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (!isCurrent()) return null;
        final raw = _core._ffi.hoverPollJson(requestId);
        _check(raw);
        final poll = jsonDecode(raw) as Map<String, Object?>;
        switch (poll['status']) {
          case 'pending':
            continue;
          case 'completed':
            final result = poll['hover'] as Map<String, Object?>?;
            if (result == null) return null;
            final range = result['range'];
            return HoverResult(
              poll['version'] as int,
              List.unmodifiable([
                for (final item
                    in (result['contents'] as List).cast<Map<String, Object?>>())
                  HoverContent(
                    HoverFormat.values.byName(item['format'] as String),
                    item['text'] as String,
                    language: item['language'] as String?,
                  ),
              ]),
              switch (range) {
                {'startUtf16': final int start, 'endUtf16': final int end} =>
                  (start: start, end: end),
                _ => null,
              },
            );
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return null;
          default:
            throw StateError('未知 Hover 状态：${poll['status']}');
        }
      }
    } finally {
      _core._ffi.hoverCancelJson(requestId);
    }
  }

  /// Empty snapshots are definitive provider results. A null snapshot means
  /// the request was unavailable, superseded or timed out.
  Future<DocumentSymbolSnapshot?> documentSymbols(
    int id, {
    int timeoutMs = 8000,
    required Future<void> cancelSignal,
  }) async {
    final ffi = _core._ffi;
    final startJson = ffi.documentSymbolsStartJson(id, timeoutMs);
    _check(startJson);
    final start = jsonDecode(startJson) as Map<String, Object?>;
    final requestId = start['requestId'] as int?;
    if (requestId == null) return null;
    var cancelled = false;
    var finished = false;
    unawaited(cancelSignal.then((_) {
      cancelled = true;
      if (!finished) ffi.documentSymbolsCancelJson(requestId);
    }));
    try {
      while (!cancelled) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (cancelled) return null;
        final pollJson = ffi.documentSymbolsPollJson(requestId);
        _check(pollJson);
        final poll = jsonDecode(pollJson) as Map<String, Object?>;
        switch (poll['status']) {
          case 'pending':
            continue;
          case 'completed':
            return (
              version: poll['version'] as int,
              symbols: (poll['symbols'] as List).cast<Map<String, Object?>>(),
            );
          case 'stale':
          case 'timeout':
          case 'cancelled':
            return null;
          default:
            throw StateError('未知文档符号请求状态：${poll['status']}');
        }
      }
      return null;
    } finally {
      finished = true;
      ffi.documentSymbolsCancelJson(requestId);
    }
  }

  /// 文档语法符号（大纲离线、面包屑与 sticky scroll）：
  /// [{kind, name, start_utf16, line, end_line}]。
  ({int version, List<Map<String, Object?>> symbols})? symbols(int id) {
    final r = jsonDecode(_core._ffi.symbolsJson(id)) as Map<String, Object?>;
    if (r['ok'] != true) return null;
    return (
      version: r['version'] as int,
      symbols: (r['symbols'] as List).cast<Map<String, Object?>>(),
    );
  }

  /// Tree-sitter tokens with absolute UTF-16 ranges, kinds and theme scopes.
  ({int version, List<Map<String, Object?>> tokens})? syntax(int id) {
    final r = jsonDecode(_core._ffi.syntaxJson(id)) as Map<String, Object?>;
    if (r['ok'] != true) return null;
    return (
      version: r['version'] as int,
      tokens: (r['tokens'] as List).cast<Map<String, Object?>>(),
    );
  }

  /// didSave：触发 flycheck（cargo check 等）。
  void didSave(int id) {
    _check(_core._ffi.lspDidSaveJson(id));
  }
}

enum LocalFileKind { file, directory, other }

class LocalFileStat {
  const LocalFileStat({
    required this.kind,
    required this.size,
    required this.modifiedMilliseconds,
    required this.readonly,
    required this.isSymlink,
  });

  final LocalFileKind kind;
  final int size;
  final int? modifiedMilliseconds;
  final bool readonly;
  final bool isSymlink;
}

enum ResourceEditAction { commit, rollback, undo, redo, discard }

/// 工作区文件系统：文件元数据、目录枚举与文本读取。
class AlulaWorkspace {
  final AlulaCore _core;

  AlulaWorkspace._(this._core);

  static AlulaWorkspace of(AlulaCore core) => AlulaWorkspace._(core);

  /// 获取本地元数据。符号链接保留链接标记，并返回目标的类型和大小。
  LocalFileStat stat(String path) {
    final r = jsonDecode(_core._ffi.wsStatJson(path)) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error']! as Map<String, Object?>;
      throw AlulaException(err['code'] as String, jsonEncode(err['detail']));
    }
    final stat = r['stat']! as Map<String, Object?>;
    return LocalFileStat(
      kind: LocalFileKind.values.byName(stat['kind'] as String),
      size: stat['size'] as int,
      modifiedMilliseconds: stat['modifiedMs'] as int?,
      readonly: stat['readonly'] as bool,
      isSymlink: stat['isSymlink'] as bool,
    );
  }

  /// Creates an empty local file or directory without replacing existing entries.
  void createEntry(String parent, String relative, {required bool directory}) {
    _check(_core._ffi.wsCreateEntryJson(parent, relative, directory));
  }

  int beginResourceEdit(Iterable<String> roots) {
    final reply = _core._ffi.wsResourceEditBeginJson(jsonEncode(roots.toList()));
    _check(reply);
    return (jsonDecode(reply) as Map<String, Object?>)['transactionId']! as int;
  }

  bool stepResourceEdit(int id, Map<String, Object?> operation) {
    final reply = _core._ffi.wsResourceEditStepJson(id, jsonEncode(operation));
    _check(reply);
    return (jsonDecode(reply) as Map<String, Object?>)['changed'] == true;
  }

  void resourceEditAction(int id, ResourceEditAction action) =>
      _check(_core._ffi.wsResourceEditActionJson(id, action.index));

  /// Renames an entry within its parent without replacing another resource.
  void renameEntry(String source, String name) {
    _check(_core._ffi.wsRenameEntryJson(source, name));
  }

  /// Moves an entry to a local path without replacing another resource.
  void moveEntry(String source, String destination) {
    _check(_core._ffi.wsMoveEntryJson(source, destination));
  }

  ({String name, bool directory}) copyEntry(String source, String parent) {
    final response = _core._ffi.wsCopyEntryJson(source, parent);
    final result = jsonDecode(response) as Map<String, Object?>;
    if (result['ok'] != true) _check(response);
    return (name: result['name'] as String, directory: result['directory'] as bool);
  }

  Uint8List? deleteEntry(String root, String path,
      {required bool trash, required int undoBudget}) {
    final response = _core._ffi.wsDeleteOperationJson(jsonEncode({
      'operation': 'delete',
      'root': root,
      'path': path,
      'trash': trash,
      'undo_budget': undoBudget,
    }));
    final result = jsonDecode(response) as Map<String, Object?>;
    if (result['ok'] != true) _check(response);
    final contents = result['contents'] as String?;
    return contents == null ? null : base64Decode(contents);
  }

  void restoreDeletedEntry(String root, String path, Uint8List contents) {
    _check(_core._ffi.wsDeleteOperationJson(jsonEncode({
      'operation': 'restore',
      'root': root,
      'path': path,
      'contents': base64Encode(contents),
    })));
  }

  /// 枚举目录：[{name, path, is_dir, size}]（目录在前）。
  List<Map<String, Object?>> listDir(String path) {
    final r =
        jsonDecode(_core._ffi.wsListDirJson(path)) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error'];
      throw AlulaException(
        err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(err),
      );
    }
    return (r['entries'] as List).cast<Map<String, Object?>>();
  }

  /// 读取受支持编码的文本，内容规范化为 LF，并保留编码/BOM/EOL 元数据。
  DecodedTextFile readFileDocument(String path, {TextEncoding? encoding}) {
    final r = jsonDecode(_core._ffi.wsReadFileDocumentJson(path, encoding?.id))
        as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error'];
      throw AlulaException(
        err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(err),
      );
    }
    return DecodedTextFile(
      content: r['content'] as String,
      options: TextFileOptions.fromJson(r),
    );
  }

  String readFile(String path) => readFileDocument(path).content;

  /// A null [expected] requires the original path to be vacant.
  void restoreFileSnapshot(String path, String snapshot, Uint8List? expected) {
    _check(_core._ffi.docRestoreSnapshotJson(path, snapshot, expected));
  }
}

class AlulaResourceStatus {
  const AlulaResourceStatus({
    required this.pressure,
    required this.totalBytes,
    required this.availableBytes,
    required this.source,
    required this.transitionedToCritical,
    required this.stoppedSearchProcesses,
  });

  final String pressure;
  final int totalBytes;
  final int availableBytes;
  final String source;
  final bool transitionedToCritical;
  final int stoppedSearchProcesses;
}

class AlulaManagedProcess {
  const AlulaManagedProcess({
    required this.rootPid,
    required this.pid,
    required this.parentPid,
    required this.name,
    required this.label,
    required this.kind,
    required this.workspace,
    required this.residentBytes,
  });

  final int rootPid;
  final int pid;
  final int? parentPid;
  final String name;
  final String label;
  final String kind;
  final String? workspace;
  final int residentBytes;
}

/// Process lifecycle and pressure status exposed by the Rust supervisor.
class AlulaRuntime {
  AlulaRuntime._(this._core);

  final AlulaCore _core;

  AlulaResourceStatus sampleResourceStatus() {
    final json = _core._ffi.resourceStatusJson();
    _check(json);
    final r = jsonDecode(json) as Map<String, Object?>;
    return AlulaResourceStatus(
      pressure: r['pressure'] as String,
      totalBytes: r['totalBytes'] as int,
      availableBytes: r['availableBytes'] as int,
      source: r['source'] as String,
      transitionedToCritical: r['transitionedToCritical'] as bool,
      stoppedSearchProcesses: r['stoppedSearchProcesses'] as int,
    );
  }

  List<AlulaManagedProcess> processSnapshot() {
    final json = _core._ffi.processSnapshotJson();
    _check(json);
    final r = jsonDecode(json) as Map<String, Object?>;
    return (r['processes'] as List)
        .cast<Map<String, Object?>>()
        .map((process) => AlulaManagedProcess(
              rootPid: process['rootPid'] as int,
              pid: process['pid'] as int,
              parentPid: process['parentPid'] as int?,
              name: process['name'] as String,
              label: process['label'] as String,
              kind: process['kind'] as String,
              workspace: process['workspace'] as String?,
              residentBytes: process['residentBytes'] as int,
            ))
        .toList(growable: false);
  }

  void registerProcess(int pid, String kind, String label, String? workspace) {
    _check(_core._ffi.processRegisterJson(pid, kind, label, workspace));
  }

  void unregisterProcess(int pid) {
    _check(_core._ffi.processUnregisterJson(pid));
  }
}

void _check(String json) {
  final r = jsonDecode(json) as Map<String, Object?>;
  if (r['ok'] != true) {
    final err = r['error'];
    throw AlulaException(
      err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
      jsonEncode(err),
    );
  }
}

/// 文档句柄：封装 id 与本地版本号，提交增量操作。
class AlulaDoc {
  final AlulaCore core;
  final int id;
  final bool readOnly;

  /// 本地视角的当前版本（与 Rust 侧确认过的最新版本一致）。
  int version;

  AlulaDoc._(this.core, this.id, this.version, {this.readOnly = false});

  /// Resolve a zero-based line from Rust without scanning the document in Dart.
  DocumentLineOffset lineOffset(int line) {
    if (line < 0) throw RangeError.value(line, 'line', 'must be non-negative');
    final json = core._ffi.docLineOffsetJson(id, line);
    final r = jsonDecode(json) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error'];
      throw AlulaException(
        err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(err),
      );
    }
    final offset = DocumentLineOffset(
      version: r['version'] as int,
      totalUtf16Length: r['totalUtf16Length'] as int,
      lineCount: r['lineCount'] as int,
      line: r['line'] as int,
      offsetUtf16: r['offsetUtf16'] as int,
    );
    version = offset.version;
    return offset;
  }

  /// Resolve up to [maxSelections] rectangular rows in Rust without reading
  /// the full document or making one FFI call per line.
  DocumentColumnSelections columnSelectionsUtf16({
    required int anchorLine,
    required int anchorColumnUtf16,
    required int activeLine,
    required int activeColumnUtf16,
    required int maxSelections,
  }) {
    if (anchorLine < 0 ||
        activeLine < 0 ||
        maxSelections < 1 ||
        maxSelections > maxDocColumnSelections) {
      throw RangeError(
        'Column selection lines must be non-negative and the limit must be 1..$maxDocColumnSelections',
      );
    }
    if (anchorColumnUtf16 < 0 || activeColumnUtf16 < 0) {
      throw RangeError('Column selection offsets must be non-negative');
    }
    final json = core._ffi.docColumnSelectionsJson(
      id,
      anchorLine,
      anchorColumnUtf16,
      activeLine,
      activeColumnUtf16,
      maxSelections,
    );
    final r = jsonDecode(json) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error'];
      throw AlulaException(
        err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(err),
      );
    }
    final resultVersion = r['version'] as int;
    final selections = (r['selections'] as List<dynamic>).map((item) {
      final selection = item as Map<String, Object?>;
      return DocumentColumnSelection(
        line: selection['line'] as int,
        baseOffsetUtf16: selection['baseOffsetUtf16'] as int,
        extentOffsetUtf16: selection['extentOffsetUtf16'] as int,
      );
    }).toList(growable: false);
    if (selections.isEmpty ||
        selections.length > maxSelections ||
        selections.first.line != activeLine ||
        selections.map((selection) => selection.line).toSet().length !=
            selections.length ||
        selections.any((selection) =>
            selection.line < 0 ||
            selection.baseOffsetUtf16 < 0 ||
            selection.extentOffsetUtf16 < 0)) {
      throw StateError('Alula returned invalid rectangular selection ranges');
    }
    version = resultVersion;
    return DocumentColumnSelections(
      version: resultVersion,
      selections: selections,
    );
  }

  /// Resolve logical-line Home/End targets without reading line text into Dart.
  DocumentLineBoundary lineBoundary(int offsetUtf16) {
    if (offsetUtf16 < 0) {
      throw RangeError.value(
          offsetUtf16, 'offsetUtf16', 'must be non-negative');
    }
    final json = core._ffi.docLineBoundaryJson(id, offsetUtf16);
    final r = jsonDecode(json) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error'];
      throw AlulaException(
        err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(err),
      );
    }
    final boundary = DocumentLineBoundary(
      version: r['version'] as int,
      line: r['line'] as int,
      startUtf16: r['startUtf16'] as int,
      firstNonWhitespaceUtf16: r['firstNonWhitespaceUtf16'] as int,
      endUtf16: r['endUtf16'] as int,
    );
    version = boundary.version;
    return boundary;
  }

  /// Read the editor link containing this absolute document offset.
  DocumentLink? linkAt(int offsetUtf16) {
    if (offsetUtf16 < 0) {
      throw RangeError.value(
          offsetUtf16, 'offsetUtf16', 'must be non-negative');
    }
    final r = jsonDecode(core._ffi.docLinkAtJson(id, offsetUtf16))
        as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error'];
      throw AlulaException(
        err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(err),
      );
    }
    final link = r['link'] as Map<String, Object?>?;
    if (link == null) return null;
    return DocumentLink(
      version: r['version'] as int,
      uri: link['uri'] as String,
      isWeb: link['isWeb'] as bool,
      startUtf16: link['startUtf16'] as int,
      endUtf16: link['endUtf16'] as int,
    );
  }

  /// Convert a zero-based LSP UTF-16 line/column to a safe absolute offset.
  DocumentPosition positionAt(int offsetUtf16) {
    if (offsetUtf16 < 0) {
      throw RangeError.value(
          offsetUtf16, 'offsetUtf16', 'must be non-negative');
    }
    final json = core._ffi.docPositionJson(id, offsetUtf16);
    final r = jsonDecode(json) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error'];
      throw AlulaException(
        err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(err),
      );
    }
    final position = DocumentPosition(
      version: r['version'] as int,
      line: r['line'] as int,
      character: r['character'] as int,
      offsetUtf16: r['offsetUtf16'] as int,
    );
    version = position.version;
    return position;
  }

  DocumentPosition positionOffset(int line, int character) {
    if (line < 0) throw RangeError.value(line, 'line', 'must be non-negative');
    if (character < 0) {
      throw RangeError.value(character, 'character', 'must be non-negative');
    }
    final json = core._ffi.docPositionOffsetJson(id, line, character);
    final r = jsonDecode(json) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error'];
      throw AlulaException(
        err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(err),
      );
    }
    final result = DocumentPosition(
      version: r['version'] as int,
      line: r['line'] as int,
      character: r['character'] as int,
      offsetUtf16: r['offsetUtf16'] as int,
    );
    version = result.version;
    return result;
  }

  /// Move one word part in the Rust-owned document without reading its text.
  int wordPartOffset(int offsetUtf16, {required bool left}) {
    if (offsetUtf16 < 0) {
      throw RangeError.value(
          offsetUtf16, 'offsetUtf16', 'must be non-negative');
    }
    final json = core._ffi.docWordPartOffsetJson(
      id,
      offsetUtf16,
      left ? 0 : 1,
    );
    final r = jsonDecode(json) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error'];
      throw AlulaException(
        err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(err),
      );
    }
    version = r['version'] as int;
    return r['offsetUtf16'] as int;
  }

  /// Resolve VS Code style word-delete ranges for a bounded set of absolute
  /// UTF-16 carets without transferring document text to Dart.
  DocumentDeleteRanges wordDeleteRanges(
    List<int> offsetsUtf16, {
    required bool left,
  }) {
    if (offsetsUtf16.length > maxDocWordDeleteCarets) {
      throw RangeError.range(
        offsetsUtf16.length,
        0,
        maxDocWordDeleteCarets,
        'offsetsUtf16.length',
      );
    }
    if (offsetsUtf16.any((offset) => offset < 0)) {
      throw RangeError('Word-delete offsets must be non-negative');
    }
    final json = core._ffi.docDeleteWordRangesJson(
      id,
      offsetsUtf16,
      left ? 0 : 1,
    );
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error'];
      throw AlulaException(
        error is Map ? (error['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(error),
      );
    }
    final ranges = (result['ranges'] as List<Object?>).map((item) {
      final range = item as Map<String, Object?>;
      return DocumentDeleteRange(
        startUtf16: range['startUtf16'] as int,
        endUtf16: range['endUtf16'] as int,
      );
    }).toList(growable: false);
    version = result['version'] as int;
    return DocumentDeleteRanges(version: version, ranges: ranges);
  }

  /// Resolve VS Code style line-boundary delete ranges for a bounded set of
  /// absolute UTF-16 selections without transferring document text to Dart.
  DocumentDeleteRanges lineDeleteRanges(
    List<DocumentDeleteRange> selectionsUtf16, {
    required bool left,
  }) {
    if (selectionsUtf16.length > maxDocLineDeleteSelections) {
      throw RangeError.range(
        selectionsUtf16.length,
        0,
        maxDocLineDeleteSelections,
        'selectionsUtf16.length',
      );
    }
    if (selectionsUtf16.any(
        (selection) => selection.startUtf16 < 0 || selection.endUtf16 < 0)) {
      throw RangeError('Line-delete selection offsets must be non-negative');
    }
    final json = core._ffi.docDeleteLineRangesJson(
      id,
      selectionsUtf16
          .map((selection) => [selection.startUtf16, selection.endUtf16])
          .toList(growable: false),
      left ? 0 : 1,
    );
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error'];
      throw AlulaException(
        error is Map ? (error['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(error),
      );
    }
    final ranges = (result['ranges'] as List<Object?>).map((item) {
      final range = item as Map<String, Object?>;
      return DocumentDeleteRange(
        startUtf16: range['startUtf16'] as int,
        endUtf16: range['endUtf16'] as int,
      );
    }).toList(growable: false);
    version = result['version'] as int;
    return DocumentDeleteRanges(version: version, ranges: ranges);
  }

  /// Resolve bounded ASCII-space/tab deletions against the Rust document.
  DocumentDeleteRanges trimTrailingWhitespace() {
    final result = jsonDecode(core._ffi.docTrimTrailingWhitespaceJson(id))
        as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error'];
      throw AlulaException(
        error is Map ? (error['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(error),
      );
    }
    final version = result['version'] as int;
    final rawRanges = result['edits'] as List<Object?>;
    if (rawRanges.length > maxDocTrailingWhitespaceEdits) {
      throw StateError('Alula returned too many trailing-whitespace edits');
    }
    final ranges = rawRanges.map((item) {
      final range = item as Map<String, Object?>;
      return DocumentDeleteRange(
        startUtf16: range['startUtf16'] as int,
        endUtf16: range['endUtf16'] as int,
      );
    }).toList(growable: false);
    var previousEnd = 0;
    for (final range in ranges) {
      if (range.startUtf16 < previousEnd ||
          range.endUtf16 <= range.startUtf16) {
        throw StateError('Alula returned invalid trailing-whitespace ranges');
      }
      previousEnd = range.endUtf16;
    }
    this.version = version;
    return DocumentDeleteRanges(version: version, ranges: ranges);
  }

  /// Resolve Code-OSS indentation conversion against a Rust-owned snapshot.
  DocumentIndentationPlan convertIndentation({
    required bool insertSpaces,
    int tabSize = 4,
  }) {
    final result = jsonDecode(core._ffi.docConvertIndentationJson(
      id,
      insertSpaces: insertSpaces,
      tabSize: tabSize,
    )) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error'];
      throw AlulaException(
        error is Map ? (error['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(error),
      );
    }
    final rawPlan = result['plan'] as Map<String, Object?>;
    final version = rawPlan['version'] as int;
    final plannedInsertSpaces = rawPlan['insertSpaces'] as bool;
    final plannedTabSize = rawPlan['tabSize'] as int;
    if (plannedInsertSpaces != insertSpaces || plannedTabSize != tabSize) {
      throw StateError('Rust returned a different indentation mode');
    }
    final rawEdits = rawPlan['edits'] as List<Object?>;
    if (rawEdits.length > maxDocIndentationConversionEdits) {
      throw StateError('Alula returned too many indentation edits');
    }
    var previousEnd = 0;
    var payloadUtf16 = 0;
    bool isWhitespace(String text) =>
        text.runes.every((rune) => rune == 0x20 || rune == 0x09);
    final edits = rawEdits.map((item) {
      final edit = item as Map<String, Object?>;
      final parsed = DocumentIndentationEdit(
        startUtf16: edit['startUtf16'] as int,
        endUtf16: edit['endUtf16'] as int,
        removedText: edit['removedText'] as String,
        insertedText: edit['insertedText'] as String,
      );
      if (parsed.startUtf16 < previousEnd ||
          parsed.endUtf16 <= parsed.startUtf16 ||
          parsed.endUtf16 - parsed.startUtf16 != parsed.removedText.length ||
          !isWhitespace(parsed.removedText) ||
          !isWhitespace(parsed.insertedText)) {
        throw StateError('Alula returned an invalid indentation edit');
      }
      previousEnd = parsed.endUtf16;
      payloadUtf16 += parsed.removedText.length + parsed.insertedText.length;
      if (payloadUtf16 > maxDocIndentationConversionPayloadUtf16) {
        throw StateError('Alula returned an oversized indentation plan');
      }
      return parsed;
    }).toList(growable: false);
    return DocumentIndentationPlan(
      version: version,
      insertSpaces: plannedInsertSpaces,
      tabSize: plannedTabSize,
      edits: edits,
    );
  }

  /// Resolve Code-OSS line-comment edits from the Rust-authoritative snapshot.
  DocumentLineCommentPlan toggleLineComment(
    List<DocumentDeleteRange> selectionsUtf16,
    String lineComment, {
    bool? noIndent,
  }) {
    if (selectionsUtf16.length > maxDocLineCommentSelections) {
      throw RangeError.range(
        selectionsUtf16.length,
        0,
        maxDocLineCommentSelections,
        'selectionsUtf16.length',
      );
    }
    if (selectionsUtf16.any(
        (selection) => selection.startUtf16 < 0 || selection.endUtf16 < 0)) {
      throw RangeError('Line-comment selection offsets must be non-negative');
    }
    final json = core._ffi.docToggleLineCommentJson(
      id,
      selectionsUtf16
          .map((selection) => [selection.startUtf16, selection.endUtf16])
          .toList(growable: false),
      lineComment,
      noIndent: noIndent,
    );
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error'];
      throw AlulaException(
        error is Map ? (error['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(error),
      );
    }
    final edits = (result['edits'] as List<Object?>).map((item) {
      final edit = item as Map<String, Object?>;
      return DocumentLineCommentEdit(
        startUtf16: edit['startUtf16'] as int,
        endUtf16: edit['endUtf16'] as int,
        removedText: edit['removedText'] as String,
        insertedText: edit['insertedText'] as String,
      );
    }).toList(growable: false);
    version = result['version'] as int;
    return DocumentLineCommentPlan(version: version, edits: edits);
  }

  Map<String, Object?>? inspectEditing({
    required Map<String, Object?> rules,
    List<int> contextOffsets = const [],
    int? bracketOffset,
  }) {
    final response = core._ffi.docInspectEditingJson({
      'id': id,
      'rules': rules,
      'contextOffsets': contextOffsets,
      if (bracketOffset != null) 'bracketOffset': bracketOffset,
    });
    final result = jsonDecode(response) as Map<String, Object?>;
    if (result['ok'] != true) return null;
    return result['inspection'] as Map<String, Object?>?;
  }

  /// Resolve Code-OSS block-comment edits from the Rust-authoritative snapshot.
  DocumentBlockCommentPlan toggleBlockComment(
    List<DocumentDeleteRange> selectionsUtf16,
    String startToken,
    String endToken, {
    required bool insertSpace,
  }) {
    if (selectionsUtf16.length > maxDocBlockCommentSelections) {
      throw RangeError.range(
        selectionsUtf16.length,
        0,
        maxDocBlockCommentSelections,
        'selectionsUtf16.length',
      );
    }
    if (selectionsUtf16.any(
        (selection) => selection.startUtf16 < 0 || selection.endUtf16 < 0)) {
      throw RangeError('Block-comment selection offsets must be non-negative');
    }
    final json = core._ffi.docToggleBlockCommentJson(
      id,
      selectionsUtf16
          .map((selection) => [selection.startUtf16, selection.endUtf16])
          .toList(growable: false),
      startToken,
      endToken,
      insertSpace: insertSpace,
    );
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error'];
      throw AlulaException(
        error is Map ? (error['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(error),
      );
    }
    final edits = (result['edits'] as List<Object?>).map((item) {
      final edit = item as Map<String, Object?>;
      return DocumentBlockCommentEdit(
        startUtf16: edit['startUtf16'] as int,
        endUtf16: edit['endUtf16'] as int,
        removedText: edit['removedText'] as String,
        insertedText: edit['insertedText'] as String,
      );
    }).toList(growable: false);
    final mappedSelections =
        (result['selections'] as List<Object?>).map((item) {
      final selection = item as Map<String, Object?>;
      return DocumentBlockCommentSelection(
        startUtf16: selection['startUtf16'] as int,
        endUtf16: selection['endUtf16'] as int,
      );
    }).toList(growable: false);
    version = result['version'] as int;
    return DocumentBlockCommentPlan(
      version: version,
      edits: edits,
      selections: mappedSelections,
    );
  }

  /// Resolve Code-OSS transpose plans without transferring document text to Dart.
  DocumentTransposePlans transposeRanges(List<int> offsetsUtf16) {
    if (offsetsUtf16.length > maxDocTransposeCarets) {
      throw RangeError.range(
        offsetsUtf16.length,
        0,
        maxDocTransposeCarets,
        'offsetsUtf16.length',
      );
    }
    if (offsetsUtf16.any((offset) => offset < 0)) {
      throw RangeError('Transpose offsets must be non-negative');
    }
    final json = core._ffi.docTransposeRangesJson(id, offsetsUtf16);
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error'];
      throw AlulaException(
        error is Map ? (error['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(error),
      );
    }
    final plans = (result['plans'] as List<Object?>).map((item) {
      if (item == null) return null;
      final plan = item as Map<String, Object?>;
      return DocumentTransposePlan(
        startUtf16: plan['startUtf16'] as int,
        endUtf16: plan['endUtf16'] as int,
        removedText: plan['removedText'] as String,
        insertedText: plan['insertedText'] as String,
      );
    }).toList(growable: false);
    version = result['version'] as int;
    return DocumentTransposePlans(version: version, plans: plans);
  }

  /// Resolve the replacement ranges for overtype-mode paste from one Rust
  /// document snapshot without transferring editor text to Dart.
  DocumentOvertypePasteRanges overtypePasteRanges(
    List<DocumentOvertypePasteSelection> selectionsUtf16,
  ) {
    if (selectionsUtf16.length > maxDocOvertypePasteSelections) {
      throw RangeError.range(
        selectionsUtf16.length,
        0,
        maxDocOvertypePasteSelections,
        'selectionsUtf16.length',
      );
    }
    if (selectionsUtf16.any((selection) =>
        selection.startUtf16 < 0 ||
        selection.endUtf16 < 0 ||
        selection.insertedUtf16 < 0)) {
      throw RangeError(
          'Overtype-paste offsets and lengths must be non-negative');
    }
    final json = core._ffi.docOvertypePasteRangesJson(
      id,
      selectionsUtf16.map((selection) => selection.toJson()).toList(),
    );
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error'];
      throw AlulaException(
        error is Map ? (error['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(error),
      );
    }
    final ranges = (result['ranges'] as List<Object?>).map((item) {
      final range = item as Map<String, Object?>;
      return DocumentDeleteRange(
        startUtf16: range['startUtf16'] as int,
        endUtf16: range['endUtf16'] as int,
      );
    }).toList(growable: false);
    return DocumentOvertypePasteRanges(
      version: result['version'] as int,
      ranges: ranges,
    );
  }

  /// Read a bounded batch of line windows without mirroring the document.
  /// The requested worst case must fit within the total UTF-16 response cap.
  DocumentLinesRead readLines({
    required int firstLine,
    required int maxLines,
    int horizontalStartUtf16 = 0,
    int maxLineUtf16 = 2048,
    int maxTotalUtf16 = maxDocReadRangeUtf16,
  }) {
    if (firstLine < 0) {
      throw RangeError.value(firstLine, 'firstLine', 'must be non-negative');
    }
    if (horizontalStartUtf16 < 0) {
      throw RangeError.value(
        horizontalStartUtf16,
        'horizontalStartUtf16',
        'must be non-negative',
      );
    }
    if (maxLines < 1 || maxLines > maxDocReadLines) {
      throw RangeError.range(maxLines, 1, maxDocReadLines, 'maxLines');
    }
    if (maxLineUtf16 < 2 || maxLineUtf16 > maxDocReadRangeUtf16) {
      throw RangeError.range(
        maxLineUtf16,
        2,
        maxDocReadRangeUtf16,
        'maxLineUtf16',
      );
    }
    if (maxTotalUtf16 < 1 || maxTotalUtf16 > maxDocReadRangeUtf16) {
      throw RangeError.range(
        maxTotalUtf16,
        1,
        maxDocReadRangeUtf16,
        'maxTotalUtf16',
      );
    }
    if (maxLineUtf16 * maxLines > maxTotalUtf16) {
      throw RangeError.value(
        maxTotalUtf16,
        'maxTotalUtf16',
        'must cover maxLineUtf16 × maxLines',
      );
    }

    final json = core._ffi.docReadLinesJson(
      id,
      firstLine,
      maxLines,
      horizontalStartUtf16,
      maxLineUtf16,
      maxTotalUtf16,
    );
    final r = jsonDecode(json) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error'];
      throw AlulaException(
        err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(err),
      );
    }
    final lines = (r['lines'] as List<dynamic>).map((item) {
      final line = item as Map<String, Object?>;
      return DocumentLineWindow(
        line: line['line'] as int,
        startUtf16: line['startUtf16'] as int,
        endUtf16: line['endUtf16'] as int,
        text: line['text'] as String,
      );
    }).toList(growable: false);
    final page = DocumentLinesRead(
      version: r['version'] as int,
      totalUtf16Length: r['totalUtf16Length'] as int,
      lineCount: r['lineCount'] as int,
      firstLine: r['firstLine'] as int,
      lines: lines,
    );
    version = page.version;
    return page;
  }

  /// Read at most 512 representative lines with 48 UTF-16 units per prefix.
  DocumentMinimapSample readMinimapSample() {
    final json = core._ffi.docMinimapSampleJson(id);
    final r = jsonDecode(json) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error'];
      throw AlulaException(
        err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(err),
      );
    }
    final lineCount = r['lineCount'] as int;
    final lines = (r['lines'] as List<dynamic>).map((item) {
      final line = item as Map<String, Object?>;
      return DocumentMinimapLineSample(
        line: line['line'] as int,
        startUtf16: line['startUtf16'] as int,
        utf16Length: line['utf16Length'] as int,
        text: line['text'] as String,
      );
    }).toList(growable: false);
    if (lineCount < 1 ||
        lines.isEmpty ||
        lines.length > maxDocMinimapSampleLines ||
        lines.any((line) =>
            line.line < 0 ||
            line.line >= lineCount ||
            line.startUtf16 < 0 ||
            line.startUtf16 > (r['totalUtf16Length'] as int) ||
            line.utf16Length < 0 ||
            line.text.length > line.utf16Length ||
            line.text.length > maxDocMinimapLineSampleUtf16) ||
        lines.indexed.any((entry) =>
            entry.$1 > 0 &&
            (lines[entry.$1 - 1].line >= entry.$2.line ||
                lines[entry.$1 - 1].startUtf16 >= entry.$2.startUtf16))) {
      throw StateError('Alula returned an invalid bounded minimap sample');
    }
    final sample = DocumentMinimapSample(
      version: r['version'] as int,
      totalUtf16Length: r['totalUtf16Length'] as int,
      lineCount: lineCount,
      lines: lines,
    );
    version = sample.version;
    return sample;
  }

  /// Read at most [maxLenUtf16] UTF-16 units without transferring the full file.
  /// The returned end is adjusted to a Unicode scalar boundary.
  TextRangeRead readRange(int startUtf16, {required int maxLenUtf16}) {
    final json = core._ffi.docReadRangeJson(id, startUtf16, maxLenUtf16);
    final r = jsonDecode(json) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error'];
      throw AlulaException(
        err is Map ? (err['code'] as String? ?? 'Unknown') : 'Unknown',
        jsonEncode(err),
      );
    }
    final range = TextRangeRead(
      version: r['version'] as int,
      totalUtf16Length: r['totalUtf16Length'] as int,
      lineCount: r['lineCount'] as int,
      startUtf16: r['startUtf16'] as int,
      endUtf16: r['endUtf16'] as int,
      startLine: r['startLine'] as int,
      startCharacter: r['startCharacter'] as int,
      text: r['text'] as String,
    );
    version = range.version;
    return range;
  }

  /// 提交一批增量操作；成功返回 Rust 确认的版本号（应等于 version + ops 数）。
  int apply(List<TextOp> ops) => applyWith(version, ops);

  /// Replace the Rust-owned savepoint, for example after restoring a dirty
  /// journal entry whose savepoint came from a different on-disk snapshot.
  void setSavepoint(String text) {
    _requireOk(core._ffi.docSetSavepointJson(id, text));
  }

  /// Mark the current Rust text as the savepoint after a successful save.
  void markSaved() {
    _requireOk(core._ffi.docMarkSavedJson(id));
  }

  /// Exact dirty comparison against the Rust-owned savepoint.
  bool get isDirty {
    return _requireOk(core._ffi.docIsDirtyJson(id))['dirty'] as bool;
  }

  /// Compare an external snapshot with the Rust-owned savepoint.
  bool savepointMatches(String text) {
    return _requireOk(core._ffi.docSavepointMatchesJson(id, text))['matches']
        as bool;
  }

  Map<String, Object?> _requireOk(String json) {
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] == true) return result;
    final error = result['error'] as Map<String, Object?>?;
    throw AlulaException(
      error?['code'] as String? ?? 'Unknown',
      jsonEncode(error?['detail']),
    );
  }

  /// 以显式 baseVersion 提交（正常编辑走 [apply]；测试与恢复路径用本方法）。
  int applyWith(int baseVersion, List<TextOp> ops) {
    if (readOnly) throw AlulaException('ReadOnlyDocument', '文档为只读');
    final json = core._ffi.docApplyJson(
        id, baseVersion, jsonEncode(ops.map((o) => o.toJson()).toList()));
    final r = jsonDecode(json) as Map<String, Object?>;
    if (r['ok'] == true) {
      version = r['version'] as int;
      return version;
    }
    final err = r['error']! as Map<String, Object?>;
    if (err['code'] == 'VersionMismatch') {
      throw SyncMismatchException((err['detail'] as Map)['current'] as int);
    }
    throw AlulaException(err['code'] as String, jsonEncode(err['detail']));
  }

  /// 原子保存当前全文到路径，并应用编码/BOM/EOL（校验版本；docs/02 §6.3）。
  void saveFile(
    String path, {
    TextFileOptions options = TextFileOptions.defaults,
  }) {
    final json = core._ffi.docSaveFileWithOptionsJson(
      id,
      path,
      version,
      options.encoding.id,
      options.bom,
      options.lineEnding.id,
    );
    final r = jsonDecode(json) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error']! as Map<String, Object?>;
      if (err['code'] == 'VersionMismatch') {
        throw SyncMismatchException((err['detail'] as Map)['current'] as int);
      }
      throw AlulaException(err['code'] as String, jsonEncode(err['detail']));
    }
  }

  /// Atomically write prepared UTF-8 text, including its exact BOM and EOLs.
  void saveVerbatimUtf8File(String path) {
    final result = jsonDecode(core._ffi.docSaveFileJson(id, path, version))
        as Map<String, Object?>;
    if (result['ok'] == true) return;
    final error = result['error']! as Map<String, Object?>;
    if (error['code'] == 'VersionMismatch') {
      throw SyncMismatchException((error['detail'] as Map)['current'] as int);
    }
    throw AlulaException(error['code'] as String, jsonEncode(error['detail']));
  }

  /// 全量重同步：拉取 Rust 侧权威版本与全文。
  ResyncResult resync() {
    final r = jsonDecode(core._ffi.docResyncJson(id)) as Map<String, Object?>;
    if (r['ok'] == true) {
      version = r['version'] as int;
      return ResyncResult(version, r['content'] as String);
    }
    final err = r['error']! as Map<String, Object?>;
    throw AlulaException(err['code'] as String, jsonEncode(err['detail']));
  }

  bool _closed = false;

  void close() {
    if (_closed) return;
    _closed = true;
    core._ffi.docCloseJson(id);
  }
}

class AlulaWorkspaceEditResult {
  const AlulaWorkspaceEditResult(this.versions);

  final Map<int, int> versions;
}

class AlulaCore {
  final AlulaFfi _ffi;

  AlulaCore._(this._ffi);

  /// Stateless three-way merge projection entry point.
  late final AlulaMergeApi merge = AlulaMergeApi(_ffi);
  late final AlulaTypeScript typescript = AlulaTypeScript._(_ffi.typescript);

  /// 核心 ABI 版本（加载时已校验）。
  int get abiVersion => _ffi.abiVersion();

  /// A null [indentSize] requests folding. Otherwise the result contains
  /// relative line indexes and new indent columns.
  List<(int, int)> configuredLinePlan(
    List<(int, int)> lines, {
    int? indentSize,
    bool offSide = false,
  }) {
    final response = _ffi.configuredLinePlanJson({
      'lines': [for (final (column, flags) in lines) [column, flags]],
      'operation': indentSize == null
          ? {'kind': 'folding', 'offSide': offSide}
          : {'kind': 'reindent', 'indentSize': indentSize},
    });
    final result = jsonDecode(response) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error'] as Map<String, Object?>?;
      throw AlulaException(
        error?['code'] as String? ?? 'InvalidArgument',
        jsonEncode(error),
      );
    }
    return [
      for (final row in result['plan'] as List)
        (row[0] as int, row[1] as int),
    ];
  }

  /// Apply a Rust-backed Unicode full case mapping to a bounded text fragment.
  String transformCaseText(String text, {required bool uppercase}) {
    final json = _ffi.textTransformCaseJson(
      jsonEncode({'text': text, 'uppercase': uppercase}),
    );
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error']! as Map<String, Object?>;
      throw AlulaException(
        error['code'] as String? ?? 'Unknown',
        jsonEncode(error['detail']),
      );
    }
    return result['text'] as String;
  }

  /// Apply the Code-OSS Unicode title-boundary transform to a bounded fragment.
  String transformTitleCaseText(String text) {
    final json = _ffi.textTransformTitleCaseJson(jsonEncode({'text': text}));
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error']! as Map<String, Object?>;
      throw AlulaException(
        error['code'] as String? ?? 'Unknown',
        jsonEncode(error['detail']),
      );
    }
    return result['text'] as String;
  }

  /// Apply the Code-OSS Unicode camel-case transform to a bounded fragment.
  String transformCamelCaseText(String text) {
    final json = _ffi.textTransformCamelCaseJson(jsonEncode({'text': text}));
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error']! as Map<String, Object?>;
      throw AlulaException(
        error['code'] as String? ?? 'Unknown',
        jsonEncode(error['detail']),
      );
    }
    return result['text'] as String;
  }

  /// Apply the Code-OSS Unicode snake-case transform to a bounded fragment.
  String transformSnakeCaseText(String text) {
    final json = _ffi.textTransformSnakeCaseJson(jsonEncode({'text': text}));
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error']! as Map<String, Object?>;
      throw AlulaException(
        error['code'] as String? ?? 'Unknown',
        jsonEncode(error['detail']),
      );
    }
    return result['text'] as String;
  }

  /// Apply the Code-OSS Unicode Pascal-case transform to a bounded fragment.
  String transformPascalCaseText(String text) {
    final json = _ffi.textTransformPascalCaseJson(jsonEncode({'text': text}));
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error']! as Map<String, Object?>;
      throw AlulaException(
        error['code'] as String? ?? 'Unknown',
        jsonEncode(error['detail']),
      );
    }
    return result['text'] as String;
  }

  /// Resolve a numeric transform in one bounded logical-line slice.
  TextNumberAdjustmentPlan? adjustNumberText({
    required String text,
    required int caretUtf16,
    required int deltaMilli,
    required bool includesLineStart,
    required bool includesLineEnd,
  }) {
    final textLength = text.codeUnits.length;
    if (textLength > maxNumberAdjustmentWindowUtf16) {
      throw RangeError.range(
        textLength,
        0,
        maxNumberAdjustmentWindowUtf16,
        'text.codeUnits.length',
      );
    }
    if (caretUtf16 < 0 || caretUtf16 > textLength) {
      throw RangeError.range(caretUtf16, 0, textLength, 'caretUtf16');
    }
    final json = _ffi.textAdjustNumberJson(jsonEncode({
      'text': text,
      'caretUtf16': caretUtf16,
      'deltaMilli': deltaMilli,
      'includesLineStart': includesLineStart,
      'includesLineEnd': includesLineEnd,
    }));
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error']! as Map<String, Object?>;
      throw AlulaException(
        error['code'] as String? ?? 'Unknown',
        jsonEncode(error['detail']),
      );
    }
    final value = result['plan'];
    if (value == null) return null;
    final plan = value as Map<String, Object?>;
    return TextNumberAdjustmentPlan(
      startUtf16: plan['startUtf16'] as int,
      endUtf16: plan['endUtf16'] as int,
      removedText: plan['removedText'] as String,
      insertedText: plan['insertedText'] as String,
    );
  }

  /// LSP / 语法能力入口。
  AlulaLsp get lsp => AlulaLsp.of(this);

  /// 工作区文件系统入口。
  AlulaWorkspace get workspace => AlulaWorkspace.of(this);

  /// 子进程生命周期与资源压力入口。
  AlulaRuntime get runtime => AlulaRuntime._(this);

  /// Atomically applies one operation batch to each listed document.
  AlulaWorkspaceEditResult applyWorkspaceEdit(
    List<AlulaWorkspaceEditDocument> documents,
  ) {
    final json = _ffi.workspaceEditTransactionJson(
      jsonEncode(documents.map((document) => document.toJson()).toList()),
    );
    final result = jsonDecode(json) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error']! as Map<String, Object?>;
      throw AlulaException(
        error['code'] as String? ?? 'Unknown',
        jsonEncode(error['detail']),
      );
    }
    final versions = (result['versions'] as List)
        .cast<Map<String, Object?>>()
        .map((item) => MapEntry(item['id'] as int, item['version'] as int));
    return AlulaWorkspaceEditResult(
        Map.unmodifiable(Map.fromEntries(versions)));
  }

  /// 加载动态库并校验 ABI 版本。
  factory AlulaCore.load() {
    final ffi = AlulaFfi(loadAlulaCore());
    final abi = ffi.abiVersion();
    validateAbiVersion(abi);
    return AlulaCore._(ffi);
  }

  /// Rejects a Rust library compiled against a different FFI contract.
  static void validateAbiVersion(int actual) {
    if (actual != expectedAbiVersion) {
      throw StateError('Alula 核心 ABI 版本不匹配：期望 $expectedAbiVersion，实际 $actual。'
          '请重新运行 scripts/build_core。');
    }
  }

  /// Open another view of an existing process-wide Rust buffer.
  AlulaDoc retainDocumentView(int id) {
    final result =
        jsonDecode(_ffi.docRetainViewJson(id)) as Map<String, Object?>;
    if (result['ok'] != true) {
      final error = result['error']! as Map<String, Object?>;
      throw AlulaException(
          error['code'] as String, jsonEncode(error['detail']));
    }
    return AlulaDoc._(this, id, result['version'] as int);
  }

  /// 打开文档（初始全量传输仅此一次）。
  AlulaDoc openDoc(int id, String content, {bool readOnly = false}) {
    final r = jsonDecode(_ffi.docOpenJson(id, content)) as Map<String, Object?>;
    if (r['ok'] != true) {
      final err = r['error']! as Map<String, Object?>;
      throw AlulaException(err['code'] as String, jsonEncode(err['detail']));
    }
    return AlulaDoc._(this, id, r['version'] as int, readOnly: readOnly);
  }
}
