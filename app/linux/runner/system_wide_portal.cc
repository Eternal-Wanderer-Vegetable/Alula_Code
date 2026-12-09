#include "system_wide_portal.h"

#include <gdk/gdk.h>
#include <gio/gio.h>

#include <algorithm>
#include <map>
#include <set>
#include <string>
#include <utility>

namespace {

constexpr char kPortal[] = "org.freedesktop.portal.Desktop";
constexpr char kDesktop[] = "/org/freedesktop/portal/desktop";
constexpr char kShortcuts[] = "org.freedesktop.portal.GlobalShortcuts";
constexpr char kRequest[] = "org.freedesktop.portal.Request";
constexpr char kSession[] = "org.freedesktop.portal.Session";

std::string TriggerFor(int64_t code) {
  const char* name = gdk_keyval_name(gdk_keyval_to_lower(code >> 4));
  if (!name || g_str_has_prefix(name, "0x")) return {};
  std::string trigger;
  if (code & 2) trigger += "CTRL+";
  if (code & 1) trigger += "ALT+";
  if (code & 4) trigger += "SHIFT+";
  if (code & 8) trigger += "LOGO+";
  return trigger + name;
}

void ReportUnavailable(FlMethodCall* call, const char* message) {
  fl_method_call_respond_error(call, "global-shortcuts-portal", message, nullptr,
                               nullptr);
}

}  // namespace

class SystemWidePortal::Session
    : public std::enable_shared_from_this<SystemWidePortal::Session> {
 public:
  Session(FlMethodChannel* channel, std::vector<int64_t> desired,
          FlMethodCall* call)
      : channel_(channel),
        desired_(std::move(desired)),
        call_(FL_METHOD_CALL(g_object_ref(call))),
        cancellable_(g_cancellable_new()) {}

  ~Session() {
    Stop();
    g_clear_object(&bus_);
    g_clear_object(&cancellable_);
  }

  bool CanReuse(const std::vector<int64_t>& desired, bool refresh_layout) const {
    return !stopped_ && !call_ && !session_path_.empty() &&
           desired_ == desired && (refresh_layout || bound_.size() == desired_.size());
  }

  void Report(FlMethodCall* call) const {
    g_autoptr(FlValue) failed = fl_value_new_list();
    for (int64_t code : desired_) {
      if (!bound_.count(code)) fl_value_append_take(failed, fl_value_new_int(code));
    }
    fl_method_call_respond_success(call, failed, nullptr);
  }

  void Start() {
    g_autoptr(GError) error = nullptr;
    g_autofree gchar* address =
        g_dbus_address_get_for_bus_sync(G_BUS_TYPE_SESSION, nullptr, &error);
    if (!address) {
      Fail("Wayland 会话没有可用的 D-Bus 会话总线");
      return;
    }
    // A separate peer registers the workbench desktop ID before its portal
    // calls, and disconnecting it releases outstanding requests and sessions.
    g_dbus_connection_new_for_address(
        address,
        static_cast<GDBusConnectionFlags>(
            G_DBUS_CONNECTION_FLAGS_AUTHENTICATION_CLIENT |
            G_DBUS_CONNECTION_FLAGS_MESSAGE_BUS_CONNECTION),
        nullptr, cancellable_, OnConnected, Retain());
  }

  void Stop() {
    if (stopped_) return;
    stopped_ = true;
    Finish();
    g_cancellable_cancel(cancellable_);
    if (!bus_) return;
    if (response_signal_) g_dbus_connection_signal_unsubscribe(bus_, response_signal_);
    if (activation_signal_) g_dbus_connection_signal_unsubscribe(bus_, activation_signal_);
    if (closed_signal_) g_dbus_connection_signal_unsubscribe(bus_, closed_signal_);
    if (!request_path_.empty()) CloseObject(request_path_, kRequest);
    if (!session_path_.empty()) CloseObject(session_path_, kSession);
    // The close calls above are queued on the same connection and flushed
    // before disconnecting. No callback targets the owning Flutter view.
    g_dbus_connection_flush(bus_, nullptr,
        [](GObject* source, GAsyncResult* result, gpointer) {
          auto* bus = G_DBUS_CONNECTION(source);
          g_dbus_connection_flush_finish(bus, result, nullptr);
          g_dbus_connection_close(bus, nullptr, nullptr, nullptr);
        }, nullptr);
  }

 private:
  using Retained = std::shared_ptr<Session>;

  gpointer Retain() { return new Retained(shared_from_this()); }

  static Retained Take(gpointer pointer) {
    const std::unique_ptr<Retained> retained(static_cast<Retained*>(pointer));
    return *retained;
  }

  static void OnConnected(GObject*, GAsyncResult* async_result, gpointer data) {
    const auto self = Take(data);
    g_autoptr(GError) error = nullptr;
    self->bus_ = g_dbus_connection_new_for_address_finish(async_result, &error);
    if (self->stopped_) {
      if (self->bus_) g_dbus_connection_close(self->bus_, nullptr, nullptr, nullptr);
      return;
    }
    if (!self->bus_) {
      self->Fail("无法连接 Wayland 系统级快捷键门户");
      return;
    }
    g_dbus_connection_set_exit_on_close(self->bus_, FALSE);
    g_dbus_connection_call(
        self->bus_, kPortal, kDesktop, "org.freedesktop.host.portal.Registry",
        "Register", g_variant_new("(s@a{sv})", APPLICATION_ID, Options()),
        G_VARIANT_TYPE_UNIT, G_DBUS_CALL_FLAGS_NONE, 5000, self->cancellable_,
        OnIdentity, self->Retain());
  }

  static void OnIdentity(GObject* source, GAsyncResult* result, gpointer data) {
    const auto self = Take(data);
    g_autoptr(GError) error = nullptr;
    g_autoptr(GVariant) reply = g_dbus_connection_call_finish(
        G_DBUS_CONNECTION(source), result, &error);
    if (self->stopped_) return;
    if (!reply && (g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) ||
                   g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_NAME_HAS_NO_OWNER))) {
      self->Fail("当前 Wayland 会话未提供系统级快捷键门户");
      return;
    }
    if (!reply && !g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD) &&
        !g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_INTERFACE)) {
      self->Fail("桌面门户无法识别 Alula 的应用标识，请检查桌面入口及门户服务");
      return;
    }
    self->Request("CreateSession", "alula_create",
                  g_variant_new("(@a{sv})", Options("alula_create", true)));
  }

  static GVariant* Options(const char* token = nullptr, bool create = false) {
    GVariantBuilder options;
    g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
    if (token) {
      g_variant_builder_add(&options, "{sv}", "handle_token",
                            g_variant_new_string(token));
    }
    if (create) {
      g_variant_builder_add(&options, "{sv}", "session_handle_token",
                            g_variant_new_string("alula_shortcuts"));
    }
    return g_variant_builder_end(&options);
  }

  void Request(const char* method, const char* token, GVariant* parameters) {
    std::string peer(g_dbus_connection_get_unique_name(bus_) + 1);
    std::replace(peer.begin(), peer.end(), '.', '_');
    request_path_ = "/org/freedesktop/portal/desktop/request/" + peer + "/" + token;
    response_signal_ = g_dbus_connection_signal_subscribe(
        bus_, kPortal, kRequest, "Response", request_path_.c_str(), nullptr,
        G_DBUS_SIGNAL_FLAGS_NONE, OnResponse, this, nullptr);
    g_dbus_connection_call(
        bus_, kPortal, kDesktop, kShortcuts, method, parameters,
        G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, 5000, cancellable_,
        [](GObject* source, GAsyncResult* result, gpointer data) {
          const auto self = Take(data);
          g_autoptr(GError) error = nullptr;
          g_autoptr(GVariant) reply = g_dbus_connection_call_finish(
              G_DBUS_CONNECTION(source), result, &error);
          if (!reply && !self->stopped_) {
            self->Fail("当前 Wayland 桌面门户无法创建或绑定系统级快捷键");
          }
        }, Retain());
  }

  static void OnResponse(GDBusConnection*, const gchar*, const gchar*,
                         const gchar*, const gchar*, GVariant* parameters,
                         gpointer data) {
    auto* self = static_cast<Session*>(data);
    g_dbus_connection_signal_unsubscribe(self->bus_, self->response_signal_);
    self->response_signal_ = 0;
    self->request_path_.clear();
    guint32 status;
    g_autoptr(GVariant) results = nullptr;
    g_variant_get(parameters, "(u@a{sv})", &status, &results);
    if (status != 0) {
      self->Fail(status == 1 ? "用户取消了 Wayland 系统级快捷键绑定"
                              : "桌面门户拒绝绑定 Wayland 系统级快捷键");
      return;
    }
    if (self->session_path_.empty()) {
      const char* path = nullptr;
      if ((!g_variant_lookup(results, "session_handle", "&s", &path) &&
           !g_variant_lookup(results, "session_handle", "&o", &path)) ||
          !g_variant_is_object_path(path)) {
        self->Fail("桌面门户未返回有效的快捷键会话");
        return;
      }
      self->session_path_ = path;
      self->Bind();
    } else {
      self->RememberBindings(results);
      self->Finish();
    }
  }

  void Bind() {
    GVariantBuilder shortcuts;
    g_variant_builder_init(&shortcuts, G_VARIANT_TYPE("a(sa{sv})"));
    for (int64_t code : desired_) {
      const auto trigger = TriggerFor(code);
      if (trigger.empty()) continue;
      const auto id = "alula_" + std::to_string(code);
      ids_.emplace(id, code);
      GVariantBuilder properties;
      g_variant_builder_init(&properties, G_VARIANT_TYPE_VARDICT);
      const auto label = "Alula Code (" + trigger + ")";
      g_variant_builder_add(&properties, "{sv}", "description",
                            g_variant_new_string(label.c_str()));
      g_variant_builder_add(&properties, "{sv}", "preferred_trigger",
                            g_variant_new_string(trigger.c_str()));
      g_variant_builder_add(&shortcuts, "(s@a{sv})", id.c_str(),
                            g_variant_builder_end(&properties));
    }
    activation_signal_ = g_dbus_connection_signal_subscribe(
        bus_, kPortal, kShortcuts, nullptr, kDesktop, nullptr,
        G_DBUS_SIGNAL_FLAGS_NONE, OnShortcutSignal, this, nullptr);
    closed_signal_ = g_dbus_connection_signal_subscribe(
        bus_, kPortal, kSession, "Closed", session_path_.c_str(), nullptr,
        G_DBUS_SIGNAL_FLAGS_NONE, OnClosed, this, nullptr);
    Request("BindShortcuts", "alula_bind",
            g_variant_new("(o@a(sa{sv})s@a{sv})", session_path_.c_str(),
                          g_variant_builder_end(&shortcuts), "",
                          Options("alula_bind")));
  }

  void RememberBindings(GVariant* results) {
    g_autoptr(GVariant) shortcuts =
        g_variant_lookup_value(results, "shortcuts", G_VARIANT_TYPE("a(sa{sv})"));
    bound_.clear();
    if (!shortcuts) return;
    GVariantIter iter;
    g_variant_iter_init(&iter, shortcuts);
    while (GVariant* entry = g_variant_iter_next_value(&iter)) {
      g_autoptr(GVariant) binding_entry = entry;
      const char* id;
      g_variant_get_child(binding_entry, 0, "&s", &id);
      const auto binding = ids_.find(id);
      if (binding != ids_.end()) bound_.insert(binding->second);
    }
    g_debug("Wayland shortcuts portal bound %zu of %zu rules",
            bound_.size(), desired_.size());
  }

  static void OnShortcutSignal(GDBusConnection*, const gchar*, const gchar*,
                               const gchar*, const gchar* signal,
                               GVariant* parameters, gpointer data) {
    auto* self = static_cast<Session*>(data);
    if (self->stopped_) return;
    if (g_strcmp0(signal, "Activated") != 0 &&
        g_strcmp0(signal, "Deactivated") != 0) return;
    const char* session = nullptr;
    g_variant_get_child(parameters, 0, "&o", &session);
    if (self->session_path_ != session) return;
    const char* id = nullptr;
    g_variant_get_child(parameters, 1, "&s", &id);
    const auto binding = self->ids_.find(id);
    if (binding == self->ids_.end()) return;
    const int64_t code = binding->second;
    if (g_strcmp0(signal, "Deactivated") == 0) {
      self->pressed_.erase(code);
    } else if (self->bound_.count(code) && self->pressed_.insert(code).second) {
      g_debug("Wayland shortcuts portal activated %s", id);
      g_autoptr(FlValue) value = fl_value_new_int(code);
      fl_method_channel_invoke_method(self->channel_, "trigger", value, nullptr,
                                      nullptr, nullptr);
    }
  }

  static void OnClosed(GDBusConnection*, const gchar*, const gchar*,
                       const gchar*, const gchar*, GVariant*, gpointer data) {
    auto* self = static_cast<Session*>(data);
    if (self->call_) {
      self->Fail("桌面门户关闭了 Wayland 快捷键会话");
    } else {
      g_autoptr(FlValue) reason = fl_value_new_string("桌面门户关闭了 Wayland 快捷键会话");
      fl_method_channel_invoke_method(self->channel_, "invalidated", reason,
                                      nullptr, nullptr, nullptr);
      self->Stop();
    }
  }

  void CloseObject(const std::string& path, const char* interface) {
    g_dbus_connection_call(bus_, kPortal, path.c_str(), interface, "Close",
                           nullptr, nullptr, G_DBUS_CALL_FLAGS_NONE, 1000,
                           nullptr, nullptr, nullptr);
  }

  void Finish() {
    if (!call_) return;
    Report(call_);
    g_clear_object(&call_);
  }

  void Fail(const char* message) {
    if (call_) {
      ReportUnavailable(call_, message);
      g_clear_object(&call_);
    }
    Stop();
  }

  FlMethodChannel* channel_;
  std::vector<int64_t> desired_;
  FlMethodCall* call_;
  GCancellable* cancellable_;
  GDBusConnection* bus_ = nullptr;
  std::string request_path_;
  std::string session_path_;
  guint response_signal_ = 0;
  guint activation_signal_ = 0;
  guint closed_signal_ = 0;
  std::map<std::string, int64_t> ids_;
  std::set<int64_t> bound_;
  std::set<int64_t> pressed_;
  bool stopped_ = false;
};

SystemWidePortal::SystemWidePortal(FlMethodChannel* channel) : channel_(channel) {}

SystemWidePortal::~SystemWidePortal() {
  if (session_) session_->Stop();
}

void SystemWidePortal::Replace(const std::vector<int64_t>& desired,
                               FlMethodCall* call, bool refresh_layout) {
  if (session_ && session_->CanReuse(desired, refresh_layout)) {
    session_->Report(call);
    return;
  }
  if (session_) session_->Stop();
  session_.reset();
  if (desired.empty()) {
    g_autoptr(FlValue) failures = fl_value_new_list();
    fl_method_call_respond_success(call, failures, nullptr);
    return;
  }
  session_ = std::make_shared<Session>(channel_, desired, call);
  session_->Start();
}
