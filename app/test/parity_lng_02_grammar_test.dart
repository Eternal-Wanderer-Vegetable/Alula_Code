import 'dart:convert';

import 'package:alula_app/workbench/bundled_grammars.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all declarations round-trip through the packaged registry', () async {
    final catalog = await BundledGrammarCatalog.read();
    final entries = catalog.declarations;
    final manifests = entries.map((entry) => entry.manifestPath).toSet();
    final scopes = entries.map((entry) => entry.scopeName).toSet();
    final assets = entries.map((entry) => entry.asset).toSet();
    expect(entries, hasLength(89));
    expect(entries.map((entry) => entry.extension).toSet(), hasLength(51));
    expect(manifests, hasLength(51));
    expect(scopes, hasLength(84));
    expect(assets, hasLength(84));
    expect(entries.where((entry) => entry.language == null), hasLength(15));
    expect(entries.where((entry) => entry.injectTo.isNotEmpty), hasLength(5));
    expect(catalog.unresolved, hasLength(90));

    for (final manifest in manifests) {
      final tracked = catalog.declarationsForManifest(manifest);
      expect(tracked.map((entry) => entry.declarationIndex),
          orderedEquals(List.generate(tracked.length, (index) => index)));
    }
    for (final entry in entries) {
      expect(catalog.declarationsForScope(entry.scopeName), contains(entry));
      expect(catalog.declarationsForAsset(entry.asset), contains(entry));
      expect(entry.manifestPath, startsWith('extensions/'));
      expect(entry.sourcePath,
          startsWith(entry.manifestPath.split('/package.json').first));
      if (entry.language case final language?) {
        expect(catalog.declarationsForLanguage(language), contains(entry));
      }
      for (final target in entry.injectTo) {
        expect(catalog.declarationsForInjectionTarget(target), contains(entry));
      }
      expect(
          entry.notices,
          containsAll([
            'assets/bundled_grammars/VSCode-LICENSE.txt',
            'assets/bundled_grammars/VSCode-ThirdPartyNotices.txt',
          ]));
    }
    for (final scope in scopes) {
      final active = catalog.grammarForScope(scope)!;
      expect(active, same(catalog.declarationsForScope(scope).last));
      expect((await catalog.loadScope(scope))?.lengthInBytes, active.bytes);
    }
    final notices = entries.expand((entry) => entry.notices).toSet();
    expect(notices, hasLength(4));
    for (final notice in notices) {
      expect((await rootBundle.load(notice)).lengthInBytes, greaterThan(0));
    }
  });

  test('source order selects active grammars and keeps shared contributions',
      () async {
    final catalog = await BundledGrammarCatalog.read();
    expect(
        catalog.declarationsForLanguage('cpp').map((entry) => entry.scopeName),
        ['source.cpp.embedded.macro', 'source.cpp']);
    expect(catalog.scopeForLanguage('cpp'), 'source.cpp');
    expect(catalog.scopeForLanguage('php'), 'text.html.php');
    expect(catalog.scopeForLanguage('jsx-tags'), isNull);
    expect(
        catalog
            .declarationsForScope('source.ini')
            .map((entry) => entry.language),
        ['ini', 'properties']);
    expect(
        catalog
            .declarationsForAsset(catalog.grammarForScope('source.ini')!.asset),
        catalog.declarationsForScope('source.ini'));
    expect(catalog.declarationsForScope('text.html.markdown.prompt'),
        hasLength(4));
    expect(catalog.grammarForScope('source.js.regexp')?.language, isNull);
    expect(catalog.grammarForScope('source.js.regexp')?.sourcePath,
        endsWith('Regular Expressions (JavaScript).tmLanguage'));
    expect(
        catalog
            .declarationsForInjectionTarget('text.html.markdown')
            .map((entry) => entry.scopeName),
        [
          'markdown.math.block',
          'markdown.math.inline',
          'markdown.math.codeblock'
        ]);
    expect(
        catalog
            .injectionsForScope('source.js.jsx')
            .map((entry) => entry.scopeName),
        ['documentation.injection.js.jsx', 'documentation.injection.js.jsx']);
    expect(catalog.declarationsForInjectionTarget('unknown'), isEmpty);
  });

  test(
      'offline traversal reads once across cycles and tolerates an absent child',
      () async {
    final bundle = _FixtureBundle();
    final catalog = await BundledGrammarCatalog.read(bundle: bundle);
    expect(bundle.reads, [BundledGrammarCatalog.assetKey]);
    final report = await catalog.probe('source.fixture');
    expect(report['loaded'], {'source.fixture': 1, 'source.fixture.child': 1});
    expect(report['unavailable'], {'source.fixture.absent': 'absent.json'});
    expect(bundle.reads.skip(1), ['root.json', 'absent.json', 'child.json']);
    expect(await catalog.loadScope('source.no-declaration'), isNull);
    await expectLater(catalog.probe('source.fixture.absent'), throwsStateError);
    final corrupt =
        await BundledGrammarCatalog.read(bundle: _FixtureBundle(childBytes: 2));
    await expectLater(corrupt.probe('source.fixture'), throwsFormatException);
  });
}

class _FixtureBundle extends CachingAssetBundle {
  _FixtureBundle({this.childBytes = 1});

  final int childBytes;
  final reads = <String>[];

  @override
  Future<ByteData> load(String key) async {
    reads.add(key);
    switch (key) {
      case BundledGrammarCatalog.assetKey:
        final declarations = [
          _grammar('source.fixture', 'root.json', 0, includes: [
            'source.fixture.absent',
            'source.fixture.child',
            'source.fixture.absent#rule',
          ]),
          _grammar('source.fixture.child', 'child.json', 1,
              includes: ['source.fixture']),
          _grammar('source.fixture.absent', 'absent.json', 2),
        ];
        return ByteData.sublistView(utf8.encode(jsonEncode({
          'sourceRef': 'fixture',
          'grammars': declarations,
          'unresolved': [],
        })));
      case 'root.json':
        return ByteData(1);
      case 'child.json':
        return ByteData(childBytes);
      default:
        throw FlutterError('Unable to load asset: $key');
    }
  }

  Map<String, Object> _grammar(
    String scope,
    String file,
    int index, {
    List<String> includes = const [],
  }) =>
      {
        'scopeName': scope,
        'extension': 'fixture',
        'manifestPath': 'extensions/fixture/package.json',
        'declarationIndex': index,
        'registrationIndex': index,
        'sourcePath': 'extensions/fixture/$file',
        'asset': file,
        'bytes': 1,
        'includes': includes,
        'injectTo': <String>[],
        'embeddedLanguages': <String, String>{},
        'notices': <String>[],
      };
}
