import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics

enum MediaKeyKind: Int, Equatable {
  case soundUp = 0
  case soundDown = 1
  case brightnessUp = 2
  case brightnessDown = 3
  case mute = 7
}

struct MediaKeyEvent: Equatable {
  let kind: MediaKeyKind
  let isDown: Bool
  let isRepeat: Bool
  static func parse(subtype: Int, data1: Int) -> MediaKeyEvent? {
    // NX_SUBTYPE_AUX_CONTROL_BUTTONS = 8
    guard subtype == 8 else { return nil }
    let rawCode = (data1 & 0xFFFF_0000) >> 16
    guard let kind = MediaKeyKind(rawValue: rawCode) else { return nil }
    let flags = data1 & 0x0000_FFFF
    let state = (flags & 0xFF00) >> 8
    guard state == 0x0A || state == 0x0B else { return nil }
    return MediaKeyEvent(kind: kind, isDown: state == 0x0A, isRepeat: (flags & 0x1) != 0)
  }
}

enum MediaKeyRoute: Equatable {
  case passThrough
  case intercept([UInt32])
}

enum MediaKeyRouter {
  // mode: 0 = mouse screen (pass through built-in), 1 = fixed external/selected display, 2 = sync all
  static func route(
    kind: MediaKeyKind,
    mode: Int,
    fixedKey: String,
    pointerDisplay: UInt32?,
    displays: [(id: UInt32, key: String, builtin: Bool)],
    duplicates: Set<String>
  ) -> MediaKeyRoute {
    let isBrightness = (kind == .brightnessUp || kind == .brightnessDown)
    let validExternal = displays.filter { !$0.builtin && !duplicates.contains($0.key) }
    switch mode {
    case 1:
      guard let target = displays.first(where: { $0.key == fixedKey }) else { return .passThrough }
      if !target.builtin && duplicates.contains(target.key) { return .passThrough }
      if target.builtin && !isBrightness { return .passThrough }
      return .intercept([target.id])
    case 2:
      if isBrightness {
        let targets = displays.filter { $0.builtin || !duplicates.contains($0.key) }.map(\.id)
        return targets.isEmpty ? .passThrough : .intercept(targets)
      }
      // For volume/mute sync mode, adjust external displays under pointer or all non-duplicate externals;
      // pass through if only built-in exists so native audio output switching keeps working.
      let targets = validExternal.map(\.id)
      return targets.isEmpty ? .passThrough : .intercept(targets)
    default:
      guard let pointerDisplay,
        let under = displays.first(where: { $0.id == pointerDisplay }),
        !under.builtin, !duplicates.contains(under.key)
      else { return .passThrough }
      return .intercept([under.id])
    }
  }
}

final class MediaKeyMonitor {
  static let shared = MediaKeyMonitor()
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var interceptedDown = Set<Int>()
  private var savedVolume = [String: Int]()
  private var mutedKeys = Set<String>()
  var enabled = false {
    didSet {
      if enabled { start() } else { stop() }
    }
  }
  var isActive: Bool { tap != nil }
  static func hasPermission() -> Bool {
    AXIsProcessTrusted() || CGPreflightListenEventAccess()
  }
  static func openPermissionSettings() {
    if let url = URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    {
      NSWorkspace.shared.open(url)
    }
  }
  @discardableResult func start() -> Bool {
    if tap != nil { return true }
    let mask = CGEventMask(1 << 14)  // NX_SYSDEFINED
    let refcon = Unmanaged.passUnretained(self).toOpaque()
    guard
      let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap,
        place: .headInsertEventTap,
        options: .defaultTap,
        eventsOfInterest: mask,
        callback: { _, type, event, info in
          guard let info else { return Unmanaged.passUnretained(event) }
          let monitor = Unmanaged<MediaKeyMonitor>.fromOpaque(info).takeUnretainedValue()
          return monitor.handle(type: type, event: event)
        },
        userInfo: refcon
      )
    else {
      Studio.shared.mediaStatus = "需要「辅助功能」权限以接管原生功能键"
      return false
    }
    let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
    tap = port
    source = src
    if let src { CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes) }
    CGEvent.tapEnable(tap: port, enable: true)
    Studio.shared.mediaStatus = "已启用原生亮度/音量键接管"
    return true
  }
  func stop() {
    interceptedDown.removeAll()
    if let src = source {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
      source = nil
    }
    if let port = tap {
      CGEvent.tapEnable(tap: port, enable: false)
      CFMachPortInvalidate(port)
      tap = nil
    }
    Studio.shared.mediaStatus = enabled ? "等待权限或重启监听" : "未启用原生功能键"
  }
  private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let port = tap, enabled { CGEvent.tapEnable(tap: port, enable: true) }
      return Unmanaged.passUnretained(event)
    }
    guard enabled, type.rawValue == 14, let ns = NSEvent(cgEvent: event),
      let parsed = MediaKeyEvent.parse(subtype: Int(ns.subtype.rawValue), data1: ns.data1)
    else { return Unmanaged.passUnretained(event) }

    if !parsed.isDown {
      if interceptedDown.remove(parsed.kind.rawValue) != nil { return nil }
      return Unmanaged.passUnretained(event)
    }
    if parsed.isRepeat && parsed.kind == .mute {
      if interceptedDown.contains(parsed.kind.rawValue) { return nil }
      return Unmanaged.passUnretained(event)
    }
    let activeScreens = screens()
    let duplicates = Hardware.onlineDuplicateKeys()
    let pointer =
      NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }?.deviceDescription[
        .init("NSScreenNumber")] as? UInt32
    let route = MediaKeyRouter.route(
      kind: parsed.kind,
      mode: Studio.shared.mediaMode,
      fixedKey: Studio.shared.mediaFixedKey,
      pointerDisplay: pointer,
      displays: activeScreens.map { ($0, screenKey($0), builtin($0)) },
      duplicates: duplicates
    )
    guard case .intercept(let targets) = route else {
      return Unmanaged.passUnretained(event)
    }
    interceptedDown.insert(parsed.kind.rawValue)
    let kind = parsed.kind
    Task { @MainActor in
      self.dispatch(kind: kind, targets: targets)
    }
    return nil
  }
  @MainActor private func dispatch(kind: MediaKeyKind, targets: [UInt32]) {
    let step = Studio.shared.step
    let isBrightness = (kind == .brightnessUp || kind == .brightnessDown)
    let isMute = (kind == .mute)
    let delta = (kind == .brightnessUp || kind == .soundUp) ? step : -step
    for d in targets {
      if builtin(d) {
        if isBrightness {
          if let x = Hardware.light(d) {
            let v = max(0, min(1, x + Float(delta) / 100))
            if Hardware.light(d, v) != nil {
              let pct = Int((v * 100).rounded())
              if Studio.shared.hud { LevelHUD.shared.display(d, light: true, value: pct) }
              Studio.shared.status = "内建亮度 · \(pct)%"
            }
          }
        }
        continue
      }
      let identity = screenKey(d)
      if isMute {
        toggleExternalMute(display: d, identity: identity)
        continue
      }
      let code: UInt8 = isBrightness ? 16 : 98
      if !isBrightness { mutedKeys.remove(identity) }
      DDCCoordinator.shared.enqueueAdjust(
        display: d, identity: identity, code: code, delta: delta,
        onOptimistic: { pct in
          if Studio.shared.hud { LevelHUD.shared.display(d, light: isBrightness, value: pct) }
          Studio.shared.status = "外接" + (isBrightness ? "亮度" : "音量") + " · \(pct)%"
        },
        onComplete: { actual in
          if Studio.shared.hud, let actual {
            LevelHUD.shared.display(d, light: isBrightness, value: actual)
          }
          Studio.shared.status =
            "外接" + (isBrightness ? "亮度" : "音量") + (actual.map { " · \($0)%" } ?? "调整失败")
        }
      )
    }
  }
  @MainActor private func toggleExternalMute(display d: UInt32, identity: String) {
    let cached = DDCCoordinator.shared.cachedEntry(d, identity, 98).map {
      Hardware.percent(from: $0.value, max: $0.max)
    }
    if mutedKeys.contains(identity) || cached == 0 {
      let restore = max(1, savedVolume[identity] ?? 30)
      mutedKeys.remove(identity)
      Task { @MainActor in
        let actual = await getDDC(d, 98, restore)
        if Studio.shared.hud, let actual {
          LevelHUD.shared.display(d, light: false, value: actual)
        }
        Studio.shared.status = actual.map { "外接音量 · \($0)%" } ?? "取消静音失败"
      }
    } else {
      if let current = cached, current > 0 { savedVolume[identity] = current }
      mutedKeys.insert(identity)
      Task { @MainActor in
        if cached == nil, let cur = await getDDC(d, 98), cur > 0 {
          self.savedVolume[identity] = cur
        }
        let actual = await getDDC(d, 98, 0)
        if Studio.shared.hud, let actual {
          LevelHUD.shared.display(d, light: false, value: actual)
        }
        Studio.shared.status = actual == 0 ? "外接音量 · 已静音" : "静音失败"
      }
    }
  }
}
