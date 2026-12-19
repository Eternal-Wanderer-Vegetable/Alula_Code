import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';

typedef EditorInlaySource = ({int version, int generation, int revision});
typedef EditorInlayRange = (int, int);

enum EditorInlayMode { on, off, onUnlessPressed, offUnlessPressed }

final class EditorInlayHint {
  EditorInlayHint(this.json, {this.targetVersions});

  final Map<String, Object?> json;
  final Object? targetVersions;
  int get offset => json['offsetUtf16'] as int;
  int? get kind => json['kind'] is int ? json['kind'] as int : null;
  String? get token => json['resolveToken'] as String?;
  bool get paddingLeft => json['paddingLeft'] == true;
  bool get paddingRight => json['paddingRight'] == true;
  String? get tooltip => _tooltip(json['tooltip']);
  List<Object?> get edits => (json['textEdits'] as List<Object?>?) ?? const [];

  List<EditorInlayPart> get parts {
    final label = json['label'];
    if (label is String) {
      return [
        EditorInlayPart({'value': label})
      ];
    }
    return [
      for (final part in label as List<Object?>)
        EditorInlayPart(part as Map<String, Object?>),
    ];
  }
}

final class EditorInlayPart {
  EditorInlayPart(this.json);

  final Map<String, Object?> json;
  String get value => json['value'] as String;
  String? get tooltip => _tooltip(json['tooltip']);
  Map<String, Object?>? get target => json['target'] is Map<String, Object?>
      ? json['target'] as Map<String, Object?>
      : null;
  Map<String, Object?>? get command => json['command'] is Map<String, Object?>
      ? json['command'] as Map<String, Object?>
      : null;
}

String? _tooltip(Object? value) {
  final raw = value is Map<String, Object?> ? value['value'] : value;
  if (raw is! String || raw.trim().isEmpty) return null;
  return raw.characters.take(2048).join();
}

final class EditorInlayProvider {
  const EditorInlayProvider({
    required this.source,
    required this.mode,
    required this.maximumLength,
    required this.fontSize,
    required this.fontFamily,
    required this.navigationWithAlt,
    required this.read,
    required this.resolve,
    required this.navigate,
    required this.accept,
    required this.isCurrent,
  });

  final EditorInlaySource source;
  final EditorInlayMode mode;
  final int maximumLength;
  final double? fontSize;
  final String? fontFamily;
  final bool navigationWithAlt;
  final Future<List<EditorInlayHint>?> Function(EditorInlayRange, Future<void>)
      read;
  final Future<EditorInlayHint?> Function(EditorInlayHint, Future<void>)
      resolve;
  final Future<void> Function(EditorInlayHint, EditorInlayPart, Future<void>)
      navigate;
  final void Function(EditorInlayHint) accept;
  final bool Function() isCurrent;
}

/// Maintains one viewport request and one lazy interaction per mounted view.
final class EditorInlayController {
  EditorInlayController({required this.onChanged});

  final VoidCallback onChanged;
  EditorInlayProvider? _provider;
  EditorInlayRange? _range;
  Timer? _debounce;
  Completer<void>? _reading;
  Completer<void>? _resolving;
  EditorInlayHint? _resolvingHint;
  Future<EditorInlayHint?>? _resolveResult;
  Completer<void>? _executing;
  List<EditorInlayHint> _items = const [];
  final _resolved = <EditorInlayHint, EditorInlayHint>{};
  final _hitRegions = <(EditorInlayHint, int), GlobalKey>{};

  GlobalKey hitRegion(EditorInlayHint item, int index) =>
      _hitRegions.putIfAbsent((item, index), GlobalKey.new);

  ({(EditorInlayHint, int) hit, PointerDownEvent event, bool navigate})? _press;
  ({(EditorInlayHint, int) hit, PointerUpEvent event})? _lastTap;

  bool containsPoint(Offset globalPosition) => _hitAt(globalPosition) != null;

  (EditorInlayHint, int)? _hitAt(Offset globalPosition) {
    for (final entry in _hitRegions.entries) {
      final box = entry.value.currentContext?.findRenderObject();
      if (box is RenderBox &&
          box.attached &&
          box.hasSize &&
          box.size.contains(box.globalToLocal(globalPosition))) {
        return entry.key;
      }
    }
    return null;
  }

  bool pointerDown(PointerDownEvent event, {required bool navigate}) {
    if (event.buttons != kPrimaryButton) return false;
    final hit = _hitAt(event.position);
    if (hit == null) {
      _lastTap = null;
      return false;
    }
    _press = (hit: hit, event: event, navigate: navigate);
    return true;
  }

  bool pointerUp(PointerUpEvent event) {
    final press = _press;
    if (press == null || press.event.pointer != event.pointer) return false;
    _press = null;
    if ((event.position - press.event.position).distance > kTouchSlop ||
        _hitAt(event.position) != press.hit) {
      _lastTap = null;
      return true;
    }
    if (press.navigate) {
      _lastTap = null;
      _activateAfterSelection(press.hit.$1, partIndex: press.hit.$2);
      return true;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed) {
      _lastTap = null;
      return true;
    }
    final last = _lastTap;
    if (last != null &&
        press.hit == last.hit &&
        event.timeStamp - last.event.timeStamp <= kDoubleTapTimeout &&
        (event.position - last.event.position).distance <= kDoubleTapSlop) {
      _lastTap = null;
      _activateAfterSelection(press.hit.$1);
    } else {
      _lastTap = (hit: press.hit, event: event);
    }
    return true;
  }

  void _activateAfterSelection(EditorInlayHint item, {int? partIndex}) {
    // EditableText may publish a selection delta for the same pointer event.
    // Let the editor flush that delta before checking the action's source.
    final scheduler = SchedulerBinding.instance;
    scheduler.addPostFrameCallback((_) {
      unawaited(activate(item, partIndex: partIndex));
    });
    scheduler.ensureVisualUpdate();
  }

  void cancelPointer(int pointer) {
    if (_press?.event.pointer == pointer) {
      _press = null;
      _lastTap = null;
    }
  }

  List<EditorInlayHint> get items => _items;

  void configure(EditorInlayProvider provider) {
    if (provider.source != _provider?.source ||
        provider.mode != _provider?.mode) {
      _dropViewport();
      _range = null;
    }
    _provider = provider;
  }

  void setViewport(EditorInlayRange range) {
    if (range == _range || _provider == null) return;
    _range = range;
    _debounce?.cancel();
    _cancelRead();
    _cancelResolve();
    final remaining = _items
        .where((item) => item.offset >= range.$1 && item.offset <= range.$2)
        .toList(growable: false);
    if (remaining.length != _items.length) {
      _items = remaining;
      _resolved.removeWhere((key, _) => !remaining.contains(key));
      _hitRegions.removeWhere((key, _) => !remaining.contains(key.$1));
      onChanged();
    }
    _debounce = Timer(const Duration(milliseconds: 100), () {
      final provider = _provider;
      if (provider != null && provider.isCurrent()) {
        unawaited(_read(provider, range));
      }
    });
  }

  Future<void> _read(
      EditorInlayProvider provider, EditorInlayRange range) async {
    final cancel = Completer<void>();
    _reading = cancel;
    try {
      final hints = await provider.read(range, cancel.future);
      if (!cancel.isCompleted && provider.isCurrent() && hints != null) {
        _cancelResolve();
        _resolved.clear();
        _hitRegions.clear();
        _items = hints
            .where((hint) => hint.offset >= range.$1 && hint.offset <= range.$2)
            .toList(growable: false);
        onChanged();
      }
    } on Exception {
      // Existing hints in the intersection remain valid for the same source.
    } finally {
      if (identical(_reading, cancel)) _reading = null;
      if (!cancel.isCompleted) cancel.complete();
    }
  }

  EditorInlayHint display(EditorInlayHint item) => _resolved[item] ?? item;

  void hover(EditorInlayHint item) {
    unawaited(_ensureResolved(item));
  }

  void exit(EditorInlayHint item) {
    if (identical(_resolvingHint, item) && _executing == null) _cancelResolve();
  }

  Future<EditorInlayHint?> _ensureResolved(EditorInlayHint item) async {
    final provider = _provider;
    if (provider == null || !provider.isCurrent() || !_items.contains(item)) {
      return null;
    }
    if (item.token == null || _resolved.containsKey(item)) return display(item);
    if (identical(_resolvingHint, item)) return _resolveResult;
    _cancelResolve();
    final cancel = Completer<void>();
    _resolving = cancel;
    _resolvingHint = item;
    final task = _resolve(provider, item, cancel);
    _resolveResult = task;
    return task;
  }

  Future<EditorInlayHint?> _resolve(EditorInlayProvider provider,
      EditorInlayHint item, Completer<void> cancel) async {
    EditorInlayHint? result;
    try {
      result = await provider.resolve(item, cancel.future);
    } on Exception {
      // A failed resolution cannot add an action to a hint.
    }
    try {
      if (cancel.isCompleted ||
          !provider.isCurrent() ||
          !_items.contains(item)) {
        return null;
      }
      if (result != null && result.offset == item.offset) {
        _resolved[item] = result;
        onChanged();
      } else {
        _resolved[item] = item;
      }
      return display(item);
    } finally {
      if (identical(_resolving, cancel)) _cancelResolve();
    }
  }

  Future<void> activate(EditorInlayHint item, {int? partIndex}) async {
    final provider = _provider;
    if (_executing != null || provider == null || !provider.isCurrent()) return;
    final action = Completer<void>();
    _executing = action;
    try {
      final resolved = await _ensureResolved(item);
      if (resolved == null ||
          action.isCompleted ||
          !provider.isCurrent() ||
          !_items.contains(item)) {
        return;
      }
      if (partIndex == null) {
        if (resolved.edits.isNotEmpty) provider.accept(resolved);
      } else {
        final parts = resolved.parts;
        if (partIndex < parts.length) {
          await provider.navigate(resolved, parts[partIndex], action.future);
        }
      }
    } finally {
      if (identical(_executing, action)) _executing = null;
      if (!action.isCompleted) action.complete();
    }
  }

  void _cancelRead() {
    final read = _reading;
    if (read != null && !read.isCompleted) read.complete();
    _reading = null;
  }

  void _cancelResolve() {
    final resolve = _resolving;
    if (resolve != null && !resolve.isCompleted) resolve.complete();
    _resolving = null;
    _resolveResult = null;
    _resolvingHint = null;
  }

  void _dropViewport() {
    _debounce?.cancel();
    _cancelRead();
    _cancelResolve();
    final action = _executing;
    if (action != null && !action.isCompleted) action.complete();
    _executing = null;
    _items = const [];
    _resolved.clear();
    _hitRegions.clear();
    _press = null;
    _lastTap = null;
  }

  void dispose() {
    _dropViewport();
    _provider = null;
  }
}

final class EditorInlayGlyph {
  final List<EditorInlayHint> before = [];
  final List<EditorInlayHint> after = [];
  Widget? leading;
  double leadingWidth = 0;

  InlineSpan buildSpan({
    required String glyph,
    required TextStyle sourceStyle,
    required BuildContext context,
    required EditorInlayProvider? provider,
    required EditorInlayController? controller,
    required bool navigationModifier,
    required TextScaler scaler,
    required double viewportWidth,
  }) {
    final font = sourceStyle.fontSize ?? 14;
    final scale = math.max(0.01, scaler.scale(font) / font);
    final hintSize = provider?.fontSize ?? font * 0.9;
    final labelStyle = TextStyle(
      fontFamily: provider?.fontFamily ?? sourceStyle.fontFamily,
      fontFamilyFallback: sourceStyle.fontFamilyFallback,
      fontSize: scaler.scale(hintSize) / scale,
      height: 1,
    );
    final charStyle = sourceStyle.copyWith(fontSize: font);
    final direction = Directionality.of(context);
    final palette = Theme.of(context).colorScheme;
    final children = <Widget>[];
    var width = 0.0;
    var ascent = 0.0;
    var descent = 0.0;

    Widget measured(String text, TextStyle style,
        {double maxWidth = double.infinity}) {
      final span = TextSpan(text: text, style: style);
      final painter = TextPainter(
        text: span,
        textDirection: direction,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: maxWidth);
      final metrics = painter.computeLineMetrics().first;
      final partWidth = painter.width;
      width += partWidth;
      ascent = math.max(ascent, metrics.ascent);
      descent = math.max(descent, metrics.descent);
      painter.dispose();
      return SizedBox(
        width: partWidth,
        child: RichText(
          text: span,
          textDirection: direction,
          textScaler: TextScaler.noScaling,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    final source = measured(glyph, charStyle);
    final availableWidth = viewportWidth / scale;
    void addHint(EditorInlayHint original) {
      if (provider == null || controller == null) return;
      final display = controller.display(original);
      if (availableWidth - width < 12) return;
      if (display.paddingLeft) {
        width += 4;
        children.add(const SizedBox(width: 4));
      }
      final parts = display.parts;
      var remaining = provider.maximumLength == 0
          ? 96
          : provider.maximumLength.clamp(1, 96);
      final background = display.kind == 1
          ? palette.tertiaryContainer
          : palette.secondaryContainer;
      final foreground = display.kind == 1
          ? palette.onTertiaryContainer
          : palette.onSecondaryContainer;
      for (var index = 0; index < parts.length && remaining > 0; index++) {
        final part = parts[index];
        final chars = part.value.characters;
        final length = chars.length;
        final shown =
            length <= remaining ? part.value : '${chars.take(remaining - 1)}…';
        remaining -= length;
        final navigable = part.target != null ||
            part.command != null ||
            original.token != null;
        final style = labelStyle.copyWith(
          color: navigationModifier && navigable ? palette.primary : foreground,
          decoration:
              navigationModifier && navigable ? TextDecoration.underline : null,
        );
        final remainingWidth =
            availableWidth - width - (display.paddingRight ? 4 : 0);
        if (remainingWidth <= 1) break;
        Widget label = ColoredBox(
          color: background,
          child: measured(shown, style, maxWidth: remainingWidth),
        );
        final partIndex = index;
        final tooltip = part.tooltip ?? display.tooltip;
        if (tooltip != null) {
          label = Tooltip(
              message: tooltip,
              waitDuration: const Duration(milliseconds: 350),
              child: label);
        }
        children.add(MouseRegion(
          cursor: navigationModifier && navigable
              ? SystemMouseCursors.click
              : MouseCursor.defer,
          onEnter: (_) => controller.hover(original),
          onExit: (_) => controller.exit(original),
          child: KeyedSubtree(
            key: controller.hitRegion(original, partIndex),
            child: label,
          ),
        ));
      }
      if (display.paddingRight) {
        width += 4;
        children.add(const SizedBox(width: 4));
      }
    }

    if (leading case final widget?) {
      children.add(widget);
      width += leadingWidth;
    }
    before.forEach(addHint);
    children.add(source);
    after.forEach(addHint);
    return _InlayGlyphSpan(
      source: glyph,
      size: Size(width * scale, (ascent + descent) * scale),
      ascent: ascent * scale,
      child: SizedBox(
        width: width,
        height: ascent + descent,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textBaseline: TextBaseline.alphabetic,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          children: children,
        ),
      ),
    );
  }
}

/// The visible replacement still consumes one source UTF-16 code unit.
class _InlayGlyphSpan extends WidgetSpan {
  const _InlayGlyphSpan({
    required this.source,
    required this.size,
    required this.ascent,
    required super.child,
  }) : super(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic);

  final String source;
  final Size size;
  final double ascent;

  @override
  void build(
    ui.ParagraphBuilder builder, {
    TextScaler textScaler = TextScaler.noScaling,
    List<PlaceholderDimensions>? dimensions,
  }) {
    builder.addPlaceholder(size.width, size.height, alignment,
        baseline: baseline, baselineOffset: ascent);
  }

  @override
  void computeToPlainText(
    StringBuffer buffer, {
    bool includeSemanticsLabels = true,
    bool includePlaceholders = true,
  }) {
    if (includePlaceholders) buffer.write(source);
  }
}
