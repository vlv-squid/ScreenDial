import AppKit
import CoreAudio
import IOKit

enum SymbolCache {
  // Main-thread UI cache for SF Symbols (bounded to keep resident memory minimal).
  private static var store = [String: NSImage]()
  private static let maxEntries = 64
  static func image(_ name: String) -> NSImage? {
    if let cached = store[name] { return cached }
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
      return nil
    }
    if store.count >= maxEntries { store.removeAll(keepingCapacity: true) }
    store[name] = img
    return img
  }
  static func count() -> Int { store.count }
}

enum Hardware {
  typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
  typealias Transfer =
    @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> Int32
  static let io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
  static let ds = dlopen(
    "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
  static func match(_ key: String, _ candidates: [String?], _ connected: [String]) -> Int? {
    guard connected.filter({ $0 == key }).count == 1 else { return nil }
    let hits = candidates.indices.filter { candidates[$0] == key }
    if hits.count == 1 { return hits[0] }
    if candidates.count == 1 && connected.count == 1 && candidates[0] == nil { return 0 }
    return nil
  }
  static func isExternalProxyLocation(_ location: String?) -> Bool {
    // On Mac mini HDMI/USB-C ports, DCPAVServiceProxy sometimes omits "Location".
    // Exclude only explicitly "Embedded" nodes so external displays still match by identity.
    guard let location else { return true }
    return location != "Embedded"
  }
  static func identity(_ dev: io_service_t) -> String? {
    let parentOpts = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
    let childOpts = IOOptionBits(kIORegistryIterateRecursively)
    let raw =
      IORegistryEntrySearchCFProperty(
        dev, kIOServicePlane, "DisplayAttributes" as CFString, nil, parentOpts)
      ?? IORegistryEntrySearchCFProperty(
        dev, kIOServicePlane, "DisplayAttributes" as CFString, nil, childOpts)
    guard
      let attrs = raw as? [String: Any],
      let p = attrs["ProductAttributes"] as? [String: Any],
      let v = p["LegacyManufacturerID"] as? NSNumber, let m = p["ProductID"] as? NSNumber
    else { return nil }
    let serial = (p["SerialNumber"] as? NSNumber)?.uint32Value ?? 0
    return "\(v.uint32Value)-\(m.uint32Value)-\(serial)"
  }
  static func onlineDisplays() -> [UInt32] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var n: UInt32 = 0
    guard CGGetOnlineDisplayList(32, &ids, &n) == .success else { return [] }
    return Array(ids.prefix(Int(n)))
  }
  static func onlineDuplicateKeys(_ displays: [UInt32]? = nil) -> Set<String> {
    let list = (displays ?? onlineDisplays()).filter { !builtin($0) }
    var counts = [String: Int]()
    for d in list { counts[screenKey(d), default: 0] += 1 }
    return Set(counts.compactMap { $0.value > 1 ? $0.key : nil })
  }
  static func audioIconName(volumePercent: Int, muted: Bool) -> String {
    if muted || volumePercent <= 0 { return "speaker.slash.fill" }
    return volumePercent < 50 ? "speaker.wave.1.fill" : "speaker.wave.3.fill"
  }
  static func percent(from value: Int, max maximum: Int) -> Int {
    guard maximum > 0 else { return 0 }
    return min(100, max(0, Int((Double(value) * 100.0 / Double(maximum)).rounded())))
  }
  static func rawValue(fromPercent percent: Int, max maximum: Int) -> Int {
    guard maximum > 0 else { return 0 }
    let clamped = min(100, max(0, percent))
    return min(maximum, max(0, Int((Double(clamped) * Double(maximum) / 100.0).rounded())))
  }
  static func service(_ display: UInt32) -> CFTypeRef? {
    guard let io, let f = dlsym(io, "IOAVServiceCreateWithService") else { return nil }
    let connected = onlineDisplays().filter { !builtin($0) }.map(screenKey)
    var it: io_iterator_t = 0
    guard IOServiceGetMatchingServices(0, IOServiceMatching("DCPAVServiceProxy"), &it) == 0 else {
      return nil
    }
    var devices = [io_service_t]()
    defer {
      IOObjectRelease(it)
      for dev in devices { IOObjectRelease(dev) }
    }
    while true {
      let dev = IOIteratorNext(it)
      if dev == 0 { break }
      let loc = IORegistryEntryCreateCFProperty(dev, "Location" as CFString, nil, 0)?
        .takeRetainedValue() as? String
      if isExternalProxyLocation(loc) {
        devices.append(dev)
      } else {
        IOObjectRelease(dev)
      }
    }
    if let i = match(screenKey(display), devices.map(identity), connected) {
      return unsafeBitCast(f, to: Create.self)(nil, devices[i])?.takeRetainedValue()
    }
    // Single-external-display fallback (common on Mac mini HDMI/USB-C topologies).
    if connected.count == 1, connected.first == screenKey(display),
      let createDefault = dlsym(io, "IOAVServiceCreate")
    {
      typealias CreateDefault = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
      return unsafeBitCast(createDefault, to: CreateDefault.self)(nil)?.takeRetainedValue()
    }
    return nil
  }
  static func diagnoseLines() -> [String] {
    let displays = onlineDisplays()
    let dupes = onlineDuplicateKeys(displays)
    let external = displays.filter { !builtin($0) }
    var it: io_iterator_t = 0
    var totalProxies = 0
    var externalProxies = 0
    var missingLocProxies = 0
    var embeddedProxies = 0
    var withIdentity = 0
    var matchedProxies = 0
    var proxyKeys = [String?]()
    if IOServiceGetMatchingServices(0, IOServiceMatching("DCPAVServiceProxy"), &it) == 0 {
      defer { IOObjectRelease(it) }
      while true {
        let dev = IOIteratorNext(it)
        if dev == 0 { break }
        defer { IOObjectRelease(dev) }
        totalProxies += 1
        let loc = IORegistryEntryCreateCFProperty(dev, "Location" as CFString, nil, 0)?
          .takeRetainedValue() as? String
        if loc == "Embedded" {
          embeddedProxies += 1
          continue
        }
        if loc == nil { missingLocProxies += 1 } else { externalProxies += 1 }
        let id = identity(dev)
        if id != nil { withIdentity += 1 }
        proxyKeys.append(id)
      }
    }
    let connectedKeys = external.map(screenKey)
    for d in external {
      if match(screenKey(d), proxyKeys, connectedKeys) != nil { matchedProxies += 1 }
    }
    let hasDefaultAV = io.flatMap { dlsym($0, "IOAVServiceCreate") } != nil
    let outInfo = defaultOutputDiagnose()
    return [
      "Online displays: \(displays.count) (external: \(external.count), duplicate keys: \(dupes.count))",
      "DCPAVServiceProxy: total=\(totalProxies) external=\(externalProxies) noLoc=\(missingLocProxies) embedded=\(embeddedProxies) id=\(withIdentity) matched=\(matchedProxies)",
      "IOAVServiceCreate fallback: \(hasDefaultAV ? "available" : "missing") | Audio: \(outInfo)",
    ]
  }
  static func ddc(_ s: CFTypeRef, _ code: UInt8, _ value: Int? = nil) -> (Int, Int)? {
    guard let io, let w = dlsym(io, "IOAVServiceWriteI2C"), let r = dlsym(io, "IOAVServiceReadI2C")
    else { return nil }
    var buf: [UInt8] = [0x82, 1, code]
    if let v = value { buf = [0x84, 3, code, UInt8(v >> 8), UInt8(v & 255)] }
    buf.append(buf.reduce(0x6e ^ 0x51, ^))
    let n = UInt32(buf.count)
    let writeFn = unsafeBitCast(w, to: Transfer.self)
    let readFn = unsafeBitCast(r, to: Transfer.self)
    for attempt in 0..<2 {
      let a = writeFn(s, 0x37, 0x51, &buf, n)
      if a != 0 {
        if attempt == 0 {
          usleep(40000)
          continue
        }
        return nil
      }
      usleep(attempt == 0 ? 80000 : 100000)
      if let v = value { return (v, 0) }
      var b = [UInt8](repeating: 0, count: 11)
      let e = readFn(s, 0x37, 0, &b, 11)
      if CommandLine.arguments.contains("--probe") { print(code, attempt, a, e, b) }
      if e == 0, b[0] == 0x6e, b[1] == 0x88, b[2] == 2, b[3] == 0, b[4] == code,
        b.reduce(0x50, ^) == 0
      {
        let m = Int(b[6]) * 256 + Int(b[7])
        let v = Int(b[8]) * 256 + Int(b[9])
        if m > 0 && v <= m { return (v, m) }
      }
      if attempt == 0 { usleep(40000) }
    }
    return nil
  }
  static func light(_ d: UInt32, _ v: Float? = nil) -> Float? {
    guard let ds, let f = dlsym(ds, "DisplayServicesGetBrightness"),
      let g = dlsym(ds, "DisplayServicesSetBrightness")
    else { return nil }
    if let v, unsafeBitCast(g, to: (@convention(c) (UInt32, Float) -> Int32).self)(d, v) != 0 {
      return nil
    }
    var x: Float = 0
    return unsafeBitCast(
      f, to: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self)(d, &x) == 0
      ? x : nil
  }
}
private final class SpeakerCache: @unchecked Sendable {
  static let shared = SpeakerCache()
  private let lock = NSLock()
  private var cachedID: UInt32?
  private var listenerInstalled = false
  private var address = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
  private func installListenerIfNeeded() {
    lock.lock()
    let shouldInstall = !listenerInstalled
    if shouldInstall { listenerInstalled = true }
    lock.unlock()
    guard shouldInstall else { return }
    var addr = address
    AudioObjectAddPropertyListenerBlock(
      AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.global(qos: .utility)
    ) { [weak self] _, _ in
      self?.invalidate()
    }
  }
  func invalidate() {
    lock.lock()
    cachedID = nil
    lock.unlock()
  }
  func resolve() -> UInt32? {
    installListenerIfNeeded()
    lock.lock()
    if let id = cachedID {
      lock.unlock()
      return id
    }
    lock.unlock()
    var a = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    var n: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(1, &a, 0, nil, &n) == 0, n >= 4 else { return nil }
    var ids = [UInt32](repeating: 0, count: Int(n) / 4)
    guard AudioObjectGetPropertyData(1, &a, 0, nil, &n, &ids) == 0 else { return nil }
    for id in ids {
      a.mSelector = kAudioDevicePropertyTransportType
      a.mScope = kAudioObjectPropertyScopeGlobal
      var t: UInt32 = 0
      var size: UInt32 = 4
      guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &t) == 0,
        t == kAudioDeviceTransportTypeBuiltIn
      else { continue }
      a.mScope = kAudioDevicePropertyScopeOutput
      a.mSelector = kAudioDevicePropertyVolumeScalar
      var writable: DarwinBoolean = false
      guard AudioObjectIsPropertySettable(id, &a, &writable) == 0, writable.boolValue else {
        continue
      }
      lock.lock()
      cachedID = id
      lock.unlock()
      return id
    }
    return nil
  }
}
func defaultOutputDeviceID() -> AudioObjectID? {
  var addr = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDefaultOutputDevice,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
  )
  var id: AudioObjectID = 0
  var size = UInt32(MemoryLayout<AudioObjectID>.size)
  guard AudioObjectGetPropertyData(
    AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == 0,
    id != kAudioObjectUnknown
  else { return nil }
  return id
}
func defaultOutputDiagnose() -> String {
  guard let id = defaultOutputDeviceID() else { return "unavailable" }
  var t: UInt32 = 0
  var size: UInt32 = 4
  var addr = AudioObjectPropertyAddress(
    mSelector: kAudioDevicePropertyTransportType,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
  )
  _ = AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &t)
  let settable = defaultOutputVolume() != nil
  return String(format: "transport=0x%08X volSettable=%@", t, settable ? "yes" : "no")
}
func defaultOutputName(_ id: AudioObjectID? = nil) -> String {
  guard let devID = id ?? defaultOutputDeviceID() else {
    return L10n.t("系统音频", "System Audio")
  }
  var nameCF: Unmanaged<CFString>?
  var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
  var addr = AudioObjectPropertyAddress(
    mSelector: kAudioObjectPropertyName,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
  )
  if AudioObjectGetPropertyData(devID, &addr, 0, nil, &size, &nameCF) == 0,
    let name = nameCF?.takeRetainedValue() as String?, !name.isEmpty
  {
    return name
  }
  return L10n.t("系统音频", "System Audio")
}
func defaultOutputState() -> (id: AudioObjectID, name: String, volume: Float, muted: Bool)? {
  guard let id = defaultOutputDeviceID(), let volume = defaultOutputVolume() else { return nil }
  let muted = defaultOutputMute() ?? false
  return (id, defaultOutputName(id), volume, muted)
}
func defaultOutputVolume(_ set: Float? = nil) -> Float? {
  guard let id = defaultOutputDeviceID() else { return nil }
  let size = UInt32(MemoryLayout<Float>.size)
  for element in [UInt32(kAudioObjectPropertyElementMain), 1, 2] {
    var addr = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyVolumeScalar,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: element
    )
    var writable: DarwinBoolean = false
    guard AudioObjectIsPropertySettable(id, &addr, &writable) == 0, writable.boolValue else {
      continue
    }
    if var v = set {
      let clamped = max(0, min(1, v))
      v = clamped
      if AudioObjectSetPropertyData(id, &addr, 0, nil, size, &v) != 0 { return nil }
      if element == 1 {
        // Mirror left channel onto right channel when master control is absent.
        addr.mElement = 2
        _ = AudioObjectSetPropertyData(id, &addr, 0, nil, size, &v)
        addr.mElement = 1
      }
    }
    var x: Float = 0
    var outSize = size
    if AudioObjectGetPropertyData(id, &addr, 0, nil, &outSize, &x) == 0 { return x }
  }
  return nil
}
func defaultOutputMute(_ set: Bool? = nil) -> Bool? {
  guard let id = defaultOutputDeviceID() else { return nil }
  var addr = AudioObjectPropertyAddress(
    mSelector: kAudioDevicePropertyMute,
    mScope: kAudioDevicePropertyScopeOutput,
    mElement: kAudioObjectPropertyElementMain
  )
  var writable: DarwinBoolean = false
  guard AudioObjectIsPropertySettable(id, &addr, &writable) == 0, writable.boolValue else {
    return nil
  }
  let size = UInt32(MemoryLayout<UInt32>.size)
  if let set {
    var v: UInt32 = set ? 1 : 0
    if AudioObjectSetPropertyData(id, &addr, 0, nil, size, &v) != 0 { return nil }
  }
  var cur: UInt32 = 0
  var outSize = size
  return AudioObjectGetPropertyData(id, &addr, 0, nil, &outSize, &cur) == 0 ? (cur != 0) : nil
}
func speaker(_ set: Float? = nil) -> Float? {
  func access(_ id: UInt32, _ set: Float?) -> Float? {
    var a = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput,
      mElement: 0)
    let size = UInt32(MemoryLayout<Float>.size)
    if var v = set, AudioObjectSetPropertyData(id, &a, 0, nil, size, &v) != 0 { return nil }
    var x: Float = 0
    var outSize = size
    return AudioObjectGetPropertyData(id, &a, 0, nil, &outSize, &x) == 0 ? x : nil
  }
  if let id = SpeakerCache.shared.resolve(), let value = access(id, set) { return value }
  SpeakerCache.shared.invalidate()
  guard let id = SpeakerCache.shared.resolve() else { return nil }
  return access(id, set)
}
struct Curve {
  var r, g, b: [Float]
  init(r: [Float], g: [Float], b: [Float]) {
    self.r = r
    self.g = g
    self.b = b
  }
  init?(_ d: UInt32) {
    let n = CGDisplayGammaTableCapacity(d)
    guard n > 1 else { return nil }
    r = Array(repeating: 0, count: Int(n))
    g = r
    b = r
    var count: UInt32 = 0
    guard CGGetDisplayTransferByTable(d, n, &r, &g, &b, &count) == .success, count > 1 else {
      return nil
    }
    r = Array(r.prefix(Int(count)))
    g = Array(g.prefix(Int(count)))
    b = Array(b.prefix(Int(count)))
  }
  func apply(_ d: UInt32, _ v: Float) -> Bool {
    func adjust(_ a: [Float]) -> [Float] {
      v == 1 ? a : a.map { max(0, min(1, ($0 - 0.5) * v + 0.5)) }
    }
    return CGSetDisplayTransferByTable(d, UInt32(r.count), adjust(r), adjust(g), adjust(b))
      == .success
  }
}
final class Level: NSSlider {
  let valueLabel = NSTextField(labelWithString: "")
  weak var caption: NSTextField?
  weak var iconView: NSImageView?
  var commit: ((Int) -> Void)?
  var percent = true
  func render() {
    valueLabel.stringValue = String(Int(doubleValue.rounded())) + (percent ? "%" : "")
  }
  @objc func changed() {
    render()
    commit?(Int(doubleValue.rounded()))
  }
  override func scrollWheel(with event: NSEvent) {
    guard isEnabled, event.scrollingDeltaY != 0, event.momentumPhase.isEmpty else { return }
    doubleValue += event.scrollingDeltaY > 0 ? 1 : -1
    changed()
  }
}
extension Dial {
  static let bus = DispatchQueue(label: "ScreenDial.DDC")
  func level(
    _ title: String, _ icon: String, _ current: Double, _ min: Double = 0, _ max: Double = 100,
    into targetMenu: NSMenu? = nil
  ) -> Level {
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 330, height: 34))
    let symbol = NSImageView(frame: NSRect(x: 13, y: 8, width: 18, height: 18))
    symbol.image = SymbolCache.image(icon)
    symbol.contentTintColor = .secondaryLabelColor
    let tag = NSTextField(labelWithString: title)
    tag.font = .systemFont(ofSize: 12)
    tag.frame = NSRect(x: 36, y: 7, width: 81, height: 20)
    let b = Level(frame: NSRect(x: 117, y: 5, width: 148, height: 24))
    b.caption = tag
    b.iconView = symbol
    b.minValue = min
    b.maxValue = max
    b.doubleValue = current
    b.valueLabel.frame = NSRect(x: 265, y: 7, width: 52, height: 20)
    b.valueLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    b.valueLabel.alignment = .right
    b.valueLabel.textColor = .controlAccentColor
    b.setAccessibilityLabel(title)
    b.target = b
    b.action = #selector(Level.changed)
    b.isContinuous = true
    b.render()
    for v in [symbol, tag, b, b.valueLabel] as [NSView] { container.addSubview(v) }
    let row = NSMenuItem()
    row.view = container
    (targetMenu ?? menu).addItem(row)
    return b
  }
  func colorSubmenu(_ d: UInt32) {
    let colorMenu = group(menu, L10n.t("色彩与色域", "Color & Gamut"), "paintpalette")
    colorMenu.delegate = self
    builders[ObjectIdentifier(colorMenu)] = { [weak self, weak colorMenu] in
      guard let self, let colorMenu else { return }
      let hdr = HDRStatus.inspect(display: d)
      let activeGamut = ColorEngine.activeProfileName(display: d)
      self.info(colorMenu, L10n.t("当前色域 · ", "Gamut · ") + activeGamut, "swatchpalette")
      self.info(
        colorMenu, hdr.summary, hdr.supportsHDR ? "sun.max.trianglebadge.exclamationmark" : "display")
      if builtin(d) && hdr.supportsHDR {
        self.info(colorMenu, L10n.t("内屏 HDR 播放 · 系统自动管理", "Built-in HDR playback · Automatic"), "play.rectangle.fill")
      } else if hdr.supportsHDR {
        self.info(
          colorMenu,
          L10n.t("HDR 模式下软件色彩可能降低动态范围", "Software color may reduce HDR range"),
          "exclamationmark.triangle")
      }
      let gamutMenu = self.group(colorMenu, L10n.t("切换色域（ICC）", "Color Gamut (ICC)"), "circle.grid.cross")
      let currentURL = ColorEngine.currentProfileURL(display: d)?.standardizedFileURL
      let defItem = self.action(
        gamutMenu, L10n.t("恢复系统默认色域", "Restore System Default"), "arrow.uturn.backward.circle",
        #selector(switchGamut(_:)))
      defItem.representedObject = (d, Optional<URL>.none)
      if currentURL == nil { defItem.state = .on }
      gamutMenu.addItem(.separator())
      for p in ColorEngine.installedProfiles(displayOnly: true) {
        let row = self.action(
          gamutMenu, p.shortLabel == p.name ? p.shortLabel : "\(p.shortLabel) · \(p.name)",
          "eyedropper", #selector(switchGamut(_:)))
        row.representedObject = (d, Optional<URL>.some(p.url))
        row.toolTip = p.description
        if currentURL == p.url.standardizedFileURL { row.state = .on }
      }
      if !builtin(d), let preset = ColorEngine.shared.ddcColorCaps[d]?.colorPreset {
        let ddcMenu = self.group(colorMenu, L10n.t("硬件色彩预设（DDC）", "Color Preset (DDC)"), "dial.medium")
        for code in ColorEngine.ddcColorPresetOptions(max: preset.max) {
          let row = self.action(
            ddcMenu, ColorEngine.ddcColorPresetLabel(code), "slider.horizontal.2.square",
            #selector(switchDDCColorPreset(_:)))
          row.representedObject = (d, code)
          if preset.value == code { row.state = .on }
        }
      }
      colorMenu.addItem(.separator())
      if !builtin(d) {
        let failed = self.channels.values.filter { $0.d == d && $0.fallback }.map { String(format: "0x%02X", $0.id) }.sorted()
        if !failed.isEmpty {
          self.info(colorMenu, L10n.t("DDC 未响应 · ", "DDC unavailable · ") + failed.joined(separator: ", "), "exclamationmark.triangle")
        }
        self.action(colorMenu, L10n.t("重新检测硬件控制", "Retry hardware controls"), "arrow.clockwise", #selector(retryHardware(_:))).representedObject = d
        self.addRedmiRemote(d, into: colorMenu)
      }
      let st = ColorEngine.shared.state(for: d)
      let dimBar = self.level(
        L10n.t("超低亮度", "Dimming"), "moon.stars.fill", Double(st.brightnessDim), 20, 100, into: colorMenu)
      if !builtin(d) { self.channel(d, 16).extraDimmer = dimBar }
      dimBar.toolTip = L10n.t("通过 Gamma 曲线继续压暗，100% 为原始亮度。", "Software dimming via Gamma LUT.")
      dimBar.commit = { [weak dimBar] v in
        if !ColorEngine.shared.setDimming(d, v) { dimBar?.valueLabel.stringValue = L10n.t("失败", "Fail") }
        if !builtin(d) { dial.channel(d, 16).syncSoftware() }
      }
      let warmBar = self.level(
        L10n.t("暖色温", "Warmth"), "thermometer.medium", Double(st.warmth), 0, 100, into: colorMenu)
      warmBar.toolTip = L10n.t("减少蓝光比例，0% 为原始色温。", "Warm tint; 0% is neutral.")
      warmBar.commit = { [weak warmBar] v in
        if !ColorEngine.shared.setWarmth(d, v) { warmBar?.valueLabel.stringValue = L10n.t("失败", "Fail") }
      }
      let gammaBar = self.level("Gamma", "camera.filters", Double(st.gamma), 70, 130, into: colorMenu)
      gammaBar.toolTip = L10n.t("100% 为中性 Gamma。", "100% is neutral Gamma.")
      gammaBar.commit = { [weak gammaBar] v in
        if !ColorEngine.shared.setGamma(d, v) { gammaBar?.valueLabel.stringValue = L10n.t("失败", "Fail") }
      }
      colorMenu.addItem(.separator())
      let resetItem = self.action(
        colorMenu, L10n.t("恢复此屏幕色彩", "Reset Display Color"), "arrow.counterclockwise",
        #selector(resetSingleColor(_:)))
      resetItem.representedObject = d
      if #available(macOS 27.0, *) { self.showIcons(colorMenu) }
    }
  }
  @objc func switchGamut(_ sender: NSMenuItem) {
    guard let (d, url) = sender.representedObject as? (UInt32, URL?) else { return }
    let ok = ColorEngine.setCustomProfile(display: d, profileURL: url)
    Studio.shared.status = ok
      ? (url == nil ? "已恢复系统默认色域" : "已切换色域 · " + ColorEngine.activeProfileName(display: d))
      : "色域切换失败（可能需要系统权限）"
  }
  @objc func switchDDCColorPreset(_ sender: NSMenuItem) {
    guard let (d, code) = sender.representedObject as? (UInt32, Int) else { return }
    ColorEngine.shared.setDDCColorPreset(display: d, code: code) { ok in
      Studio.shared.status = ok
        ? "硬件色彩预设 · " + ColorEngine.ddcColorPresetLabel(code)
        : "硬件色彩预设切换失败"
    }
  }
  @objc func resetSingleColor(_ sender: NSMenuItem) {
    guard let d = sender.representedObject as? UInt32 else { return }
    _ = ColorEngine.shared.reset(d)
    channels.values.filter { $0.d == d }.forEach { $0.syncSoftware() }
  }
  private func addSystemAudioSlider(display d: UInt32) {
    guard let state = defaultOutputState() else {
      if let v = speaker() {
        let b = level(L10n.t("内置扬声器", "Speaker"), "speaker.wave.2.fill", Double(v) * 100)
        b.toolTip = L10n.t("只调整 Mac 内置扬声器。", "Built-in speakers only.")
        b.commit = { [weak b] val in
          if speaker(Float(val) / 100) == nil {
            b?.valueLabel.stringValue = L10n.t("失败", "Fail")
          } else {
            b?.iconView?.image = SymbolCache.image(
              Hardware.audioIconName(volumePercent: val, muted: false))
            if Studio.shared.hud { LevelHUD.shared.display(d, light: false, value: val) }
          }
        }
      }
      return
    }
    let pct = Int((state.volume * 100).rounded())
    let iconName = Hardware.audioIconName(volumePercent: pct, muted: state.muted)
    let b = level(
      L10n.t("系统音量", "Volume"), iconName, state.muted ? 0 : Double(state.volume) * 100)
    if state.muted { b.valueLabel.stringValue = L10n.t("静音", "Muted") }
    b.toolTip = state.name + L10n.t(" · 与系统音量/静音键实时同步（点喇叭静音）", " · Synced with system volume & mute keys (click icon to mute)")
    if let iconView = b.iconView, let rowView = iconView.superview {
      let muteBtn = NSButton(frame: NSRect(x: 10, y: 5, width: 24, height: 24))
      muteBtn.title = ""
      muteBtn.isBordered = false
      muteBtn.isTransparent = true
      muteBtn.target = self
      muteBtn.action = #selector(toggleSystemMute)
      muteBtn.toolTip = L10n.t("点击切换静音", "Click to toggle mute")
      rowView.addSubview(muteBtn)
    }
    b.commit = { [weak self, weak b] v in
      let mutedNow = defaultOutputMute() ?? false
      if v > 0 && mutedNow { _ = defaultOutputMute(false) }
      guard let actual = defaultOutputVolume(Float(v) / 100) else {
        b?.valueLabel.stringValue = L10n.t("失败", "Fail")
        return
      }
      let actualPct = Int((actual * 100).rounded())
      let mutedAfter = defaultOutputMute() ?? false
      if let b {
        Self.applyAudioState(b, icon: b.iconView, volume: actual, muted: mutedAfter)
      }
      if Studio.shared.hud {
        LevelHUD.shared.display(d, light: false, value: mutedAfter ? 0 : actualPct, muted: mutedAfter)
      }
      self?.syncLiveControls()
    }
    registerLiveAudio(slider: b, icon: b.iconView, display: d, deviceID: state.id)
  }
  func controls(_ d: UInt32, includeSystemAudio: Bool = true, section:MenuSection? = nil) {
    if CGDisplayIsBuiltin(d) != 0 {
      if let x = Hardware.light(d) {
        let b = level(L10n.t("亮度", "Brightness"), "sun.max.fill", Double(x) * 100)
        b.toolTip = L10n.t("与系统亮度键实时同步", "Synced with system brightness keys")
        b.commit = { [weak self, weak b] v in
          if Hardware.light(d, Float(v) / 100) == nil {
            b?.valueLabel.stringValue = L10n.t("失败", "Fail")
          } else {
            if Studio.shared.hud { LevelHUD.shared.display(d, light: true, value: v) }
            self?.syncLiveControls()
          }
        }
        registerLiveBrightness(display: d, slider: b)
      }
      section?.mark(.brightness)
      if ColorEngine.shared.state(for: d).contrast != 100 || CGDisplayGammaTableCapacity(d) > 1 {
        let b = level(
          L10n.t("软件对比度", "Contrast"), "circle.lefthalf.filled",
          Double(ColorEngine.shared.state(for: d).contrast), 70, 130)
        b.toolTip = L10n.t("100% 为原始曲线，退出时恢复。", "100% is neutral; restored on quit.")
        b.commit = { [weak b] v in
          if !ColorEngine.shared.setContrast(d, v) { b?.valueLabel.stringValue = L10n.t("失败", "Fail") }
        }
      }
      section?.mark(.contrast)
      if includeSystemAudio { addSystemAudioSlider(display: d) }
    } else if Hardware.onlineDuplicateKeys().contains(screenKey(d)) {
      info(menu, L10n.t("设备标识重复 · 暂停硬件控制", "Duplicate ID · DDC paused"), "exclamationmark.triangle")
      if includeSystemAudio { addSystemAudioSlider(display: d) }
    } else {
      for (code, title, icon) in [
        (16, L10n.t("亮度", "Brightness"), "sun.max.fill"),
        (18, L10n.t("对比度", "Contrast"), "circle.lefthalf.filled"),
        (98, L10n.t("屏幕音量", "Volume"), "speaker.wave.2.fill"),
      ] {
        let b = level(title, icon, 0)
        channel(d, UInt8(code)).attach(b)
        section?.mark(code == 16 ? .brightness : code == 18 ? .contrast : .monitorAudio)
      }
      if includeSystemAudio { addSystemAudioSlider(display: d) }
    }
    section?.mark(.audio)
    if !builtin(d) { rotationMenu(menu,d) }
    section?.mark(.rotation)
    if !builtin(d), let signal = HDRLink.read(d) {
      if HDRLink.target(d) != nil && !Hardware.onlineDuplicateKeys().contains(screenKey(d)) {
        let row = action(menu, L10n.t("高动态范围", "High Dynamic Range") + "  ·  " + HDRLink.output(d),
                         "sun.max.fill", #selector(switchHDR(_:)))
        row.state = signal.enabled ? .on : .off
        row.representedObject = d
        row.toolTip = L10n.t("切换 HDR10 / SDR，15 秒内未确认将恢复", "Switch HDR10 / SDR with 15-second rollback")
      } else {
        action(menu, HDRLink.output(d) + "  ·  " + L10n.t("系统设置…", "Settings…"), "display", #selector(settings))
      }
    }
    section?.mark(.hdr)
    colorSubmenu(d)
    section?.mark(.color)
  }
  func channel(_ d: UInt32, _ code: UInt8) -> MonitorChannel {
    let key = "\(d)-\(screenKey(d))-\(code)"
    if let cached = channels[key] { return cached }
    let new = MonitorChannel(d, code)
    channels[key] = new
    return new
  }
  @objc func resetCurves() {
    ColorEngine.shared.resetAll()
  }
}
// Shared cache and burst-coalescing coordinator for DDC/CI hotkey & preset access.
// Injectable transport lets automated tests verify coalescing and non-100 scaling without hardware writes.
final class DDCCoordinator {
  static let shared = DDCCoordinator()
  struct Entry {
    var value: Int
    var max: Int
    var stamp: Date
  }
  struct Slot {
    var cached: Entry?
    var inFlight = false
    var inFlightPercent: Int?
    var pendingPercent: Int?
    var pendingRaw: Int?
    var pendingDelta = 0
    var generation = 0
  }
  typealias ReadOp = (UInt32, String, UInt8) -> (Int, Int)?
  typealias WriteOp = (UInt32, String, UInt8, Int) -> (Int, Int)?
  let readOp: ReadOp
  let writeOp: WriteOp
  let settleUs: useconds_t
  let queue: DispatchQueue
  let cacheTTL: TimeInterval
  var slots = [String: Slot]()
  var onSync: ((String, Int, Int) -> Void)?
  var onDeliver: ((@escaping () -> Void) -> Void)
  init(
    readOp: @escaping ReadOp = { d, identity, code in
      guard CGDisplayIsOnline(d) != 0, screenKey(d) == identity, !builtin(d),
        let s = Hardware.service(d)
      else { return nil }
      return Hardware.ddc(s, code)
    },
    writeOp: @escaping WriteOp = { d, identity, code, raw in
      guard CGDisplayIsOnline(d) != 0, screenKey(d) == identity, !builtin(d),
        let s = Hardware.service(d), Hardware.ddc(s, code, raw) != nil
      else { return nil }
      usleep(140000)
      return Hardware.ddc(s, code)
    },
    settleUs: useconds_t = 0,
    queue: DispatchQueue = Dial.bus,
    cacheTTL: TimeInterval = 5.0,
    onDeliver: @escaping (@escaping () -> Void) -> Void = { block in
      RunLoop.main.perform(inModes: [.common, .eventTracking, .modalPanel], block: block)
    }
  ) {
    self.readOp = readOp
    self.writeOp = writeOp
    self.settleUs = settleUs
    self.queue = queue
    self.cacheTTL = cacheTTL
    self.onDeliver = onDeliver
  }
  static func key(_ d: UInt32, _ identity: String, _ code: UInt8) -> String {
    "\(d)-\(identity)-\(code)"
  }
  func record(_ d: UInt32, _ identity: String, _ code: UInt8, value: Int, max: Int) {
    let k = Self.key(d, identity, code)
    var slot = slots[k] ?? Slot()
    slot.cached = Entry(value: value, max: max, stamp: Date())
    slots[k] = slot
  }
  func prune(keeping validKeys: Set<String>) {
    slots = slots.filter { validKeys.contains($0.key) }
  }
  func cachedEntry(_ d: UInt32, _ identity: String, _ code: UInt8) -> Entry? {
    slots[Self.key(d, identity, code)]?.cached
  }
  func enqueueAdjust(
    display d: UInt32, identity: String, code: UInt8, delta: Int,
    onOptimistic: ((Int) -> Void)? = nil,
    onComplete: @escaping (Int?) -> Void
  ) {
    let k = Self.key(d, identity, code)
    var slot = slots[k] ?? Slot()
    slot.generation += 1
    slot.pendingRaw = nil
    if let base = slot.pendingPercent ?? slot.inFlightPercent {
      slot.pendingPercent = min(100, max(0, base + delta))
      slot.pendingDelta = 0
      onOptimistic?(slot.pendingPercent!)
    } else if let cached = slot.cached, Date().timeIntervalSince(cached.stamp) <= cacheTTL {
      let current = Hardware.percent(from: cached.value, max: cached.max)
      let next = min(100, max(0, current + delta))
      slot.pendingPercent = next
      slot.pendingDelta = 0
      onOptimistic?(next)
    } else {
      slot.pendingDelta += delta
    }
    let wasInFlight = slot.inFlight
    slot.inFlight = true
    slots[k] = slot
    if !wasInFlight { drain(k, display: d, identity: identity, code: code, onComplete: onComplete) }
  }
  func enqueueSetRaw(
    display d: UInt32, identity: String, code: UInt8, rawValue: Int,
    onComplete: @escaping ((Int, Int)?) -> Void
  ) {
    let k = Self.key(d, identity, code)
    var slot = slots[k] ?? Slot()
    slot.generation += 1
    slot.pendingRaw = max(0, rawValue)
    slot.pendingPercent = nil
    slot.pendingDelta = 0
    let wasInFlight = slot.inFlight
    slot.inFlight = true
    slots[k] = slot
    if !wasInFlight {
      drain(k, display: d, identity: identity, code: code, onComplete: { _ in }, onRawComplete: onComplete)
    }
  }
  private func drain(
    _ k: String, display d: UInt32, identity: String, code: UInt8,
    onComplete: @escaping (Int?) -> Void,
    onRawComplete: (((Int, Int)?) -> Void)? = nil
  ) {
    guard var slot = slots[k] else { return }
    let rawToWrite = slot.pendingRaw
    let targetPercent = slot.pendingPercent
    let deltaToApply = slot.pendingDelta
    let cachedFresh = slot.cached.flatMap {
      Date().timeIntervalSince($0.stamp) <= cacheTTL ? $0 : nil
    }
    slot.inFlightPercent = targetPercent
    slot.pendingRaw = nil
    slot.pendingPercent = nil
    slot.pendingDelta = 0
    slots[k] = slot
    queue.async { [self] in
      if let rawToWrite {
        if settleUs > 0 { usleep(settleUs) }
        let outcome = writeOp(d, identity, code, rawToWrite)
        onDeliver { [self] in
          finishDrain(
            k, display: d, identity: identity, code: code, result: outcome,
            onComplete: onComplete, onRawComplete: onRawComplete)
        }
        return
      }
      let base: (Int, Int)?
      if let cachedFresh {
        base = (cachedFresh.value, cachedFresh.max)
      } else {
        base = readOp(d, identity, code)
      }
      guard let (cur, maxVal) = base, maxVal > 0 else {
        onDeliver { [self] in
          finishDrain(
            k, display: d, identity: identity, code: code, result: nil,
            onComplete: onComplete, onRawComplete: onRawComplete)
        }
        return
      }
      let curPct = Hardware.percent(from: cur, max: maxVal)
      let desiredPct = min(100, max(0, targetPercent ?? (curPct + deltaToApply)))
      let desiredRaw = Hardware.rawValue(fromPercent: desiredPct, max: maxVal)
      let outcome: (Int, Int)?
      if desiredRaw == cur {
        outcome = (cur, maxVal)
      } else {
        if settleUs > 0 { usleep(settleUs) }
        outcome = writeOp(d, identity, code, desiredRaw)
      }
      onDeliver { [self] in
        finishDrain(
          k, display: d, identity: identity, code: code, result: outcome,
          onComplete: onComplete, onRawComplete: onRawComplete)
      }
    }
  }
  private func finishDrain(
    _ k: String, display d: UInt32, identity: String, code: UInt8, result: (Int, Int)?,
    onComplete: @escaping (Int?) -> Void,
    onRawComplete: (((Int, Int)?) -> Void)? = nil
  ) {
    guard var slot = slots[k] else { return }
    if let (x, m) = result {
      slot.cached = Entry(value: x, max: m, stamp: Date())
      slots[k] = slot
      onSync?(k, x, m)
    } else {
      slots[k] = slot
    }
    if slot.pendingRaw != nil || slot.pendingPercent != nil || slot.pendingDelta != 0 {
      if result == nil {
        // Clear pending work on hardware failure to avoid retry storms.
        slot.inFlightPercent = nil
        slot.pendingRaw = nil
        slot.pendingPercent = nil
        slot.pendingDelta = 0
        slot.inFlight = false
        slots[k] = slot
        onComplete(nil)
        onRawComplete?(nil)
        return
      }
      drain(
        k, display: d, identity: identity, code: code, onComplete: onComplete,
        onRawComplete: onRawComplete)
      return
    }
    slot.inFlightPercent = nil
    slot.inFlight = false
    slots[k] = slot
    onComplete(result.map { Hardware.percent(from: $0.0, max: $0.1) })
    onRawComplete?(result)
  }
}
// One channel per physical display and VCP code. Menu views can disappear
// while the serial hardware queue is still serving an earlier request.
final class MonitorChannel {
  static let freshTTL: TimeInterval = 2.5
  let d: UInt32, id: UInt8, identity: String
  weak var slider: Level?
  weak var extraDimmer: Level?
  var last: (Int, Int)?
  var stamp = Date.distantPast
  var pending: Int?
  var active = false
  var fallback = false
  var failures = 0
  var generation = 0
  init(_ display: UInt32, _ code: UInt8) {
    d = display
    id = code
    identity = screenKey(display)
  }
  func syncFromHardware(_ value: Int, max maximum: Int) {
    guard maximum > 0, !fallback else { return }
    last = (value, maximum)
    stamp = Date()
    failures = 0
    present()
  }
  func previewOptimistic(_ percent: Int) {
    guard let b = slider, b.cell?.isHighlighted != true, let (_, m) = last, m > 0 else { return }
    let raw = Hardware.rawValue(fromPercent: percent, max: m)
    b.isHidden = false
    b.isEnabled = true
    b.doubleValue = Double(raw)
    b.render()
  }
  func attach(_ b: Level) {
    slider = b
    b.isContinuous = false
    if fallback { showFallback(b); return }
    b.toolTip = "DDC/CI · 松手写入，滚轮微调"
    if let cached = DDCCoordinator.shared.cachedEntry(d, identity, id), cached.stamp > stamp {
      last = (cached.value, cached.max)
      stamp = cached.stamp
      failures = 0
    }
    b.commit = { [weak self] v in
      guard let self else { return }
      self.pending = v
      self.failures = 0
      self.refresh()
    }
    present()
    if Date().timeIntervalSince(stamp) > Self.freshTTL && !active {
      refresh()
    }
  }
  func present() {
    guard let b = slider else { return }
    if fallback { showFallback(b); return }
    if let (x, m) = last {
      b.isHidden = false
      b.isEnabled = true
      b.percent = m == 100
      b.maxValue = Double(m)
      if b.cell?.isHighlighted != true {
        b.doubleValue = Double(pending ?? x)
        b.render()
      }
      if failures > 0 { b.valueLabel.stringValue = "待核实" }
    } else {
      b.isEnabled = false
      b.isHidden = true
      b.valueLabel.stringValue = failures == 0 ? "读取中" : failures < 4 ? "重试中" : "无响应"
    }
  }
  func refresh() {
    guard !active, !fallback, !Hardware.onlineDuplicateKeys().contains(identity), CGDisplayIsOnline(d) != 0, screenKey(d) == identity,
      !builtin(d)
    else { return }
    active = true
    generation += 1
    let write = pending
    pending = nil
    Dial.bus.async { [self] in
      let result = Hardware.service(d).flatMap { s -> (Int, Int)? in
        guard CGDisplayIsOnline(d) != 0, screenKey(d) == identity else { return nil }
        if let v = write {
          guard Hardware.ddc(s, id, v) != nil else { return nil }
          usleep(140000)
        }
        return Hardware.ddc(s, id)
      }
      RunLoop.main.perform(inModes: [.common, .eventTracking, .modalPanel]) { [self] in
        if write != nil, let (x, m) = result, Studio.shared.hud, id == 16 || id == 98 {
          LevelHUD.shared.display(d, light: id == 16, value: Hardware.percent(from: x, max: m))
        }
        finish(result)
      }
    }
  }
  func finish(_ result: (Int, Int)?) {
    active = false
    if let result {
      last = result
      stamp = Date()
      failures = 0
      DDCCoordinator.shared.record(d, identity, id, value: result.0, max: result.1)
    } else {
      failures += 1
      stamp = .distantPast
      if failures >= 3 && pending == nil { fallback = true }
    }
    present()
    BrightnessFollower.shared.resolved(self)
    if pending != nil {
      refresh()
      return
    }
    guard result == nil, !fallback else { return }
    let token = generation
    let retry = Timer(timeInterval: 0.25 * Double(failures), repeats: false) { [weak self] _ in
      guard let self, token == self.generation, !self.fallback else { return }
      self.refresh()
    }
    RunLoop.main.add(retry, forMode: .common)
  }
}
