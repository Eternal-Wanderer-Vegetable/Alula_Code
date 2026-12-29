import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart'
    show
        kDoubleTapSlop,
        kDoubleTapTimeout,
        kPrimaryButton,
        kTouchSlop,
        PointerDeviceKind,
        PointerDownEvent,
        PointerMoveEvent,
        PointerUpEvent,
        PointerCancelEvent;
import 'package:flutter/rendering.dart' show AxisDirection, RenderEditable;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../bridge/alula_core.dart';
import 'bundled_language_editing.dart';
import 'editor_native_text_drag_drop.dart';
import 'editor_code_lens.dart';
import 'editor_document_colors.dart';
import 'editor_inlay_hints.dart';
import 'editor_line_ends.dart';
import 'editor_folding.dart';
import 'editor_rendering.dart';
import 'editor_quick_diff.dart';
import 'editor_scroll_controller.dart';
import 'inline_suggestions.dart';
import 'language_document_rules.dart';
import 'multi_selection.dart';
import 'occurrence_search.dart' show defaultMultiCursorLimit;
import 'text_drag_drop.dart';
import 'rust_text_input_window.dart';
import '../theme/workbench_typography.dart';

/// Editor fallbacks for the current platform: the rest of VS Code's default
/// `editor.fontFamily` plus the zh-Hans CJK face (docs/12-字体规范.md).
List<String> get editorFontFamilyFallbacks => WorkbenchFonts.editorFallback();

class _SyntaxTextEditingController extends TextEditingController {
  _SyntaxTextEditingController.fromValue(super.value) : super.fromValue();

  List<Map<String, Object?>> _tokens = const [];
  int _tokenVersion = -1;
  int _windowVersion = -2;
  int _windowStartUtf16 = 0;
  String _windowText = '';
  Color Function(String kind)? _colorForKind;
  TextStyle? Function(Map<String, Object?>)? _styleForToken;
  List<EditorFoldRange> _foldedRanges = const [];
  ({
    _EditorInlineGapLayout layout,
    InlineSpan span,
    double? tabLetterSpacing,
  })? inlineGap;
  Map<int, ({int end, InlineSpan span})> codeLensBreaks = const {};
  Map<int, EditorInlayGlyph> inlayGlyphs = const {};
  InlineSpan Function(EditorInlayGlyph, String, TextStyle, BuildContext)? buildInlayGlyph;

  void configureSyntax({
    required List<Map<String, Object?>> tokens,
    required int tokenVersion,
    required int windowVersion,
    required int windowStartUtf16,
    required String windowText,
    required Color Function(String kind)? colorForKind,
    required TextStyle? Function(Map<String, Object?>)? styleForToken,
    required List<EditorFoldRange> foldedRanges,
  }) {
    _tokens = tokens;
    _tokenVersion = tokenVersion;
    _windowVersion = windowVersion;
    _windowStartUtf16 = windowStartUtf16;
    _windowText = windowText;
    _colorForKind = colorForKind;
    _styleForToken = styleForToken;
    _foldedRanges = foldedRanges;
  }

  List<_ResolvedSyntaxToken> _visibleTokens() {
    final colorForKind = _colorForKind;
    if ((colorForKind == null && _styleForToken == null) ||
        _tokenVersion != _windowVersion ||
        text != _windowText ||
        text.isEmpty ||
        _tokens.isEmpty) {
      return const [];
    }

    final windowEnd = _windowStartUtf16 + text.length;
    var low = 0;
    var high = _tokens.length;
    // Rust returns ordered, non-overlapping document-absolute UTF-16 tokens.
    // Skip preceding tokens without copying the complete document token list.
    while (low < high) {
      final middle = (low + high) >> 1;
      final end = (_tokens[middle]['end_utf16'] as num?)?.toInt() ?? 0;
      if (end <= _windowStartUtf16) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }

    final visible = <_ResolvedSyntaxToken>[];
    for (var index = low; index < _tokens.length; index++) {
      final token = _tokens[index];
      final absoluteStart = (token['start_utf16'] as num?)?.toInt();
      final absoluteEnd = (token['end_utf16'] as num?)?.toInt();
      if (absoluteStart == null || absoluteEnd == null) continue;
      if (absoluteStart >= windowEnd) break;
      if (absoluteEnd <= _windowStartUtf16 || absoluteEnd <= absoluteStart) {
        continue;
      }
      final start =
          absoluteStart > _windowStartUtf16 ? absoluteStart : _windowStartUtf16;
      final end = absoluteEnd < windowEnd ? absoluteEnd : windowEnd;
      if (start >= end) continue;
      visible.add(
        _ResolvedSyntaxToken(
          start: start - _windowStartUtf16,
          end: end - _windowStartUtf16,
          style: _styleForToken?.call(token) ??
              TextStyle(
                  color: colorForKind?.call(token['kind'] as String? ?? '')),
        ),
      );
    }
    return visible;
  }

  List<EditorFoldRange> _visibleFoldedRanges() {
    if (text != _windowText || _foldedRanges.isEmpty) return const [];
    final composing = value.composing;
    if (!composing.isValid || composing.isCollapsed) return _foldedRanges;
    return _foldedRanges
        .where((range) =>
            composing.end <= range.hiddenStartUtf16 ||
            composing.start >= range.hiddenEndUtf16)
        .toList(growable: false);
  }

  bool get hasVisibleFoldedRanges => _visibleFoldedRanges().isNotEmpty;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
    bool includeInlineGap = true,
  }) {
    final visible = _visibleTokens();
    final foldedRanges = _visibleFoldedRanges();
    final configuredGap = includeInlineGap ? inlineGap : null;
    final gap = configuredGap?.layout.text == text ? configuredGap : null;
    final lensBreaks = includeInlineGap && text == _windowText &&
            (!value.composing.isValid || value.composing.isCollapsed)
        ? codeLensBreaks
        : const <int, ({int end, InlineSpan span})>{};
    final inlays = text == _windowText && (!value.composing.isValid || value.composing.isCollapsed)
        ? inlayGlyphs
        : const <int, EditorInlayGlyph>{};
    if (visible.isEmpty && foldedRanges.isEmpty && gap == null &&
        lensBreaks.isEmpty && inlays.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final composing =
        withComposing && value.composing.isValid && value.isComposingRangeValid
            ? value.composing
            : null;
    final boundaries = <int>{0, text.length};
    final gapOffset = gap?.layout.spanOffset;
    final styledSeparator = gap?.layout.separatorStyle != null;
    final gapEnd = gapOffset == null
        ? null
        : styledSeparator
            ? gap!.layout.lineBreak + 1
            : gapOffset + 1;
    final indentOffset = gap == null ||
            styledSeparator ||
            gap.layout.followingWhitespace != null
        ? null
        : gap.layout.lineBreak + 1;
    final nextCharacter = indentOffset == null ? null : text[indentOffset];
    final indent =
        nextCharacter == ' ' || nextCharacter == '\t' ? nextCharacter : null;
    if (gapOffset != null) {
      boundaries
        ..add(gapOffset)
        ..add(gapEnd!);
    }
    if (indent != null) boundaries.add(indentOffset! + 1);
    for (final token in visible) {
      boundaries
        ..add(token.start)
        ..add(token.end);
    }
    for (final range in foldedRanges) {
      boundaries
        ..add(range.hiddenStartUtf16)
        ..add(range.hiddenEndUtf16);
    }
    if (composing != null) {
      boundaries
        ..add(composing.start)
        ..add(composing.end);
    }
    if (styledSeparator) {
      boundaries.removeWhere((offset) => gapOffset! < offset && offset < gapEnd!);
    }
    for (final entry in lensBreaks.entries) {
      boundaries
        ..add(entry.key)
        ..add(entry.value.end);
      if (entry.value.end - entry.key > 1) boundaries.remove(entry.key + 1);
    }
    for (final offset in inlays.keys) {
      boundaries
        ..add(offset)
        ..add(offset + 1);
    }
    final sortedBoundaries = boundaries.toList()..sort();
    final spans = <InlineSpan>[];
    var tokenIndex = 0;
    var foldedIndex = 0;
    for (var index = 0; index + 1 < sortedBoundaries.length; index++) {
      final start = sortedBoundaries[index];
      final end = sortedBoundaries[index + 1];
      if (start >= end) continue;
      while (tokenIndex < visible.length && visible[tokenIndex].end <= start) {
        tokenIndex++;
      }
      while (foldedIndex < foldedRanges.length &&
          foldedRanges[foldedIndex].hiddenEndUtf16 <= start) {
        foldedIndex++;
      }
      final token = tokenIndex < visible.length &&
              visible[tokenIndex].start <= start &&
              visible[tokenIndex].end >= end
          ? visible[tokenIndex]
          : null;
      final isComposing =
          composing != null && composing.start <= start && composing.end >= end;
      final isFolded = foldedIndex < foldedRanges.length &&
          foldedRanges[foldedIndex].hiddenStartUtf16 <= start &&
          foldedRanges[foldedIndex].hiddenEndUtf16 >= end;
      if (gap != null && start == gapOffset && !isFolded && !isComposing) {
        spans.add(gap.span);
        continue;
      }
      if (lensBreaks[start] case final lensBreak?) {
        spans.add(lensBreak.span);
        continue;
      }
      final tokenStyle = token?.style;
      final composingDecoration = isComposing
          ? TextDecoration.combine([
              TextDecoration.underline,
              if (tokenStyle?.decoration case final decoration?) decoration,
            ])
          : null;
      final segmentStyle = isFolded
          ? const TextStyle(
              color: Color(0x00000000),
              fontSize: 0,
              height: 0,
              letterSpacing: 0,
            )
          : isComposing
              ? (tokenStyle ?? const TextStyle())
                  .copyWith(decoration: composingDecoration)
              : tokenStyle;
      if (indent != null && start == indentOffset) {
        final spacing = gap?.tabLetterSpacing;
        spans.add(_EditorInlineIndentSpan(
          indent,
          style: spacing == null
              ? segmentStyle
              : (segmentStyle ?? const TextStyle())
                  .copyWith(letterSpacing: spacing),
        ));
        continue;
      }
      if (inlays[start] case final inlay? when !isFolded && !isComposing) {
        spans.add(buildInlayGlyph!(
          inlay,
          text.substring(start, end),
          style?.merge(segmentStyle) ?? segmentStyle ?? const TextStyle(),
          context,
        ));
        continue;
      }
      spans.add(TextSpan(text: text.substring(start, end), style: segmentStyle));
    }
    return TextSpan(style: style, children: spans);
  }
}

typedef _EditorGapWhitespace = ({
  int offset,
  String character,
  double width,
  double ascent,
  double height,
});

typedef _EditorInlineGapLayout = ({
  String text,
  int lineBreak,
  int spanOffset,
  Size size,
  double scale,
  TextStyle? tabStyle,
  _EditorGapWhitespace? followingWhitespace,
  TextStyle? separatorStyle,
});

/// Reserves room for the overlay while preserving the input and UTF-16
/// indexing. An existing space or tab on the first visual line after an
/// empty row can carry the gap while keeping the actual line break.
class _EditorInlineGapSpan extends WidgetSpan {
  _EditorInlineGapSpan({
    required this.size,
    required double scale,
    this.sourceCharacter = '\n',
    this.baselineOffset,
  }) : super(
          alignment: baselineOffset == null
              ? PlaceholderAlignment.top
              : PlaceholderAlignment.baseline,
          baseline: baselineOffset == null ? null : TextBaseline.alphabetic,
          child: SizedBox(
            width: size.width / scale,
            height: size.height / scale,
          ),
        );

  final Size size;
  final String sourceCharacter;
  final double? baselineOffset;

  @override
  void build(
    ui.ParagraphBuilder builder, {
    TextScaler textScaler = TextScaler.noScaling,
    List<PlaceholderDimensions>? dimensions,
  }) {
    builder.addPlaceholder(
      size.width,
      size.height,
      alignment,
      baseline: baseline,
      baselineOffset: baselineOffset ?? 0,
    );
  }

  @override
  void computeToPlainText(
    StringBuffer buffer, {
    bool includeSemanticsLabels = true,
    bool includePlaceholders = true,
  }) {
    if (includePlaceholders) buffer.write(sourceCharacter);
  }

  @override
  void computeSemanticsInformation(
    List<InlineSpanSemanticsInformation> collector,
  ) {
    collector.add(InlineSpanSemanticsInformation(sourceCharacter));
  }
}

/// Keeps the first indentation character on the line after the placeholder.
class _EditorInlineIndentSpan extends TextSpan {
  const _EditorInlineIndentSpan(this.indent, {super.style})
      : super(text: '\u00a0', semanticsLabel: indent);

  final String indent;

  @override
  void computeToPlainText(
    StringBuffer buffer, {
    bool includeSemanticsLabels = true,
    bool includePlaceholders = true,
  }) {
    buffer.write(indent);
  }
}

class _ResolvedSyntaxToken {
  const _ResolvedSyntaxToken({
    required this.start,
    required this.end,
    required this.style,
  });

  final int start;
  final int end;
  final TextStyle style;
}

/// A multiline Flutter input client whose document mirror is a bounded Rust
/// text window. Flutter's EditableText owns native IME and candidate geometry.
typedef EditorInputColors = ({
  Color cursor,
  Color secondaryCursor,
  Color selection,
  Color inactiveSelection,
  Color gutter,
  Color lineNumber,
  Color indentGuide,
  Color whitespace,
});

/// A multiline EditableText enables scrollbars in its own copy of the
/// inherited behavior. Only the workbench provides a separate draggable
/// overview track, so leave embedded inputs on the platform default.
class _WorkbenchTextScrollBehavior extends MaterialScrollBehavior {
  const _WorkbenchTextScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

class RustTextInputField extends StatefulWidget {
  const RustTextInputField({
    super.key,
    required this.inputWindow,
    this.focusNode,
    this.scrollController,
    this.inputFormatter,
    this.additionalSelections = const [],
    this.additionalOperations,
    this.autofocus = false,
    this.style,
    this.colors,
    this.currentLineStyle,
    this.cursorWidth,
    this.fontFamilyFallback,
    this.decoration,
    this.fitTextViewport = false,
    this.showLineNumbers = true,
    this.minimumGutterWidth = 30,
    this.showOverviewRuler = true,
    this.scrollBeyondLastLine = false,
    this.showIndentGuides = true,
    this.wordWrap = false,
    this.horizontalScrollController,
    this.rangeDecorations = const [],
    this.canHoverFileLink,
    this.onOpenFileLink,
    this.documentLinkAt,
    this.caretOverlay,
    this.codeLensProvider,
    this.inlayHintProvider,
    this.documentColorProvider,
    this.codeLensFontSize,
    this.codeLensFontFamily,
    this.caretOverlayAnchorUtf16,
    this.reserveCaretOverlayLineSpace = false,
    this.caretOverlayHeightInLines,
    this.syntaxTokens = const [],
    this.syntaxVersion = -1,
    this.syntaxTokenColor,
    this.syntaxTokenStyle,
    this.whitespaceMode = EditorWhitespaceMode.none,
    this.tabSize = 4,
    this.enableCodeFolding = false,
    this.languageId,
    this.preferStructuralFolds = true,
    this.foldingProviderKey,
    this.foldingMaximumRegions = 5000,
    this.semanticsLabel,
    this.contextMenuBuilder,
    this.onLineContext,
    this.onTap,
    this.onAltClick,
    this.onColumnSelectionDrag,
    this.onCrossWindowLineSelection,
    this.onCrossWindowDragSelection,
    this.onTextDragDrop,
    this.onTextDragCompleted,
    this.onExternalTextDrop,
    this.acceptExternalFileDrop = false,
    this.onDelta,
    this.onError,
    this.onPresentationChanged,
    this.onFoldRangesChanged,
  })  : assert(tabSize > 0),
        assert(minimumGutterWidth >= 0);

  final RustTextInputWindow inputWindow;
  final FocusNode? focusNode;
  final ScrollController? scrollController;
  final TextInputFormatter? inputFormatter;
  final List<TextSelection> additionalSelections;
  final List<TextOp> Function()? additionalOperations;
  final bool autofocus;
  final TextStyle? style;
  final EditorInputColors? colors;
  final EditorCurrentLineStyle? currentLineStyle;
  final double? cursorWidth;
  final List<String>? fontFamilyFallback;
  final InputDecoration? decoration;

  /// Fit the input and line-number insets inside a short viewport.
  final bool fitTextViewport;
  static const double minimumViewportContentHeight = 16;
  final bool showLineNumbers;
  final double minimumGutterWidth;
  final bool showOverviewRuler;
  final bool scrollBeyondLastLine;
  final bool showIndentGuides;
  final bool wordWrap;
  final ScrollController? horizontalScrollController;
  final List<EditorRangeDecoration> rangeDecorations;

  /// Enables file-link feedback for a host that also handles modifier-click.
  final bool Function(DocumentLink link)? canHoverFileLink;
  final ValueChanged<DocumentLink>? onOpenFileLink;
  final DocumentLink? Function(int offsetUtf16)? documentLinkAt;

  /// Optional popup positioned beside the local caret and clamped to the
  /// visible editor viewport.
  final Widget? caretOverlay;
  final EditorCodeLensProvider? codeLensProvider;
  final EditorInlayProvider? inlayHintProvider;
  final EditorColorProvider? documentColorProvider;
  final double? codeLensFontSize;
  final String? codeLensFontFamily;

  /// Absolute document offset for the overlay. The selection extent is used
  /// when this offset is outside the current bounded input window.
  final int? caretOverlayAnchorUtf16;

  /// If the anchor has a following line, reserve space in the editor for
  /// the overlay while keeping the underlying text selection intact.
  final bool reserveCaretOverlayLineSpace;

  /// Requested inline space in editor lines. The viewport can cap this size.
  final int? caretOverlayHeightInLines;
  final List<Map<String, Object?>> syntaxTokens;
  final int syntaxVersion;
  final Color Function(String kind)? syntaxTokenColor;
  final TextStyle? Function(Map<String, Object?>)? syntaxTokenStyle;
  final EditorWhitespaceMode whitespaceMode;
  final int tabSize;
  final bool enableCodeFolding;
  final String? languageId;
  final bool preferStructuralFolds;
  /// The host supplies a session and resource identity only in automatic mode.
  final Object? foldingProviderKey;
  final int foldingMaximumRegions;
  final String? semanticsLabel;
  final EditableTextContextMenuBuilder? contextMenuBuilder;
  final void Function(int line, Offset position)? onLineContext;
  final VoidCallback? onTap;
  final ValueChanged<int>? onAltClick;
  final ColumnSelectionDragChanged? onColumnSelectionDrag;
  final ValueChanged<TextSelection>? onCrossWindowLineSelection;
  final CrossWindowDragSelectionChanged? onCrossWindowDragSelection;
  final ValueChanged<EditorTextDragDropRequest>? onTextDragDrop;
  final EditorTextDragCompleted? onTextDragCompleted;
  final ValueChanged<EditorExternalTextDropRequest>? onExternalTextDrop;
  final bool acceptExternalFileDrop;
  final ValueChanged<RustTextInputDelta>? onDelta;
  final ValueChanged<Object>? onError;
  final VoidCallback? onPresentationChanged;
  final EditorFoldRangesChanged? onFoldRangesChanged;

  @override
  RustTextInputFieldState createState() => RustTextInputFieldState();
}

typedef CrossWindowDragSelectionChanged = void Function(
  TextSelection selection, {
  required bool started,
});

typedef ColumnSelectionDragChanged = void Function(
  int pointer,
  ColumnSelectionState selection, {
  required bool started,
});

class RustTextInputFieldState extends State<RustTextInputField> {
  bool _quickDiffHovered = false;
  late _SyntaxTextEditingController _controller;
  EditorCodeLensController? _codeLenses;
  EditorInlayController? _inlayHints;
  late final EditorColorController _documentColors = EditorColorController(() {
    if (mounted) setState(() {});
  });
  ScrollController? _inlayScroll;
  bool _inlayKeyboardBound = false;
  bool _inlayViewportScheduled = false;
  bool _inlayToggleChord = false;
  bool _inlayNavigationModifier = false;
  late TextEditingValue _lastAcceptedValue;
  late FocusNode _focusNode;
  late ScrollController _horizontalScrollController;
  bool _ownsFocusNode = false;
  bool _ownsHorizontalScrollController = false;
  FocusNode? _listenedFocusNode;
  bool _flushScheduled = false;
  bool _restoringValue = false;
  int _mouseClickCount = 0;
  Duration? _lastMouseClickTimeStamp;
  Offset? _lastMouseClickPosition;
  int? _lastMouseClickDevice;
  int? _mouseDragPointer;
  int? _mouseDragAnchorUtf16;
  int? _mouseDragDocumentId;
  int? _mouseDragDocumentVersion;
  Offset? _mouseDragPosition;
  Offset? _mouseDragStartPosition;
  bool _crossWindowMouseDrag = false;
  bool _mouseDragInputWindowChanged = false;
  int _mouseDragIdleTicks = 0;
  TextSelection? _lastCrossWindowDragSelection;
  int? _columnDragPointer;
  Offset? _columnDragStartPosition;
  Offset? _columnDragPosition;
  int? _columnDragDocumentId;
  int? _columnDragDocumentVersion;
  int? _columnDragAnchorLine;
  int? _columnDragAnchorColumnUtf16;
  ColumnSelectionState? _lastColumnDragSelection;
  bool _columnDragMoved = false;
  Timer? _mouseDragAutoScrollTimer;
  String? _errorMessage;
  int _lineMetadataVersion = -1;
  int _lineMetadataStartUtf16 = -1;
  int _firstLineNumber = 0;
  int _documentLineCount = 1;
  final GlobalKey _horizontalViewportKey = GlobalKey();
  final GlobalKey _editorOverlayStackKey = GlobalKey();
  Rect? _caretRectInOverlay;
  Rect? _inlineOverlayRect;
  ({double height, bool beforeFinalBreak, double width})? _terminalOverlayLayout;
  bool _terminalOverlayRevealRequested = false;
  ({
    ScrollController controller,
    EditorScrollPosition position,
    RenderEditable editable,
  })? _terminalScrollPadding;
  bool _inlineOverlayRevealScheduled = false;
  ({TextStyle style, double scale, double height})? _inlineOverlayLineMetrics;
  ({
    TextStyle style,
    TextScaler scaler,
    TextDirection direction,
    double height,
    TextStyle? separatorStyle,
  })? _inlineSeparatorStyle;
  bool _caretOverlayUpdateScheduled = false;
  ScrollController? _listenedCaretVerticalScrollController;
  ScrollController? _listenedCaretHorizontalScrollController;
  static const Duration _mouseDragAutoScrollPeriod = Duration(
    milliseconds: 16,
  );

  int _nextEditorTextDragToken = 1;
  static const double _mouseDragMaxScrollPixelsPerSecond = 3600;
  Timer? _foldSymbolsTimer;
  int _foldGeneration = 0;
  int _scheduledFoldDocId = -1;
  int _scheduledFoldVersion = -1;
  int _foldSymbolsDocId = -1;
  int _foldSymbolsVersion = -1;
  List<EditorFoldSymbol> _foldSymbols = const [];
  final Set<String> _collapsedFoldKeys = {};
  EditorFoldLayout _lastFoldLayout = const EditorFoldLayout.empty();
  int _reportedFoldDocId = -1;
  int _reportedFoldVersion = -1;
  List<EditorDocumentLineRange> _reportedFoldRanges = const [];

  // A transient projection for a modal edit. Neither the IME value nor
  // the authoritative document may receive provisional keystrokes.
  ({String text, String source, int version, int start})? _replacementPreview;

  void previewReplacements(String? text) {
    if (!mounted || (text == null && _replacementPreview == null)) return;
    final window = widget.inputWindow;
    setState(() {
      _replacementPreview = text == null ? null : (
        text: text,
        source: window.text,
        version: window.version,
        start: window.startUtf16,
      );
    });
  }

  RustTextInputWindow? _symbolPreviewWindow;
  ScrollController? _symbolPreviewScroll;
  GlobalKey<RustTextInputFieldState>? _symbolPreviewKey;
  EditorRangeDecoration? _symbolPreviewRange;

  TextEditingValue get editingValue => _controller.value;
  ValueListenable<TextEditingValue> get editingValues => _controller;

  /// The horizontal position of an attached, unwrapped editor viewport.
  ScrollPosition? get horizontalScrollPosition {
    if (widget.wordWrap) return null;
    final position = _horizontalScrollController.positions.singleOrNull;
    if (position == null ||
        !position.hasPixels ||
        !position.hasContentDimensions) {
      return null;
    }
    return position;
  }

  /// Shows a bounded, non-interactive view without moving the editing caret.
  void previewSymbolLines({
    required int firstLine,
    required int lastLine,
    required int documentVersion,
  }) {
    final source = widget.inputWindow;
    if (!mounted ||
        firstLine < 1 ||
        lastLine < firstLine ||
        source.version != documentVersion ||
        source.document.version != documentVersion) {
      return;
    }
    final document = source.document;
    try {
      final start = document.lineOffset(firstLine - 1);
      final end = lastLine < start.lineCount
          ? document.lineOffset(lastLine).offsetUtf16
          : start.totalUtf16Length;
      if (end <= start.offsetUtf16) return;

      var preview = _symbolPreviewWindow;
      if (preview == null ||
          !identical(preview.document, document) ||
          preview.version != documentVersion ||
          start.offsetUtf16 < preview.startUtf16 ||
          start.offsetUtf16 >= preview.endUtf16) {
        final startsInSource = start.offsetUtf16 >= source.startUtf16 &&
            start.offsetUtf16 < source.endUtf16;
        preview = startsInSource
            ? RustTextInputWindow.open(
                document,
                startUtf16: source.startUtf16,
                maxWindowUtf16: source.maxWindowUtf16,
              )
            : RustTextInputWindow.openAround(
                document,
                selectionUtf16: start.offsetUtf16,
                maxWindowUtf16: source.maxWindowUtf16,
              );
        _symbolPreviewScroll ??= ScrollController(
          initialScrollOffset:
              startsInSource ? editorScrollOffset(widget.scrollController) : 0,
        );
      }
      final range = EditorRangeDecoration(
        documentVersion: documentVersion,
        startUtf16: start.offsetUtf16,
        endUtf16: end,
        backgroundColor:
            Theme.of(context).colorScheme.primary.withValues(alpha: 0.16),
      );
      setState(() {
        _symbolPreviewWindow = preview;
        _symbolPreviewKey ??= GlobalKey<RustTextInputFieldState>();
        _symbolPreviewRange = range;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !identical(_symbolPreviewRange, range)) return;
        final field = _symbolPreviewKey?.currentState;
        if (field == null) return;
        field.setState(() => field._symbolPreviewRange = range);
        field._revealSymbolPreview(range);
      });
    } on AlulaException {
      clearSymbolPreview();
    }
  }

  void clearSymbolPreview() {
    final scroll = _symbolPreviewScroll;
    if (!mounted || scroll == null) return;
    setState(() {
      _symbolPreviewRange = null;
      _symbolPreviewWindow = null;
      _symbolPreviewScroll = null;
      _symbolPreviewKey = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => scroll.dispose());
  }

  /// Reveal a document range after layout without modifying the selection.
  void revealRange(EditorRangeDecoration range) => _revealSymbolPreview(range);

  void _revealSymbolPreview(EditorRangeDecoration range) {
    final position = editorPrimaryScrollPosition(widget.scrollController);
    final editable = _findEditableRenderObject(context);
    if (position == null ||
        !position.haveDimensions ||
        editable == null ||
        !editable.hasSize ||
        widget.inputWindow.version != range.documentVersion) {
      return;
    }
    final window = widget.inputWindow;
    Rect caretAt(int offset) => editable.getLocalRectForCaret(
          TextPosition(
            offset: (offset - window.startUtf16)
                .clamp(0, window.text.length)
                .toInt(),
            affinity: TextAffinity.upstream,
          ),
        );
    final first = caretAt(range.startUtf16);
    final last = caretAt(range.endUtf16);
    final height = position.viewportDimension;
    if (first.top >= 0 && last.bottom <= height) return;
    final center = last.bottom - first.top > height
        ? first.center.dy
        : (first.top + last.bottom) / 2;
    position.jumpTo(
      (position.pixels + center - height / 2)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble(),
    );
  }

  static const _fileLinkHintDelay = Duration(milliseconds: 300);
  bool _trackingFileLinkHover = false;
  Offset? _fileLinkHoverPosition;
  DocumentLink? _hoveredFileLink;
  DocumentLink? _fileLinkHint;
  Timer? _fileLinkHintTimer;
  OverlayEntry? _fileLinkHintEntry;

  @visibleForTesting
  bool get hasActiveMouseDragAutoScrollTimer =>
      _mouseDragAutoScrollTimer != null;

  /// Hit-tests a global pointer coordinate against this editor's text layout.
  int? _textOffsetAtGlobalPosition(Offset globalPosition) {
    final editable = _findEditableRenderObject(context);
    if (editable == null) return null;
    return editable.getPositionForPoint(globalPosition).offset;
  }

  /// Matches an absolute document offset against the glyphs at both pointer
  /// positions. A nearby caret position alone can also refer to blank space.
  DocumentLink? linkAtPointer(
    int offset,
    Offset position, {
    Offset? release,
  }) {
    final window = widget.inputWindow;
    if (window.version != window.document.version || window.hasComposition) {
      return null;
    }
    final cached = _hoveredFileLink ?? _fileLinkHint;
    final link =
        cached != null &&
            cached.version == window.version &&
            cached.startUtf16 <= offset &&
            offset <= cached.endUtf16
        ? cached
        : widget.documentLinkAt?.call(offset) ?? window.document.linkAt(offset);
    if (link == null || link.version != window.version) return null;
    final editable = _findEditableRenderObject(context);
    if (editable == null || !editable.attached) return null;
    final boxes = editable.getBoxesForSelection(
      TextSelection(
        baseOffset: (link.startUtf16 - window.startUtf16).clamp(
          0,
          window.text.length,
        ),
        extentOffset: (link.endUtf16 - window.startUtf16).clamp(
          0,
          window.text.length,
        ),
      ),
    );
    bool hitsLink(Offset point) {
      final local = editable.globalToLocal(point);
      return boxes.any((box) => box.toRect().contains(local));
    }

    return hitsLink(position) && (release == null || hitsLink(release))
        ? link
        : null;
  }

  void _onFileLinkHover(Offset position) {
    if (!_trackingFileLinkHover) {
      _trackingFileLinkHover = true;
      HardwareKeyboard.instance.addHandler(_onFileLinkModifier);
      widget.scrollController?.addListener(_clearFileLinkHover);
      _horizontalScrollController.addListener(_clearFileLinkHover);
    }
    _fileLinkHoverPosition = position;
    _updateFileLinkHover();
    if (widget.onOpenFileLink == null) return;
    _fileLinkHintTimer?.cancel();
    final hint = _fileLinkHint;
    if (hint != null && identical(_fileLinkAtHoverPosition(position), hint)) {
      return;
    }
    _hideFileLinkHint();
    _fileLinkHintTimer = Timer(_fileLinkHintDelay, _showFileLinkHint);
  }

  DocumentLink? _fileLinkAtHoverPosition(Offset position) {
    final window = widget.inputWindow;
    final offset = _textOffsetAtGlobalPosition(position);
    if (offset == null || offset < 0 || offset > window.text.length) {
      return null;
    }
    return linkAtPointer(window.startUtf16 + offset, position);
  }

  void _showFileLinkHint() {
    _fileLinkHintTimer = null;
    final position = _fileLinkHoverPosition;
    final isAllowed = widget.canHoverFileLink;
    if (!mounted || position == null || isAllowed == null) return;
    final link = _fileLinkAtHoverPosition(position);
    if (link == null || !isAllowed(link)) return;
    final overlay = Overlay.maybeOf(context);
    final box = overlay?.context.findRenderObject();
    if (overlay == null || box is! RenderBox || !box.hasSize) return;
    final target = box.globalToLocal(position);
    final colorScheme = Theme.of(context).colorScheme;
    final shortcut = defaultTargetPlatform == TargetPlatform.macOS
        ? '（Cmd+单击）'
        : '（Ctrl+单击）';
    final entry = OverlayEntry(
      builder: (context) => CustomSingleChildLayout(
        delegate: _FileLinkHintPosition(target),
        child: MouseRegion(
          onEnter: (_) => _fileLinkHintTimer?.cancel(),
          onExit: (_) => _scheduleFileLinkHintDismissal(),
          child: Material(
            color: colorScheme.surfaceContainerHigh,
            elevation: 4,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    key: const ValueKey('editor-file-link-hint-action'),
                    onPressed: _followFileLinkHint,
                    child: const Text('打开链接'),
                  ),
                  Text(shortcut),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    _fileLinkHint = link;
    _fileLinkHintEntry = entry;
    overlay.insert(entry);
  }

  void _followFileLinkHint() {
    final link = _fileLinkHint;
    final onOpen = widget.onOpenFileLink;
    final window = widget.inputWindow;
    _clearFileLinkHover();
    if (link != null &&
        !window.hasComposition &&
        link.version == window.version &&
        link.version == window.document.version) {
      onOpen?.call(link);
    }
  }

  void _hideFileLinkHint() {
    _fileLinkHint = null;
    final entry = _fileLinkHintEntry;
    _fileLinkHintEntry = null;
    entry?.remove();
    entry?.dispose();
  }

  void _scheduleFileLinkHintDismissal() {
    if (_fileLinkHintEntry == null) return;
    _fileLinkHintTimer?.cancel();
    _fileLinkHintTimer = Timer(_fileLinkHintDelay, _clearFileLinkHover);
  }

  void _exitFileLinkHover() {
    if (_fileLinkHintEntry == null) {
      _clearFileLinkHover();
      return;
    }
    _fileLinkHoverPosition = null;
    if (_hoveredFileLink != null) setState(() => _hoveredFileLink = null);
    _scheduleFileLinkHintDismissal();
  }

  bool _onFileLinkModifier(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _clearFileLinkHover();
    } else if (event is! KeyRepeatEvent) {
      const modifierKeys = [
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.controlRight,
        LogicalKeyboardKey.metaLeft,
        LogicalKeyboardKey.metaRight,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.shiftRight,
      ];
      if (modifierKeys.contains(event.logicalKey)) _updateFileLinkHover();
    }
    return false;
  }

  void _updateFileLinkHover() {
    DocumentLink? link;
    final keyboard = HardwareKeyboard.instance;
    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? keyboard.isMetaPressed
        : keyboard.isControlPressed;
    final position = _fileLinkHoverPosition;
    final isAllowed = widget.canHoverFileLink;
    if (modifier &&
        !keyboard.isShiftPressed &&
        position != null &&
        isAllowed != null) {
      link = _fileLinkAtHoverPosition(position);
      if (link != null &&
          !identical(link, _hoveredFileLink) &&
          !isAllowed(link)) {
        link = null;
      }
    }
    if (link != _hoveredFileLink && mounted) {
      setState(() => _hoveredFileLink = link);
    }
  }

  void _detachFileLinkHover(ScrollController? verticalScroll) {
    if (!_trackingFileLinkHover) return;
    _trackingFileLinkHover = false;
    _fileLinkHoverPosition = null;
    _hoveredFileLink = null;
    _fileLinkHintTimer?.cancel();
    _fileLinkHintTimer = null;
    _hideFileLinkHint();
    HardwareKeyboard.instance.removeHandler(_onFileLinkModifier);
    verticalScroll?.removeListener(_clearFileLinkHover);
    _horizontalScrollController.removeListener(_clearFileLinkHover);
  }

  void _clearFileLinkHover() {
    final wasActive = _hoveredFileLink != null;
    _detachFileLinkHover(widget.scrollController);
    if (!wasActive || !mounted) return;
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      scheduler.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  EditorTextDragPayload? _editorTextDragPayloadAt(Offset globalPosition) {
    final window = widget.inputWindow;
    if (widget.onTextDragDrop == null ||
        window.hasComposition ||
        window.pendingCount != 0 ||
        window.version != window.document.version) {
      return null;
    }
    final selection = _controller.selection;
    if (!selection.isValid ||
        selection.isCollapsed ||
        selection.start < 0 ||
        selection.end > _controller.text.length ||
        selection.end - selection.start > maxEditorTextDragUtf16) {
      return null;
    }
    final localOffset = _textOffsetAtGlobalPosition(globalPosition);
    if (localOffset == null ||
        localOffset < selection.start ||
        localOffset >= selection.end) {
      return null;
    }
    final documentStart = window.startUtf16 + selection.start;
    final selectedLength = selection.end - selection.start;
    try {
      final range = window.document.readRange(
        documentStart,
        maxLenUtf16: selectedLength,
      );
      if (range.version != window.version ||
          range.startUtf16 != documentStart ||
          range.endUtf16 != documentStart + selectedLength ||
          range.text.length != selectedLength ||
          range.text !=
              _controller.text.substring(selection.start, selection.end)) {
        return null;
      }
      return EditorTextDragPayload(
        selection: EditorTextDragSelection(
          documentId: window.document.id,
          documentVersion: window.version,
          startUtf16: documentStart,
          endUtf16: documentStart + selectedLength,
        ),
        selectedText: range.text,
        token: _nextEditorTextDragToken++,
      );
    } on AlulaException {
      return null;
    }
  }

  EditorTextDragDropRequest? _buildEditorTextDropRequest(
    EditorTextDragPayload payload,
    Offset globalPosition,
    EditorTextDropOperation operation,
  ) {
    final window = widget.inputWindow;
    final source = payload.selection;
    final sameDocument = source.documentId == window.document.id;
    if (widget.onTextDragDrop == null ||
        window.hasComposition ||
        window.pendingCount != 0 ||
        window.version != window.document.version ||
        source.documentVersion <= 0 ||
        source.startUtf16 < 0 ||
        source.lengthUtf16 <= 0 ||
        source.lengthUtf16 > maxEditorTextDragUtf16 ||
        payload.selectedText.length != source.lengthUtf16 ||
        (sameDocument &&
            (source.documentVersion != window.version ||
                source.endUtf16 > window.totalUtf16Length))) {
      return null;
    }
    final localOffset = _textOffsetAtGlobalPosition(globalPosition);
    if (localOffset == null ||
        localOffset < 0 ||
        localOffset > _controller.text.length ||
        !_isUtf16Boundary(_controller.text, localOffset)) {
      return null;
    }
    final targetOffset = window.startUtf16 + localOffset;
    if (sameDocument) {
      final isInsideSource =
          targetOffset > source.startUtf16 && targetOffset < source.endUtf16;
      if (isInsideSource ||
          (operation == EditorTextDropOperation.move &&
              (targetOffset == source.startUtf16 ||
                  targetOffset == source.endUtf16))) {
        return null;
      }
    }
    return EditorTextDragDropRequest(
      payload: payload,
      targetDocumentId: window.document.id,
      targetDocumentVersion: window.version,
      targetOffsetUtf16: targetOffset,
      operation: operation,
    );
  }

  EditorExternalTextDropTarget? externalTextDropTargetAt(Offset globalPosition) =>
      _buildExternalTextDropTarget(globalPosition);

  EditorExternalTextDropTarget? _buildExternalTextDropTarget(
    Offset globalPosition,
  ) {
    final window = widget.inputWindow;
    if (widget.onExternalTextDrop == null ||
        window.hasComposition ||
        window.pendingCount != 0 ||
        window.version != window.document.version) {
      return null;
    }
    final localOffset = _textOffsetAtGlobalPosition(globalPosition);
    if (localOffset == null ||
        localOffset < 0 ||
        localOffset > _controller.text.length ||
        !_isUtf16Boundary(_controller.text, localOffset)) {
      return null;
    }
    return EditorExternalTextDropTarget(
      targetDocumentId: window.document.id,
      targetDocumentVersion: window.version,
      targetOffsetUtf16: window.startUtf16 + localOffset,
    );
  }

  bool _isUtf16Boundary(String text, int offset) {
    if (offset <= 0 || offset >= text.length) return true;
    final before = text.codeUnitAt(offset - 1);
    final after = text.codeUnitAt(offset);
    return !(before >= 0xD800 &&
        before <= 0xDBFF &&
        after >= 0xDC00 &&
        after <= 0xDFFF);
  }

  void _handlePointerDown(PointerDownEvent event) {
    _stopMouseDrag();
    _stopColumnDrag();
    if (_inlayHints?.pointerDown(event, navigate: _inlayNavigationModifier) == true) {
      return;
    }
    final keyboard = HardwareKeyboard.instance;
    if (widget.onColumnSelectionDrag != null &&
        event.kind == PointerDeviceKind.mouse &&
        event.buttons == kPrimaryButton &&
        keyboard.isAltPressed &&
        keyboard.isShiftPressed &&
        !keyboard.isControlPressed &&
        !keyboard.isMetaPressed) {
      final localOffset = _textOffsetAtGlobalPosition(event.position);
      if (localOffset != null) {
        final window = widget.inputWindow;
        final documentOffset = window.startUtf16 + localOffset;
        try {
          final boundary = window.document.lineBoundary(documentOffset);
          if (boundary.version == window.version) {
            _columnDragPointer = event.pointer;
            _columnDragDocumentId = window.document.id;
            _columnDragDocumentVersion = window.version;
            _columnDragAnchorLine = boundary.line;
            _columnDragAnchorColumnUtf16 = documentOffset - boundary.startUtf16;
            _columnDragStartPosition = event.position;
            _columnDragPosition = event.position;
            _lastColumnDragSelection = null;
            _columnDragMoved = false;
          }
        } on AlulaException {
          // A native hit test may briefly return an invalid UTF-16 boundary;
          // do not start a document-wide drag from inside a surrogate pair.
        }
      }
    }
    if (widget.onCrossWindowDragSelection != null &&
        event.kind == PointerDeviceKind.mouse &&
        event.buttons == kPrimaryButton &&
        !keyboard.isAltPressed &&
        !keyboard.isControlPressed &&
        !keyboard.isMetaPressed &&
        !keyboard.isShiftPressed) {
      final localOffset = _textOffsetAtGlobalPosition(event.position);
      if (localOffset != null) {
        final window = widget.inputWindow;
        _mouseDragPointer = event.pointer;
        _mouseDragAnchorUtf16 = window.startUtf16 +
            localOffset.clamp(0, window.text.length).toInt();
        _mouseDragDocumentId = window.document.id;
        _mouseDragDocumentVersion = window.version;
        _mouseDragStartPosition = event.position;
        _mouseDragPosition = event.position;
      }
    }
    if (event.buttons == kPrimaryButton &&
        keyboard.isAltPressed &&
        !keyboard.isShiftPressed &&
        !keyboard.isControlPressed) {
      final offset = _textOffsetAtGlobalPosition(event.position);
      if (offset != null) widget.onAltClick?.call(offset);
    }

    final supportsDesktopTripleClick =
        defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.macOS;
    if (!supportsDesktopTripleClick ||
        event.kind != PointerDeviceKind.mouse ||
        event.buttons != kPrimaryButton ||
        keyboard.isAltPressed ||
        keyboard.isControlPressed ||
        keyboard.isShiftPressed ||
        keyboard.isMetaPressed) {
      _resetMouseClickSequence();
      return;
    }

    final previousTimeStamp = _lastMouseClickTimeStamp;
    final previousPosition = _lastMouseClickPosition;
    final elapsed =
        previousTimeStamp == null ? null : event.timeStamp - previousTimeStamp;
    final continuesSequence = elapsed != null &&
        elapsed >= Duration.zero &&
        elapsed <= kDoubleTapTimeout &&
        previousPosition != null &&
        (event.position - previousPosition).distance <= kDoubleTapSlop &&
        _lastMouseClickDevice == event.device;
    _mouseClickCount = continuesSequence ? _mouseClickCount + 1 : 1;
    _lastMouseClickTimeStamp = event.timeStamp;
    _lastMouseClickPosition = event.position;
    _lastMouseClickDevice = event.device;

    if (_mouseClickCount == 2 && widget.languageId != null) {
      final offset = _textOffsetAtGlobalPosition(event.position);
      if (offset != null) {
        _selectConfiguredWordAt(widget.inputWindow.startUtf16 + offset);
      }
    } else if (_mouseClickCount == 3) {
      _resetMouseClickSequence();
      final localOffset = _textOffsetAtGlobalPosition(event.position);
      if (localOffset != null) {
        final window = widget.inputWindow;
        _selectLogicalLineAt(window.startUtf16 + localOffset);
      }
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_columnDragPointer == event.pointer &&
        (event.buttons & kPrimaryButton) != 0) {
      final startPosition = _columnDragStartPosition;
      if (startPosition == null) return;
      if (!_columnDragMoved &&
          (event.position - startPosition).distance < kTouchSlop) {
        return;
      }
      _columnDragPosition = event.position;
      _updateColumnSelectionDrag(event.position);
      _updateMouseDragAutoScroll();
      return;
    }
    if (_mouseDragPointer != event.pointer ||
        (event.buttons & kPrimaryButton) == 0) {
      return;
    }
    _mouseDragPosition = event.position;
    _updateCrossWindowMouseDragSelection();
    _updateMouseDragAutoScroll();
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (_inlayHints?.pointerUp(event) == true) return;
    if (_columnDragPointer == event.pointer) {
      if (_columnDragMoved) _updateColumnSelectionDrag(event.position);
      _stopColumnDrag();
    }
    if (_mouseDragPointer == event.pointer) _stopMouseDrag();
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    _inlayHints?.cancelPointer(event.pointer);
    if (_columnDragPointer == event.pointer) _stopColumnDrag();
    if (_mouseDragPointer == event.pointer) _stopMouseDrag();
  }

  void _stopColumnDrag() {
    if (_mouseDragPointer == null) {
      _mouseDragAutoScrollTimer?.cancel();
      _mouseDragAutoScrollTimer = null;
    }
    _columnDragPointer = null;
    _columnDragStartPosition = null;
    _columnDragPosition = null;
    _columnDragDocumentId = null;
    _columnDragDocumentVersion = null;
    _columnDragAnchorLine = null;
    _columnDragAnchorColumnUtf16 = null;
    _lastColumnDragSelection = null;
    _columnDragMoved = false;
  }

  ColumnSelectionState? _columnSelectionAt(Offset position) {
    final document = widget.inputWindow.document;
    final expectedVersion = _columnDragDocumentVersion;
    final anchorLine = _columnDragAnchorLine;
    final anchorColumn = _columnDragAnchorColumnUtf16;
    if (document.id != _columnDragDocumentId ||
        document.version != expectedVersion ||
        widget.inputWindow.version != expectedVersion ||
        anchorLine == null ||
        anchorColumn == null) {
      _stopColumnDrag();
      return null;
    }
    final localOffset = _textOffsetAtGlobalPosition(position);
    if (localOffset == null) return null;
    final documentOffset = widget.inputWindow.startUtf16 +
        localOffset.clamp(0, widget.inputWindow.text.length).toInt();
    try {
      final boundary = document.lineBoundary(documentOffset);
      if (boundary.version != expectedVersion) return null;
      if ((boundary.line - anchorLine).abs() + 1 > defaultMultiCursorLimit) {
        return null;
      }
      return ColumnSelectionState(
        anchorLine: anchorLine,
        anchorColumn: anchorColumn,
        activeLine: boundary.line,
        activeColumn: documentOffset - boundary.startUtf16,
      );
    } on AlulaException {
      return null;
    }
  }

  void _updateColumnSelectionDrag(Offset position) {
    final pointer = _columnDragPointer;
    final selection = _columnSelectionAt(position);
    if (pointer == null || selection == null) return;
    final started = !_columnDragMoved;
    if (!started && selection == _lastColumnDragSelection) return;
    _columnDragMoved = true;
    _lastColumnDragSelection = selection;
    widget.onColumnSelectionDrag?.call(
      pointer,
      selection,
      started: started,
    );
  }

  void _updateCrossWindowMouseDragSelection() {
    final anchor = _mouseDragAnchorUtf16;
    final startPosition = _mouseDragStartPosition;
    final position = _mouseDragPosition;
    final document = widget.inputWindow.document;
    if (anchor == null || startPosition == null || position == null) return;
    if (document.id != _mouseDragDocumentId ||
        document.version != _mouseDragDocumentVersion ||
        widget.inputWindow.version != _mouseDragDocumentVersion) {
      _stopMouseDrag();
      return;
    }
    if (!_crossWindowMouseDrag &&
        (position - startPosition).distance < kTouchSlop) {
      return;
    }
    final localOffset = _textOffsetAtGlobalPosition(position);
    if (localOffset == null) return;
    final window = widget.inputWindow;
    final boundedOffset = localOffset.clamp(0, window.text.length).toInt();
    var extent = window.startUtf16 + boundedOffset;
    final viewport = _mouseDragViewportRect();
    if (viewport != null &&
        boundedOffset == 0 &&
        window.startUtf16 > 0 &&
        (position.dy < viewport.top || position.dx < viewport.left)) {
      final previous = window.document.readRange(
        window.startUtf16 - 1,
        maxLenUtf16: 1,
      );
      if (previous.version == window.version &&
          previous.endUtf16 == window.startUtf16) {
        extent = previous.startUtf16;
      }
    } else if (viewport != null &&
        boundedOffset == window.text.length &&
        window.endUtf16 < window.totalUtf16Length &&
        (position.dy > viewport.bottom || position.dx > viewport.right)) {
      final next = window.document.readRange(
        window.endUtf16,
        maxLenUtf16: 1,
      );
      if (next.version == window.version &&
          next.startUtf16 == window.endUtf16) {
        extent = next.endUtf16;
      }
    }
    const edgeLeadUtf16 = 64;
    final extendsBeforeWindow = window.startUtf16 > 0 &&
        extent <= window.startUtf16 + edgeLeadUtf16 &&
        viewport != null &&
        (position.dy < viewport.top || position.dx < viewport.left);
    final extendsAfterWindow = window.endUtf16 < window.totalUtf16Length &&
        extent >= window.endUtf16 - edgeLeadUtf16 &&
        viewport != null &&
        (position.dy > viewport.bottom || position.dx > viewport.right);
    final reachedWindowEdge = extent <= window.startUtf16 ||
        extent >= window.endUtf16 ||
        extendsBeforeWindow ||
        extendsAfterWindow;
    if (!_crossWindowMouseDrag && !reachedWindowEdge) return;

    final started = !_crossWindowMouseDrag;
    _crossWindowMouseDrag = true;
    final selection = TextSelection(
      baseOffset: anchor,
      extentOffset: extent,
    );
    if (!started && selection == _lastCrossWindowDragSelection) return;
    _lastCrossWindowDragSelection = selection;
    widget.onCrossWindowDragSelection?.call(selection, started: started);
  }

  Rect? _mouseDragViewportRect() {
    final editable = _findEditableRenderObject(context);
    if (editable == null || !editable.hasSize) return null;
    final editableRect = editable.localToGlobal(Offset.zero) & editable.size;
    final horizontalViewport =
        _horizontalViewportKey.currentContext?.findRenderObject();
    if (horizontalViewport is! RenderBox || !horizontalViewport.hasSize) {
      return editableRect;
    }
    final horizontalRect =
        horizontalViewport.localToGlobal(Offset.zero) & horizontalViewport.size;
    final top = editableRect.top > horizontalRect.top
        ? editableRect.top
        : horizontalRect.top;
    final bottom = editableRect.bottom < horizontalRect.bottom
        ? editableRect.bottom
        : horizontalRect.bottom;
    if (bottom <= top) return editableRect;
    return Rect.fromLTRB(
        horizontalRect.left, top, horizontalRect.right, bottom);
  }

  double _mouseDragEdgeVelocity(double coordinate, double start, double end) {
    final overshoot = coordinate < start
        ? start - coordinate
        : coordinate > end
            ? coordinate - end
            : 0.0;
    if (overshoot <= 0) return 0;
    final speed = (300 + overshoot * 12)
        .clamp(300.0, _mouseDragMaxScrollPixelsPerSecond)
        .toDouble();
    return coordinate < start ? -speed : speed;
  }

  void _updateMouseDragAutoScroll() {
    final pointer = _mouseDragPointer != null
        ? _mouseDragPosition
        : _columnDragPointer != null
            ? _columnDragPosition
            : null;
    final viewport = _mouseDragViewportRect();
    if (pointer == null || viewport == null) {
      _mouseDragAutoScrollTimer?.cancel();
      _mouseDragAutoScrollTimer = null;
      return;
    }
    final horizontalVelocity = _mouseDragEdgeVelocity(
      pointer.dx,
      viewport.left,
      viewport.right,
    );
    final verticalVelocity = _mouseDragEdgeVelocity(
      pointer.dy,
      viewport.top,
      viewport.bottom,
    );
    final canScrollHorizontally =
        horizontalVelocity != 0 && _horizontalScrollController.hasClients;
    final verticalController = widget.scrollController;
    final canScrollVertically = verticalVelocity != 0 &&
        verticalController != null &&
        verticalController.hasClients;
    if (!canScrollHorizontally && !canScrollVertically) {
      _mouseDragAutoScrollTimer?.cancel();
      _mouseDragAutoScrollTimer = null;
      return;
    }
    _mouseDragAutoScrollTimer ??= Timer.periodic(
      _mouseDragAutoScrollPeriod,
      (_) => _scrollWhileMouseDragIsOutside(),
    );
  }

  void _scrollWhileMouseDragIsOutside() {
    if (!mounted || (_mouseDragPointer == null && _columnDragPointer == null)) {
      _stopMouseDrag();
      _stopColumnDrag();
      return;
    }
    final pointer =
        _mouseDragPointer != null ? _mouseDragPosition : _columnDragPosition;
    final viewport = _mouseDragViewportRect();
    if (pointer == null || viewport == null) return;
    final seconds = _mouseDragAutoScrollPeriod.inMicroseconds / 1000000;
    var changed = false;

    final horizontalVelocity = _mouseDragEdgeVelocity(
      pointer.dx,
      viewport.left,
      viewport.right,
    );
    if (horizontalVelocity != 0 && _horizontalScrollController.hasClients) {
      final position = _horizontalScrollController.position;
      final next = (position.pixels + horizontalVelocity * seconds)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if (next != position.pixels) {
        position.jumpTo(next);
        changed = true;
      }
    }

    final verticalVelocity = _mouseDragEdgeVelocity(
      pointer.dy,
      viewport.top,
      viewport.bottom,
    );
    final verticalController = widget.scrollController;
    if (verticalVelocity != 0 &&
        verticalController != null &&
        verticalController.hasClients) {
      final position = verticalController.position;
      final next = (position.pixels + verticalVelocity * seconds)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if (next != position.pixels) {
        position.jumpTo(next);
        changed = true;
      }
    }

    final previousSelection = _lastCrossWindowDragSelection;
    final previousColumnSelection = _lastColumnDragSelection;
    final inputWindowChanged = _mouseDragInputWindowChanged;
    _mouseDragInputWindowChanged = false;
    if (_mouseDragPointer != null) _updateCrossWindowMouseDragSelection();
    if (_columnDragPointer != null) {
      _updateColumnSelectionDrag(pointer);
    }
    final selectionChanged =
        previousSelection != _lastCrossWindowDragSelection ||
            previousColumnSelection != _lastColumnDragSelection;
    if (changed || inputWindowChanged || selectionChanged) {
      _mouseDragIdleTicks = 0;
    } else {
      _mouseDragIdleTicks++;
      if (_mouseDragIdleTicks >= 3) {
        _mouseDragAutoScrollTimer?.cancel();
        _mouseDragAutoScrollTimer = null;
      }
    }
  }

  void _stopMouseDrag() {
    if (_columnDragPointer == null) {
      _mouseDragAutoScrollTimer?.cancel();
      _mouseDragAutoScrollTimer = null;
    }
    _mouseDragPointer = null;
    _mouseDragAnchorUtf16 = null;
    _mouseDragDocumentId = null;
    _mouseDragDocumentVersion = null;
    _mouseDragPosition = null;
    _mouseDragStartPosition = null;
    _crossWindowMouseDrag = false;
    _mouseDragInputWindowChanged = false;
    _mouseDragIdleTicks = 0;
    _lastCrossWindowDragSelection = null;
  }

  void _handleFocusChanged() {
    if (!_focusNode.hasFocus) {
      _stopMouseDrag();
      _stopColumnDrag();
    }
    // A closing group can reattach a painter after disposing its focus node.
    // Keep focus ownership here and pass only the current state to paint.
    final style = widget.currentLineStyle;
    if (mounted && style != null &&
        (style.onlyWhenFocused || style.background != style.inactiveBackground)) {
      setState(() {});
    }
  }

  void _scheduleMouseDragCaretToViewportEdge() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          (_mouseDragPointer == null && _columnDragPointer == null)) {
        return;
      }
      final isCrossWindowDrag = _mouseDragPointer != null;
      final pointer =
          isCrossWindowDrag ? _mouseDragPosition : _columnDragPosition;
      final viewport = _mouseDragViewportRect();
      final selection = _lastCrossWindowDragSelection;
      final editable = _findEditableRenderObject(context);
      if (pointer == null ||
          viewport == null ||
          (isCrossWindowDrag && selection == null) ||
          editable == null) {
        return;
      }
      final localOffset = isCrossWindowDrag
          ? (selection!.extentOffset - widget.inputWindow.startUtf16)
              .clamp(0, widget.inputWindow.text.length)
              .toInt()
          : _controller.value.selection.extentOffset
              .clamp(0, widget.inputWindow.text.length)
              .toInt();
      final caret = editable.getLocalRectForCaret(
        TextPosition(offset: localOffset),
      );
      final caretGlobal = Rect.fromPoints(
        editable.localToGlobal(caret.topLeft),
        editable.localToGlobal(caret.bottomRight),
      );

      final verticalController = widget.scrollController;
      if (verticalController != null && verticalController.hasClients) {
        final position = verticalController.position;
        double? delta;
        if (pointer.dy > viewport.bottom) {
          delta = caretGlobal.bottom - viewport.bottom;
        } else if (pointer.dy < viewport.top) {
          delta = caretGlobal.top - viewport.top;
        }
        if (delta != null) {
          position.jumpTo(
            (position.pixels + delta)
                .clamp(position.minScrollExtent, position.maxScrollExtent)
                .toDouble(),
          );
        }
      }

      if (_horizontalScrollController.hasClients) {
        final position = _horizontalScrollController.position;
        double? delta;
        if (pointer.dx > viewport.right) {
          delta = caretGlobal.right - viewport.right;
        } else if (pointer.dx < viewport.left) {
          delta = caretGlobal.left - viewport.left;
        }
        if (delta != null) {
          position.jumpTo(
            (position.pixels + delta)
                .clamp(position.minScrollExtent, position.maxScrollExtent)
                .toDouble(),
          );
        }
      }
    });
  }

  void _resetMouseClickSequence() {
    _mouseClickCount = 0;
    _lastMouseClickTimeStamp = null;
    _lastMouseClickPosition = null;
    _lastMouseClickDevice = null;
  }

  void _selectLogicalLineAt(int documentOffsetUtf16) {
    final initialWindow = widget.inputWindow;
    final document = initialWindow.document;
    final documentId = document.id;
    final version = initialWindow.version;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final window = widget.inputWindow;
      if (window.document.id != documentId ||
          window.version != version ||
          (window.pendingText != null && window.pendingText != window.text)) {
        return;
      }
      final boundary = document.lineBoundary(documentOffsetUtf16);
      if (boundary.version != version) return;

      var selectionEnd = boundary.endUtf16;
      final lineEnding = document.readRange(
        selectionEnd,
        maxLenUtf16: 2,
      );
      if (lineEnding.version != version ||
          lineEnding.startUtf16 != selectionEnd) {
        return;
      }
      if (lineEnding.text.startsWith('\r\n')) {
        selectionEnd += 2;
      } else if (lineEnding.text.startsWith('\n') ||
          lineEnding.text.startsWith('\r')) {
        selectionEnd++;
      }

      final localStart = boundary.startUtf16 - window.startUtf16;
      final localEnd = selectionEnd - window.startUtf16;
      final spansInputWindow = boundary.startUtf16 < window.startUtf16 ||
          selectionEnd > window.endUtf16;
      if (spansInputWindow) {
        final callback = widget.onCrossWindowLineSelection;
        if (callback == null) {
          setSelection(TextSelection(
            baseOffset: localStart.clamp(0, window.text.length).toInt(),
            extentOffset: localEnd.clamp(0, window.text.length).toInt(),
          ));
        } else {
          callback(TextSelection(
            baseOffset: boundary.startUtf16,
            extentOffset: selectionEnd,
          ));
        }
        return;
      }
      if (localStart < 0 ||
          localStart > window.text.length ||
          localEnd > window.text.length ||
          localStart > localEnd) {
        return;
      }
      setSelection(
          TextSelection(baseOffset: localStart, extentOffset: localEnd));
    });
  }

  void _selectConfiguredWordAt(int offset) {
    final original = widget.inputWindow;
    final language = widget.languageId;
    if (language == null) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.languageId != language) return;
      final window = widget.inputWindow;
      if (!identical(original, window) ||
          window.pendingText != null ||
          window.hasComposition ||
          window.version != window.document.version) {
        return;
      }
      try {
        final match = configuredDocumentWord(
          window.document,
          LanguageEditingRules.forLanguage(language),
          offset,
        );
        if (match == null) return;
        if (match.start >= window.startUtf16 && match.end <= window.endUtf16) {
          setSelection(TextSelection(
            baseOffset: match.start - window.startUtf16,
            extentOffset: match.end - window.startUtf16,
          ));
        } else {
          widget.onCrossWindowLineSelection?.call(TextSelection(
            baseOffset: match.start,
            extentOffset: match.end,
          ));
        }
      } on AlulaException {
        // A stale window or an offset outside the authoritative document
        // leaves the default pointer selection in place.
      }
    });
  }

  EditableTextState? _findEditableTextState(BuildContext subtree) {
    if (subtree is StatefulElement && subtree.state is EditableTextState) {
      return subtree.state as EditableTextState;
    }
    EditableTextState? found;
    subtree.visitChildElements((child) {
      found ??= _findEditableTextState(child);
    });
    return found;
  }

  RenderEditable? _findEditableRenderObject(BuildContext subtree) =>
      _findEditableTextState(subtree)?.renderEditable;

  void revealSelection() {
    final selection = _controller.selection;
    if (!selection.isValid) return;
    _findEditableTextState(context)?.bringIntoView(selection.extent);
  }

  /// Changes the local selection while keeping the input window's acknowledged
  /// selection in step with the Flutter text-input client.
  void setSelection(TextSelection selection) {
    _controller.value = _controller.value.copyWith(
      selection: selection,
      composing: TextRange.empty,
    );
  }

  /// Applies a local bounded value through the field's ordinary enqueue path.
  void setEditingValue(TextEditingValue value) {
    _controller.value = value;
  }

  /// Restores the input mirror after its Rust-backed window has been replaced.
  /// Unlike [setEditingValue], this does not enqueue an edit against the old
  /// window that the field widget is still bound to until the next rebuild.
  void restoreInputWindow(RustTextInputWindow inputWindow) {
    if (widget.inputWindow.pendingCount != 0) {
      throw StateError('Flush the old input window before replacing it.');
    }
    _restoreValue(inputWindow.initialValue);
  }

  /// Applies a host-generated edit through the same multi-selection formatter
  /// used by platform typing, then follows the ordinary bounded writeback path.
  void applyFormattedValue(TextEditingValue value) {
    final formatter = widget.inputFormatter;
    _controller.value =
        formatter?.formatEditUpdate(_controller.value, value) ?? value;
  }

  void requestFocus() => _focusNode.requestFocus();

  @override
  void initState() {
    super.initState();
    _configureCodeLenses();
    _configureInlayHints();
    _documentColors.configure(widget.documentColorProvider);
    _controller = _SyntaxTextEditingController.fromValue(
      widget.inputWindow.initialValue,
    )
      ..addListener(_handleEditingValueChanged)
      ..addListener(_handleFoldSelectionChanged);
    _lastAcceptedValue = _controller.value;
    _setFocusNode(widget.focusNode);
    _setHorizontalScrollController(widget.horizontalScrollController);
    _syncCaretOverlayScrollListeners();
    _syncFoldSymbols();
    _scheduleCaretOverlayAnchorReveal();
    _scheduleCaretOverlayUpdate();
  }

  @override
  void didUpdateWidget(covariant RustTextInputField oldWidget) {
    super.didUpdateWidget(oldWidget);
    _configureCodeLenses();
    _configureInlayHints();
    _documentColors.configure(widget.documentColorProvider);
    if (oldWidget.languageId != widget.languageId ||
        oldWidget.preferStructuralFolds != widget.preferStructuralFolds ||
        oldWidget.foldingProviderKey != widget.foldingProviderKey ||
        oldWidget.foldingMaximumRegions != widget.foldingMaximumRegions ||
        oldWidget.tabSize != widget.tabSize) {
      _cancelFoldRequest();
      _foldSymbolsDocId = -1;
      _foldSymbolsVersion = -1;
      _foldSymbols = const [];
      _collapsedFoldKeys.clear();
    }
    final hint = _fileLinkHint;
    if (oldWidget.inputWindow != widget.inputWindow ||
        (hint != null && hint.version != widget.inputWindow.document.version) ||
        (oldWidget.onOpenFileLink != null && widget.onOpenFileLink == null) ||
        oldWidget.scrollController != widget.scrollController ||
        oldWidget.horizontalScrollController !=
            widget.horizontalScrollController ||
        widget.canHoverFileLink == null) {
      _detachFileLinkHover(oldWidget.scrollController);
    }
    if (oldWidget.inputWindow != widget.inputWindow &&
        _columnDragPointer != null) {
      _scheduleMouseDragCaretToViewportEdge();
      SchedulerBinding.instance.addPostFrameCallback((_) {
        final position = _columnDragPosition;
        if (mounted && position != null && _columnDragPointer != null) {
          _updateColumnSelectionDrag(position);
        }
      });
    }
    if (oldWidget.inputWindow != widget.inputWindow &&
        _mouseDragPointer != null) {
      _mouseDragInputWindowChanged = true;
      _mouseDragIdleTicks = 0;
      _scheduleMouseDragCaretToViewportEdge();
    }
    if (oldWidget.focusNode != widget.focusNode) {
      _disposeOwnedFocusNode();
      _setFocusNode(widget.focusNode);
    }
    if (oldWidget.horizontalScrollController !=
        widget.horizontalScrollController) {
      _disposeOwnedHorizontalScrollController();
      _setHorizontalScrollController(widget.horizontalScrollController);
    }
    final overlaySourceChanged =
        oldWidget.scrollController != widget.scrollController ||
            oldWidget.horizontalScrollController !=
                widget.horizontalScrollController ||
            oldWidget.caretOverlay != widget.caretOverlay;
    final anchorChanged =
        oldWidget.caretOverlayAnchorUtf16 != widget.caretOverlayAnchorUtf16;
    if (overlaySourceChanged) _syncCaretOverlayScrollListeners();
    if (anchorChanged) {
      _terminalOverlayRevealRequested = true;
      _scheduleCaretOverlayAnchorReveal();
    }
    if (overlaySourceChanged ||
        oldWidget.inputWindow != widget.inputWindow ||
        anchorChanged) {
      _scheduleCaretOverlayUpdate();
    }
    if (widget.caretOverlay == null) _caretRectInOverlay = null;
    if (oldWidget.wordWrap && !widget.wordWrap) {
      _scheduleCaretReveal();
    }
    if (oldWidget.inputWindow != widget.inputWindow) {
      assert(
        oldWidget.inputWindow.pendingCount == 0,
        'Flush the old input window before replacing it.',
      );
      _restoreValue(widget.inputWindow.initialValue);
      _errorMessage = null;
    }
    _syncFoldSymbols();
  }

  void _cancelFoldRequest() {
    _foldSymbolsTimer?.cancel();
    _foldSymbolsTimer = null;
    _scheduledFoldDocId = -1;
    _scheduledFoldVersion = -1;
    _foldGeneration++;
  }

  void _syncFoldSymbols() {
    if (!widget.enableCodeFolding) {
      _cancelFoldRequest();
      _foldSymbols = const [];
      _foldSymbolsDocId = -1;
      _foldSymbolsVersion = -1;
      _collapsedFoldKeys.clear();
      return;
    }
    final document = widget.inputWindow.document;
    final version = widget.inputWindow.version;
    if (widget.inputWindow.pendingText != null || document.version != version) {
      _cancelFoldRequest();
      return;
    }
    if ((_foldSymbolsDocId == document.id && _foldSymbolsVersion == version) ||
        (_scheduledFoldDocId == document.id &&
            _scheduledFoldVersion == version)) {
      return;
    }
    _cancelFoldRequest();
    final generation = _foldGeneration;
    _scheduledFoldDocId = document.id;
    _scheduledFoldVersion = version;
    final language = widget.languageId;
    final structural = widget.preferStructuralFolds;
    final tabSize = widget.tabSize;
    final provider = widget.foldingProviderKey;
    final limit = widget.foldingMaximumRegions;
    bool current() =>
        mounted &&
        generation == _foldGeneration &&
        widget.enableCodeFolding &&
        widget.foldingProviderKey == provider &&
        identical(widget.inputWindow.document, document) &&
        widget.inputWindow.version == version &&
        widget.inputWindow.pendingText == null &&
        document.version == version;
    _foldSymbolsTimer = Timer(const Duration(milliseconds: 350), () async {
      _foldSymbolsTimer = null;
      try {
        if (!current()) return;
        List<EditorFoldSymbol>? symbols;
        if (provider != null) {
          try {
            final result = await document.core.lsp.foldingRanges(
              document.id,
              limit: limit,
              isCurrent: current,
            );
            if (!current() || (result != null && result.version != version)) {
              return;
            }
            // An empty provider result is authoritative. Only unavailable
            // requests fall through to indentation and language markers.
            if (result != null) {
              symbols = [
                for (final range in result.items)
                  EditorFoldSymbol(
                    kind: 'lsp:$version:${range.kind ?? 'range'}',
                    name: '第 ${range.startLine + 1} 行',
                    startUtf16: range.startUtf16,
                    line: range.startLine + 1,
                    endLine: range.endLine + 1,
                  ),
              ];
            }
          } on AlulaException catch (error) {
            if (!current()) return;
            debugPrint('Folding ranges: $error');
          }
        }
        if (symbols == null && structural) {
          final result = document.core.lsp.symbols(document.id);
          if (result != null) {
            if (result.version != version) return;
            symbols = [
              for (final value in result.symbols)
                if (EditorFoldSymbol.fromMap(value) case final symbol?) symbol,
            ];
          }
        }
        symbols ??= language == null
            ? const []
            : await _configuredFoldSymbols(document, version, language, tabSize);
        if (!current()) return;
        final folds = List<EditorFoldSymbol>.unmodifiable(symbols.take(limit));
        final validKeys = folds.map((symbol) => symbol.key).toSet();
        setState(() {
          _foldSymbols = folds;
          _foldSymbolsDocId = document.id;
          _foldSymbolsVersion = version;
          _collapsedFoldKeys.removeWhere((key) => !validKeys.contains(key));
        });
      } finally {
        if (generation == _foldGeneration) _cancelFoldRequest();
      }
    });
  }

  Future<List<EditorFoldSymbol>> _configuredFoldSymbols(
    AlulaDoc document,
    int version,
    String language,
    int tabSize,
  ) async {
    const capacity = 2 * maxConfiguredLanguageLines;
    final first = (_firstLineNumber - 129)
        .clamp(0, math.max(0, _documentLineCount - capacity)).toInt();
    final request = (
      first: first,
      end: math.min(first + capacity, _documentLineCount),
      language: language,
      tabSize: tabSize,
    );
    try {
      if (_documentLineCount > 512 ||
          widget.inputWindow.totalUtf16Length > maxDocReadRangeUtf16) {
        return await readDocumentSnapshot(
              document.id, version, request, _readFoldPages,
            ) ?? const [];
      }
      return _readFoldPages(document, request);
    } on AlulaException {
      return const [];
    }
  }

  /// Keep the region stack across pages by giving Rust one compact plan.
  /// Retain only offsets and short labels, never the pages' complete text.
  static List<EditorFoldSymbol> _readFoldPages(
    AlulaDoc document,
    ({int first, int end, String language, int tabSize}) request,
  ) {
    final (:first, :end, :language, :tabSize) = request;
    final version = document.version;
    final watch = Stopwatch()..start();
    final rules = LanguageEditingRules.forLanguage(language).folding;
    final rows = <(int, int)>[];
    final headers = <(int, String)>[];
    const width = 2048;
    var continuationBudget = 4 * maxDocReadRangeUtf16;
    while (first + rows.length < end) {
      if (watch.elapsedMilliseconds >= 1500) return const [];
      final cursor = first + rows.length;
      final page = document.readLines(
        firstLine: cursor,
        maxLines: math.min(end - cursor, maxDocReadRangeUtf16 ~/ width),
        maxLineUtf16: width,
      );
      if (page.version != version || page.lines.isEmpty) return const [];
      for (final line in page.lines) {
        if (line.line != first + rows.length) return const [];
        var text = line.text;
        // A clipped whitespace-only prefix can still be a nonblank child.
        if (text.length >= width - 1 && text.trim().isEmpty) {
          final boundary = document.lineBoundary(line.startUtf16);
          if (boundary.version != version) return const [];
          final prefix = StringBuffer(text);
          var start = line.endUtf16;
          while (start < boundary.endUtf16) {
            if (continuationBudget <= 0 || watch.elapsedMilliseconds >= 1500) {
              return const [];
            }
            final more = document.readRange(start,
                maxLenUtf16: math.min(width, boundary.endUtf16 - start));
            if (more.version != version || more.endUtf16 <= start) return const [];
            continuationBudget -= more.text.length;
            prefix.write(more.text);
            start = more.endUtf16;
            if (more.text.trim().isNotEmpty) break;
          }
          text = prefix.toString();
        }
        final (column, flags) = classifyFolding(text, rules, tabSize);
        rows.add((math.min(column, 409600), flags));
        final name = text.trim();
        headers.add((line.startUtf16, name.length <= 128 ? name : '第 ${line.line + 1} 行'));
      }
    }
    final plan = document.core.configuredLinePlan(rows, offSide: rules.offSide);
    return [
      for (final (start, stop) in plan)
        EditorFoldSymbol(
          kind: 'indentation:$language',
          name: headers[start].$2,
          startUtf16: headers[start].$1,
          line: first + start + 1,
          endLine: first + stop + 1,
        ),
    ];
  }

  EditorFoldLayout _buildFoldLayout(String text) {
    final window = widget.inputWindow;
    if (!widget.enableCodeFolding ||
        window.pendingText != null ||
        window.version != window.document.version ||
        text != window.text ||
        _foldSymbolsDocId != window.document.id ||
        _foldSymbolsVersion != window.version) {
      return const EditorFoldLayout.empty();
    }
    return buildEditorFoldLayout(
      text: text,
      firstDocumentLine: _firstLineNumber,
      symbols: _foldSymbols,
      collapsedKeys: _collapsedFoldKeys,
    );
  }

  void _reportFoldRanges() {
    final callback = widget.onFoldRangesChanged;
    if (callback == null) return;
    final window = widget.inputWindow;
    final document = window.document;
    final isCurrent = widget.enableCodeFolding &&
        window.pendingText == null &&
        window.version == document.version &&
        _foldSymbolsDocId == document.id &&
        _foldSymbolsVersion == window.version;
    final ranges = isCurrent
        ? normalizeEditorDocumentLineRanges(
            _foldSymbols
                .where((symbol) => _collapsedFoldKeys.contains(symbol.key))
                .map((symbol) => EditorDocumentLineRange(
                      startLine: symbol.line,
                      endLineExclusive: symbol.endLine,
                    )),
            documentLineCount: _documentLineCount,
          )
        : const <EditorDocumentLineRange>[];
    final documentId = document.id;
    final version = window.version;
    if (_reportedFoldDocId == documentId &&
        _reportedFoldVersion == version &&
        listEquals(_reportedFoldRanges, ranges)) {
      return;
    }
    _reportedFoldDocId = documentId;
    _reportedFoldVersion = version;
    _reportedFoldRanges = ranges;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.inputWindow.document.id != documentId ||
          widget.inputWindow.version != version) {
        return;
      }
      callback(documentId, version, ranges);
    });
  }

  bool _editingValueIntersectsFold(
    TextEditingValue value,
    EditorFoldRange range,
  ) {
    bool intersects(TextRange selection) {
      if (!selection.isValid) return false;
      if (selection.isCollapsed) {
        return selection.start >= range.hiddenStartUtf16 &&
            selection.start < range.hiddenEndUtf16;
      }
      return selection.start < range.hiddenEndUtf16 &&
          selection.end > range.hiddenStartUtf16;
    }

    return intersects(value.selection) || intersects(value.composing);
  }

  void _handleFoldSelectionChanged() {
    if (!widget.enableCodeFolding ||
        _collapsedFoldKeys.isEmpty ||
        _controller.text != widget.inputWindow.text) {
      return;
    }
    final value = _controller.value;
    final expanded = _lastFoldLayout.collapsedRanges
        .where((range) => _editingValueIntersectsFold(value, range))
        .map((range) => range.symbol.key)
        .toSet();
    if (!expanded.any(_collapsedFoldKeys.contains)) return;
    _collapsedFoldKeys.removeAll(expanded);
    setState(() {});
  }

  void _toggleFold(EditorFoldLayout layout, EditorFoldSymbol symbol) {
    if (_collapsedFoldKeys.remove(symbol.key)) {
      setState(() {});
      return;
    }
    final range = layout.foldRangesByLine.values
        .where((candidate) => candidate.symbol.key == symbol.key)
        .firstOrNull;
    if (range == null ||
        _editingValueIntersectsFold(_controller.value, range)) {
      return;
    }
    setState(() => _collapsedFoldKeys.add(symbol.key));
  }

  void _handleFoldGutterTap({
    bool secondary = false,
    required double gutterWidth,
    required TapUpDetails details,
    required EditorFoldLayout layout,
    required TextSpan textSpan,
    required TextDirection textDirection,
    required TextScaler textScaler,
    required StrutStyle? strutStyle,
    required EdgeInsets padding,
    required double textWidth,
  }) {
    final quick = QuickDiffScope.of(context);
    final markerTap = quick?.onTap != null &&
        details.localPosition.dx >= gutterWidth - 8;
    if (!secondary && !markerTap && (details.localPosition.dx > 14 || layout.foldableByLine.isEmpty)) return;
    final painter = TextPainter(
      text: textSpan,
      textDirection: textDirection,
      textScaler: textScaler,
      textWidthBasis: TextWidthBasis.parent,
      strutStyle: strutStyle,
    )..layout(
        maxWidth: (textWidth - padding.horizontal)
            .clamp(1, double.infinity)
            .toDouble(),
      );
    final scrollY = editorScrollOffset(widget.scrollController);
    final lineHeight = painter.preferredLineHeight;
    final lines = editorLogicalLines(_controller.text);
    if (secondary) {
      final y = details.localPosition.dy - padding.top + scrollY;
      final offset = painter.getPositionForOffset(Offset(0, y)).offset;
      final valid = y >= 0 && y < painter.height;
      painter.dispose();
      if (valid) {
        final i = lines.lastIndexWhere((line) => line.startUtf16 <= offset);
        if (i >= 0 && !layout.hiddenLineIndices.contains(i)) {
          widget.onLineContext?.call(_firstLineNumber + i + 1, details.globalPosition);
        }
      }
      return;
    }
    if (markerTap) {
      final y = details.localPosition.dy;
      for (final entry in quick!.lines.entries) {
        final index = entry.key - _firstLineNumber - 1;
        if (index < 0 || index >= lines.length || layout.hiddenLineIndices.contains(index)) continue;
        double dy(int offset) => padding.top - scrollY +
            painter.getOffsetForCaret(TextPosition(offset: offset),
                Rect.fromLTWH(0, 0, 1.5, lineHeight)).dy;
        final bottom = dy(lines[index].contentEndUtf16) + lineHeight;
        if (entry.value.kind == QuickDiffKind.deleted
            ? (y - bottom).abs() <= 5
            : y >= dy(lines[index].startUtf16) && y < bottom) {
          quick.onTap!(entry.key);
          break;
        }
      }
      painter.dispose();
      return;
    }
    EditorFoldSymbol? hit;
    for (final entry in layout.foldableByLine.entries) {
      final line = lines[entry.key];
      final caret = painter.getOffsetForCaret(
        TextPosition(offset: line.startUtf16),
        Rect.fromLTWH(0, 0, 1.5, lineHeight),
      );
      final top = padding.top + caret.dy - scrollY;
      if (details.localPosition.dy >= top &&
          details.localPosition.dy <= top + lineHeight) {
        hit = entry.value;
        break;
      }
    }
    painter.dispose();
    if (hit != null) _toggleFold(layout, hit);
  }

  List<
      ({
        EditorFoldSymbol symbol,
        double top,
        double height,
        bool collapsed,
      })> _foldControlTargets({
    required EditorFoldLayout layout,
    required TextSpan textSpan,
    required TextDirection textDirection,
    required TextScaler textScaler,
    required StrutStyle? strutStyle,
    required EdgeInsets padding,
    required double textWidth,
    required double viewportHeight,
  }) {
    if (layout.foldableByLine.isEmpty) return const [];
    final painter = TextPainter(
      text: textSpan,
      textDirection: textDirection,
      textScaler: textScaler,
      textWidthBasis: TextWidthBasis.parent,
      strutStyle: strutStyle,
    )..layout(
        maxWidth: (textWidth - padding.horizontal)
            .clamp(1, double.infinity)
            .toDouble(),
      );
    final scrollY = editorScrollOffset(widget.scrollController);
    final lineHeight = painter.preferredLineHeight;
    final lines = editorLogicalLines(_controller.text);
    final controls = <({
      EditorFoldSymbol symbol,
      double top,
      double height,
      bool collapsed,
    })>[];
    for (final entry in layout.foldableByLine.entries) {
      if (layout.hiddenLineIndices.contains(entry.key) ||
          entry.key < 0 ||
          entry.key >= lines.length) {
        continue;
      }
      final caret = painter.getOffsetForCaret(
        TextPosition(offset: lines[entry.key].startUtf16),
        Rect.fromLTWH(0, 0, 1.5, lineHeight),
      );
      final top = padding.top + caret.dy - scrollY;
      if (top + lineHeight < 0 || top > viewportHeight) continue;
      controls.add((
        symbol: entry.value,
        top: top,
        height: lineHeight,
        collapsed: layout.collapsedRanges
            .any((range) => range.symbol.key == entry.value.key),
      ));
    }
    painter.dispose();
    return List.unmodifiable(controls);
  }

  void _setFocusNode(FocusNode? external) {
    _listenedFocusNode?.removeListener(_handleFocusChanged);
    _ownsFocusNode = external == null;
    _focusNode = external ?? FocusNode();
    _listenedFocusNode = _focusNode;
    _listenedFocusNode!.addListener(_handleFocusChanged);
  }

  void _disposeOwnedFocusNode() {
    _listenedFocusNode?.removeListener(_handleFocusChanged);
    _listenedFocusNode = null;
    if (_ownsFocusNode) _focusNode.dispose();
  }

  void _setHorizontalScrollController(ScrollController? external) {
    _ownsHorizontalScrollController = external == null;
    _horizontalScrollController = external ?? ScrollController();
  }

  void _syncCaretOverlayScrollListeners() {
    _listenedCaretVerticalScrollController
        ?.removeListener(_scheduleCaretOverlayUpdate);
    _listenedCaretHorizontalScrollController
        ?.removeListener(_scheduleCaretOverlayUpdate);
    _listenedCaretVerticalScrollController =
        widget.caretOverlay == null ? null : widget.scrollController;
    _listenedCaretHorizontalScrollController =
        widget.caretOverlay == null ? null : _horizontalScrollController;
    _listenedCaretVerticalScrollController
        ?.addListener(_scheduleCaretOverlayUpdate);
    _listenedCaretHorizontalScrollController
        ?.addListener(_scheduleCaretOverlayUpdate);
  }

  TextPosition _caretOverlayPosition(TextSelection selection) {
    final anchor = widget.caretOverlayAnchorUtf16;
    final offset =
        anchor == null ? null : anchor - widget.inputWindow.startUtf16;
    return offset != null && offset >= 0 && offset <= _controller.text.length
        ? TextPosition(offset: offset)
        : selection.extent;
  }

  void _scheduleCaretOverlayAnchorReveal() {
    if (widget.caretOverlayAnchorUtf16 == null ||
        _inlineOverlayRevealScheduled) {
      return;
    }
    _inlineOverlayRevealScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _inlineOverlayRevealScheduled = false;
      if (!mounted ||
          widget.caretOverlay == null ||
          widget.caretOverlayAnchorUtf16 == null) {
        return;
      }
      final selection = _controller.selection;
      final editable = _findEditableTextState(context);
      if (!selection.isValid || editable == null) return;
      final gap = _controller.inlineGap?.layout;
      if (gap != null && gap.text == _controller.text) {
        // Reveal the following row and then the anchor. When navigating up
        // from below the gap, revealing only the following row hides the pane.
        editable.bringIntoView(TextPosition(offset: gap.lineBreak + 1));
      }
      editable.bringIntoView(_caretOverlayPosition(selection));
    });
  }

  void _scheduleCaretOverlayUpdate() {
    if (_caretOverlayUpdateScheduled ||
        (widget.caretOverlay == null && _terminalScrollPadding == null)) {
      return;
    }
    _caretOverlayUpdateScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _caretOverlayUpdateScheduled = false;
      if (!mounted) return;
      if (widget.caretOverlay == null) {
        _releaseTerminalScrollPadding();
        return;
      }
      final selection = _controller.selection;
      final editable = _findEditableRenderObject(context);
      final overlayObject =
          _editorOverlayStackKey.currentContext?.findRenderObject();
      if (!selection.isValid ||
          editable == null ||
          overlayObject is! RenderBox ||
          !overlayObject.hasSize) {
        return;
      }
      Rect caretRect() {
        final caret =
            editable.getLocalRectForCaret(_caretOverlayPosition(selection));
        return Rect.fromPoints(
          overlayObject.globalToLocal(editable.localToGlobal(caret.topLeft)),
          overlayObject.globalToLocal(editable.localToGlobal(caret.bottomRight)),
        );
      }

      final gap = _controller.inlineGap?.layout;
      final terminal = _terminalOverlayLayout;
      final Rect? inlineRect;
      if (terminal != null) {
        inlineRect = _terminalInlineRect(
          editable,
          overlayObject,
          caretRect(),
          terminal.height,
          beforeFinalBreak: terminal.beforeFinalBreak,
        );
      } else {
        _releaseTerminalScrollPadding();
        inlineRect = gap == null || gap.text != _controller.text
            ? null
            : _inlineGapRect(editable, overlayObject, gap);
      }
      final localRect = caretRect();
      if (_caretRectInOverlay == localRect &&
          _inlineOverlayRect == inlineRect) {
        return;
      }
      setState(() {
        _caretRectInOverlay = localRect;
        _inlineOverlayRect = inlineRect;
      });
    });
  }

  Rect? _inlineGapRect(
    RenderEditable editable,
    RenderBox overlay,
    _EditorInlineGapLayout gap,
  ) {
    Offset local(Offset point) =>
        overlay.globalToLocal(editable.localToGlobal(point));

    if (gap.separatorStyle != null) {
      final nextRow = editable.getLocalRectForCaret(
        TextPosition(offset: gap.lineBreak + 1),
      );
      final bottom = local(nextRow.topLeft).dy;
      return Rect.fromLTWH(
        0,
        bottom - gap.size.height,
        overlay.size.width,
        gap.size.height,
      );
    }

    final slot = editable
        .getBoxesForSelection(
          TextSelection(
            baseOffset: gap.spanOffset,
            extentOffset: gap.spanOffset + 1,
          ),
        )
        .firstOrNull
        ?.toRect();
    if (slot == null) return null;
    final top = local(slot.topLeft);
    return gap.followingWhitespace == null
        ? Rect.fromPoints(top, local(slot.bottomRight))
        : Rect.fromLTWH(0, top.dy, overlay.size.width, gap.size.height);
  }

  void _releaseTerminalScrollPadding() {
    final previous = _terminalScrollPadding;
    _terminalScrollPadding = null;
    if (previous != null &&
        previous.controller.positions.contains(previous.position) &&
        previous.position.reserveTrailingExtent(0) &&
        previous.editable.attached) {
      previous.editable.markNeedsLayout();
    }
  }

  Rect? _terminalInlineRect(
    RenderEditable editable,
    RenderBox overlay,
    Rect anchor,
    double height, {
    required bool beforeFinalBreak,
  }) {
    final reveal = _terminalOverlayRevealRequested;
    _terminalOverlayRevealRequested = false;
    final endCaret = editable.getLocalRectForCaret(
      TextPosition(offset: _controller.text.length),
    );
    final end = overlay.globalToLocal(editable.localToGlobal(endCaret.topLeft));
    final endBottom = end.dy + endCaret.height;
    var top = beforeFinalBreak ? end.dy : endBottom;
    final revealBottom = endBottom + height;
    final viewportHeight = overlay.size.height;
    if (revealBottom - anchor.top > viewportHeight) {
      _releaseTerminalScrollPadding();
      return null;
    }

    final position = editable.offset;
    final controller = widget.scrollController;
    if (position is EditorScrollPosition &&
        controller != null &&
        controller.positions.contains(position) &&
        position.hasContentDimensions) {
      final previous = _terminalScrollPadding;
      if (previous != null &&
          (previous.position != position ||
              previous.controller != controller ||
              previous.editable != editable)) {
        _releaseTerminalScrollPadding();
      }
      final destination = position.pixels + revealBottom - viewportHeight;
      final trailingExtent =
          (destination - position.unpaddedMaxScrollExtent)
              .clamp(0.0, double.infinity)
              .ceilToDouble();
      _terminalScrollPadding = (
        controller: controller,
        position: position,
        editable: editable,
      );
      if (position.reserveTrailingExtent(trailingExtent)) {
        _terminalOverlayRevealRequested = reveal;
        editable.markNeedsLayout();
        _scheduleCaretOverlayUpdate();
        return null;
      }
      final previousPixels = position.pixels;
      if (reveal && destination > position.pixels) {
        position.jumpTo(destination
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble());
      }
      top -= position.pixels - previousPixels;
    } else {
      _releaseTerminalScrollPadding();
      if (revealBottom > viewportHeight) return null;
    }
    return Rect.fromLTWH(0, top, overlay.size.width, height);
  }

  void _disposeOwnedHorizontalScrollController() {
    if (_ownsHorizontalScrollController) _horizontalScrollController.dispose();
  }

  void _scheduleCaretReveal() {
    if (widget.wordWrap) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_horizontalScrollController.hasClients) return;
      final selection = _controller.selection;
      if (!selection.isValid) return;
      final viewport =
          _horizontalViewportKey.currentContext?.findRenderObject();
      final editable = _findEditableRenderObject(context);
      if (viewport is! RenderBox || !viewport.hasSize || editable == null) {
        return;
      }
      final caret = editable.getLocalRectForCaret(selection.extent);
      final caretTopLeft = editable.localToGlobal(caret.topLeft);
      final caretBottomRight = editable.localToGlobal(caret.bottomRight);
      final caretRect = Rect.fromPoints(caretTopLeft, caretBottomRight);
      final viewportRect = viewport.localToGlobal(Offset.zero) & viewport.size;
      final position = _horizontalScrollController.position;
      var delta = 0.0;
      if (position.axisDirection == AxisDirection.right) {
        if (caretRect.right > viewportRect.right) {
          delta = caretRect.right - viewportRect.right + 8;
        } else if (caretRect.left < viewportRect.left) {
          delta = caretRect.left - viewportRect.left - 8;
        }
      } else if (position.axisDirection == AxisDirection.left) {
        if (caretRect.left < viewportRect.left) {
          delta = viewportRect.left - caretRect.left + 8;
        } else if (caretRect.right > viewportRect.right) {
          delta = viewportRect.right - caretRect.right - 8;
        }
      }
      if (delta == 0) return;
      position.jumpTo(
        (position.pixels + delta)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble(),
      );
    });
  }

  void _handleEditingValueChanged() {
    if (_restoringValue) return;
    _scheduleCaretReveal();
    _scheduleCaretOverlayUpdate();
    final value = _controller.value;
    final additionalOperations =
        widget.additionalOperations?.call() ?? const <TextOp>[];
    try {
      widget.inputWindow.enqueue(
        value,
        additionalOperations: additionalOperations,
      );
      if (additionalOperations.isEmpty) {
        _lastAcceptedValue = value;
        _scheduleFlush();
      } else {
        flushPending();
      }
    } on TextInputWindowLimitException catch (error) {
      if (value.text.length > widget.inputWindow.maxWindowUtf16) {
        try {
          final previousPresentation = widget.inputWindow.presentedText;
          final delta = widget.inputWindow.applyOversized(
            value,
            additionalOperations: additionalOperations,
          );
          _restoreValue(
              delta.replacementValue ?? widget.inputWindow.initialValue);
          _notifyPresentationChanged(previousPresentation);
          _clearError();
          widget.onDelta?.call(delta);
        } catch (oversizedError) {
          _restoreValue(_lastAcceptedValue);
          _reportError(oversizedError);
        }
      } else {
        _restoreValue(_lastAcceptedValue);
        _reportError(error);
      }
    } catch (error) {
      _reportError(error);
    }
  }

  void _scheduleFlush() {
    if (_flushScheduled) return;
    _flushScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _flushScheduled = false;
      if (!mounted) return;
      try {
        flushPending();
      } catch (_) {
        // The error is reported by flushPending and the Rust session retains
        // the unsynchronized value for an explicit recovery attempt.
      }
    });
  }

  /// Flushes the one-slot queue. Call before saving or switching documents.
  RustTextInputDelta? flushPending() {
    try {
      final previousPresentation = widget.inputWindow.presentedText;
      final delta = widget.inputWindow.flushPending();
      if (delta != null) {
        if (mounted) {
          setState(() => _lineMetadataVersion = -1);
        }
        _notifyPresentationChanged(previousPresentation);
        _lastAcceptedValue = _controller.value;
        _clearError();
        widget.onDelta?.call(delta);
      }
      return delta;
    } catch (error) {
      _reportError(error);
      rethrow;
    }
  }

  /// Commits the active preedit before a host save/focus operation.
  RustTextInputDelta? commitComposition() {
    try {
      final previousPresentation = widget.inputWindow.presentedText;
      final delta = widget.inputWindow.commitComposition();
      if (delta != null) {
        _notifyPresentationChanged(previousPresentation);
        _restoreValue(_valueForDelta(delta));
        _clearError();
        widget.onDelta?.call(delta);
      }
      return delta;
    } catch (error) {
      _reportError(error);
      rethrow;
    }
  }

  /// Cancels the active preedit and restores the text last committed to Rust.
  RustTextInputDelta? cancelComposition() {
    try {
      final previousPresentation = widget.inputWindow.presentedText;
      final delta = widget.inputWindow.cancelComposition();
      if (delta != null) {
        _notifyPresentationChanged(previousPresentation);
        _restoreValue(delta.replacementValue ?? _valueForDelta(delta));
        _clearError();
        widget.onDelta?.call(delta);
      }
      return delta;
    } catch (error) {
      _reportError(error);
      rethrow;
    }
  }

  void recoverPending() {
    try {
      final previousPresentation = widget.inputWindow.presentedText;
      final delta = widget.inputWindow.recoverPending();
      if (delta == null) {
        _notifyPresentationChanged(previousPresentation);
        _clearError();
        return;
      }
      _notifyPresentationChanged(previousPresentation);
      _restoreValue(_valueForDelta(delta));
      _clearError();
      widget.onDelta?.call(delta);
    } catch (error) {
      _reportError(error);
    }
  }

  Future<void> copyPendingDraft() async {
    final pending = widget.inputWindow.pendingText;
    if (pending == null) return;
    await Clipboard.setData(ClipboardData(text: pending));
  }

  TextEditingValue _valueForDelta(RustTextInputDelta delta) {
    final localSelection = delta.selectionWindow;
    return TextEditingValue(
      text: widget.inputWindow.text,
      selection: localSelection ??
          TextSelection.collapsed(offset: widget.inputWindow.text.length),
      composing: TextRange.empty,
    );
  }

  void _restoreValue(TextEditingValue value) {
    _restoringValue = true;
    try {
      _controller.value = value;
      _lastAcceptedValue = value;
    } finally {
      _restoringValue = false;
    }
  }

  void _notifyPresentationChanged(String previousPresentation) {
    if (previousPresentation != widget.inputWindow.presentedText) {
      widget.onPresentationChanged?.call();
    }
  }

  void _reportError(Object error) {
    if (mounted) {
      setState(() => _errorMessage = error.toString());
    }
    widget.onError?.call(error);
  }

  void _clearError() {
    if (_errorMessage == null || !mounted) return;
    setState(() => _errorMessage = null);
  }

  void _updateLineMetadata() {
    final window = widget.inputWindow;
    if (_lineMetadataVersion == window.version &&
        _lineMetadataStartUtf16 == window.startUtf16) {
      return;
    }
    final position =
        resolveEditorDocumentLinePosition(window.document, window.startUtf16);
    _lineMetadataVersion = window.version;
    _lineMetadataStartUtf16 = window.startUtf16;
    _firstLineNumber = position.firstLineNumber;
    _documentLineCount = position.lineCount;
  }

  bool _hasTerminalInlineAnchor(
    TextEditingValue value,
    EditorFoldLayout folds,
  ) {
    final window = widget.inputWindow;
    final anchor = widget.caretOverlayAnchorUtf16;
    if (!widget.reserveCaretOverlayLineSpace ||
        widget.caretOverlay == null ||
        anchor == null ||
        window.endUtf16 != window.totalUtf16Length ||
        value.text != window.text ||
        value.composing.isValid && !value.composing.isCollapsed) {
      return false;
    }
    final local = anchor - window.startUtf16;
    if (local < 0 || local > value.text.length) return false;
    final lineBreak = value.text.indexOf('\n', local);
    if (lineBreak >= 0 &&
        (lineBreak + 1 != value.text.length ||
            value.selection ==
                TextSelection.collapsed(offset: value.text.length))) {
      return false;
    }
    final endOfLine = lineBreak < 0 ? local : lineBreak;
    return !folds.collapsedRanges.any(
      (range) =>
          range.hiddenStartUtf16 <= endOfLine &&
          local < range.hiddenEndUtf16,
    );
  }

  _EditorInlineGapLayout? _inlineGapLayout(
    TextEditingValue value, {
    required EditorFoldLayout folds,
    required double width,
    required double viewportHeight,
    required double scale,
    required TextStyle textStyle,
    required TextScaler textScaler,
    required TextDirection textDirection,
  }) {
    final anchor = widget.caretOverlayAnchorUtf16;
    if (!widget.reserveCaretOverlayLineSpace ||
        widget.caretOverlay == null ||
        anchor == null ||
        value.text != widget.inputWindow.text ||
        value.composing.isValid && !value.composing.isCollapsed) {
      return null;
    }
    final localAnchor = anchor - widget.inputWindow.startUtf16;
    final text = value.text;
    if (localAnchor < 0 || localAnchor >= text.length) return null;
    final lineBreak = text.indexOf('\n', localAnchor);
    if (lineBreak < 0 ||
        lineBreak + 1 == text.length ||
        folds.collapsedRanges.any((range) =>
            range.hiddenStartUtf16 <= lineBreak &&
            lineBreak < range.hiddenEndUtf16)) {
      return null;
    }
    final lineStart =
        localAnchor == 0 ? 0 : text.lastIndexOf('\n', localAnchor - 1) + 1;
    final height = _inlineOverlayHeight(viewportHeight, textStyle, scale);
    if (height == null) return null;
    final nextLine = lineBreak + 1;
    var spanOffset = lineBreak;
    _EditorGapWhitespace? followingWhitespace;
    TextStyle? separatorStyle;
    if (text.substring(lineStart, lineBreak).trim().isEmpty) {
      final nextBreak = text.indexOf('\n', nextLine);
      final candidate = _measureGapWhitespace(
        text.substring(nextLine, nextBreak < 0 ? text.length : nextBreak),
        width: width,
        scale: scale,
        style: textStyle,
        textDirection: textDirection,
      );
      if (candidate != null) {
        spanOffset = nextLine + candidate.offset;
        if (folds.collapsedRanges.any((range) =>
            range.hiddenStartUtf16 <= spanOffset &&
            nextLine < range.hiddenEndUtf16)) {
          return null;
        }
        followingWhitespace = candidate;
      } else {
        final separatorStart =
            lineBreak > 0 && text.codeUnitAt(lineBreak - 1) == 0x0d
                ? lineBreak - 1
                : lineBreak;
        if (lineStart != separatorStart || _controller.hasVisibleFoldedRanges) {
          return null;
        }
        separatorStyle = _measureInlineSeparatorStyle(
          textStyle,
          textScaler,
          textDirection,
          height,
        );
        if (separatorStyle == null) return null;
        spanOffset = separatorStart;
      }
    }
    return (
      text: text,
      lineBreak: lineBreak,
      spanOffset: spanOffset,
      size: Size(width, height),
      scale: scale,
      tabStyle: followingWhitespace == null &&
              separatorStyle == null &&
              text.codeUnitAt(nextLine) == 0x09
          ? textStyle
          : null,
      followingWhitespace: followingWhitespace,
      separatorStyle: separatorStyle,
    );
  }

  TextStyle? _measureInlineSeparatorStyle(
    TextStyle style,
    TextScaler scaler,
    TextDirection direction,
    double height,
  ) {
    if (_inlineSeparatorStyle case final saved?
        when saved.style == style &&
            saved.scaler == scaler &&
            saved.direction == direction &&
            saved.height == height) {
      return saved.separatorStyle;
    }
    final scaledFontSize = scaler.scale(style.fontSize ?? 14);
    if (!scaledFontSize.isFinite || scaledFontSize <= 0) return null;
    // This font has zero ascent and adds descent on the original line break.
    // The editor strut preserves the blank row's normal caret and line number.
    TextStyle separator(double descent) => TextStyle(
          fontFamily: 'AlulaEditorLineGap',
          leadingDistribution: TextLeadingDistribution.proportional,
          height: descent / scaledFontSize,
        );
    final painter = TextPainter(
      textDirection: direction,
      textScaler: scaler,
      strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: false),
    );
    (double, double) rowTops(TextStyle? lineBreakStyle) {
      painter.text = TextSpan(style: style, children: [
        const TextSpan(text: 'M\n'),
        TextSpan(text: '\n', style: lineBreakStyle),
        const TextSpan(text: 'M'),
      ]);
      painter.layout();
      return (
        painter.getOffsetForCaret(const TextPosition(offset: 2), Rect.zero).dy,
        painter.getOffsetForCaret(const TextPosition(offset: 3), Rect.zero).dy,
      );
    }

    TextStyle? measuredStyle;
    try {
      final (anchor, next) = rowTops(null);
      final (probeAnchor, probeNext) = rowTops(separator(height));
      final shift = probeNext - next;
      final descent = height + (height - shift);
      if ((probeAnchor - anchor).abs() <= 1 && shift > 0 && descent > 0) {
        final candidate = separator(descent);
        final (candidateAnchor, candidateNext) = rowTops(candidate);
        if ((candidateAnchor - anchor).abs() <= 1 &&
            (candidateNext - next - height).abs() <= 1) {
          measuredStyle = candidate;
        }
      }
    } finally {
      painter.dispose();
    }
    _inlineSeparatorStyle = (
      style: style,
      scaler: scaler,
      direction: direction,
      height: height,
      separatorStyle: measuredStyle,
    );
    return measuredStyle;
  }

  _EditorGapWhitespace? _measureGapWhitespace(
    String line, {
    required double width,
    required double scale,
    required TextStyle style,
    required TextDirection textDirection,
  }) {
    final offset = line.indexOf(RegExp(r'[ \t]'));
    if (offset < 0 || line.trim().isEmpty) return null;
    final painter = TextPainter(
      text: TextSpan(text: line, style: style),
      textDirection: textDirection,
      textScaler: TextScaler.linear(scale),
      textWidthBasis: TextWidthBasis.parent,
      strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: false),
    )..layout(maxWidth: width);
    try {
      final metrics = painter.computeLineMetrics().firstOrNull;
      if (metrics == null) return null;
      final first =
          painter.getOffsetForCaret(const TextPosition(offset: 0), Rect.zero);
      final start =
          painter.getOffsetForCaret(TextPosition(offset: offset), Rect.zero);
      final end =
          painter.getOffsetForCaret(TextPosition(offset: offset + 1), Rect.zero);
      final advance = end.dx - start.dx;
      if (start.dy != first.dy || start.dy != end.dy || advance <= 0) {
        return null;
      }
      return (
        offset: offset,
        character: line[offset],
        width: advance,
        ascent: metrics.ascent,
        height: metrics.height,
      );
    } finally {
      painter.dispose();
    }
  }

  double? _inlineOverlayHeight(
    double viewportHeight,
    TextStyle textStyle,
    double scale,
  ) {
    if (widget.caretOverlay case final InlineGhostText ghost) {
      final height = _inlineOverlayLineHeight(textStyle, scale) * ghost.extraLines;
      return height > 0 ? height : null;
    }
    var availableHeight = viewportHeight - 56;
    var requestedHeight = 132.0;
    if (widget.caretOverlayHeightInLines case final lines?) {
      final lineHeight = _inlineOverlayLineHeight(textStyle, scale);
      final maximumLines =
          (viewportHeight * 0.8 / lineHeight).clamp(12.0, 20.0);
      requestedHeight = lines.clamp(4, maximumLines).toDouble() * lineHeight;
      availableHeight = viewportHeight - (2 * lineHeight + 14);
    }
    final height = availableHeight.clamp(0.0, requestedHeight).toDouble();
    return height < 48 ? null : height;
  }

  double _inlineOverlayLineHeight(TextStyle style, double scale) {
    if (_inlineOverlayLineMetrics case final metrics?
        when metrics.style == style && metrics.scale == scale) {
      return metrics.height;
    }
    final painter = TextPainter(
      text: TextSpan(text: 'M', style: style),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.linear(scale),
    );
    final height = painter.preferredLineHeight.clamp(1.0, double.infinity).toDouble();
    painter.dispose();
    _inlineOverlayLineMetrics = (style: style, scale: scale, height: height);
    return height;
  }

  InlineSpan _inlineGapSpan(_EditorInlineGapLayout gap) {
    if (gap.separatorStyle case final style?) {
      return TextSpan(
        text: gap.text.substring(gap.spanOffset, gap.lineBreak + 1),
        style: style,
      );
    }
    final whitespace = gap.followingWhitespace;
    return _EditorInlineGapSpan(
      size: whitespace == null
          ? gap.size
          : Size(whitespace.width, whitespace.height + gap.size.height),
      scale: gap.scale,
      sourceCharacter: whitespace?.character ?? '\n',
      baselineOffset: whitespace == null
          ? null
          : whitespace.ascent + gap.size.height,
    );
  }

  double _inlineTabLetterSpacing(TextStyle style, double scale) {
    final painter = TextPainter(
      text: TextSpan(text: '\t\u00a0x', style: style),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.linear(scale),
    )..layout();
    try {
      final start =
          painter.getOffsetForCaret(const TextPosition(offset: 0), Rect.zero).dx;
      final tabEnd =
          painter.getOffsetForCaret(const TextPosition(offset: 1), Rect.zero).dx;
      final spaceEnd =
          painter.getOffsetForCaret(const TextPosition(offset: 2), Rect.zero).dx;
      return (style.letterSpacing ?? 0.0) +
          (tabEnd - start) - (spaceEnd - tabEnd);
    } finally {
      painter.dispose();
    }
  }

  bool inlayHintAt(Offset globalPosition) =>
      _inlayHints?.containsPoint(globalPosition) ?? false;

  void _configureInlayHints() {
    final provider = widget.inlayHintProvider;
    if (provider == null) {
      _disposeInlayHints();
      return;
    }
    final controller = _inlayHints ??= EditorInlayController(
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    controller.configure(provider);
    if (_inlayScroll != widget.scrollController) {
      _inlayScroll?.removeListener(_scheduleInlayViewport);
      _inlayScroll = widget.scrollController;
      _inlayScroll?.addListener(_scheduleInlayViewport);
    }
    if (!_inlayKeyboardBound) {
      _inlayKeyboardBound = true;
      HardwareKeyboard.instance.addHandler(_inlayModifiersChanged);
    }
    final (toggle, navigation) = _inlayModifiers(provider);
    _inlayToggleChord = toggle;
    _inlayNavigationModifier = navigation;
  }

  (bool, bool) _inlayModifiers(EditorInlayProvider provider) {
    final keyboard = HardwareKeyboard.instance;
    final toggle =
        keyboard.isControlPressed &&
        keyboard.isAltPressed &&
        !keyboard.isShiftPressed &&
        !keyboard.isMetaPressed;
    final navigation = provider.navigationWithAlt
        ? keyboard.isAltPressed
        : defaultTargetPlatform == TargetPlatform.macOS
        ? keyboard.isMetaPressed
        : keyboard.isControlPressed;
    return (toggle, navigation);
  }

  bool _inlayModifiersChanged(KeyEvent event) {
    final provider = widget.inlayHintProvider;
    if (!mounted || provider == null) return false;
    final (toggle, navigation) = _inlayModifiers(provider);
    if (toggle != _inlayToggleChord || navigation != _inlayNavigationModifier) {
      setState(() {
        _inlayToggleChord = toggle;
        _inlayNavigationModifier = navigation;
      });
    }
    return false;
  }

  void _disposeInlayHints() {
    _inlayHints?.dispose();
    _inlayHints = null;
    _inlayScroll?.removeListener(_scheduleInlayViewport);
    _inlayScroll = null;
    if (_inlayKeyboardBound) {
      HardwareKeyboard.instance.removeHandler(_inlayModifiersChanged);
      _inlayKeyboardBound = false;
    }
    _inlayToggleChord = false;
    _inlayNavigationModifier = false;
  }

  void _scheduleInlayViewport() {
    if (_inlayHints == null || _inlayViewportScheduled) return;
    _inlayViewportScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _inlayViewportScheduled = false;
      if (!mounted || _inlayHints == null) return;
      final window = widget.inputWindow;
      if (window.version != window.document.version ||
          window.pendingText != null ||
          window.hasComposition ||
          _controller.text != window.text) {
        return;
      }
      final viewport = _editorOverlayStackKey.currentContext
          ?.findRenderObject();
      final editable = _findEditableRenderObject(context);
      if (viewport is! RenderBox ||
          !viewport.hasSize ||
          editable == null ||
          !editable.hasSize) {
        return;
      }

      final top = viewport.localToGlobal(Offset.zero);
      final x = editable.localToGlobal(Offset.zero).dx;
      final firstOffset = editable
          .getPositionForPoint(Offset(x, top.dy + 1))
          .offset;
      final lastOffset = editable
          .getPositionForPoint(
            Offset(x, top.dy + math.max(1, viewport.size.height - 1)),
          )
          .offset;
      final lines = editorLogicalLines(window.text);
      int lineAt(int offset) {
        var low = 0;
        var high = lines.length;
        while (low + 1 < high) {
          final middle = (low + high) ~/ 2;
          if (lines[middle].startUtf16 <= offset) {
            low = middle;
          } else {
            high = middle;
          }
        }
        return low;
      }

      const bucket = 24;
      final first = (lineAt(firstOffset) ~/ bucket) * bucket;
      final last = math.min(
        lines.length - 1,
        ((lineAt(lastOffset) ~/ bucket) + 1) * bucket,
      );
      _inlayHints?.setViewport((
        window.startUtf16 + lines[first].startUtf16,
        window.startUtf16 + lines[last].contentEndUtf16,
      ));
    });
  }

  void _layoutInlayHints(
    TextEditingValue value,
    TextScaler scaler,
    double viewportWidth,
    double fontSize,
  ) {
    final provider = widget.inlayHintProvider;
    final hints = _inlayHints;
    final visible = switch (provider?.mode) {
      EditorInlayMode.on => true,
      EditorInlayMode.onUnlessPressed => !_inlayToggleChord,
      EditorInlayMode.offUnlessPressed => _inlayToggleChord,
      _ => false,
    };
    _controller.inlayGlyphs = const {};
    _controller.buildInlayGlyph = null;
    if (widget.inputWindow.pendingText != null ||
        widget.inputWindow.hasComposition ||
        value.text != widget.inputWindow.text) {
      return;
    }
    final window = widget.inputWindow;
    final items = visible ? hints?.items ?? const [] : const <EditorInlayHint>[];
    final colorProvider = widget.documentColorProvider;
    final colorItems = colorProvider?.source.version == window.version &&
            window.version == window.document.version
        ? _documentColors.colors
        : const <EditorDocumentColor>[];
    final candidates = <int>{};
    for (final hint in items) {
      final offset = hint.offset - window.startUtf16;
      if (offset >= 0 && offset <= value.text.length) {
        candidates
          ..add(offset - 1)
          ..add(offset);
      }
    }
    for (final color in colorItems) {
      if (color.start >= window.startUtf16 &&
          color.end <= window.startUtf16 + value.text.length) {
        candidates.add(color.start - window.startUtf16);
      }
    }
    if (candidates.isEmpty) return;
    final target = candidates.reduce(
      (left, right) => left > right ? left : right,
    );
    final legal = <int>{};
    var offset = 0;
    for (final cluster in value.text.characters) {
      if (offset > target) break;
      if (candidates.contains(offset) &&
          cluster.length == 1 &&
          cluster.codeUnitAt(0) > 0x1f &&
          cluster != '﻿') {
        legal.add(offset);
      }
      offset += cluster.length;
    }
    final glyphs = <int, EditorInlayGlyph>{};
    for (final hint in items) {
      final offset = hint.offset - window.startUtf16;
      if (legal.contains(offset - 1)) {
        glyphs.putIfAbsent(offset - 1, EditorInlayGlyph.new).after.add(hint);
      } else if (legal.contains(offset)) {
        glyphs.putIfAbsent(offset, EditorInlayGlyph.new).before.add(hint);
      }
    }
    if (colorProvider != null) {
      final size = math.min(14.0, fontSize * 0.78);
      for (final item in colorItems) {
        final offset = item.start - window.startUtf16;
        if (!legal.contains(offset) ||
            item.end > window.startUtf16 + value.text.length) {
          continue;
        }
        final end = item.end - window.startUtf16;
        final glyph = glyphs.putIfAbsent(offset, EditorInlayGlyph.new);
        glyph
          ..leadingWidth = size + 3
          ..leading = EditorColorSwatch(
            key: ValueKey(('editor-color-swatch', colorProvider.source, item.start)),
            item: item,
            provider: colorProvider,
            literal: value.text.substring(offset, math.min(offset + 128, end)),
            size: size,
          );
      }
    }
    _controller.inlayGlyphs = glyphs;
    _controller.buildInlayGlyph = (glyph, source, style, context) =>
        glyph.buildSpan(
          glyph: source,
          sourceStyle: style,
          context: context,
          provider: provider,
          controller: hints,
          navigationModifier: _inlayNavigationModifier,
          scaler: scaler,
          viewportWidth: viewportWidth,
        );
  }

  void _configureCodeLenses() {
    final provider = widget.codeLensProvider;
    if (provider == null) {
      _codeLenses?.dispose();
      _codeLenses = null;
      return;
    }
    final controller = _codeLenses ??= EditorCodeLensController(
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    controller.configure(provider);
  }

  Future<List<EditorCodeLens>> codeLensCommands(int line) =>
      _codeLenses?.prepareLine(line) ?? Future.value(const []);

  Future<bool> executeCodeLens(EditorCodeLens item) =>
      _codeLenses?.execute(item) ?? Future.value(false);

  Map<int, EditorLogicalLine> _codeLensLines(
    TextEditingValue value,
    EditorFoldLayout folds,
  ) {
    final lenses = _codeLenses;
    if (lenses == null ||
        lenses.lines.isEmpty ||
        value.text != widget.inputWindow.text ||
        value.composing.isValid && !value.composing.isCollapsed) {
      return {};
    }
    final lines = editorLogicalLines(value.text);
    return {
      for (final line in lenses.lines)
        if (line >= _firstLineNumber &&
            line - _firstLineNumber < lines.length &&
            !folds.hiddenLineIndices.contains(line - _firstLineNumber))
          line: lines[line - _firstLineNumber],
    };
  }

  Widget _buildCodeLensRows({
    required Map<int, EditorLogicalLine> rows,
    required TextSpan text,
    required StrutStyle? strut,
    required TextDirection direction,
    required TextScaler scaler,
    required EdgeInsets padding,
    required double textWidth,
    required double viewportHeight,
    required double viewportWidth,
    required double gutterWidth,
    required double laneHeight,
    required TextStyle commandStyle,
  }) {
    final controller = _codeLenses!;
    final painter =
        TextPainter(
          text: text,
          textDirection: direction,
          textScaler: scaler,
          textWidthBasis: TextWidthBasis.parent,
          strutStyle: strut,
        )..layout(
          maxWidth: (textWidth - padding.horizontal)
              .clamp(1, double.infinity)
              .toDouble(),
        );
    final vertical = editorScrollOffset(widget.scrollController);
    final horizontal = editorScrollOffset(_horizontalScrollController);
    final visible = <int>{};
    final children = <Widget>[];
    try {
      for (final entry in rows.entries) {
        final line = entry.value;
        final source = _controller.text.substring(
          line.startUtf16,
          line.contentEndUtf16,
        );
        final indent = source.indexOf(RegExp(r'\S'));
        final caret = painter.getOffsetForCaret(
          TextPosition(offset: line.startUtf16 + (indent < 0 ? 0 : indent)),
          Rect.fromLTWH(0, 0, 1, painter.preferredLineHeight),
        );
        final top = padding.top + caret.dy - vertical - laneHeight;
        if (top + laneHeight <= 0 || top >= viewportHeight) continue;
        visible.add(entry.key);
        final commands = controller.commandsOnLine(entry.key);
        if (commands.isEmpty) continue;
        final start = (caret.dx - horizontal)
            .clamp(0.0, double.infinity)
            .toDouble();
        final left = gutterWidth + padding.left + start;
        if (left + padding.right >= viewportWidth) continue;
        children.add(
          Positioned(
            key: ValueKey('editor-code-lens-line-${entry.key}'),
            top: top,
            left: left,
            right: padding.right,
            height: laneHeight,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, lens) in commands.indexed) ...[
                    Flexible(
                      child: TextButton(
                        onPressed: () => unawaited(executeCodeLens(lens)),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.only(left: index == 0 ? 0 : 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: commandStyle,
                          foregroundColor: commandStyle.color,
                        ),
                        child: Text(
                          lens.title!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      }
    } finally {
      painter.dispose();
    }
    controller.setViewport(visible);
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.hardEdge,
      children: children,
    );
  }

  @override
  Widget build(BuildContext context) {
    _updateLineMetadata();
    _syncFoldSymbols();
    _scheduleInlayViewport();
    final foldLayout = _buildFoldLayout(_controller.text);
    _lastFoldLayout = foldLayout;
    _reportFoldRanges();
    _controller.configureSyntax(
      tokens: widget.syntaxTokens,
      tokenVersion: widget.syntaxVersion,
      windowVersion: widget.inputWindow.version,
      windowStartUtf16: widget.inputWindow.startUtf16,
      windowText: widget.inputWindow.text,
      colorForKind: widget.syntaxTokenColor,
      styleForToken: widget.syntaxTokenStyle,
      foldedRanges: foldLayout.collapsedRanges,
    );
    final requestedStyle =
        widget.style ?? TextStyle(fontFamily: WorkbenchFonts.editorFamily());
    final editorStyle = requestedStyle.copyWith(
      fontFamilyFallback: widget.fontFamilyFallback ??
          requestedStyle.fontFamilyFallback ??
          editorFontFamilyFallbacks,
    );
    final theme = Theme.of(context);
    final colors = widget.colors;
    final inputBaseStyle = theme.useMaterial3
        ? theme.textTheme.bodyLarge!
        : theme.textTheme.titleMedium!;
    // Match the decoration inset to the padding used by the gutter.
    final decoration = (widget.decoration ??
            const InputDecoration(
              border: InputBorder.none,
              isCollapsed: true,
            ))
        .copyWith(visualDensity: VisualDensity.standard);
    final textStyle = inputBaseStyle.merge(editorStyle);
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    double caretWidth() {
      final requested = widget.cursorWidth;
      if (requested == null) return 2;
      var width = requested > 0 ? requested : 2.0;
      if (width > 2) {
        final glyph = TextPainter(
          text: TextSpan(text: 'n', style: textStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        width = math.min(width, glyph.width);
        glyph.dispose();
      }
      // Code-OSS sizes the caret in whole physical pixels, even at 125%.
      return math.max(1, (width * pixelRatio).floor()) / pixelRatio;
    }
    final cursorWidth = caretWidth();
    Widget buildField(
      StrutStyle? inlineStrut,
      bool linkHovered,
      InputDecoration? fieldDecoration,
      EdgeInsets inputPadding,
    ) {
      final hoverEnabled = widget.canHoverFileLink != null;
      final textField = TextField(
        key: const ValueKey<String>('rust-bounded-text-input'),
        cursorColor: colors?.cursor,
        cursorWidth: cursorWidth,
        controller: _controller,
        readOnly: widget.inputWindow.document.readOnly,
        focusNode: _focusNode,
        mouseCursor: linkHovered ? SystemMouseCursors.click : null,
        scrollController: widget.scrollController,
        inputFormatters: widget.inputFormatter == null
            ? null
            : [widget.inputFormatter!],
        autofocus: widget.autofocus,
        contextMenuBuilder:
            widget.contextMenuBuilder ??
            (_, state) => AdaptiveTextSelectionToolbar.editableText(
              editableTextState: state,
            ),
        onTap: widget.onTap,
        keyboardType: TextInputType.multiline,
        maxLines: null,
        expands: true,
        textAlignVertical: TextAlignVertical.top,
        style: editorStyle,
        strutStyle: _controller.hasVisibleFoldedRanges
            ? StrutStyle.disabled
            : inlineStrut,
        decoration: fieldDecoration,
      );
      final input = colors == null
          ? textField
          : ListenableBuilder(
              listenable: _focusNode,
              child: textField,
              builder: (context, child) => TextSelectionTheme(
                data: TextSelectionThemeData(
                  cursorColor: colors.cursor,
                  selectionColor: _focusNode.hasFocus
                      ? colors.selection
                      : colors.inactiveSelection,
                  selectionHandleColor: colors.cursor,
                ),
                child: child!,
              ),
            );
      final field = Listener(
        onPointerDown: hoverEnabled
            ? (event) {
                _clearFileLinkHover();
                _handlePointerDown(event);
              }
            : _handlePointerDown,
        onPointerMove: _handlePointerMove,
        onPointerUp: _handlePointerUp,
        onPointerCancel: _handlePointerCancel,
        child: widget.fitTextViewport
            ? Padding(
                padding: fieldDecoration == null ? inputPadding : EdgeInsets.zero,
                child: widget.showOverviewRuler
                    ? input
                    : ScrollConfiguration(
                        behavior: const _WorkbenchTextScrollBehavior(),
                        child: input,
                      ),
              )
            : input,
      );
      if (!hoverEnabled) return field;
      return MouseRegion(
        onHover: (event) => _onFileLinkHover(event.position),
        onExit: (_) => _exitFileLinkHover(),
        child: field,
      );
    }

    final gutterStyle = textStyle.copyWith(fontSize: 11);
    final normalPadding = (decoration.contentPadding ?? EdgeInsets.zero)
        .resolve(Directionality.of(context));
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final quickDiff = QuickDiffScope.of(context);
    final showGutter = widget.showLineNumbers ||
        foldLayout.foldableByLine.isNotEmpty || quickDiff != null;
    final gutterWidth = widget.showLineNumbers
        ? editorGutterWidth(
            lineCount: _documentLineCount,
            style: gutterStyle,
            textScaler: textScaler,
            textDirection: textDirection,
          ).clamp(widget.minimumGutterWidth, double.infinity).toDouble()
        : showGutter
            ? 18.0
            : 0.0;
    final previewWindow = _symbolPreviewWindow;
    final previewRange = _symbolPreviewRange;
    final currentPreview = previewRange != null &&
        previewRange.documentVersion == widget.inputWindow.version &&
        previewRange.documentVersion == widget.inputWindow.document.version;
    final editor = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final availableInsets = (constraints.maxHeight -
                      RustTextInputField.minimumViewportContentHeight)
                  .clamp(0.0, normalPadding.vertical)
                  .toDouble();
              final basePadding = widget.fitTextViewport &&
                      availableInsets < normalPadding.vertical
                  ? normalPadding.copyWith(
                      top: normalPadding.top *
                          availableInsets / normalPadding.vertical,
                      bottom: normalPadding.bottom *
                          availableInsets / normalPadding.vertical,
                    )
                  : normalPadding;
              // InputDecorator gives its child loose vertical constraints.
              // Apply the same padding outside the field so the workbench
              // scroll position measures the viewport, not the text height.
              final needsBareInput = widget.fitTextViewport &&
                  (!widget.showOverviewRuler ||
                      constraints.maxHeight <
                          RustTextInputField.minimumViewportContentHeight);
              final editorWidth = (constraints.maxWidth - gutterWidth)
                  .clamp(1.0, double.infinity)
                  .toDouble();
              return ValueListenableBuilder<TextEditingValue>(
                valueListenable: _controller,
                builder: (context, editingValue, _) {
                  _layoutInlayHints(
                    editingValue,
                    textScaler,
                    editorWidth,
                    textStyle.fontSize ?? 14,
                  );
                  final lensRows = _codeLensLines(editingValue, foldLayout);
                  final textSize = textStyle.fontSize ?? 14;
                  final lensFontSize = widget.codeLensFontSize ?? textSize * 0.9;
                  final lensHeight = (textScaler.scale(lensFontSize) *
                          math.max(1.3, textStyle.height ?? 1.3))
                      .ceilToDouble();
                  final leadingLens = lensRows.containsKey(_firstLineNumber);
                  final padding = leadingLens
                      ? basePadding.copyWith(top: basePadding.top + lensHeight)
                      : basePadding;
                  final fieldDecoration = needsBareInput ? null : decoration.copyWith(contentPadding: padding);
                  final contentWidth = widget.wordWrap
                      ? editorWidth
                      : editorUnwrappedTextWidth(
                          text: editingValue.text,
                          // Inlays (including CSS swatches) affect line width.
                          // The gap already spans the viewport. Measuring it
                          // here would grow that viewport on every frame.
                          textSpan: _controller.inlayGlyphs.isEmpty
                              ? null
                              : _controller.buildTextSpan(
                                  context: context,
                                  style: textStyle,
                                  withComposing: true,
                                  includeInlineGap: false,
                                ),
                          style: textStyle,
                          textScaler: textScaler,
                          textDirection: textDirection,
                          padding: padding,
                        ).clamp(editorWidth, double.infinity).toDouble();
                  final fontSize = textStyle.fontSize ?? 14;
                  if (widget.scrollController case EditorScrollController scroll) {
                    final window = widget.inputWindow;
                    // A partial input window uses its actual range for edge
                    // navigation and absolute caret hit testing, even at EOF.
                    scroll.endScroll = widget.scrollBeyondLastLine &&
                            window.startUtf16 == 0 &&
                            window.endUtf16 == window.totalUtf16Length
                        ? (
                            lineHeight: textScaler.scale(fontSize) * (textStyle.height ?? 1),
                            lines: math.max(1, _documentLineCount - _firstLineNumber -
                                foldLayout.hiddenLineIndices.length),
                          )
                        : null;
                  }
                  final gap = _inlineGapLayout(
                    editingValue,
                    folds: foldLayout,
                    width: (contentWidth - padding.horizontal)
                        .clamp(1.0, double.infinity)
                        .toDouble(),
                    viewportHeight: constraints.maxHeight,
                    scale: textScaler.scale(fontSize) / fontSize,
                    textStyle: textStyle,
                    textScaler: textScaler,
                    textDirection: textDirection,
                  );
                  if (_controller.inlineGap?.layout != gap) {
                    _controller.inlineGap = gap == null
                        ? null
                        : (
                            layout: gap,
                            span: _inlineGapSpan(gap),
                            tabLetterSpacing: gap.tabStyle == null
                                ? null
                                : _inlineTabLetterSpacing(
                                    gap.tabStyle!,
                                    gap.scale,
                                  ),
                          );
                    _inlineOverlayRect = null;
                    _scheduleCaretOverlayAnchorReveal();
                    _scheduleCaretOverlayUpdate();
                  }
                  final terminalHeight = gap == null &&
                          _hasTerminalInlineAnchor(editingValue, foldLayout)
                      ? _inlineOverlayHeight(
                          constraints.maxHeight,
                          textStyle,
                          textScaler.scale(fontSize) / fontSize,
                        )
                      : null;
                  final terminalLayout = terminalHeight == null
                      ? null
                      : (
                          height: terminalHeight,
                          beforeFinalBreak: editingValue.text.endsWith('\n') &&
                              widget.caretOverlayAnchorUtf16! <
                                  widget.inputWindow.endUtf16,
                          width: contentWidth,
                        );
                  if (_terminalOverlayLayout != terminalLayout) {
                    _terminalOverlayLayout = terminalLayout;
                    _terminalOverlayRevealRequested = terminalLayout != null;
                    _inlineOverlayRect = null;
                    _scheduleCaretOverlayAnchorReveal();
                    _scheduleCaretOverlayUpdate();
                  }
                  final lensBreaks = <int, ({int end, InlineSpan span})>{};
                  if (lensRows.isNotEmpty) {
                    final style = _measureInlineSeparatorStyle(
                        textStyle, textScaler, textDirection, lensHeight);
                    lensRows.removeWhere((_, line) {
                      if (line.startUtf16 == 0) return false;
                      final end = line.startUtf16;
                      final start = end >= 2 && editingValue.text.codeUnitAt(end - 2) == 13
                          ? end - 2
                          : end - 1;
                      if (gap != null && gap.spanOffset < end && gap.lineBreak + 1 >= start) {
                        return true;
                      }
                      final text = editingValue.text;
                      // A styled newline only contributes descent on an empty
                      // row. After text the engine ignores its height. Reuse
                      // the inline overlay's full-width LF placeholder there.
                      // Leave the CR intact so every UTF-16 position survives.
                      if (start > 0 && text.codeUnitAt(start - 1) != 10 &&
                          text.codeUnitAt(end - 1) == 10) {
                        lensBreaks[end - 1] = (
                          end: end,
                          span: _EditorInlineGapSpan(
                            size: Size(
                              math.max(1, contentWidth - padding.horizontal),
                              lensHeight,
                            ),
                            scale: textScaler.scale(fontSize) / fontSize,
                          ),
                        );
                      } else {
                        if (style == null) return true;
                        lensBreaks[start] = (
                          end: end,
                          span: TextSpan(text: text.substring(start, end), style: style),
                        );
                      }
                      return false;
                    });
                  }
                  _controller.codeLensBreaks = lensBreaks;
                  if (lensRows.isEmpty) _codeLenses?.setViewport(const {});
                  final inlineStrut = gap == null && lensBreaks.isEmpty ||
                          _controller.hasVisibleFoldedRanges
                      ? null
                      : StrutStyle.fromTextStyle(
                          textStyle,
                          forceStrutHeight: false,
                        );
                  // EditableText forces the base strut unless an inline
                  // overlay or folded view supplies its own line metrics.
                  final gutterStrut = _controller.hasVisibleFoldedRanges
                      ? StrutStyle.disabled
                      : inlineStrut ??
                          StrutStyle.fromTextStyle(
                            textStyle,
                            forceStrutHeight: true,
                          );
                  final editorTextSpan = _controller.buildTextSpan(
                    context: context,
                    style: textStyle,
                    withComposing: true,
                  );
                  final window = widget.inputWindow;
                  final hover = _hoveredFileLink;
                  final linkHovered =
                      hover != null &&
                      hover.version == window.version &&
                      hover.version == window.document.version &&
                      !window.hasComposition;
                  final rangeDecorations = !linkHovered
                      ? widget.rangeDecorations
                      : [
                          ...widget.rangeDecorations,
                          EditorRangeDecoration(
                            documentVersion: hover.version,
                            startUtf16: hover.startUtf16,
                            endUtf16: hover.endUtf16,
                            underlineColor: theme.colorScheme.primary,
                          ),
                        ];
                  final replacement = _replacementPreview;
                  final lineEnds = currentPreview || gap != null || replacement != null
                      ? null
                      : EditorLineEndScope.of(context, window)?.layout(
                          value: editingValue,
                          additional: widget.additionalSelections,
                          firstLine: _firstLineNumber,
                          hidden: foldLayout.hiddenLineIndices,
                          span: editorTextSpan,
                          width: contentWidth,
                          padding: padding,
                          style: textStyle,
                          direction: textDirection,
                          scaler: textScaler,
                          strut: inlineStrut,
                          scroll: widget.scrollController,
                        );
                  final terminalGapHeight = terminalLayout?.beforeFinalBreak == true
                      ? _inlineOverlayRect?.height ?? 0.0
                      : 0.0;
                  final currentLine = switch (widget.currentLineStyle) {
                    final style? when !currentPreview => EditorCurrentLine(
                        style: style,
                        focused: _focusNode.hasFocus,
                        selection: editingValue.selection,
                        additional: widget.additionalSelections,
                        wordWrap: widget.wordWrap,
                        terminalGapHeight: terminalGapHeight,
                      ),
                    _ => null,
                  };
                  // A composite decoration belongs to both layers. A link
                  // underline alone must never enter the line background.
                  final backgrounds = rangeDecorations
                      .where((item) => item.backgroundColor != null)
                      .toList(growable: false);
                  final editorContent = Stack(
                    fit: StackFit.expand,
                    children: [
                      if (currentPreview && previewWindow == null)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: EditorRangeDecorationPainter(
                                text: editingValue.text,
                                textSpan: editorTextSpan,
                                strutStyle: inlineStrut,
                                windowVersion: widget.inputWindow.version,
                                windowStartUtf16: widget.inputWindow.startUtf16,
                                decorations: [previewRange],
                                style: textStyle,
                                textDirection: textDirection,
                                textScaler: textScaler,
                                padding: padding,
                                scrollController: widget.scrollController,
                                paintBackgrounds: true,
                                fillBackgroundLines: true,
                              ),
                            ),
                          ),
                        ),
                      if (currentLine?.hasContent == true || backgrounds.isNotEmpty)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: EditorRangeDecorationPainter(
                                text: editingValue.text,
                                textSpan: editorTextSpan,
                                strutStyle: inlineStrut,
                                windowVersion: widget.inputWindow.version,
                                windowStartUtf16: widget.inputWindow.startUtf16,
                                decorations: backgrounds,
                                currentLine: currentLine,
                                style: textStyle,
                                textDirection: textDirection,
                                textScaler: textScaler,
                                padding: padding,
                                scrollController: widget.scrollController,
                                paintBackgrounds: true,
                              ),
                            ),
                          ),
                        ),
                      Semantics(
                        // Background and selection layers can change together.
                        // Preserve EditableText and its active IME connection.
                        key: const ValueKey('editor-text-layer'),
                        label: widget.semanticsLabel,
                        value: editingValue.text,
                        textField: true,
                        child: buildField(
                          inlineStrut,
                          linkHovered,
                          fieldDecoration,
                          padding,
                        ),
                      ),
                      if (widget.showIndentGuides ||
                          widget.whitespaceMode != EditorWhitespaceMode.none)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: EditorTextDecorationPainter(
                                text: editingValue.text,
                                textSpan: editorTextSpan,
                                strutStyle: inlineStrut,
                                style: textStyle,
                                textDirection: textDirection,
                                textScaler: textScaler,
                                padding: padding,
                                scrollController: widget.scrollController,
                                showIndentGuides: widget.showIndentGuides,
                                tabSize: widget.tabSize,
                                whitespaceMode: widget.whitespaceMode,
                                guideColor: colors?.indentGuide ?? const Color(0x557A8290),
                                whitespaceColor: colors?.whitespace ?? const Color(0xFF727983),
                                hiddenLineIndices: foldLayout.hiddenLineIndices,
                              ),
                            ),
                          ),
                        ),
                      if (lineEnds != null) Positioned.fill(child: lineEnds),
                      if (widget.additionalSelections.isNotEmpty)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _AdditionalSelectionsPainter(
                                text: editingValue.text,
                                textSpan: editorTextSpan,
                                strutStyle: inlineStrut,
                                selections: widget.additionalSelections,
                                style: textStyle,
                                textDirection: textDirection,
                                textScaler: textScaler,
                                padding: padding,
                                scrollController: widget.scrollController,
                                caretColor:
                                    colors?.secondaryCursor ?? theme.colorScheme.primary,
                                selectionColor:
                                    colors?.selection ?? const Color(0x665B9BD5),
                              ),
                            ),
                          ),
                        ),
                      if (rangeDecorations.any(
                        (decoration) =>
                            decoration.borderColor != null ||
                            decoration.underlineColor != null ||
                            decoration.afterText != null,
                      ))
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: EditorRangeDecorationPainter(
                                text: editingValue.text,
                                textSpan: editorTextSpan,
                                strutStyle: inlineStrut,
                                windowVersion: widget.inputWindow.version,
                                windowStartUtf16: widget.inputWindow.startUtf16,
                                decorations: rangeDecorations,
                                style: textStyle,
                                textDirection: textDirection,
                                textScaler: textScaler,
                                padding: padding,
                                scrollController: widget.scrollController,
                                paintBackgrounds: false,
                              ),
                            ),
                          ),
                        ),
                      if (replacement != null &&
                          replacement.version == window.version &&
                          replacement.start == window.startUtf16 &&
                          replacement.source == editingValue.text)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ColoredBox(
                              color: theme.colorScheme.surface,
                              child: ClipRect(
                                child: Stack(children: [
                                  Positioned(
                                    top: padding.top -
                                        editorScrollOffset(widget.scrollController),
                                    left: padding.left,
                                    right: padding.right,
                                    child: Text(
                                      replacement.text,
                                      key: const ValueKey('emmet-wrap-preview'),
                                      style: textStyle,
                                      softWrap: widget.wordWrap,
                                      strutStyle: gutterStrut,
                                    ),
                                  ),
                                ]),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                  final editorViewport = widget.wordWrap
                      ? editorContent
                      : SingleChildScrollView(
                          key: _horizontalViewportKey,
                          controller: _horizontalScrollController,
                          primary: false,
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: math.max(contentWidth, lineEnds?.requiredWidth ?? 0.0),
                            child: editorContent,
                          ),
                        );
                  final dragDropViewport = EditorNativeTextDragDrop(
                    enabled: (widget.onTextDragDrop != null ||
                            widget.onExternalTextDrop != null) &&
                        !kIsWeb &&
                        (defaultTargetPlatform == TargetPlatform.linux ||
                            defaultTargetPlatform == TargetPlatform.windows ||
                            defaultTargetPlatform == TargetPlatform.macOS),
                    payloadAt: _editorTextDragPayloadAt,
                    buildDropRequest: _buildEditorTextDropRequest,
                    onDrop: (request) => widget.onTextDragDrop?.call(request),
                    onDragCompleted: (payload, operation) =>
                        widget.onTextDragCompleted?.call(payload, operation),
                    editorExternalTextDropTargetAt:
                        widget.onExternalTextDrop == null
                            ? null
                            : _buildExternalTextDropTarget,
                    onExternalTextDrop: (request) =>
                        widget.onExternalTextDrop?.call(request),
                    acceptExternalFiles: widget.acceptExternalFileDrop,
                    child: editorViewport,
                  );
                  Widget buildGutterContents() {
                    final controls = _foldControlTargets(
                      layout: foldLayout,
                      textSpan: editorTextSpan,
                      strutStyle: gutterStrut,
                      textDirection: textDirection,
                      textScaler: textScaler,
                      padding: padding,
                      textWidth: contentWidth,
                      viewportHeight: constraints.maxHeight,
                    );
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        CustomPaint(
                          painter: EditorGutterPainter(
                            quickDiff: quickDiff?.style.hover == true && !_quickDiffHovered
                                ? null : quickDiff,
                            text: editingValue.text,
                            textSpan: editorTextSpan,
                            strutStyle: gutterStrut,
                            firstLineNumber: _firstLineNumber,
                            style: textStyle,
                            textDirection: textDirection,
                            textScaler: textScaler,
                            padding: padding,
                            textWidth: contentWidth,
                            scrollController: widget.scrollController,
                            backgroundColor: colors?.gutter ?? const Color(0xFF191B20),
                            foregroundColor: colors?.lineNumber ?? const Color(0xFF858585),
                            dividerColor: colors == null ? const Color(0xFF2A2D33) : Colors.transparent,
                            hiddenLineIndices: foldLayout.hiddenLineIndices,
                            foldableLineIndices: foldLayout.foldableLineIndices,
                            collapsedLineIndices:
                                foldLayout.collapsedLineIndices,
                            showLineNumbers: widget.showLineNumbers,
                            currentLine: currentLine,
                            terminalGapHeight: terminalGapHeight,
                          ),
                        ),
                        for (final control in controls)
                          Positioned(
                            left: 0,
                            top: control.top,
                            width: 14,
                            height: control.height,
                            child: Semantics(
                              key: ValueKey(
                                'editor-fold-${control.symbol.key}',
                              ),
                              button: true,
                              label: control.collapsed
                                  ? '展开 ${control.symbol.name} 区域'
                                  : '折叠 ${control.symbol.name} 区域',
                              value: control.collapsed ? '已折叠' : '已展开',
                              hint: '第 ${control.symbol.line} 行',
                              onTap: () => _toggleFold(
                                foldLayout,
                                control.symbol,
                              ),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                excludeFromSemantics: true,
                                onTap: () => _toggleFold(
                                  foldLayout,
                                  control.symbol,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                      ],
                    );
                  }

                  final scrollController = widget.scrollController;
                  final gutterContents = scrollController == null
                      ? buildGutterContents()
                      : AnimatedBuilder(
                          animation: scrollController,
                          builder: (context, _) => buildGutterContents(),
                        );
                  return Stack(
                    key: _editorOverlayStackKey,
                    fit: StackFit.expand,
                    clipBehavior: Clip.hardEdge,
                    children: [
                      Positioned.fill(
                        child: Row(
                          textDirection: TextDirection.ltr,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (showGutter)
                              GestureDetector(
                                key: const ValueKey<String>(
                                    'rust-editor-gutter'),
                                behavior: HitTestBehavior.opaque,
                                onSecondaryTapUp: !widget.showLineNumbers || widget.onLineContext == null
                                    ? null
                                    : (details) => _handleFoldGutterTap(
                                          secondary: true,
                                          gutterWidth: gutterWidth,
                                          details: details,
                                          layout: foldLayout,
                                          textSpan: editorTextSpan,
                                          strutStyle: gutterStrut,
                                          textDirection: textDirection,
                                          textScaler: textScaler,
                                          padding: padding,
                                          textWidth: contentWidth,
                                        ),
                                onTapUp: foldLayout.foldableByLine.isEmpty && quickDiff?.onTap == null
                                    ? null
                                    : (details) => _handleFoldGutterTap(
                                          gutterWidth: gutterWidth,
                                          details: details,
                                          layout: foldLayout,
                                          textSpan: editorTextSpan,
                                          strutStyle: gutterStrut,
                                          textDirection: textDirection,
                                          textScaler: textScaler,
                                          padding: padding,
                                          textWidth: contentWidth,
                                        ),
                                child: SizedBox(
                                  width: gutterWidth,
                                  child: quickDiff?.style.hover == true
                                      ? MouseRegion(
                                          onEnter: (_) => setState(() => _quickDiffHovered = true),
                                          onExit: (_) => setState(() => _quickDiffHovered = false),
                                          child: gutterContents,
                                        )
                                      : gutterContents,
                                ),
                              ),
                            Expanded(child: dragDropViewport),
                          ],
                        ),
                      ),
                      if (widget.showOverviewRuler && rangeDecorations.any(
                          (decoration) => decoration.overviewRulerColor != null))
                        Positioned(
                          right: 0,
                          top: 0,
                          bottom: 0,
                          width: 6,
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: EditorOverviewRulerPainter(
                                decorations: rangeDecorations,
                                documentVersion: window.version,
                                totalUtf16Length: window.totalUtf16Length,
                              ),
                            ),
                          ),
                        ),
                      if (lensRows.isNotEmpty)
                        Positioned.fill(
                          child: AnimatedBuilder(
                            animation: Listenable.merge([
                              widget.scrollController,
                              _horizontalScrollController,
                            ]),
                            builder: (context, _) => _buildCodeLensRows(
                              rows: lensRows,
                              text: editorTextSpan,
                              strut: gutterStrut,
                              direction: textDirection,
                              scaler: textScaler,
                              padding: padding,
                              textWidth: contentWidth,
                              viewportHeight: constraints.maxHeight,
                              viewportWidth: constraints.maxWidth,
                              gutterWidth: gutterWidth,
                              laneHeight: lensHeight,
                              commandStyle: TextStyle(
                                fontSize: lensFontSize,
                                fontFamily: widget.codeLensFontFamily ?? textStyle.fontFamily,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      if (widget.caretOverlay case final InlineGhostText ghost) ...[
                        if (_caretRectInOverlay case final caret?)
                          ...ghost.layout(
                            caret: caret,
                            gap: _inlineOverlayRect,
                            gutter: gutterWidth,
                            origin: padding.left - editorScrollOffset(_horizontalScrollController),
                            sourceStyle: textStyle,
                            background: theme.colorScheme.surface,
                            style: textStyle.copyWith(
                              color: (textStyle.color ?? theme.colorScheme.onSurface)
                                  .withValues(alpha: 0.53),
                            ),
                          ),
                        if (ghost.toolbar case final toolbar?)
                          if (_caretRectInOverlay case final anchor?)
                            CustomSingleChildLayout(
                              delegate: _CaretOverlayPositionDelegate(anchor),
                              child: toolbar,
                            ),
                      ] else if (widget.caretOverlay case final overlay?)
                        if (_inlineOverlayRect case final rect?)
                          Positioned(
                            key: const ValueKey('rust-editor-inline-overlay'),
                            left: gutterWidth + 8,
                            right: 8,
                            top: rect.top + 4,
                            height: rect.height - 8,
                            child: overlay,
                          )
                        else if (_caretRectInOverlay case final caretRect? when gap == null)
                          CustomSingleChildLayout(
                            delegate: _CaretOverlayPositionDelegate(caretRect),
                            child: overlay,
                          ),
                    ],
                  );
                },
              );
            },
          ),
        ),
        if (_errorMessage case final message?)
          Material(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        message,
                        key: const ValueKey<String>(
                            'rust-bounded-text-input-error'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: recoverPending,
                    child: const Text('重试同步'),
                  ),
                  TextButton(
                    onPressed: widget.inputWindow.pendingText == null
                        ? null
                        : copyPendingDraft,
                    child: const Text('复制草稿'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    if (previewWindow == null ||
        !currentPreview ||
        !identical(previewWindow.document, widget.inputWindow.document)) {
      return editor;
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        editor,
        Positioned.fill(
          child: ExcludeSemantics(
            child: ExcludeFocus(
              child: IgnorePointer(
                child: ColoredBox(
                  color: theme.colorScheme.surface,
                  child: RustTextInputField(
                    key: _symbolPreviewKey,
                    inputWindow: previewWindow,
                    scrollController: _symbolPreviewScroll,
                    style: widget.style,
                    fontFamilyFallback: widget.fontFamilyFallback,
                    decoration: widget.decoration,
                    showLineNumbers: widget.showLineNumbers,
                    showIndentGuides: widget.showIndentGuides,
                    wordWrap: widget.wordWrap,
                    syntaxTokens: widget.syntaxTokens,
                    syntaxVersion: widget.syntaxVersion,
                    syntaxTokenColor: widget.syntaxTokenColor,
                    syntaxTokenStyle: widget.syntaxTokenStyle,
                    whitespaceMode: widget.whitespaceMode,
                    tabSize: widget.tabSize,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _detachFileLinkHover(widget.scrollController);
    _codeLenses?.dispose();
    _disposeInlayHints();
    _documentColors.dispose();
    _stopMouseDrag();
    _stopColumnDrag();
    _listenedCaretVerticalScrollController
        ?.removeListener(_scheduleCaretOverlayUpdate);
    _listenedCaretHorizontalScrollController
        ?.removeListener(_scheduleCaretOverlayUpdate);
    assert(
      widget.inputWindow.pendingCount == 0,
      'Flush the bounded input window before removing this widget.',
    );
    _controller
      ..removeListener(_handleEditingValueChanged)
      ..removeListener(_handleFoldSelectionChanged)
      ..dispose();
    _foldSymbolsTimer?.cancel();
    _symbolPreviewScroll?.dispose();
    _disposeOwnedFocusNode();
    _disposeOwnedHorizontalScrollController();
    super.dispose();
  }
}

class _FileLinkHintPosition extends SingleChildLayoutDelegate {
  const _FileLinkHintPosition(this.target);

  final Offset target;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) => positionDependentBox(
    size: size,
    childSize: childSize,
    target: target,
    preferBelow: false,
    verticalOffset: 10,
  );

  @override
  bool shouldRelayout(covariant _FileLinkHintPosition oldDelegate) =>
      oldDelegate.target != target;
}

class _CaretOverlayPositionDelegate extends SingleChildLayoutDelegate {
  const _CaretOverlayPositionDelegate(this.caretRect);

  final Rect caretRect;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      maxWidth: (constraints.maxWidth - 16).clamp(0.0, double.infinity),
      maxHeight: (constraints.maxHeight - 16).clamp(0.0, double.infinity),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final maxLeft =
        (size.width - childSize.width - 8).clamp(0.0, double.infinity);
    final left = caretRect.left.clamp(8.0, maxLeft).toDouble();
    final below = caretRect.bottom + 4;
    final preferredTop = below + childSize.height <= size.height
        ? below
        : caretRect.top - childSize.height - 4;
    final maxTop =
        (size.height - childSize.height - 8).clamp(0.0, double.infinity);
    final top = preferredTop.clamp(8.0, maxTop).toDouble();
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(covariant _CaretOverlayPositionDelegate oldDelegate) =>
      oldDelegate.caretRect != caretRect;
}

class _AdditionalSelectionsPainter extends CustomPainter {
  _AdditionalSelectionsPainter({
    required this.text,
    required this.textSpan,
    this.strutStyle,
    required this.selections,
    required this.style,
    required this.textDirection,
    required this.textScaler,
    required this.padding,
    required this.scrollController,
    required this.caretColor,
    required this.selectionColor,
  }) : super(repaint: scrollController);

  final String text;
  final TextSpan textSpan;
  final StrutStyle? strutStyle;
  final List<TextSelection> selections;
  final TextStyle style;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final EdgeInsets padding;
  final ScrollController? scrollController;
  final Color caretColor;
  final Color selectionColor;

  @override
  void paint(Canvas canvas, Size size) {
    final painter = TextPainter(
      text: textSpan,
      textDirection: textDirection,
      textScaler: textScaler,
      textWidthBasis: TextWidthBasis.parent,
      strutStyle: strutStyle,
    )..layout(
        maxWidth: (size.width - padding.horizontal)
            .clamp(1, double.infinity)
            .toDouble(),
      );
    final scrollY = editorScrollOffset(scrollController);
    final origin = Offset(padding.left, padding.top - scrollY);
    final selectionPaint = Paint()..color = selectionColor;
    final caretPaint = Paint()
      ..color = caretColor
      ..strokeWidth = 1.5;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final selection in selections) {
      final base = selection.baseOffset.clamp(0, text.length).toInt();
      final extent = selection.extentOffset.clamp(0, text.length).toInt();
      final start = base < extent ? base : extent;
      final end = base < extent ? extent : base;
      if (start != end) {
        for (final box in painter.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: end),
        )) {
          canvas.drawRect(box.toRect().shift(origin), selectionPaint);
        }
      } else {
        final caret = painter.getOffsetForCaret(
          TextPosition(offset: extent),
          Rect.fromLTWH(0, 0, 2, painter.preferredLineHeight),
        );
        canvas.drawLine(
          origin + caret,
          origin + caret + Offset(0, painter.preferredLineHeight),
          caretPaint,
        );
      }
    }
    canvas.restore();
    painter.dispose();
  }

  @override
  bool shouldRepaint(covariant _AdditionalSelectionsPainter oldDelegate) =>
      oldDelegate.text != text ||
      oldDelegate.textSpan != textSpan ||
      oldDelegate.strutStyle != strutStyle ||
      !listEquals(oldDelegate.selections, selections) ||
      oldDelegate.style != style ||
      oldDelegate.textDirection != textDirection ||
      oldDelegate.textScaler != textScaler ||
      oldDelegate.padding != padding ||
      oldDelegate.scrollController != scrollController ||
      oldDelegate.caretColor != caretColor ||
      oldDelegate.selectionColor != selectionColor;
}
