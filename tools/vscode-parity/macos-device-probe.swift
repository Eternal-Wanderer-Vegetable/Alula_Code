// macOS 实机窗口与退出观察 helper（Issue #27）。
//
// 编译：
//   swiftc -O -framework AppKit -framework CoreGraphics \
//     tools/vscode-parity/macos-device-probe.swift -o /tmp/alula-macos-device-probe
//
// 用法：
//   alula-macos-device-probe --snapshot <pid>
//   alula-macos-device-probe --quit <pid> <budgetSeconds>
//   alula-macos-device-probe --quit <pid> <budgetSeconds> --no-terminate
//
// 输出一个 JSON 对象：窗口数量/几何、是否实际发送终止请求、观察窗内应用是否退出。
// 判定与 docs/plans/macos-native-quit-diagnostics.md 一致：应用仍存活即失败；
// wrapper 的退出码不能替代应用状态。

import AppKit
import CoreGraphics
import Darwin
import Foundation

func windows(for pid: Int32) -> [[String: Any]] {
  (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
    as? [[String: Any]] ?? [])
    .filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid }
}

func windowRecords(_ list: [[String: Any]]) -> [[String: Any]] {
  list.map { window in
    let bounds = window[kCGWindowBounds as String] as? [String: Any] ?? [:]
    return [
      "layer": window[kCGWindowLayer as String] as? Int ?? -1,
      "x": bounds["X"] ?? 0,
      "y": bounds["Y"] ?? 0,
      "width": bounds["Width"] ?? 0,
      "height": bounds["Height"] ?? 0,
    ]
  }
}

func emit(_ payload: [String: Any], status: Int32) -> Never {
  let data = try! JSONSerialization.data(
    withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
  FileHandle.standardOutput.write(data)
  FileHandle.standardOutput.write("\n".data(using: .utf8)!)
  exit(status)
}

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
  FileHandle.standardError.write("usage: macos-device-probe --snapshot <pid> | --quit <pid> <seconds> [--no-terminate]\n".data(using: .utf8)!)
  exit(2)
}
guard let pid = Int32(arguments[2]) else { exit(2) }

if arguments[1] == "--snapshot" {
  emit([
    "pid": Int(pid),
    "windows": windowRecords(windows(for: pid)),
    "active": NSRunningApplication(processIdentifier: pid)?.isActive ?? false,
  ], status: 0)
}

guard arguments[1] == "--quit", arguments.count >= 4, let budget = Double(arguments[3]),
      budget > 0, budget <= 120 else { exit(2) }
let terminate = !arguments.contains("--no-terminate")
let start = Date()
var before: [[String: Any]] = []
while Date().timeIntervalSince(start) < budget {
  before = windows(for: pid)
  if !before.isEmpty { break }
  usleep(200_000)
}
let app = NSRunningApplication(processIdentifier: pid)
var terminateSent = false
if terminate, !before.isEmpty, let app {
  terminateSent = app.terminate()
}
var terminated = false
if terminate {
  let deadline = Date().addingTimeInterval(budget)
  while Date() < deadline {
    if kill(pid, 0) != 0 {
      terminated = true
      break
    }
    usleep(100_000)
  }
}
emit([
  "pid": Int(pid),
  "windowCountBefore": before.count,
  "windowsBefore": windowRecords(before),
  "terminateRequested": terminateSent,
  "appTerminated": terminated,
  "observationWindowMs": Int(budget * 1000),
  "windowCountAfter": windows(for: pid).count,
  "windowsAfter": windowRecords(windows(for: pid)),
], status: terminated || !terminate ? 0 : 1)
