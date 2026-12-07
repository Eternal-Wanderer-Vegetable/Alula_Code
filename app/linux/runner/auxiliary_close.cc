#include "auxiliary_close.h"

#ifdef GDK_WINDOWING_X11
#include <EGL/egl.h>
#include <gdk/gdkx.h>

namespace {

GtkWidget* FindFlutterRenderer(GtkWidget* widget) {
  if (g_str_equal(G_OBJECT_TYPE_NAME(widget), "FlViewRenderer")) {
    return widget;
  }
  if (!GTK_IS_CONTAINER(widget)) {
    return nullptr;
  }

  g_autoptr(GList) children =
      gtk_container_get_children(GTK_CONTAINER(widget));
  for (GList* child = children; child != nullptr; child = child->next) {
    if (GtkWidget* renderer = FindFlutterRenderer(GTK_WIDGET(child->data))) {
      return renderer;
    }
  }
  return nullptr;
}

gboolean ReleaseFlutterRenderer(gpointer data) {
  // GTK's X11 paint context uses GLX. Flutter's compositor destructor binds
  // an EGL context, which cannot be made current while GLX is current.
  gdk_gl_context_clear_current();
  g_object_unref(data);

  // The compositor can leave its EGL context current after deleting shaders.
  // Release it before GTK's next GLX operation.
  EGLDisplay display = eglGetCurrentDisplay();
  if (display != EGL_NO_DISPLAY && eglGetCurrentContext() != EGL_NO_CONTEXT &&
      !eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT)) {
    g_warning("Failed to release the auxiliary compositor EGL context");
  }
  return G_SOURCE_REMOVE;
}

void OnAuxiliaryEngineDisposed(gpointer renderer, GObject*) {
  // The engine shuts down the raster thread during disposal. Let any
  // already queued GTK redraw callbacks release their renderer references.
  g_idle_add_full(G_PRIORITY_LOW, ReleaseFlutterRenderer, renderer, nullptr);
}

gboolean DisposeDetachedRenderer(gpointer renderer) {
  // GtkWidget disposal releases the renderer's engine reference even when
  // the renderer itself is retained for compositor finalization.
  gtk_widget_destroy(GTK_WIDGET(renderer));
  return G_SOURCE_REMOVE;
}

void OnAuxiliaryWindowDestroy(FlView* view, GtkWidget*) {
  GtkWidget* renderer = FindFlutterRenderer(GTK_WIDGET(view));
  FlEngine* engine = fl_view_get_engine(view);
  if (renderer == nullptr || engine == nullptr) {
    return;
  }

  // Release the GTK paint context before detachment invalidates its drawable.
  gdk_gl_context_clear_current();
  g_object_weak_ref(G_OBJECT(engine), OnAuxiliaryEngineDisposed,
                    g_object_ref(renderer));
  g_idle_add_full(G_PRIORITY_LOW, DisposeDetachedRenderer,
                  g_object_ref(renderer), g_object_unref);
}

}  // namespace
#endif

void RegisterX11AuxiliaryClose(FlView* view) {
#ifdef GDK_WINDOWING_X11
  GtkWidget* window = gtk_widget_get_toplevel(GTK_WIDGET(view));
  if (!GTK_IS_WINDOW(window) ||
      !GDK_IS_X11_DISPLAY(gtk_widget_get_display(window))) {
    return;
  }

  // desktop_multi_window connects its FlView detachment handler after the
  // window-created callback returns, so our handler takes the reference first.
  g_signal_connect_object(window, "destroy",
                          G_CALLBACK(OnAuxiliaryWindowDestroy), view,
                          G_CONNECT_SWAPPED);
#else
  (void)view;
#endif
}
