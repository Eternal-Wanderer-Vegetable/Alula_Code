#include "system_wide_keybindings.h"

#include <gtk/gtk.h>
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include <memory>
#include <set>

#include "system_wide_portal.h"
#include "system_wide_x11.h"

namespace {

bool UsesWayland(GdkDisplay* display) {
  if (g_strcmp0(g_getenv("XDG_SESSION_TYPE"), "wayland") == 0) return true;
#ifdef GDK_WINDOWING_WAYLAND
  return GDK_IS_WAYLAND_DISPLAY(display);
#else
  return false;
#endif
}

class RegistrationChannel {
 public:
  explicit RegistrationChannel(FlView* view) {
    g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
    channel_ = fl_method_channel_new(
        fl_engine_get_binary_messenger(fl_view_get_engine(view)),
        "alula/system_wide_keybindings", FL_METHOD_CODEC(codec));
    auto* display = gtk_widget_get_display(GTK_WIDGET(view));
    if (UsesWayland(display)) {
      portal_ = std::make_unique<SystemWidePortal>(channel_);
    } else {
      x11_ = std::make_unique<SystemWideX11>(display, [this](int64_t code) {
        g_autoptr(FlValue) value = fl_value_new_int(code);
        fl_method_channel_invoke_method(channel_, "trigger", value, nullptr,
                                        nullptr, nullptr);
      });
    }
    fl_method_channel_set_method_call_handler(channel_, OnCall, this, nullptr);
  }

  ~RegistrationChannel() {
    fl_method_channel_set_method_call_handler(channel_, nullptr, nullptr, nullptr);
    portal_.reset();
    x11_.reset();
    g_object_unref(channel_);
  }

 private:
  static void OnCall(FlMethodChannel*, FlMethodCall* call, gpointer data) {
    auto* self = static_cast<RegistrationChannel*>(data);
    const char* method = fl_method_call_get_name(call);
    const bool refresh_layout = g_strcmp0(method, "refreshLayout") == 0;
    if (!refresh_layout && g_strcmp0(method, "sync") != 0) {
      fl_method_call_respond_not_implemented(call, nullptr);
      return;
    }
    auto* arguments = fl_method_call_get_args(call);
    if (fl_value_get_type(arguments) != FL_VALUE_TYPE_LIST) {
      fl_method_call_respond_error(call, "invalid-shortcuts", "Expected a list",
                                   nullptr, nullptr);
      return;
    }
    std::vector<int64_t> desired;
    std::set<int64_t> seen;
    for (size_t i = 0; i < fl_value_get_length(arguments); ++i) {
      FlValue* entry = fl_value_get_list_value(arguments, i);
      if (fl_value_get_type(entry) != FL_VALUE_TYPE_INT) {
        fl_method_call_respond_error(call, "invalid-shortcut",
                                     "Expected an integer code", nullptr, nullptr);
        return;
      }
      const int64_t code = fl_value_get_int(entry);
      const int64_t keysym = code >> 4;
      if (keysym <= 0 || keysym > G_MAXUINT32) {
        fl_method_call_respond_error(call, "invalid-shortcut",
                                     "Invalid Linux keysym", nullptr, nullptr);
        return;
      }
      if (seen.insert(code).second) desired.push_back(code);
    }
    if (self->portal_) {
      self->portal_->Replace(desired, call, refresh_layout);
      return;
    }
    if (!self->x11_->available() && !desired.empty()) {
      fl_method_call_respond_error(call, "unsupported-session",
          "当前 Linux 桌面会话无法注册系统级快捷键", nullptr, nullptr);
      return;
    }
    g_autoptr(FlValue) failures = fl_value_new_list();
    for (auto code : self->x11_->Replace(desired)) {
      fl_value_append_take(failures, fl_value_new_int(code));
    }
    fl_method_call_respond_success(call, failures, nullptr);
  }

  FlMethodChannel* channel_ = nullptr;
  std::unique_ptr<SystemWideX11> x11_;
  std::unique_ptr<SystemWidePortal> portal_;
};

}  // namespace

void RegisterSystemWideKeybindingsChannel(FlView* view) {
  g_object_set_data_full(
      G_OBJECT(view), "alula-system-wide-keybindings",
      new RegistrationChannel(view),
      [](gpointer data) { delete static_cast<RegistrationChannel*>(data); });
}
