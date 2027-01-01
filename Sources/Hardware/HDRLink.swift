import AppKit
import QuartzCore

enum HDRLink {
  struct Mode: Equatable {
    let id: UInt64
    let width, height, depth: Int
    let hz: Double
    let vrr: Bool
    let format, color: String
    var enabled: Bool { format == "HDR10" }
    var encoding: String {
      color.replacingOccurrences(of: "HDR10_", with: "").replacingOccurrences(of: "YCbCr", with: "")
    }
    func matches(_ other: Mode) -> Bool {
      width == other.width && height == other.height && abs(hz - other.hz) < 0.01 && vrr == other.vrr
    }
    func alternative(in choices: [Mode]) -> Mode? {
      guard format == "HDR10" || format == "SDR" else { return nil }
      let candidates = choices.filter {
        matches($0) && $0.format == (enabled ? "SDR" : "HDR10") &&
        $0.encoding == encoding && $0.depth >= (enabled ? 8 : 10)
      }
      return candidates.min { abs($0.depth - depth) < abs($1.depth - depth) }
    }
  }
  // Keep the private display API optional. Unknown formats and missing selectors remain read-only.
  private static func lookup(_ object: NSObject, _ field: String) -> Any? {
    guard object.responds(to: NSSelectorFromString(field)) else { return nil }
    return object.value(forKey: field)
  }
  private static func device(_ d: UInt32) -> NSObject? {
    guard CGDisplayIsOnline(d) != 0, CGDisplayIsBuiltin(d) == 0,
          let cls = NSClassFromString("CADisplay") as? NSObject.Type,
          cls.responds(to: NSSelectorFromString("displays")),
          let list = cls.perform(NSSelectorFromString("displays"))?.takeUnretainedValue() as? [NSObject]
    else { return nil }
    return list.first { (lookup($0, "displayId") as? NSNumber)?.uint32Value == d }
  }
  private static func mode(_ obj: NSObject) -> Mode? {
    guard let id = lookup(obj, "internalRepresentation") as? UInt64, id != UInt64.max,
          let width = lookup(obj,"width") as? Int, let height = lookup(obj,"height") as? Int,
          let hz = lookup(obj,"refreshRate") as? Double, let vrr = lookup(obj,"isVRR") as? Bool,
          let depth = lookup(obj,"bitDepth") as? Int, let format = lookup(obj,"hdrMode") as? String,
          let color = lookup(obj,"colorMode") as? String else { return nil }
    return Mode(id: id, width: width, height: height, depth: depth, hz: hz, vrr: vrr, format: format, color: color)
  }
  static func read(_ d: UInt32) -> Mode? {
    guard let display = device(d), let current = lookup(display,"currentMode") as? NSObject else { return nil }
    return mode(current)
  }
  static func target(_ d: UInt32) -> Mode? {
    guard CGDisplayIsInMirrorSet(d) == 0, let display = device(d),
          display.responds(to: NSSelectorFromString("setCurrentMode:")),
          let current = read(d), let all = lookup(display,"availableModes") as? [NSObject] else { return nil }
    return current.alternative(in: all.compactMap(mode))
  }
  static func request(_ d: UInt32, _ desired: Mode) -> Bool {
    let set = NSSelectorFromString("setCurrentMode:")
    guard CGDisplayIsInMirrorSet(d) == 0, let display = device(d),
          display.responds(to: set), let all = lookup(display,"availableModes") as? [NSObject],
          let dest = all.first(where: { mode($0)?.id == desired.id && mode($0)?.format == desired.format })
    else { return false }
    guard let m = class_getInstanceMethod(type(of: display), set), let types = method_getTypeEncoding(m),
          String(cString: types) == "v24@0:8@16" else { return false }
    typealias Setter = @convention(c) (NSObject, Selector, NSObject) -> Void
    unsafeBitCast(method_getImplementation(m), to: Setter.self)(display, set, dest)
    return true
  }
}

extension HDRLink {
  static func output(_ d: UInt32) -> String {
    guard let mode = read(d) else { return L10n.t("输出格式未知", "Unknown signal") }
    let rate = mode.vrr ? "VRR" : L10n.t("固定刷新", "Fixed")
    return "\(mode.format) · \(mode.depth) bit · \(rate)"
  }

  @MainActor static func change(_ d: UInt32, to enabled: Bool, confirm: Bool) async -> Bool {
    let key = screenKey(d)
    func valid() -> Bool {
      CGDisplayIsOnline(d) != 0 && screenKey(d) == key && !Hardware.onlineDuplicateKeys().contains(key)
        && CGDisplayIsInMirrorSet(d) == 0
    }
    guard valid(), let original = read(d), ["SDR","HDR10"].contains(original.format),
          let desktop = CGDisplayCopyDisplayMode(d) else { return false }
    if original.enabled == enabled { return true }
    guard let next = target(d), next.enabled == enabled else { return false }
    let engine = ColorEngine.shared
    let saved = engine.state(for: d)
    let memoryKey = "dynamicRange." + key + "."
    let prefs = UserDefaults.standard
    func stable(_ mode: Mode) async -> Bool {
      var hits = 0
      for _ in 0..<24 {
        try? await Task.sleep(nanoseconds: 200_000_000)
        guard valid() else { return false }
        if let signal = read(d), signal.id == mode.id, signal.format == mode.format,
           let m = CGDisplayCopyDisplayMode(d), m.width == desktop.width, m.height == desktop.height,
           m.pixelWidth == desktop.pixelWidth, m.pixelHeight == desktop.pixelHeight,
           abs(m.refreshRate - desktop.refreshRate) < 0.01 {
          hits += 1
          if hits == 4 { return true }
        } else { hits = 0 }
      }
      return false
    }
    defer {
      engine.invalidateMeta(display: d)
      dial.channels.values.filter { $0.d == d }.forEach { $0.syncSoftware() }
      Studio.shared.objectWillChange.send()
    }
    if !saved.isIdentity && !engine.reset(d) { return false }
    guard request(d, next) else {
      if !saved.isIdentity { _ = engine.apply(d, state: saved) }
      return false
    }
    if await stable(next), !confirm || dial.confirmMode("\(next.format) · \(next.depth) bit · \(desktop.label)"),
       valid(), read(d)?.id == next.id {
      var state = saved
      let memory = prefs.dictionary(forKey: memoryKey + next.format) as? [String:Int]
      state.brightnessDim = memory?["dim"] ?? 100
      state.contrast = memory?["contrast"] ?? 100
      if state.isIdentity || engine.apply(d, state: state) {
        prefs.set(["dim":saved.brightnessDim,"contrast":saved.contrast], forKey: memoryKey + original.format)
        return true
      }
    }
    guard valid() else { return false }
    _ = request(d, original)
    if !(await stable(original)) {
      dial.warn(L10n.t("未能确认输出已恢复，请检查系统显示设置。", "Could not confirm rollback. Check System Settings → Displays."))
    } else if !saved.isIdentity {
      _ = engine.apply(d, state: saved)
    }
    return false
  }
}

extension Studio {
  func toggleHDR(_ d: UInt32, enabled: Bool) {
    guard !busy else { return }
    busy = true
    status = L10n.t("正在验证显示器输出…", "Checking display signal…")
    Task { @MainActor in
      let ok = await HDRLink.change(d, to: enabled, confirm: true)
      busy = false
      status = ok ? HDRLink.output(d) : L10n.t("已取消或无法切换 HDR", "HDR cancelled or unavailable")
    }
  }
}

extension Dial {
  @objc func switchHDR(_ sender: NSMenuItem) {
    guard let d = sender.representedObject as? UInt32 else { return }
    Studio.shared.toggleHDR(d, enabled: sender.state != .on)
  }
}
