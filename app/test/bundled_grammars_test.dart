import 'package:alula_app/workbench/bundled_grammars.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loads installed grammar bytes for a shared scope and both languages',
      () async {
    final catalog = await BundledGrammarCatalog.read();
    expect(
      catalog.declarationsForScope('source.ini').map((entry) => entry.language),
      unorderedEquals(['ini', 'properties']),
    );
    final data = await catalog.loadScope('source.ini');
    expect(data?.lengthInBytes, greaterThan(0));
    expect(await catalog.loadScope('source.missing'), isNull);
  });

  test('probes HTML, its bundled resources, and unresolved embeddings',
      () async {
    final catalog = await BundledGrammarCatalog.read();
    final report = await catalog.probe('text.html.basic');
    expect(
      (report['loaded'] as Map).keys,
      containsAll([
        'text.html.basic',
        'source.css',
        'source.js',
        'source.python',
        'documentation.injection.js.jsx',
      ]),
    );
    expect(
        report['unresolved'],
        contains(equals({
          'scopeName': 'text.html.basic',
          'kind': 'embeddedLanguage',
          'target': 'smarty',
        })));
  });
}
