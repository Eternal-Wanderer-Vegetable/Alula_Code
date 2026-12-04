import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

const filenames = [
  'sample.txt',
  'notes.txt',
  'engine_snapshot.dart',
  'README.md',
  'WWWiii.py',
];
const families = ['system-ui', 'sans-serif', 'DejaVu Sans'];
const bodyCases = [
  (material3: false, leading: null),
  (material3: true, leading: null),
  (material3: false, leading: TextLeadingDistribution.even),
  (material3: true, leading: TextLeadingDistribution.even),
];

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final keys = List.generate(bodyCases.length, (_) => GlobalKey());
  runApp(
    MaterialApp(
      home: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < bodyCases.length; index++)
            Theme(
              data: ThemeData(
                brightness: Brightness.dark,
                useMaterial3: bodyCases[index].material3,
              ),
              child: Material(
                child: SizedBox(
                  height: 120,
                  child: TextField(
                    key: keys[index],
                    controller: TextEditingController(
                      text: 'Sample workspace\nSecond line\n',
                    ),
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 14,
                      height: 19 / 14,
                      leadingDistribution: bodyCases[index].leading,
                      fontWeight: FontWeight.w400,
                      letterSpacing: 0,
                      color: const Color(0xffcccccc),
                    ),
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      isCollapsed: true,
                      contentPadding: EdgeInsets.only(right: 8),
                      visualDensity: VisualDensity.standard,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    stdout.writeln(
      jsonEncode({
        'tabAdvances': {
          for (final family in families)
            family: {
              for (final name in filenames)
                name: {
                  for (final style in FontStyle.values)
                    style.name: measureAdvance(name, family, style),
                },
            },
        },
        'editorLineMetrics': [
          for (var index = 0; index < bodyCases.length; index++)
            measureEditor(
              keys[index].currentContext! as Element,
              bodyCases[index],
            ),
        ],
      }),
    );
    exit(0);
  });
}

double measureAdvance(String value, String family, FontStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: value,
      style: TextStyle(
        fontFamily: family,
        fontSize: 13,
        fontStyle: style,
        letterSpacing: 0,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  try {
    return painter.width;
  } finally {
    painter.dispose();
  }
}

Map<String, Object?> measureEditor(
  Element field,
  ({bool material3, TextLeadingDistribution? leading}) configuration,
) {
  RenderEditable? editor;
  void visit(Element element) {
    if (element.widget is EditableText) {
      final state = (element as StatefulElement).state as EditableTextState;
      editor = state.renderEditable;
      return;
    }
    element.visitChildren(visit);
  }

  visit(field);
  final render = editor!;
  final origin = (field.findRenderObject()! as RenderBox).localToGlobal(
    Offset.zero,
  );
  return {
    'material3': configuration.material3,
    'leading': configuration.leading?.name,
    'contentInsetY': render.localToGlobal(Offset.zero).dy - origin.dy,
    'alphabeticBaseline': render.getDistanceToBaseline(TextBaseline.alphabetic),
    'lineHeight': render.preferredLineHeight,
  };
}
