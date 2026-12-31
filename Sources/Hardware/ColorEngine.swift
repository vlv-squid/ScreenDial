import AppKit
import ColorSync
import CoreGraphics
import Foundation

struct ColorState: Equatable {
  var brightnessDim: Int = 100  // 20...100% software dimming for ultra-low brightness
  var contrast: Int = 100       // 70...130% around midpoint 0.5
  var warmth: Int = 0           // 0...100% software warm tint (reduces blue/slight green)
  var gamma: Int = 100          // 70...130% (1.0 neutral)
  var redGain: Int = 100        // 50...100%
  var greenGain: Int = 100      // 50...100%
  var blueGain: Int = 100       // 50...100%
  var isIdentity: Bool {
    brightnessDim == 100 && contrast == 100 && warmth == 0 && gamma == 100
      && redGain == 100 && greenGain == 100 && blueGain == 100
  }
  mutating func clamp() {
    brightnessDim = min(100, max(20, brightnessDim))
    contrast = min(130, max(70, contrast))
    warmth = min(100, max(0, warmth))
    gamma = min(130, max(70, gamma))
    redGain = min(100, max(50, redGain))
    greenGain = min(100, max(50, greenGain))
    blueGain = min(100, max(50, blueGain))
  }
}

struct HDRStatus: Equatable {
  let potentialEDR: Double
  let currentEDR: Double
  let referenceEDR: Double
  var supportsHDR: Bool { potentialEDR > 1.01 }
  var summary: String {
    if supportsHDR {
      return String(format: "HDR / EDR 可用（峰值 %.2f×，当前 %.2f×）", potentialEDR, currentEDR)
    }
    return "SDR（当前模式未开启 HDR / EDR）"
  }
  static func inspect(display d: UInt32) -> HDRStatus {
    guard
      let screen = NSScreen.screens.first(where: {
        ($0.deviceDescription[.init("NSScreenNumber")] as? UInt32) == d
      })
    else { return HDRStatus(potentialEDR: 1.0, currentEDR: 1.0, referenceEDR: 1.0) }
    return HDRStatus(
      potentialEDR: Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue),
      currentEDR: Double(screen.maximumExtendedDynamicRangeColorComponentValue),
      referenceEDR: Double(screen.maximumReferenceExtendedDynamicRangeColorComponentValue)
    )
  }
}

struct ColorProfileInfo: Identifiable, Equatable {
  let url: URL
  let name: String
  var id: String { url.path }
}

struct DDCColorCapabilities: Equatable {
  var supportsColorPreset = false
  var supportsRed = false
  var supportsGreen = false
  var supportsBlue = false
  var summary: String {
    var list = [String]()
    if supportsColorPreset { list.append("色温预设") }
    if supportsRed || supportsGreen || supportsBlue { list.append("RGB 增益") }
    return list.isEmpty ? "未检测到硬件色彩 VCP 支持" : "支持：" + list.joined(separator: "、")
  }
}

final class ColorEngine: ObservableObject {
  static let shared = ColorEngine()
  @Published private(set) var states = [UInt32: ColorState]()
  @Published private(set) var ddcColorCaps = [UInt32: DDCColorCapabilities]()
  private var baselines = [UInt32: Curve]()
  var hasActiveAdjustments: Bool { !baselines.isEmpty }

  func state(for d: UInt32) -> ColorState {
    states[d] ?? ColorState()
  }

  // Pure composable LUT math: applies contrast, gamma, warmth, RGB gain, and dimming in one pass.
  static func transformTable(base: Curve, state rawState: ColorState) -> (r: [Float], g: [Float], b: [Float]) {
    var s = rawState
    s.clamp()
    let dim = Float(s.brightnessDim) / 100.0
    let contrast = Float(s.contrast) / 100.0
    let invGamma = 1.0 / (Float(s.gamma) / 100.0)
    let warmth = Float(s.warmth) / 100.0
    let rGain = Float(s.redGain) / 100.0
    let gGain = (Float(s.greenGain) / 100.0) * (1.0 - 0.14 * warmth)
    let bGain = (Float(s.blueGain) / 100.0) * (1.0 - 0.44 * warmth)
    func mapChannel(_ arr: [Float], gain: Float) -> [Float] {
      arr.map { sample in
        var v = max(0, min(1, sample))
        if contrast != 1.0 { v = (v - 0.5) * contrast + 0.5 }
        v = max(0, min(1, v))
        if invGamma != 1.0 { v = powf(v, invGamma) }
        v *= gain * dim
        return max(0, min(1, v))
      }
    }
    return (
      mapChannel(base.r, gain: rGain),
      mapChannel(base.g, gain: gGain),
      mapChannel(base.b, gain: bGain)
    )
  }

  @discardableResult func apply(_ d: UInt32, state rawState: ColorState) -> Bool {
    var next = rawState
    next.clamp()
    if next.isIdentity {
      return reset(d)
    }
    guard let base = baselines[d] ?? Curve(d) else { return false }
    let table = Self.transformTable(base: base, state: next)
    var r = table.r
    var g = table.g
    var b = table.b
    guard CGSetDisplayTransferByTable(d, UInt32(r.count), &r, &g, &b) == .success else {
      return false
    }
    baselines[d] = base
    states[d] = next
    dial.contrast[d] = next.contrast
    return true
  }

  @discardableResult func setContrast(_ d: UInt32, _ percent: Int) -> Bool {
    var s = state(for: d)
    s.contrast = percent
    return apply(d, state: s)
  }

  @discardableResult func setDimming(_ d: UInt32, _ percent: Int) -> Bool {
    var s = state(for: d)
    s.brightnessDim = percent
    return apply(d, state: s)
  }

  @discardableResult func setWarmth(_ d: UInt32, _ percent: Int) -> Bool {
    var s = state(for: d)
    s.warmth = percent
    return apply(d, state: s)
  }

  @discardableResult func setGamma(_ d: UInt32, _ percent: Int) -> Bool {
    var s = state(for: d)
    s.gamma = percent
    return apply(d, state: s)
  }

  @discardableResult func setRGB(_ d: UInt32, r: Int, g: Int, b: Int) -> Bool {
    var s = state(for: d)
    s.redGain = r
    s.greenGain = g
    s.blueGain = b
    return apply(d, state: s)
  }

  @discardableResult func reset(_ d: UInt32) -> Bool {
    let base = baselines.removeValue(forKey: d)
    states.removeValue(forKey: d)
    dial.contrast.removeValue(forKey: d)
    dial.curves.removeValue(forKey: d)
    if baselines.isEmpty {
      // Restore ColorSync cleanly so Night Shift / True Tone changes aren't overwritten.
      CGDisplayRestoreColorSyncSettings()
      return true
    }
    return base?.apply(d, 1) ?? true
  }

  func resetAll() {
    guard !baselines.isEmpty || !states.isEmpty else { return }
    baselines.removeAll()
    states.removeAll()
    dial.contrast.removeAll()
    dial.curves.removeAll()
    CGDisplayRestoreColorSyncSettings()
  }

  func pruneOffline(_ online: Set<UInt32>) {
    baselines = baselines.filter { online.contains($0.key) }
    states = states.filter { online.contains($0.key) }
    ddcColorCaps = ddcColorCaps.filter { online.contains($0.key) }
  }

  // Read-only probe for private HDR toggle symbols across macOS releases (never calls unverified setters).
  static func hdrSymbolProbe() -> String {
    let candidates: [(String, UnsafeMutableRawPointer?, String)] = [
      ("DisplayServices", Hardware.ds, "DisplayServicesSetHDR"),
      ("DisplayServices", Hardware.ds, "DisplayServicesGetHDR"),
      ("DisplayServices", Hardware.ds, "DisplayServicesGetLinearBrightness"),
      ("CoreDisplay", dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY),
        "CoreDisplay_Display_GetUserBrightness"),
    ]
    let found = candidates.compactMap { lib, handle, sym -> String? in
      guard let handle, dlsym(handle, sym) != nil else { return nil }
      return "\(lib).\(sym)"
    }
    return found.isEmpty ? "未探测到可用私有 HDR 控制符号（保留只读检测）" : "探测到符号：" + found.joined(separator: ", ")
  }

  // Read-only DDC color VCP capability probe for external displays.
  func probeDDCColor(display d: UInt32) {
    guard !builtin(d), !Hardware.onlineDuplicateKeys().contains(screenKey(d)) else { return }
    let identity = screenKey(d)
    Dial.bus.async { [weak self] in
      guard CGDisplayIsOnline(d) != 0, screenKey(d) == identity, let s = Hardware.service(d) else {
        return
      }
      let caps = DDCColorCapabilities(
        supportsColorPreset: Hardware.ddc(s, 0x14) != nil,
        supportsRed: Hardware.ddc(s, 0x16) != nil,
        supportsGreen: Hardware.ddc(s, 0x18) != nil,
        supportsBlue: Hardware.ddc(s, 0x1A) != nil
      )
      DispatchQueue.main.async { self?.ddcColorCaps[d] = caps }
    }
  }

  // Public ColorSync ICC profile enumeration (read-only).
  static func installedProfiles() -> [ColorProfileInfo] {
    var list = [ColorProfileInfo]()
    let dirs = [
      "/System/Library/ColorSync/Profiles",
      "/Library/ColorSync/Profiles",
      NSHomeDirectory() + "/Library/ColorSync/Profiles",
    ]
    var seen = Set<String>()
    for dir in dirs {
      let url = URL(fileURLWithPath: dir)
      guard let items = try? FileManager.default.contentsOfDirectory(
        at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
      else { continue }
      for item in items where ["icc", "icm"].contains(item.pathExtension.lowercased()) {
        if seen.insert(item.path).inserted {
          let name = item.deletingPathExtension().lastPathComponent
          list.append(ColorProfileInfo(url: item, name: name))
        }
      }
    }
    return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
  }

  static func currentProfileURL(display d: UInt32) -> URL? {
    guard let uuid = CGDisplayCreateUUIDFromDisplayID(d)?.takeRetainedValue(),
      let info = ColorSyncDeviceCopyDeviceInfo(
        kColorSyncDisplayDeviceClass.takeUnretainedValue(), uuid)?.takeRetainedValue()
        as? [String: Any],
      let custom = info["CustomProfiles"] as? [String: Any],
      let url = (custom["1"] as? URL) ?? (custom["1"] as? String).map(URL.init(fileURLWithPath:))
    else { return nil }
    return url
  }

  static func setCustomProfile(display d: UInt32, profileURL: URL?) -> Bool {
    guard let uuid = CGDisplayCreateUUIDFromDisplayID(d)?.takeRetainedValue() else { return false }
    let value: Any = profileURL.map { $0 as CFURL } ?? (kCFNull as Any)
    let dict = [kColorSyncDeviceDefaultProfileID.takeUnretainedValue() as String: value] as CFDictionary
    return ColorSyncDeviceSetCustomProfiles(
      kColorSyncDisplayDeviceClass.takeUnretainedValue(), uuid, dict)
  }
}
