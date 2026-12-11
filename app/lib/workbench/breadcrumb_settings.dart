enum BreadcrumbPathMode {
  on,
  off,
  last;

  static BreadcrumbPathMode parse(Object? value) => switch (value) {
        'last' => last,
        'off' => off,
        _ => on,
      };

  List<T> visible<T>(List<T> path) => switch (this) {
        on => path,
        off => [],
        last => [if (path.isNotEmpty) path.last],
      };
}
