import Cocoa
import FlutterMacOS
import desktop_multi_window

// Resolve the window attached to this engine, including hidden auxiliary windows.
@MainActor
private func registerWindowHost(_ controller: FlutterViewController) {
  let channel = FlutterMethodChannel(
    name: "alula/window_host", binaryMessenger: controller.engine.binaryMessenger)
  channel.setMethodCallHandler { [weak controller] call, result in
    guard call.method == "getHandle" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let controller, controller.isViewLoaded, let window = controller.view.window else {
      result(FlutterError(code: "window-unavailable", message: "No attached host window", details: nil))
      return
    }
    result(Int(bitPattern: Unmanaged.passUnretained(window).toOpaque()))
  }
}

class MainFlutterWindow: NSWindow {
  private var systemWideShortcuts: SystemWideMacOSShortcuts?
  private var systemWideChannel: FlutterMethodChannel?
  private var contrastChannel: FlutterEventChannel?
  private let contrastEvents = SystemContrastEvents()

  override func awakeFromNib() {
    let flutterViewController: FlutterViewController
    #if arch(x86_64)
    if CommandLine.arguments.dropFirst().first == "--offline-resource-probe",
       ProcessInfo.processInfo.environment["ALULA_OFFLINE_PROBE_RENDERER"] == "skia" {
      flutterViewController = FlutterViewController(project: OfflineResourceDartProject())
    } else {
      flutterViewController = FlutterViewController()
    }
    #else
    flutterViewController = FlutterViewController()
    #endif
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    registerWindowHost(flutterViewController)
    installSystemWideShortcuts(flutterViewController.engine.binaryMessenger)
    let contrast = FlutterEventChannel(
      name: "alula/macos_high_contrast",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    contrast.setStreamHandler(contrastEvents)
    contrastChannel = contrast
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
      registerWindowHost(controller)
    }

    super.awakeFromNib()
  }

  override func close() {
    systemWideChannel?.setMethodCallHandler(nil)
    systemWideShortcuts?.stop()
    systemWideChannel = nil
    systemWideShortcuts = nil
    contrastEvents.stop()
    contrastChannel?.setStreamHandler(nil)
    contrastChannel = nil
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

#if arch(x86_64)
private final class OfflineResourceDartProject: FlutterDartProject {
  // Flutter 3.47.8 consults this Objective-C getter when starting the engine.
  // Keep the signed bundle intact when retrying an Intel runner's image capture.
  @objc var enableImpeller: Bool { false }
}
#endif

private final class SystemContrastEvents: NSObject, FlutterStreamHandler {
  private let workspace = NSWorkspace.shared
  private var observer: NSObjectProtocol?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    stop()
    observer = workspace.notificationCenter.addObserver(
      forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
      object: workspace, queue: .main
    ) { [weak self] _ in
      self?.send(to: events)
    }
    send(to: events)
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stop()
    return nil
  }

  private func send(to events: FlutterEventSink) {
    events(workspace.accessibilityDisplayShouldIncreaseContrast
      || workspace.accessibilityDisplayShouldInvertColors)
  }

  func stop() {
    if let observer {
      workspace.notificationCenter.removeObserver(observer)
      self.observer = nil
    }
  }

  deinit {
    stop()
  }
}
