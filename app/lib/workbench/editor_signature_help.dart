import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../bridge/alula_core.dart';
import '../theme/workbench_typography.dart';
import 'workbench_markdown.dart';

int? signatureParameterIndex(
  SignatureInformation signature,
  int? defaultParameter,
) {
  if (signature.parameters.isEmpty) return null;
  final index = signature.activeParameter ?? defaultParameter ?? 0;
  return index >= 0 && index < signature.parameters.length ? index : 0;
}

TextRange? signatureHighlight(SignatureInformation signature, int parameter) {
  final label = signature.label;
  final selected = signature.parameters[parameter].label;
  if (selected case [final int start, final int end]) {
    bool splitsScalar(int offset) =>
        offset > 0 &&
        offset < label.length &&
        (label.codeUnitAt(offset) & 0xfc00) == 0xdc00 &&
        (label.codeUnitAt(offset - 1) & 0xfc00) == 0xd800;
    return start >= 0 &&
            start < end &&
            end <= label.length &&
            !splitsScalar(start) &&
            !splitsScalar(end)
        ? TextRange(start: start, end: end)
        : null;
  }
  if (selected is! String || selected.isEmpty) return null;
  final occurrence = signature.parameters
      .take(parameter)
      .where((previous) => previous.label == selected)
      .length;
  final pattern = RegExp(
    r'(^|[^\w])' + RegExp.escape(selected) + r'(?=[^\w]|$)',
    unicode: true,
  );
  final matches = pattern.allMatches(label).skip(occurrence);
  if (matches.isEmpty) return null;
  final match = matches.first;
  return TextRange(start: match.end - selected.length, end: match.end);
}

class EditorSignatureHelpPopup extends StatelessWidget {
  const EditorSignatureHelpPopup({
    super.key,
    required this.anchor,
    required this.snapshot,
    required this.selected,
    required this.previous,
    required this.next,
  });

  final Rect anchor;
  final SignatureHelpSnapshot snapshot;
  final int selected;
  final VoidCallback previous;
  final VoidCallback next;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final signature = snapshot.signatures[selected];
    final index = signatureParameterIndex(signature, snapshot.activeParameter);
    final range = index == null ? null : signatureHighlight(signature, index);
    final label = signature.label;
    final parameterDocs =
        index == null ? null : signature.parameters[index].documentation;
    final docs = [
      if (parameterDocs != null) parameterDocs,
      if (signature.documentation case final document?) document,
    ];
    return LayoutBuilder(builder: (context, constraints) {
      const inset = 8.0;
      const gap = 4.0;
      final width = math.min(440.0, constraints.maxWidth - 2 * inset);
      final above = anchor.top - inset - gap;
      final below = constraints.maxHeight - anchor.bottom - inset - gap;
      final useAbove = above >= 148 || above >= below;
      final height = math.min(220.0, useAbove ? above : below);
      if (width < 80.0 ||
          height < 44.0 ||
          anchor.bottom < 0 ||
          anchor.top > constraints.maxHeight ||
          anchor.right < 0 ||
          anchor.left > constraints.maxWidth) {
        return const SizedBox.shrink();
      }
      return Stack(children: [
        Positioned(
          left: anchor.left
              .clamp(inset, constraints.maxWidth - width - inset)
              .toDouble(),
          bottom: useAbove ? constraints.maxHeight - anchor.top + gap : null,
          top: useAbove ? null : anchor.bottom + gap,
          width: width,
          child: TextFieldTapRegion(
            child: Material(
              key: const ValueKey('editor-signature-help'),
              color: theme.colorScheme.surfaceContainerHigh,
              elevation: 5,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(5),
                side: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: height),
                child: SingleChildScrollView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (snapshot.signatures.length > 1)
                        ExcludeFocus(
                          child: Row(
                            children: [
                              _overloadButton(
                                'signature-previous',
                                '上一重载',
                                Icons.keyboard_arrow_up,
                                previous,
                              ),
                              Text(
                                  '${selected + 1}/${snapshot.signatures.length}',
                                  key: const ValueKey('signature-overload')),
                              _overloadButton(
                                'signature-next',
                                '下一重载',
                                Icons.keyboard_arrow_down,
                                next,
                              ),
                            ],
                          ),
                        ),
                      Text.rich(
                        key: const ValueKey('signature-label'),
                        style: WorkbenchFonts.monospaceText(),
                        TextSpan(children: [
                          if (range == null)
                            TextSpan(text: label)
                          else ...[
                            TextSpan(text: label.substring(0, range.start)),
                            TextSpan(
                              text: label.substring(range.start, range.end),
                              style: TextStyle(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            TextSpan(text: label.substring(range.end)),
                          ],
                        ]),
                      ),
                      for (final document in docs)
                        if (document.format == HoverFormat.markdown)
                          ...workbenchMarkdownBlocks(
                            context,
                            document.text,
                            wrapCode: true,
                          )
                        else
                          Text(document.text),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ]);
    });
  }

  Widget _overloadButton(
    String key,
    String label,
    IconData icon,
    VoidCallback action,
  ) =>
      IconButton(
        key: ValueKey(key),
        tooltip: label,
        constraints: const BoxConstraints.tightFor(width: 28, height: 25),
        padding: EdgeInsets.zero,
        iconSize: 16,
        onPressed: action,
        icon: Icon(icon),
      );
}
