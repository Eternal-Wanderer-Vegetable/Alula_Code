import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

extension MaterialTooltipFinders on CommonFinders {
  /// Flutter's byTooltip checks the SDK Tooltip type when the semantics label
  /// is provided by the parent. The standalone Material library has its own
  /// Tooltip type. Count the wrapper or its RawTooltip, never both.
  Finder byMaterialTooltip(Pattern message, {bool skipOffstage = true}) {
    bool matches(String? text) =>
        message is RegExp ? message.hasMatch(text ?? '') : text == message;
    return byWidgetPredicate((widget) {
      if (widget is Tooltip) {
        final text = widget.message ?? widget.richMessage!.toPlainText();
        return (widget.excludeFromSemantics == true || text.isEmpty) &&
            matches(text);
      }
      return widget is RawTooltip && matches(widget.semanticsTooltip);
    }, skipOffstage: skipOffstage);
  }
}
