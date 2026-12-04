# Linux X11 auxiliary window close

## Reproduction

The December 4 follow-up used the Linux release from product revision `efed9cec8aa4878f0fef677dce5f59ff4dc16567`. The executable SHA-256 `de99c338ad3f7c5efdfa9f892b266d2c3688fdd07f993036842b5e804d08eb3a` matches the [recorded release capture](../fix/linux/alula-capture.json). Flutter 3.47.8 uses engine revision `cf636b1dfb818dd6a3ff16e390e93b1a036969c8`. The loaded `libflutter_linux_gtk.so` SHA-256 was `360ff98cd21382014818e418a9b96dcddf93240751300627fe14816d5993a891`.

In a private Ubuntu 24.04 Xvfb/Xfwm4 session with Mesa software GL, `GDK_BACKEND=x11`, 96 DPI, and `GDK_GL` unset, the [capture harness](../linux/capture-workbench-x11.py) opened `sample.txt` in the auxiliary editor. `Alt+F4` closed the auxiliary window and left the main window visible. Reopening `sample.txt` and moving it to the auxiliary editor produced a second window. In the traced run, both client images were 780 × 560 and had SHA-256 `a0556c980bbfd0107335c963832f9e6dfa4f896da13af1eed4a72855d8c8b415`. The shader warning appeared in the traced run and the December 3 P05 visual evidence run. It was absent in one uninstrumented follow-up run, which also closed and reopened the auxiliary editor.

## Context ownership at close

The diagnostic wrapper traced EGL calls for the release process. Identifiers are replaced below with their roles. The thread, display and return values in the rows come from the trace.

| Event | Observation |
| --- | --- |
| Main and auxiliary engine initialization | Both `eglInitialize` calls used the same `EGLDisplay`. Each engine created three contexts. |
| Auxiliary shader teardown | On the GTK thread, the auxiliary platform `eglMakeCurrent` failed with `EGL_BAD_ACCESS` (`0x3002`) while `glXGetCurrentContext()` returned a non-null GTK context. Flutter logged `Failed to cleanup compositor shaders, unable to make OpenGL context current`. |
| Auxiliary engine shutdown | The auxiliary render context also failed to bind on the GTK thread. All three `eglDestroyContext` calls succeeded, followed by successful `eglTerminate` on the shared display. |
| Auxiliary editor reopened | EGL was initialized again on the same display, with three newly created contexts. The reopened editor rendered, and the run recorded no fatal X11 GLX error. |

The pinned shader disposer binds the platform EGL context before deleting its shader program and vertex buffer. Its success path leaves that context current. The pinned public `FlView` and `FlEngine` APIs expose neither compositor teardown nor an EGL context handoff. A previous scratch build that cleared the GTK context on `destroy` progressed to a fatal X11 `BadAccess` in GLX `MakeCurrent` (`150/26`) while closing. The current X11 creation hook remains scoped to `window-added`. [Pinned shader disposer](https://github.com/flutter/flutter/blob/cf636b1dfb818dd6a3ff16e390e93b1a036969c8/engine/src/flutter/shell/platform/linux/fl_compositor_opengl_shader.cc#L143), [public FlEngine API](https://github.com/flutter/flutter/blob/cf636b1dfb818dd6a3ff16e390e93b1a036969c8/engine/src/flutter/shell/platform/linux/public/flutter_linux/fl_engine.h), [pinned OpenGL manager](https://github.com/flutter/flutter/blob/cf636b1dfb818dd6a3ff16e390e93b1a036969c8/engine/src/flutter/shell/platform/linux/fl_opengl_manager.cc#L31).

Flutter issue #197516 independently reproduces the same shader disposal warning with the stock Linux runner and Flutter's own `RegularWindow` API on Xvfb. It was open when checked on December 4. Flutter merged #194520 to stop a single engine from terminating the shared EGL display. The pinned 3.47.8 engine still calls `eglTerminate`. The merged change addresses display lifetime, and shader context binding remains tracked separately. [Flutter #197516](https://github.com/flutter/flutter/issues/197516), [Flutter #194399](https://github.com/flutter/flutter/issues/194399), [Flutter PR #194520](https://github.com/flutter/flutter/pull/194520).

## Auxiliary title controls

An intermediate custom-title build reported zero external frame extents and pointer drags at the tested edges failed to resize it. The follow-up source adds a 5 logical pixel client resize region while the Linux auxiliary window is unmaximized.

The release with the resize region had executable SHA-256 `6387c7625fd9e1abdb8d34d502e1f69e8c79539ad58bd5bde4d43adb7dc2a830` and Dart AOT `libapp.so` SHA-256 `62a5fc7925dde86f0d0524b91a74a65b170a270071c3c3514d0759de8f6bf024`. In successful runs with `GDK_GL` unset and with `GDK_GL=gles`, real left-button pointer drags changed client size by `+70 × +60` at the bottom-right corner, `+70 × 0` at the right edge and `0 × +60` at the bottom edge. Blank-title drag, maximize and restore, minimize and reactivate, `Alt+F4` with auxiliary focus, reopening, and closing through the client button all passed. The initial and reopened 780 × 560 client captures all had SHA-256 `0138d6a4e4fe95556cb5302e30d0b37e811cc840556a703ba210297a1daee614`. The reopened editors had 278 distinct RGB colors. Both closes in each run reproduced the shader warning and left the main window visible. These runs logged no fatal X11 GLX error or Dart reopen exception. An earlier concurrent `GDK_GL=gles` pass timed out before the fixture opened the auxiliary window. The standalone rerun passed.

A WSLg Wayland startup smoke with the same release reached toplevel configuration and submitted seven buffers to the Wayland compositor. The process stayed live until the 12-second test timeout. Auxiliary pointer interactions in this document use X11.
