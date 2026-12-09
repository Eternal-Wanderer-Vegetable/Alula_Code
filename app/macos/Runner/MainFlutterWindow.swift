import Cocoa
import FlutterMacOS
import desktop_multi_window

class MainFlutterWindow: NSWindow {
  private var systemWideShortcuts: SystemWideMacOSShortcuts?
  private var systemWideChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    installSystemWideShortcuts(flutterViewController.engine.binaryMessenger)
    let dragInput = FlutterMethodChannel(
      name: "alula/drag_input",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    dragInput.setMethodCallHandler { call, result in
      guard call.method == "splitTogglePressed" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(NSEvent.modifierFlags.contains(.shift))
    }
    FlutterMultiWindowPlugin.setOnWindowCreatedCallback { controller in
      RegisterGeneratedPlugins(registry: controller)
    }

    super.awakeFromNib()
  }

  override func close() {
    systemWideChannel?.setMethodCallHandler(nil)
    systemWideShortcuts?.stop()
    systemWideChannel = nil
    systemWideShortcuts = nil
    super.close()
  }

  private func installSystemWideShortcuts(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "alula/system_wide_keybindings", binaryMessenger: messenger)
    let shortcuts = SystemWideMacOSShortcuts { [weak channel] code in
      channel?.invokeMethod("trigger", arguments: code)
    }
    channel.setMethodCallHandler { [weak shortcuts] call, result in
      guard call.method == "sync", let shortcuts else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let codes = call.arguments as? [Int],
            codes.allSatisfy({ $0 >= 0 && $0 <= 0xfff && ($0 & 0xff) <= 0x7f }) else {
        result(FlutterError(code: "invalid-shortcuts",
                            message: "Expected macOS virtual key combinations", details: nil))
        return
      }
      result(shortcuts.replace(Set(codes)))
    }
    systemWideChannel = channel
    systemWideShortcuts = shortcuts
  }
}
