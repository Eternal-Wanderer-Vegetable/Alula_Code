import 'dart:ui';

/// Decides whether a released editor tab is outside the native workbench
/// window. Both inputs use desktop logical screen coordinates.
class EditorTabTearOutPolicy {
  const EditorTabTearOutPolicy._();

  static bool supportsGlobalScreenCoordinates({
    required bool isLinux,
    required String? waylandDisplay,
    required String? gdkBackend,
  }) {
    if (!isLinux) return true;
    final backend = gdkBackend?.split(',').first.trim().toLowerCase();
    if (backend != null && backend.isNotEmpty) return backend == 'x11';
    return waylandDisplay == null || waylandDisplay.isEmpty;
  }

  static bool shouldTearOut({
    required Rect? windowBounds,
    required Offset? pointerPosition,
  }) {
    if (windowBounds == null || pointerPosition == null) return false;
    if (windowBounds.isEmpty ||
        !windowBounds.left.isFinite ||
        !windowBounds.top.isFinite ||
        !windowBounds.right.isFinite ||
        !windowBounds.bottom.isFinite ||
        !pointerPosition.dx.isFinite ||
        !pointerPosition.dy.isFinite) {
      return false;
    }
    return !windowBounds.contains(pointerPosition);
  }
}
