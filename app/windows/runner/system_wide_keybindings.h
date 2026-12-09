#ifndef RUNNER_SYSTEM_WIDE_KEYBINDINGS_H_
#define RUNNER_SYSTEM_WIDE_KEYBINDINGS_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <set>

class WindowsSystemWideKeybindings {
 public:
  WindowsSystemWideKeybindings(HWND window, flutter::BinaryMessenger* messenger);
  ~WindowsSystemWideKeybindings();

  bool HandleHotkey(WPARAM id, LPARAM keys);

 private:
  void Sync(const flutter::EncodableValue* arguments,
            flutter::MethodResult<flutter::EncodableValue>& result);

  HWND window_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  std::set<int> registered_;
};

#endif  // RUNNER_SYSTEM_WIDE_KEYBINDINGS_H_
