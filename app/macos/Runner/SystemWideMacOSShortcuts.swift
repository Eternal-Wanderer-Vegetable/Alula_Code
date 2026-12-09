import Carbon
import Foundation

/// Owns the hotkeys registered by one workbench. Carbon delivers only the
/// registered combinations to this application event target.
final class SystemWideMacOSShortcuts {
  static let signature: OSType = 0x414c554c  // ALUL

  private let activate: (Int) -> Void
  private var handler: EventHandlerRef?
  private var registered: [Int: EventHotKeyRef] = [:]
  private var pressed: Set<Int> = []

  init(activate: @escaping (Int) -> Void) {
    self.activate = activate
  }

  deinit {
    stop()
  }

  func replace(_ desired: Set<Int>) -> [Int] {
    for code in registered.keys.filter({ !desired.contains($0) }) {
      if let hotKey = registered.removeValue(forKey: code) {
        UnregisterEventHotKey(hotKey)
      }
      pressed.remove(code)
    }
    guard !desired.isEmpty else {
      removeHandler()
      return []
    }
    guard installHandler() else {
      return desired.sorted()
    }

    var failed: [Int] = []
    for code in desired.sorted() where registered[code] == nil {
      var modifiers: UInt32 = 0
      if code & 0x100 != 0 { modifiers |= UInt32(optionKey) }
      if code & 0x200 != 0 { modifiers |= UInt32(controlKey) }
      if code & 0x400 != 0 { modifiers |= UInt32(shiftKey) }
      if code & 0x800 != 0 { modifiers |= UInt32(cmdKey) }
      let id = EventHotKeyID(signature: Self.signature, id: UInt32(code))
      var hotKey: EventHotKeyRef?
      let status = RegisterEventHotKey(
        UInt32(code & 0xff), modifiers, id, GetApplicationEventTarget(),
        OptionBits(kEventHotKeyExclusive), &hotKey)
      if status == noErr, let hotKey {
        registered[code] = hotKey
      } else {
        NSLog("Alula system-wide shortcut \(code) registration returned OSStatus \(status)")
        failed.append(code)
      }
    }
    if registered.isEmpty {
      removeHandler()
    }
    return failed
  }

  func stop() {
    for hotKey in registered.values {
      UnregisterEventHotKey(hotKey)
    }
    registered.removeAll()
    pressed.removeAll()
    removeHandler()
  }

  private func installHandler() -> Bool {
    if handler != nil { return true }
    let events = [
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                    eventKind: UInt32(kEventHotKeyPressed)),
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                    eventKind: UInt32(kEventHotKeyReleased)),
    ]
    let status = events.withUnsafeBufferPointer { types in
      InstallEventHandler(
        GetApplicationEventTarget(), { _, event, context in
          guard let event, let context else {
            return OSStatus(eventNotHandledErr)
          }
          let owner = Unmanaged<SystemWideMacOSShortcuts>.fromOpaque(context)
            .takeUnretainedValue()
          return owner.handle(event)
        }, types.count, types.baseAddress,
        Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    if status != noErr {
      NSLog("Alula system-wide shortcut event handler returned OSStatus \(status)")
    }
    return status == noErr
  }

  private func removeHandler() {
    if let handler {
      RemoveEventHandler(handler)
      self.handler = nil
    }
  }

  private func handle(_ event: EventRef) -> OSStatus {
    var id = EventHotKeyID(signature: 0, id: 0)
    let status = GetEventParameter(
      event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
      nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
    let code = Int(id.id)
    guard status == noErr, id.signature == Self.signature, registered[code] != nil else {
      return OSStatus(eventNotHandledErr)
    }
    if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
      pressed.remove(code)
    } else if pressed.insert(code).inserted {
      activate(code)
    }
    return noErr
  }
}
