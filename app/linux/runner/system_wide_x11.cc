#include "system_wide_x11.h"

#if defined(GDK_WINDOWING_X11) && defined(ALULA_X11_HOLD_INPUT)
#include <X11/XKBlib.h>
#include <X11/keysym.h>
#include <gdk/gdkx.h>

#include <algorithm>
#include <map>
#include <set>
#include <utility>

class SystemWideX11::Registrations {
 public:
  Registrations(GdkDisplay* display, std::function<void(int64_t)> trigger)
      : gdk_display_(display),
        display_(gdk_x11_display_get_xdisplay(display)),
        root_(DefaultRootWindow(display_)),
        trigger_(std::move(trigger)) {}

  ~Registrations() { Replace({}); }

  std::vector<int64_t> Replace(const std::vector<int64_t>& desired) {
    if (desired.empty() && grabs_.empty()) return {};
    const unsigned int ignored =
        LockMask | XkbKeysymToModifiers(display_, XK_Num_Lock) |
        XkbKeysymToModifiers(display_, XK_Scroll_Lock);
    GdkKeymap* keymap = gdk_keymap_get_for_display(gdk_display_);
    GdkModifierType super = GDK_SUPER_MASK;
    gdk_keymap_map_virtual_modifiers(keymap, &super);

    XkbStateRec state{};
    XkbGetState(display_, XkbUseCoreKbd, &state);
    std::map<int64_t, Grab> next;
    std::set<std::pair<int, unsigned int>> claimed;
    std::vector<int64_t> failed;
    for (int64_t code : desired) {
      const int keycode = ResolveKeycode(keymap, code >> 4, state.group);
      const unsigned int modifiers =
          ((code & 1) ? Mod1Mask : 0) | ((code & 2) ? ControlMask : 0) |
          ((code & 4) ? ShiftMask : 0) | ((code & 8) ? (super & 0xff) : 0);
      if (!keycode || ((code & 8) && !(super & 0xff)) ||
          !claimed.emplace(keycode, modifiers).second) {
        failed.push_back(code);
        continue;
      }
      next.emplace(code, Grab{keycode, modifiers, ignored & ~modifiers});
    }
    for (auto it = grabs_.begin(); it != grabs_.end();) {
      const auto wanted = next.find(it->first);
      if (wanted != next.end() && wanted->second == it->second) {
        ++it;
      } else {
        Ungrab(it->second);
        it = grabs_.erase(it);
      }
    }
    for (const auto& entry : next) {
      const auto code = entry.first;
      const auto& grab = entry.second;
      if (grabs_.count(code)) continue;
      gdk_x11_display_error_trap_push(gdk_display_);
      ForLockMasks(grab, [&](unsigned int modifiers) {
        XGrabKey(display_, grab.keycode, modifiers, root_, False, GrabModeAsync,
                 GrabModeAsync);
      });
      if (gdk_x11_display_error_trap_pop(gdk_display_) != 0) {
        Ungrab(grab);
        failed.push_back(code);
      } else {
        grabs_.emplace(code, grab);
      }
    }
    if (!grabs_.empty() && !filter_added_) {
      gdk_window_add_filter(nullptr, Filter, this);
      filter_added_ = true;
    } else if (grabs_.empty() && filter_added_) {
      gdk_window_remove_filter(nullptr, Filter, this);
      filter_added_ = false;
      held_.clear();
    }
    XFlush(display_);
    return failed;
  }

 private:
  struct Grab {
    int keycode;
    unsigned int modifiers;
    unsigned int ignored;
    bool operator==(const Grab& other) const {
      return keycode == other.keycode && modifiers == other.modifiers &&
             ignored == other.ignored;
    }
  };

  static int ResolveKeycode(GdkKeymap* keymap, guint keysym, int group) {
    GdkKeymapKey* raw_entries = nullptr;
    int count = 0;
    if (!gdk_keymap_get_entries_for_keyval(
            keymap, gdk_keyval_to_lower(keysym), &raw_entries, &count)) {
      return 0;
    }
    g_autofree GdkKeymapKey* entries = raw_entries;
    int keycode = 0;
    int level = G_MAXINT;
    for (int i = 0; i < count; ++i) {
      if (entries[i].group == group && entries[i].level < level) {
        keycode = entries[i].keycode;
        level = entries[i].level;
      }
    }
    return keycode;
  }

  template <class Apply>
  static void ForLockMasks(const Grab& grab, Apply apply) {
    unsigned int mask = grab.ignored;
    for (;;) {
      apply(grab.modifiers | mask);
      if (!mask) return;
      mask = (mask - 1) & grab.ignored;
    }
  }

  void Ungrab(const Grab& grab) {
    ForLockMasks(grab, [&](unsigned int modifiers) {
      XUngrabKey(display_, grab.keycode, modifiers, root_);
    });
    held_.erase(grab.keycode);
  }

  static GdkFilterReturn Filter(GdkXEvent* raw, GdkEvent*, gpointer data) {
    auto* self = static_cast<Registrations*>(data);
    const auto* event = static_cast<const XEvent*>(raw);
    if ((event->type != KeyPress && event->type != KeyRelease) ||
        event->xkey.window != self->root_ ||
        event->xkey.display != self->display_) {
      return GDK_FILTER_CONTINUE;
    }
    const auto& key = event->xkey;
    if (event->type == KeyRelease) {
      if (!self->held_.count(key.keycode)) return GDK_FILTER_CONTINUE;
      if (XEventsQueued(self->display_, QueuedAfterReading) > 0) {
        XEvent next;
        XPeekEvent(self->display_, &next);
        if (next.type == KeyPress && next.xkey.time == key.time &&
            next.xkey.keycode == key.keycode) {
          return GDK_FILTER_REMOVE;
        }
      }
      self->held_.erase(key.keycode);
      return GDK_FILTER_REMOVE;
    }
    for (const auto& entry : self->grabs_) {
      const auto code = entry.first;
      const auto& grab = entry.second;
      if (grab.keycode == static_cast<int>(key.keycode) &&
          (key.state & 0xff & ~grab.ignored) == grab.modifiers) {
        if (self->held_.insert(key.keycode).second) self->trigger_(code);
        return GDK_FILTER_REMOVE;
      }
    }
    return GDK_FILTER_CONTINUE;
  }

  GdkDisplay* gdk_display_;
  Display* display_;
  Window root_;
  std::function<void(int64_t)> trigger_;
  std::map<int64_t, Grab> grabs_;
  std::set<unsigned int> held_;
  bool filter_added_ = false;
};
#else
class SystemWideX11::Registrations {};
#endif

SystemWideX11::SystemWideX11(GdkDisplay* display,
                             std::function<void(int64_t)> trigger) {
#if defined(GDK_WINDOWING_X11) && defined(ALULA_X11_HOLD_INPUT)
  if (GDK_IS_X11_DISPLAY(display)) {
    registrations_ = std::make_unique<Registrations>(display, std::move(trigger));
  }
#else
  (void)display;
  (void)trigger;
#endif
}

SystemWideX11::~SystemWideX11() = default;

bool SystemWideX11::available() const { return registrations_ != nullptr; }

std::vector<int64_t> SystemWideX11::Replace(
    const std::vector<int64_t>& desired) {
#if defined(GDK_WINDOWING_X11) && defined(ALULA_X11_HOLD_INPUT)
  if (registrations_) return registrations_->Replace(desired);
#endif
  return desired;
}
