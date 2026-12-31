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
      return L10n.t(
        String(format: "HDR / EDR 可用（峰值 %.2f×，当前 %.2f×）", potentialEDR, currentEDR),
        String(format: "HDR / EDR Ready (Peak %.2f×, Current %.2f×)", potentialEDR, currentEDR)
      )
    }
    return L10n.t("SDR（当前模式未开启 HDR / EDR）", "SDR (HDR / EDR inactive)")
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
  let description: String
  let shortLabel: String
  let priority: Int
  var id: String { url.path }
}

struct DDCColorCapabilities: Equatable {
  var colorPreset: (value: Int, max: Int)?
  var redGain: (value: Int, max: Int)?
  var greenGain: (value: Int, max: Int)?
  var blueGain: (value: Int, max: Int)?
  var supportsColorPreset: Bool { colorPreset != nil }
  var supportsRGB: Bool { redGain != nil || greenGain != nil || blueGain != nil }
  var summary: String {
    var list = [String]()
    if let p = colorPreset {
      list.append(L10n.t("色温预设 ", "Preset ") + ColorEngine.ddcColorPresetLabel(p.value))
    }
    if supportsRGB { list.append(L10n.t("RGB 增益", "RGB Gain")) }
    return list.isEmpty
      ? L10n.t("未检测到硬件色彩 VCP 支持", "No hardware color VCP detected")
      : L10n.t("支持：", "Supported: ") + list.joined(separator: L10n.t("、", ", "))
  }
  static func == (lhs: DDCColorCapabilities, rhs: DDCColorCapabilities) -> Bool {
    lhs.colorPreset?.value == rhs.colorPreset?.value
      && lhs.colorPreset?.max == rhs.colorPreset?.max
      && lhs.redGain?.value == rhs.redGain?.value
      && lhs.greenGain?.value == rhs.greenGain?.value
      && lhs.blueGain?.value == rhs.blueGain?.value
  }
}

final class ColorEngine: ObservableObject {
  static let shared = ColorEngine()
  struct DisplayMeta: Equatable {
    let activeName: String
    let currentURL: URL?
    let modeLabel: String
    let hdr: HDRStatus
  }
  @Published private(set) var states = [UInt32: ColorState]()
  @Published private(set) var ddcColorCaps = [UInt32: DDCColorCapabilities]()
  @Published private(set) var profileRevision = 0
  private var baselines = [UInt32: Curve]()
  private var metaCache = [UInt32: DisplayMeta]()
  var hasActiveAdjustments: Bool { !baselines.isEmpty }
  func cachedMeta(display d: UInt32) -> DisplayMeta {
    if let cached = metaCache[d] { return cached }
    let meta = DisplayMeta(
      activeName: Self.activeProfileName(display: d),
      currentURL: Self.currentProfileURL(display: d)?.standardizedFileURL,
      modeLabel: CGDisplayCopyDisplayMode(d)?.label ?? L10n.t("未知模式", "Unknown"),
      hdr: HDRStatus.inspect(display: d)
    )
    metaCache[d] = meta
    return meta
  }
  func invalidateMeta(display d: UInt32? = nil) {
    if let d { metaCache.removeValue(forKey: d) } else { metaCache.removeAll() }
  }
  // MCCS 0x14 (Select Color Preset) standard code labels
  static func ddcColorPresetLabel(_ code: Int) -> String {
    switch code {
    case 1: return "sRGB"
    case 2: return L10n.t("原生", "Native")
    case 4: return "5000K"
    case 5: return "6500K"
    case 6: return "7500K"
    case 7: return "8200K"
    case 8: return "9300K"
    case 9: return "10000K"
    case 11: return L10n.t("自定义 1", "User 1")
    case 12: return L10n.t("自定义 2", "User 2")
    case 13: return L10n.t("自定义 3", "User 3")
    default: return L10n.t("预设 \(code)", "Preset \(code)")
    }
  }
  static func ddcColorPresetOptions(max maximum: Int) -> [Int] {
    let standard = [1, 2, 4, 5, 6, 7, 8, 9, 11, 12, 13]
    let matched = standard.filter { $0 <= maximum }
    if matched.isEmpty && maximum >= 1 { return Array(1...min(maximum, 16)) }
    return matched
  }
  static func isDisplayRGBHeader(_ header: Data) -> Bool {
    guard header.count >= 20 else { return false }
    let devClass = header.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 12, as: UInt32.self) }
    let space = header.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 16, as: UInt32.self) }
    // ICC signatures: 'mntr' = 0x6D6E7472, 'RGB ' = 0x52474220 (host or big-endian)
    let isMonitor = (devClass == 0x6D6E_7472) || (devClass == 0x7274_6E6D)
    let isRGB = (space == 0x5247_4220) || (space == 0x2042_4752)
    return isMonitor && isRGB
  }
  static func cleanProfileName(_ raw: String) -> String {
    // Strip trailing UUID suffixes such as "Color LCD-37D8832A-2D66-02CA-B9F7-8F30A301B230"
    let pattern = #"-[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$"#
    if let range = raw.range(of: pattern, options: .regularExpression) {
      let stripped = String(raw[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
      if !stripped.isEmpty { return stripped }
    }
    return raw
  }
  static func gamutMetadata(name: String, desc: String) -> (short: String, priority: Int) {
    let key = (name + " " + desc).lowercased()
    if key.contains("display p3") { return ("Display P3", 1) }
    if key.contains("srgb") { return ("sRGB", 2) }
    if key.contains("adobe") { return ("Adobe RGB", 3) }
    if key.contains("dci") && key.contains("p3") { return ("DCI-P3", 4) }
    if key.contains("709") { return ("Rec.709", 5) }
    if key.contains("2020") { return ("Rec.2020", 6) }
    if key.contains("romm") || key.contains("prophoto") { return ("ROMM RGB", 7) }
    if key.contains("aces") { return ("ACEScg", 8) }
    return (cleanProfileName(name), 50)
  }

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
    metaCache = metaCache.filter { online.contains($0.key) }
  }

  // Cached once per launch (avoids repeated dlopen on SwiftUI redraws).
  private static let cachedHDRProbe: String = {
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
  }()
  static func hdrSymbolProbe() -> String { cachedHDRProbe }

  // Read-only DDC color VCP capability probe for external displays.
  func probeDDCColor(display d: UInt32) {
    guard !builtin(d), !Hardware.onlineDuplicateKeys().contains(screenKey(d)) else { return }
    let identity = screenKey(d)
    Dial.bus.async { [weak self] in
      guard CGDisplayIsOnline(d) != 0, screenKey(d) == identity, let s = Hardware.service(d) else {
        return
      }
      let caps = DDCColorCapabilities(
        colorPreset: Hardware.ddc(s, 0x14),
        redGain: Hardware.ddc(s, 0x16),
        greenGain: Hardware.ddc(s, 0x18),
        blueGain: Hardware.ddc(s, 0x1A)
      )
      DispatchQueue.main.async { self?.ddcColorCaps[d] = caps }
    }
  }

  func setDDCColorPreset(display d: UInt32, code: Int, onDone: ((Bool) -> Void)? = nil) {
    guard !builtin(d), !Hardware.onlineDuplicateKeys().contains(screenKey(d)) else {
      onDone?(false)
      return
    }
    let identity = screenKey(d)
    Dial.bus.async { [weak self] in
      guard CGDisplayIsOnline(d) != 0, screenKey(d) == identity, let s = Hardware.service(d),
        Hardware.ddc(s, 0x14, code) != nil
      else {
        DispatchQueue.main.async { onDone?(false) }
        return
      }
      usleep(160000)
      let verified = Hardware.ddc(s, 0x14)
      DispatchQueue.main.async {
        if let verified {
          var caps = self?.ddcColorCaps[d] ?? DDCColorCapabilities()
          caps.colorPreset = verified
          self?.ddcColorCaps[d] = caps
        }
        onDone?(verified != nil)
      }
    }
  }

  func setDDCGain(display d: UInt32, vcp: UInt8, value: Int, onDone: ((Bool) -> Void)? = nil) {
    guard !builtin(d), !Hardware.onlineDuplicateKeys().contains(screenKey(d)),
      [0x16, 0x18, 0x1A].contains(Int(vcp))
    else {
      onDone?(false)
      return
    }
    let identity = screenKey(d)
    let previous: (Int, Int)?
    switch vcp {
    case 0x16: previous = ddcColorCaps[d]?.redGain
    case 0x18: previous = ddcColorCaps[d]?.greenGain
    case 0x1A: previous = ddcColorCaps[d]?.blueGain
    default: previous = nil
    }
    let knownMax = previous?.1 ?? 100
    let clamped = min(knownMax, max(0, value))
    // Optimistically reflect target so rapid stepper clicks advance sequentially while DDC coalesces writes.
    var optCaps = ddcColorCaps[d] ?? DDCColorCapabilities()
    if vcp == 0x16 { optCaps.redGain = (clamped, knownMax) }
    if vcp == 0x18 { optCaps.greenGain = (clamped, knownMax) }
    if vcp == 0x1A { optCaps.blueGain = (clamped, knownMax) }
    ddcColorCaps[d] = optCaps
    // Route hardware RGB gain writes through DDCCoordinator so rapid stepper clicks coalesce.
    DDCCoordinator.shared.enqueueSetRaw(display: d, identity: identity, code: vcp, rawValue: clamped) {
      [weak self] verified in
      var caps = self?.ddcColorCaps[d] ?? DDCColorCapabilities()
      let resolved = verified ?? previous
      if vcp == 0x16 { caps.redGain = resolved }
      if vcp == 0x18 { caps.greenGain = resolved }
      if vcp == 0x1A { caps.blueGain = resolved }
      self?.ddcColorCaps[d] = caps
      onDone?(verified != nil)
    }
  }

  // Cached ICC enumeration keyed by ColorSync directory mtimes (zero repeated disk parsing).
  private static var profileCache: [Bool: (sig: [Date?], items: [ColorProfileInfo])] = [:]
  static func installedProfiles(displayOnly: Bool = true) -> [ColorProfileInfo] {
    let dirs = [
      "/System/Library/ColorSync/Profiles",
      "/Library/ColorSync/Profiles",
      NSHomeDirectory() + "/Library/ColorSync/Profiles",
    ]
    let sig = dirs.map {
      (try? FileManager.default.attributesOfItem(atPath: $0)[.modificationDate]) as? Date
    }
    if let cached = profileCache[displayOnly], cached.sig == sig { return cached.items }
    var list = [ColorProfileInfo]()
    var seen = Set<String>()
    for dir in dirs {
      let url = URL(fileURLWithPath: dir)
      guard let items = try? FileManager.default.contentsOfDirectory(
        at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
      else { continue }
      for item in items where ["icc", "icm"].contains(item.pathExtension.lowercased()) {
        guard seen.insert(item.path).inserted else { continue }
        let name = item.deletingPathExtension().lastPathComponent
        var err: Unmanaged<CFError>?
        let prof = ColorSyncProfileCreateWithURL(item as CFURL, &err)?.takeRetainedValue()
        if displayOnly {
          guard let prof,
            let header = ColorSyncProfileCopyHeader(prof)?.takeRetainedValue() as Data?,
            isDisplayRGBHeader(header)
          else { continue }
        }
        let desc = prof.flatMap {
          ColorSyncProfileCopyDescriptionString($0)?.takeRetainedValue() as String?
        } ?? name
        let meta = gamutMetadata(name: name, desc: desc)
        list.append(
          ColorProfileInfo(
            url: item, name: name, description: desc, shortLabel: meta.short,
            priority: meta.priority))
      }
    }
    let sorted = list.sorted {
      if $0.priority != $1.priority { return $0.priority < $1.priority }
      return $0.shortLabel.localizedCaseInsensitiveCompare($1.shortLabel) == .orderedAscending
    }
    profileCache[displayOnly] = (sig, sorted)
    return sorted
  }

  static func activeProfileName(display d: UInt32) -> String {
    if let url = currentProfileURL(display: d) {
      let name = url.deletingPathExtension().lastPathComponent
      var err: Unmanaged<CFError>?
      let prof = ColorSyncProfileCreateWithURL(url as CFURL, &err)?.takeRetainedValue()
      let desc = prof.flatMap {
        ColorSyncProfileCopyDescriptionString($0)?.takeRetainedValue() as String?
      } ?? name
      return gamutMetadata(name: name, desc: desc).short
    }
    if let uuid = CGDisplayCreateUUIDFromDisplayID(d)?.takeRetainedValue(),
      let info = ColorSyncDeviceCopyDeviceInfo(
        kColorSyncDisplayDeviceClass.takeUnretainedValue(), uuid)?.takeRetainedValue()
        as? [String: Any],
      let factory = info["FactoryProfiles"] as? [String: Any],
      let entry = factory["1"] as? [String: Any],
      let rawURL = (entry["DeviceProfileURL"] as? URL)
        ?? (entry["DeviceProfileURL"] as? String).map(URL.init(fileURLWithPath:))
    {
      return L10n.t("默认 · ", "Default · ") + cleanProfileName(rawURL.deletingPathExtension().lastPathComponent)
    }
    if let s = NSScreen.screens.first(where: {
      ($0.deviceDescription[.init("NSScreenNumber")] as? UInt32) == d
    }), let csName = s.colorSpace?.localizedName, !csName.isEmpty {
      return L10n.t("默认 · ", "Default · ") + csName
    }
    return L10n.t("系统默认", "System Default")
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

  @discardableResult static func setCustomProfile(display d: UInt32, profileURL: URL?) -> Bool {
    guard let uuid = CGDisplayCreateUUIDFromDisplayID(d)?.takeRetainedValue() else { return false }
    let value: Any = profileURL.map { $0 as CFURL } ?? (kCFNull as Any)
    let dict = [kColorSyncDeviceDefaultProfileID.takeUnretainedValue() as String: value] as CFDictionary
    let ok = ColorSyncDeviceSetCustomProfiles(
      kColorSyncDisplayDeviceClass.takeUnretainedValue(), uuid, dict)
    if ok {
      DispatchQueue.main.async {
        shared.invalidateMeta(display: d)
        shared.profileRevision += 1
      }
    }
    return ok
  }
}
