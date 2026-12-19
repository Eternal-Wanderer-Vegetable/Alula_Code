import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

typedef EditorColorSource = ({
  int id,
  String? uri,
  int version,
  int? generation,
  String defaults,
  int limit,
  String activation,
  bool readOnly,
});

final class EditorDocumentColor {
  EditorDocumentColor(Map<String, Object?> json, {required this.fromServer})
      : start = json['startUtf16'] as int,
        end = json['endUtf16'] as int,
        value = _color(json['color'] as Map<String, Object?>);

  final int start;
  final int end;
  final Color value;
  final bool fromServer;

  static Color _color(Map<String, Object?> rgba) => Color.from(
        alpha: (rgba['alpha'] as num).toDouble(),
        red: (rgba['red'] as num).toDouble(),
        green: (rgba['green'] as num).toDouble(),
        blue: (rgba['blue'] as num).toDouble(),
      );
}

Map<String, double> editorColorChannels(Color color) => {
      'red': color.r,
      'green': color.g,
      'blue': color.b,
      'alpha': color.a,
    };

final class EditorColorPresentation {
  const EditorColorPresentation(this.label,
      {this.edit, this.additional = const []});

  factory EditorColorPresentation.fromJson(Map<String, Object?> json) =>
      EditorColorPresentation(
        json['label'] as String,
        edit: json['textEdit'] as Map<String, Object?>?,
        additional: (json['additionalTextEdits'] as List<Object?>?) ?? const [],
      );

  final String label;
  final Map<String, Object?>? edit;
  final List<Object?> additional;
}

List<EditorColorPresentation> defaultColorPresentations(Color value) {
  int byte(double n) => (n * 255).round();
  String hex(double n) => byte(n).toRadixString(16).padLeft(2, '0');
  String number(double n) =>
      n.toStringAsFixed(5).replaceFirst(RegExp(r'\.?0+$'), '');
  final rgb = '${byte(value.r)}, ${byte(value.g)}, ${byte(value.b)}';
  final hsl = HSLColor.fromColor(value);
  final hslText = '${number(hsl.hue)}, '
      '${number(hsl.saturation * 100)}%, ${number(hsl.lightness * 100)}%';
  final opacity = number(value.a);
  final transparent = value.a < 1;
  return [
    EditorColorPresentation(
      '#${hex(value.r)}${hex(value.g)}${hex(value.b)}${transparent ? hex(value.a) : ''}',
    ),
    EditorColorPresentation(transparent ? 'rgba($rgb, $opacity)' : 'rgb($rgb)'),
    EditorColorPresentation(
        transparent ? 'hsla($hslText, $opacity)' : 'hsl($hslText)'),
  ];
}

final class EditorColorProvider {
  const EditorColorProvider({
    required this.source,
    required this.read,
    required this.present,
    required this.apply,
    required this.isCurrent,
  });

  final EditorColorSource source;
  final Future<List<EditorDocumentColor>> Function(Future<void>) read;
  final Future<List<EditorColorPresentation>> Function(
    EditorDocumentColor,
    Color,
    Future<void>,
  ) present;
  final bool Function(EditorDocumentColor, EditorColorPresentation) apply;
  final bool Function() isCurrent;
}

final class EditorColorController {
  EditorColorController(this.onChanged);

  final VoidCallback onChanged;
  EditorColorProvider? _provider;
  Timer? _timer;
  Completer<void>? _request;
  List<EditorDocumentColor> colors = const [];

  void configure(EditorColorProvider? provider) {
    final previous = _provider?.source;
    _provider = provider;
    if (previous == provider?.source) return;
    _cancel();
    colors = const [];
    if (provider == null) return;
    _timer = Timer(const Duration(milliseconds: 120), () {
      final active = _provider;
      if (active != null) unawaited(_read(active));
    });
  }

  Future<void> _read(EditorColorProvider provider) async {
    final request = _request = Completer<void>();
    try {
      final result = await provider.read(request.future);
      if (identical(_request, request) && provider.isCurrent()) {
        colors = result;
        onChanged();
      }
    } finally {
      if (identical(_request, request)) {
        _request = null;
        request.complete();
      }
    }
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
    _request?.complete();
    _request = null;
  }

  void dispose() {
    _cancel();
    _provider = null;
  }
}

class EditorColorSwatch extends StatefulWidget {
  const EditorColorSwatch({
    required this.item,
    required this.provider,
    required this.literal,
    required this.size,
    super.key,
  });

  final EditorDocumentColor item;
  final EditorColorProvider provider;
  final String literal;
  final double size;

  @override
  State<EditorColorSwatch> createState() => _EditorColorSwatchState();
}

class _EditorColorSwatchState extends State<EditorColorSwatch> {
  final MenuController _menu = MenuController();
  Timer? _hover;
  bool _hoverOpening = false;

  bool get _enabled => !widget.provider.source.readOnly;

  void _open({bool fromHover = false}) {
    if (!_enabled || !widget.provider.isCurrent() || _menu.isOpen) return;
    _hoverOpening = fromHover;
    _menu.open();
  }

  void _hoverEnter() {
    _hover?.cancel();
    if (widget.provider.source.activation != 'click' && !_menu.isOpen) {
      _hover = Timer(
          const Duration(milliseconds: 300), () => _open(fromHover: true));
    }
  }

  void _hoverLeave() {
    _hover?.cancel();
    if (_hoverOpening && _menu.isOpen) {
      _hover = Timer(const Duration(milliseconds: 300), _menu.close);
    }
  }

  @override
  void dispose() {
    _hover?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MenuAnchor(
        controller: _menu,
        style: const MenuStyle(
          padding: WidgetStatePropertyAll(EdgeInsets.zero),
          visualDensity: VisualDensity.standard,
        ),
        consumeOutsideTap: true,
        menuChildren: [
          MouseRegion(
            onEnter: (_) => _hover?.cancel(),
            onExit: (_) => _hoverLeave(),
            child: Listener(
              onPointerDown: (_) {
                _hover?.cancel();
                _hoverOpening = false;
              },
              child: _ColorPicker(
                item: widget.item,
                provider: widget.provider,
                literal: widget.literal,
                close: _menu.close,
              ),
            ),
          ),
        ],
        builder: (context, controller, child) => MouseRegion(
          onEnter: (_) => _hoverEnter(),
          onExit: (_) => _hoverLeave(),
          cursor:
              _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: FocusableActionDetector(
            enabled: _enabled,
            shortcuts: const {
              SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
              SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
            },
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
                _open();
                return null;
              })
            },
            child: Semantics(
              button: true,
              enabled: _enabled,
              label: '编辑颜色 ${widget.literal}',
              onTap: _enabled ? _open : null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _enabled && widget.provider.source.activation != 'hover'
                    ? _open
                    : null,
                child: Padding(
                  padding: const EdgeInsets.only(right: 3),
                  child: _ColorPreview(
                      color: widget.item.value, size: widget.size),
                ),
              ),
            ),
          ),
        ),
      );
}

class _ColorPreview extends StatelessWidget {
  const _ColorPreview({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _ColorPreviewPainter(
              color, Theme.of(context).colorScheme.outline),
        ),
      );
}

class _ColorPreviewPainter extends CustomPainter {
  const _ColorPreviewPainter(this.color, this.border);
  final Color color;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, paint..color = const Color(0xFFFFFFFF));
    final half = size.width / 2;
    paint.color = const Color(0xFF999999);
    canvas.drawRect(Rect.fromLTWH(0, 0, half, half), paint);
    canvas.drawRect(Rect.fromLTWH(half, half, half, half), paint);
    canvas.drawRect(bounds, paint..color = color);
    canvas.drawRect(
        bounds.deflate(0.5),
        paint
          ..color = border
          ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_ColorPreviewPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.border != border;
}

class _ColorPicker extends StatefulWidget {
  const _ColorPicker({
    required this.item,
    required this.provider,
    required this.literal,
    required this.close,
  });

  final EditorDocumentColor item;
  final EditorColorProvider provider;
  final String literal;
  final VoidCallback close;

  @override
  State<_ColorPicker> createState() => _ColorPickerState();
}

class _ColorPickerState extends State<_ColorPicker> {
  final FocusNode _formatFocus = FocusNode(debugLabel: 'Color representation');
  final FocusNode _applyFocus = FocusNode(debugLabel: 'Apply color');
  late HSVColor _color = HSVColor.fromColor(widget.item.value);
  List<EditorColorPresentation> _options = const [];
  int _selected = 0;
  bool _first = true;
  bool _pending = true;
  Timer? _timer;
  Completer<void>? _request;

  @override
  void initState() {
    super.initState();
    _timer = Timer(Duration.zero, _requestPresentations);
  }

  void _queue(HSVColor color) {
    _timer?.cancel();
    _request?.complete();
    _request = null;
    setState(() {
      _color = color;
      _pending = true;
    });
    _timer = Timer(const Duration(milliseconds: 120), _requestPresentations);
  }

  Future<void> _requestPresentations() async {
    final request = _request = Completer<void>();
    final options = await widget.provider
        .present(widget.item, _color.toColor(), request.future);
    if (!mounted || !identical(_request, request)) return;
    _request = null;
    request.complete();
    final sameText = _first
        ? options.indexWhere((item) => item.label == widget.literal)
        : -1;
    setState(() {
      _selected = sameText < 0
          ? math.min(_selected, math.max(0, options.length - 1))
          : sameText;
      _options = options;
      _first = false;
      _pending = false;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _request?.complete();
    _formatFocus.dispose();
    _applyFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final option = _options.isEmpty ? null : _options[_selected];
    final color = _color;
    void nextPresentation() {
      if (!_pending && _options.length > 1) {
        setState(() => _selected = (_selected + 1) % _options.length);
      }
    }

    void apply() {
      if (!_pending && option != null) {
        widget.provider.apply(widget.item, option);
        widget.close();
      }
    }

    Widget keyboardButton(VoidCallback activate, Widget child) =>
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.enter): activate,
            const SingleActivator(LogicalKeyboardKey.space): activate,
          },
          child: child,
        );

    Widget slider(String label, String key, double value, double max,
            ValueChanged<double> change) =>
        Row(
          children: [
            SizedBox(width: 62, child: Text(label)),
            Expanded(
              child: Slider(
                key: ValueKey(key),
                value: value,
                max: max,
                divisions: max == 360 ? 360 : 100,
                onChanged: change,
                label: max == 360
                    ? '${value.round()}°'
                    : '${(value * 100).round()}%',
                semanticFormatterCallback: (value) => max == 360
                    ? '$label ${value.round()}°'
                    : '$label ${(value * 100).round()}%',
              ),
            ),
          ],
        );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.close
      },
      child: Focus(
        autofocus: true,
        child: SizedBox(
          key: const ValueKey('editor-color-picker'),
          width: 312,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    _ColorPreview(color: color.toColor(), size: 24),
                    const SizedBox(width: 8),
                    Expanded(
                      child: keyboardButton(
                        nextPresentation,
                        TextButton(
                          focusNode: _formatFocus,
                          key: const ValueKey('editor-color-format'),
                          onPressed: !_pending && _options.length > 1
                              ? nextPresentation
                              : null,
                          child: Text(
                            _pending
                                ? '正在获取颜色表示…'
                                : option?.label ?? '没有可用的颜色表示',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                slider('色相', 'editor-color-hue', color.hue, 360,
                    (value) => _queue(color.withHue(value))),
                slider('饱和度', 'editor-color-saturation', color.saturation, 1,
                    (value) => _queue(color.withSaturation(value))),
                slider('明度', 'editor-color-value', color.value, 1,
                    (value) => _queue(color.withValue(value))),
                slider('不透明度', 'editor-color-alpha', color.alpha, 1,
                    (value) => _queue(color.withAlpha(value))),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                        onPressed: widget.close, child: const Text('取消')),
                    const SizedBox(width: 8),
                    keyboardButton(
                      apply,
                      FilledButton(
                        focusNode: _applyFocus,
                        key: const ValueKey('editor-color-apply'),
                        onPressed: !_pending && option != null ? apply : null,
                        child: const Text('应用'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
