import 'package:flutter/foundation.dart' show setEquals;

import '../configuration/configuration_layers.dart';
import 'document_symbols.dart';
import 'workspace_configuration.dart';

const _showKind = [
  'showFiles',
  'showModules',
  'showNamespaces',
  'showPackages',
  'showClasses',
  'showMethods',
  'showProperties',
  'showFields',
  'showConstructors',
  'showEnums',
  'showInterfaces',
  'showFunctions',
  'showVariables',
  'showConstants',
  'showStrings',
  'showNumbers',
  'showBooleans',
  'showArrays',
  'showObjects',
  'showKeys',
  'showNull',
  'showEnumMembers',
  'showStructs',
  'showEvents',
  'showOperators',
  'showTypeParameters',
];

bool breadcrumbSymbolVisible(
  ConfigurationLayers layers,
  String? kind,
  String language,
) {
  final rank = kind == null ? null : breadcrumbSymbolKindRank(kind);
  return rank == null || _kindVisible(layers, rank, language);
}

bool _kindVisible(ConfigurationLayers layers, int rank, String language) =>
    layers.getValue('breadcrumbs.${_showKind[rank]}', languageId: language) !=
    false;

BreadcrumbSymbolSettings readBreadcrumbSymbolSettings(
  WorkspaceConfiguration configuration,
  String? uri,
  String language,
) =>
    BreadcrumbSymbolSettings(
      // The pinned picker constructs its sorter without a resource URI.
      configuration.forResource().getValue('breadcrumbs.symbolSortOrder'),
      configuration.forResource(uri),
      language,
    );

class BreadcrumbSymbolSettings {
  BreadcrumbSymbolSettings(
    Object? order,
    ConfigurationLayers layers,
    String language,
  )   : sort = switch (order) {
          'name' => DocumentSymbolSort.name,
          'type' => DocumentSymbolSort.kind,
          _ => DocumentSymbolSort.position,
        },
        _hidden = {
          for (var rank = 0; rank < _showKind.length; rank++)
            if (!_kindVisible(layers, rank, language)) rank,
        };

  final DocumentSymbolSort sort;
  final Set<int> _hidden;

  bool sameAs(BreadcrumbSymbolSettings other) =>
      sort == other.sort && setEquals(_hidden, other._hidden);

  List<DocumentSymbolNode> ordered(Iterable<DocumentSymbolNode> siblings) =>
      orderBreadcrumbSymbols(
        siblings.where(
            (item) => !_hidden.contains(breadcrumbSymbolKindRank(item.kind))),
        sort,
      );
}
