import 'package:flutter/widgets.dart';

part 'product_icons.g.dart';

/// The default Codicon definitions and aliases of the pinned workbench.
abstract final class ProductIcons {
  static const fontFamily = 'AlulaCodicon';

  static const workbenchViewIds = {
    'explorer': 'explorer-view-icon',
    'search': 'search-view-icon',
    'git': 'source-control-view-icon',
    'outline': 'outline-view-icon',
  };

  static Iterable<String> get registeredIds => _productIconDefaults.keys;

  static T? resolveOverride<T>(String id, Map<String, T> overrides) {
    var current = id;
    while (true) {
      final override = overrides[current];
      if (override != null) return override;
      final alias = _productIconDefaults[current];
      if (alias is! String) return null;
      current = alias;
    }
  }

  static IconData resolve(String id) {
    Object? definition = _productIconDefaults[id];
    while (definition is String) {
      definition = _productIconDefaults[definition];
    }
    return definition is IconData ? definition : _fallbackProductIcon;
  }
}
