import AppKit
import ApplicationServices
import Carbon
import Foundation

private let f7 = 0xd00 | Int(kVK_F7)
private let f8 = 0xd00 | Int(kVK_F8)
private let f10 = 0xd00 | Int(kVK_F10)
private let f11 = 0xd00 | Int(kVK_F11)

private func require(_ condition: Bool, _ message: String) throws {
  if !condition {
    throw NSError(domain: "AlulaMacOSShortcuts", code: 1,
                  userInfo: [NSLocalizedDescriptionKey: message])
  }
}

@MainActor
private func pump(_ seconds: TimeInterval) {
  let end = Date(timeIntervalSinceNow: seconds)
  while Date() < end {
    if let event = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) {
      NSApp.sendEvent(event)
    } else {
      break
    }
  }
}

@MainActor
private func waitFor(_ label: String, seconds: TimeInterval = 12,
                     _ condition: () -> Bool) throws {
  let end = Date(timeIntervalSinceNow: seconds)
  while Date() < end {
    if condition() { return }
    pump(0.05)
  }
  try require(condition(), "Timed out: \(label)")
}

private func sendCarbonEvent(code: Int, kind: Int) throws {
  var event: EventRef?
  let creation = CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind),
                             GetCurrentEventTime(), 0, &event)
  try require(creation == noErr && event != nil, "Could not create a Carbon event")
  guard let event else { return }
  defer { ReleaseEvent(event) }
  var id = EventHotKeyID(signature: SystemWideMacOSShortcuts.signature, id: UInt32(code))
  let parameter = SetEventParameter(
    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
    MemoryLayout<EventHotKeyID>.size, &id)
  try require(parameter == noErr, "Could not set the Carbon event identifier")
  try require(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr,
              "The production Carbon event handler did not accept the fixture event")
}

private func postKeyboard(_ key: Int) throws {
  let source = CGEventSource(stateID: .hidSystemState)
  let modifiers: [(Int, CGEventFlags)] = [
    (Int(kVK_Command), .maskCommand),
    (Int(kVK_Option), .maskAlternate),
    (Int(kVK_Shift), .maskShift),
  ]
  var flags = CGEventFlags()
  func post(_ code: Int, down: Bool) throws {
    guard let event = CGEvent(keyboardEventSource: source,
                              virtualKey: CGKeyCode(code), keyDown: down) else {
      try require(false, "Could not create a macOS keyboard event")
      return
    }
    event.flags = flags
    event.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.025)
  }
  for (code, flag) in modifiers {
    flags.insert(flag)
    try post(code, down: true)
  }
  try post(key, down: true)
  try post(key, down: false)
  for (code, flag) in modifiers.reversed() {
    flags.remove(flag)
    try post(code, down: false)
  }
}

@MainActor
private func activateFixture(_ window: NSWindow) throws -> pid_t {
  window.makeKeyAndOrderFront(nil)
  let fixturePID = NSRunningApplication.current.processIdentifier
  if #available(macOS 14.0, *) {
    NSApp.activate()
  } else {
    NSApp.activate(ignoringOtherApps: true)
  }
  if (try? waitFor("focus on the external fixture", seconds: 3, {
    NSWorkspace.shared.frontmostApplication?.processIdentifier == fixturePID
  })) != nil {
    return fixturePID
  }
  guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
    throw NSError(domain: "AlulaMacOSShortcuts", code: 1,
                  userInfo: [NSLocalizedDescriptionKey: "No external application can take focus"])
  }
  _ = finder.activate(options: [.activateIgnoringOtherApps])
  try waitFor("focus on Finder", seconds: 4) {
    NSWorkspace.shared.frontmostApplication?.processIdentifier == finder.processIdentifier
  }
  return finder.processIdentifier
}

private func writeJSON(_ value: Any, to path: URL, comment: String = "") throws {
  let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
  try (Data(comment.utf8) + data).write(to: path, options: .atomic)
}

private func recentFiles(_ history: URL) -> [String] {
  guard let data = try? Data(contentsOf: history),
        let journal = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
        let payload = journal["payload"] as? [String: Any] else {
    return []
  }
  return payload["files"] as? [String] ?? []
}

private func beginApp(_ exe: URL, in home: URL, label: String) throws -> Process {
  let process = Process()
  var environment = ProcessInfo.processInfo.environment
  environment["HOME"] = home.path
  environment.removeValue(forKey: "ALULA_WORKBENCH_WINDOW_OPEN")
  process.environment = environment
  process.executableURL = exe
  process.currentDirectoryURL = exe.deletingLastPathComponent()
  let log = home.appendingPathComponent(label + ".log")
  _ = FileManager.default.createFile(atPath: log.path, contents: nil)
  let output = try FileHandle(forWritingTo: log)
  process.standardOutput = output
  process.standardError = output
  try process.run()
  try output.close()
  return process
}

@MainActor
private func run(_ exe: URL, in home: URL) throws {
  let app = NSApplication.shared
  app.setActivationPolicy(.regular)
  app.finishLaunching()
  let window = NSWindow(contentRect: NSRect(x: 90, y: 90, width: 350, height: 180),
                        styleMask: [.titled], backing: .buffered, defer: false)
  window.title = "Alula system-wide shortcut fixture"

  var deliveries: [Int] = []
  let external = SystemWideMacOSShortcuts { deliveries.append($0) }
  var held: Set<Int> = [f10, f11]
  try require(external.replace(held).isEmpty, "Could not reserve the fixture's global shortcuts")
  defer { external.stop() }

  for kind in [kEventHotKeyPressed, kEventHotKeyPressed, kEventHotKeyReleased] {
    try sendCarbonEvent(code: f11, kind: Int(kind))
  }
  try require(deliveries == [f11], "Carbon event handler duplicated the press")
  print("Production Carbon handler received one press and cleared its release.")

  let canPostKeyboard = CGPreflightPostEventAccess()
  var keyboardRoute = false
  if canPostKeyboard {
    try postKeyboard(Int(kVK_F11))
    keyboardRoute = (try? waitFor("neutral global input", seconds: 2) {
      deliveries.count >= 2
    }) != nil
  }
  print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString), " +
        "keyboard posting permitted: \(canPostKeyboard), " +
        "foreground before launch: \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"), " +
        "global keyboard delivery: \(keyboardRoute)")

  let config = home.appendingPathComponent(".alula", isDirectory: true)
  try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
  let keybindings = config.appendingPathComponent("keybindings.json")
  let history = config.appendingPathComponent("session.json.recent-history")
  try writeJSON(["window.openFilesInNewWindow": "off",
                 "security.workspace.trust.untrustedFiles": "open"],
                to: config.appendingPathComponent("settings.json"))
  let first = home.appendingPathComponent("first.txt")
  let duplicate = home.appendingPathComponent("duplicate.txt")
  let second = home.appendingPathComponent("second.txt")
  for file in [first, duplicate, second] {
    try Data("fixture\n".utf8).write(to: file)
  }
  func binding(_ key: String, _ file: URL) -> [String: Any] {
    ["key": "cmd+alt+shift+" + key, "command": "file.openRecent",
     "when": "editorTextFocus && fixtureNever",
     "args": ["path": file.path, "kind": "file"], "systemWide": true]
  }
  let quitRule: [String: Any] = [
    "key": "cmd+alt+shift+f7", "command": "workbench.action.quit", "systemWide": true,
  ]
  let rules: [[String: Any]] = [
    binding("f8", first), binding("f8", duplicate), binding("f10", second),
    quitRule,
  ]
  try writeJSON(rules, to: keybindings)
  func occupied(_ code: Int) -> Bool {
    let failed = external.replace(held.union([code]))
    _ = external.replace(held)
    return failed.contains(code)
  }

  let process = try beginApp(exe, in: home, label: "runner")
  defer { if process.isRunning { process.terminate() } }
  try waitFor("Alula app launch", seconds: 20) {
    NSRunningApplication(processIdentifier: process.processIdentifier)?.isFinishedLaunching == true
  }
  pump(0.8)
  try waitFor("app-owned Cmd+Option+Shift+F8") { occupied(f8) }
  let runnerLog = home.appendingPathComponent("runner.log")
  try waitFor("the app reported the fixture's F10 conflict") {
    (try? String(contentsOf: runnerLog, encoding: .utf8))?.contains(
      "shortcut \(f10) registration returned OSStatus \(eventHotKeyExistsErr)") == true
  }
  if keyboardRoute {
    let foregroundPID = try activateFixture(window)
    try postKeyboard(Int(kVK_F8))
    try waitFor("background original args") { recentFiles(history).contains(first.path) }
    try require(!recentFiles(history).contains(duplicate.path), "The duplicate rule won")
    try require(NSWorkspace.shared.frontmostApplication?.processIdentifier == foregroundPID,
                "The global callback activated the workbench")
    try postKeyboard(Int(kVK_F10))
    pump(0.35)
    try require(!recentFiles(history).contains(second.path), "The occupied shortcut dispatched")
    print("Native Cmd+Option input preserved first-rule args and the external foreground.")
  }

  held.remove(f10)
  try require(external.replace(held).isEmpty, "The fixture could not release F10")
  try writeJSON(rules, to: keybindings, comment: "// Retry after the other owner releases F10.\n")
  pump(1)
  try waitFor("the app registered F10 after release") { occupied(f10) }
  if keyboardRoute {
    try postKeyboard(Int(kVK_F10))
    try waitFor("the reloaded shortcut dispatched") { recentFiles(history).contains(second.path) }
  }
  try writeJSON([quitRule], to: keybindings)
  try waitFor("the app released deleted bindings", seconds: 20) { !occupied(f8) && !occupied(f10) }
  try require(occupied(f7), "Deleting the file bindings removed the unrelated quit shortcut")
  if keyboardRoute {
    _ = try activateFixture(window)
    try postKeyboard(Int(kVK_F7))
  } else {
    _ = NSRunningApplication(processIdentifier: process.processIdentifier)?.terminate()
  }
  try waitFor("app quit", seconds: 20) { !process.isRunning }
  try require(process.terminationStatus == 0 && !occupied(f7), "App exit did not release the key")
  print("Release runner passed native conflict, reload, deletion and graceful exit.")

  try writeJSON(rules, to: keybindings)
  let restarted = try beginApp(exe, in: home, label: "runner-restarted")
  defer { if restarted.isRunning { restarted.terminate() } }
  try waitFor("Alula app restart", seconds: 20) {
    NSRunningApplication(processIdentifier: restarted.processIdentifier)?.isFinishedLaunching == true
  }
  pump(0.8)
  try waitFor("restarted app registered F8") { occupied(f8) }
  _ = NSRunningApplication(processIdentifier: restarted.processIdentifier)?.terminate()
  try waitFor("restarted app exited", seconds: 20) { !restarted.isRunning }
  try require(restarted.terminationStatus == 0 && !occupied(f8), "Restarted app leaked a key")
  print("The restarted Release runner reacquired and released its native registration.")
}

@main
enum Main {
  @MainActor
  static func main() {
    do {
      let args = CommandLine.arguments
      try require(args.count == 3, "Pass the Release executable and evidence directory")
      let home = URL(fileURLWithPath: args[2], isDirectory: true)
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
      try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
      try run(URL(fileURLWithPath: args[1]).standardizedFileURL, in: home)
    } catch {
      FileHandle.standardError.write(Data("macOS shortcut probe: \(error.localizedDescription)\n".utf8))
      exit(1)
    }
  }
}
