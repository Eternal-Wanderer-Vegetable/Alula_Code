#include "system_wide_keybindings.h"

#include <flutter/standard_method_codec.h>

#include <memory>
#include <variant>

namespace {

// The wire value packs the Win32 modifier mask and virtual key into twelve
// bits. The same number is a legal RegisterHotKey ID for this window.
constexpr int kKeyMask = 0xff;
constexpr int kModifierMask = MOD_ALT | MOD_CONTROL | MOD_SHIFT | MOD_WIN;

}  // namespace

WindowsSystemWideKeybindings::WindowsSystemWideKeybindings(
    HWND window, flutter::BinaryMessenger* messenger)
    : window_(window),
      channel_(messenger, "alula/system_wide_keybindings",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "sync") {
      Sync(call.arguments(), *result);
    } else {
      result->NotImplemented();
    }
  });
}

WindowsSystemWideKeybindings::~WindowsSystemWideKeybindings() {
  channel_.SetMethodCallHandler(nullptr);
  for (int id : registered_) {
    UnregisterHotKey(window_, id);
  }
}

void WindowsSystemWideKeybindings::Sync(
    const flutter::EncodableValue* arguments,
    flutter::MethodResult<flutter::EncodableValue>& result) {
  const auto* shortcuts = std::get_if<flutter::EncodableList>(arguments);
  if (!shortcuts) {
    result.Error("invalid-shortcuts", "Expected a list of shortcuts");
    return;
  }
  std::set<int> desired;
  for (const auto& item : *shortcuts) {
    const auto* code = std::get_if<int32_t>(&item);
    if (!code || *code <= 0 || (*code & kKeyMask) == 0 ||
        (*code >> 8) > kModifierMask) {
      result.Error("invalid-shortcut", "Invalid Windows hotkey");
      return;
    }
    desired.insert(*code);
  }
  for (auto it = registered_.begin(); it != registered_.end();) {
    if (desired.count(*it)) {
      ++it;
    } else {
      UnregisterHotKey(window_, *it);
      it = registered_.erase(it);
    }
  }
  flutter::EncodableList failures;
  for (int code : desired) {
    if (registered_.count(code)) {
      continue;
    }
    if (RegisterHotKey(window_, code, (code >> 8) | MOD_NOREPEAT,
                       code & kKeyMask)) {
      registered_.insert(code);
    } else {
      failures.emplace_back(code);
    }
  }
  result.Success(flutter::EncodableValue(failures));
}

bool WindowsSystemWideKeybindings::HandleHotkey(WPARAM id, LPARAM keys) {
  const int code = ((LOWORD(keys) & kModifierMask) << 8) | HIWORD(keys);
  if (id != static_cast<WPARAM>(code) || !registered_.count(code)) {
    return false;
  }
  channel_.InvokeMethod("trigger",
                        std::make_unique<flutter::EncodableValue>(code));
  return true;
}
