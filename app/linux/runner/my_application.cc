#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gio/gio.h>
#include <desktop_multi_window/desktop_multi_window_plugin.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"
#include "auxiliary_close.h"
#include "hold_input.h"
#include "system_wide_keybindings.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

static void respond_screen_reader_status(FlMethodCall* call, gboolean enabled) {
  g_autoptr(FlValue) result = fl_value_new_bool(enabled);
  fl_method_call_respond_success(call, result, nullptr);
}

static void screen_reader_status_ready(GObject* source,
                                       GAsyncResult* result,
                                       gpointer user_data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(user_data);
  g_autoptr(GVariant) response = g_dbus_connection_call_finish(
      G_DBUS_CONNECTION(source), result, nullptr);
  if (response == nullptr) {
    respond_screen_reader_status(call, FALSE);
    return;
  }
  g_autoptr(GVariant) value = nullptr;
  g_variant_get(response, "(v)", &value);
  respond_screen_reader_status(
      call, g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN) &&
                g_variant_get_boolean(value));
}

static void accessibility_bus_ready(GObject*,
                                    GAsyncResult* result,
                                    gpointer user_data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(user_data);
  g_autoptr(GDBusConnection) bus = g_bus_get_finish(result, nullptr);
  if (bus == nullptr) {
    respond_screen_reader_status(call, FALSE);
    return;
  }
  g_dbus_connection_call(
      bus, "org.a11y.Bus", "/org/a11y/bus", "org.freedesktop.DBus.Properties",
      "Get", g_variant_new("(ss)", "org.a11y.Status", "ScreenReaderEnabled"),
      G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NO_AUTO_START, 500, nullptr,
      screen_reader_status_ready, g_steal_pointer(&call));
}

static void accessibility_method_call(FlMethodChannel*,
                                      FlMethodCall* call,
                                      gpointer) {
  if (g_strcmp0(fl_method_call_get_name(call), "screenReaderEnabled") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  g_bus_get(G_BUS_TYPE_SESSION, nullptr, accessibility_bus_ready,
            g_object_ref(call));
}

// X11 PRIMARY (and the display backend's equivalent) must stay separate
// from CLIPBOARD. Never block the GTK thread waiting for another owner.
static void terminal_primary_method_call(FlMethodChannel*, FlMethodCall* call,
                                         gpointer data) {
  GtkClipboard* primary = gtk_clipboard_get_for_display(
      gtk_widget_get_display(GTK_WIDGET(data)), GDK_SELECTION_PRIMARY);
  const gchar* method = fl_method_call_get_name(call);
  if (g_strcmp0(method, "read") == 0) {
    gtk_clipboard_request_text(
        primary,
        [](GtkClipboard*, const gchar* text, gpointer pending) {
          g_autoptr(FlMethodCall) request = FL_METHOD_CALL(pending);
          g_autoptr(FlValue) value =
              text != nullptr ? fl_value_new_string(text) : nullptr;
          fl_method_call_respond_success(request, value, nullptr);
        },
        g_object_ref(call));
  } else if (g_strcmp0(method, "write") == 0) {
    FlValue* args = fl_method_call_get_args(call);
    if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_STRING) {
      fl_method_call_respond_error(call, "invalid", "Expected text", nullptr,
                                   nullptr);
      return;
    }
    gtk_clipboard_set_text(primary, fl_value_get_string(args), -1);
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

static void register_terminal_primary(FlView* view) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "alula/terminal_primary", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      channel, terminal_primary_method_call, view, nullptr);
}

// Flutter keyboard events do not follow a native drag into another engine.
static void drag_input_method_call(FlMethodChannel*,
                                   FlMethodCall* call,
                                   gpointer user_data) {
  if (g_strcmp0(fl_method_call_get_name(call), "splitTogglePressed") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  GtkWidget* widget = GTK_WIDGET(user_data);
  GdkWindow* window = gtk_widget_get_window(widget);
  GdkSeat* seat = gdk_display_get_default_seat(gtk_widget_get_display(widget));
  GdkDevice* pointer = seat == nullptr ? nullptr : gdk_seat_get_pointer(seat);
  if (window == nullptr || pointer == nullptr) {
    fl_method_call_respond_success(call, nullptr, nullptr);
    return;
  }
  GdkModifierType modifiers = static_cast<GdkModifierType>(0);
  gdk_device_get_state(pointer, window, nullptr, &modifiers);
  g_autoptr(FlValue) result =
      fl_value_new_bool((modifiers & GDK_MOD1_MASK) != 0);
  fl_method_call_respond_success(call, result, nullptr);
}

// Resolve this engine's own GtkWindow even while another window has focus.
static void register_window_host(FlView* view) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "alula/window_host", FL_METHOD_CODEC(codec));
  auto* reference = new GWeakRef;
  g_weak_ref_init(reference, G_OBJECT(view));
  fl_method_channel_set_method_call_handler(
      channel,
      [](FlMethodChannel*, FlMethodCall* call, gpointer data) {
        if (g_strcmp0(fl_method_call_get_name(call), "getHandle") != 0) {
          fl_method_call_respond_not_implemented(call, nullptr);
          return;
        }
        g_autoptr(GObject) owner =
            G_OBJECT(g_weak_ref_get(static_cast<GWeakRef*>(data)));
        GtkWidget* host =
            owner ? gtk_widget_get_toplevel(GTK_WIDGET(owner)) : nullptr;
        if (!GTK_IS_WINDOW(host) || gtk_widget_in_destruction(host)) {
          fl_method_call_respond_error(call, "window-unavailable",
                                       "No attached host window", nullptr,
                                       nullptr);
          return;
        }
        g_autoptr(FlValue) handle = fl_value_new_int(GPOINTER_TO_SIZE(host));
        fl_method_call_respond_success(call, handle, nullptr);
      },
      reference, [](gpointer data) {
        auto* weak = static_cast<GWeakRef*>(data);
        g_weak_ref_clear(weak);
        delete weak;
      });
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "alula_app");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "alula_app");
  }

  gtk_window_set_default_size(window, 1280, 720);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  RegisterHoldInputChannel(view);
  register_window_host(view);
  RegisterSystemWideKeybindingsChannel(view);
  register_terminal_primary(view);

  g_autoptr(FlStandardMethodCodec) accessibility_codec =
      fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) accessibility_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "alula/accessibility", FL_METHOD_CODEC(accessibility_codec));
  fl_method_channel_set_method_call_handler(
      accessibility_channel, accessibility_method_call, nullptr, nullptr);

  g_autoptr(FlMethodChannel) drag_input_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "alula/drag_input", FL_METHOD_CODEC(accessibility_codec));
  fl_method_channel_set_method_call_handler(
      drag_input_channel, drag_input_method_call, view, nullptr);

  desktop_multi_window_plugin_set_window_created_callback(
      [](FlPluginRegistry* registry) {
        fl_register_plugins(registry);
        RegisterHoldInputChannel(FL_VIEW(registry));
        register_window_host(FL_VIEW(registry));
        register_terminal_primary(FL_VIEW(registry));
        RegisterX11AuxiliaryClose(FL_VIEW(registry));
      });

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);

#ifdef GDK_WINDOWING_X11
  // GTK can leave a GLX context current after drawing an X11 window. Release
  // it before Flutter initializes the next window's EGL compositor on the
  // same GTK thread, where EGL otherwise rejects the context switch.
  g_signal_connect(
      application, "window-added",
      G_CALLBACK(+[](GtkApplication*, GtkWindow* window, gpointer) {
        if (GDK_IS_X11_DISPLAY(gtk_widget_get_display(GTK_WIDGET(window)))) {
          gdk_gl_context_clear_current();
        }
      }),
      nullptr);
#endif
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
