import AppKit
import CoreAudio
import IOKit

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
  static func identity(_ dev: io_service_t) -> String? {
    let options = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
    guard
      let attrs = IORegistryEntrySearchCFProperty(
        dev, kIOServicePlane, "DisplayAttributes" as CFString, nil, options) as? [String: Any],
      let p = attrs["ProductAttributes"] as? [String: Any],
      let v = p["LegacyManufacturerID"] as? NSNumber, let m = p["ProductID"] as? NSNumber
    else { return nil }
    let serial = (p["SerialNumber"] as? NSNumber)?.uint32Value ?? 0
    return "\(v.uint32Value)-\(m.uint32Value)-\(serial)"
  }
  static func service(_ display: UInt32) -> CFTypeRef? {
    guard let io, let f = dlsym(io, "IOAVServiceCreateWithService") else { return nil }
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var n: UInt32 = 0
    guard CGGetOnlineDisplayList(32, &ids, &n) == .success else { return nil }
    let connected = ids.prefix(Int(n)).filter { !builtin($0) }.map(screenKey)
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
      if IORegistryEntryCreateCFProperty(dev, "Location" as CFString, nil, 0)?.takeRetainedValue()
        as? String == "External"
      {
        devices.append(dev)
      } else {
        IOObjectRelease(dev)
      }
    }
    guard let i = match(screenKey(display), devices.map(identity), connected) else { return nil }
    return unsafeBitCast(f, to: Create.self)(nil, devices[i])?.takeRetainedValue()
  }
  static func ddc(_ s: CFTypeRef, _ code: UInt8, _ value: Int? = nil) -> (Int, Int)? {
    guard let io, let w = dlsym(io, "IOAVServiceWriteI2C"), let r = dlsym(io, "IOAVServiceReadI2C")
    else { return nil }
    var buf: [UInt8] = [0x82, 1, code]
    if let v = value { buf = [0x84, 3, code, UInt8(v >> 8), UInt8(v & 255)] }
    buf.append(buf.reduce(0x6e ^ 0x51, ^))
    let n = UInt32(buf.count)
    let a = unsafeBitCast(w, to: Transfer.self)(s, 0x37, 0x51, &buf, n)
    usleep(80000)
    if a != 0 { return nil }
    if let v = value { return (v, 0) }
    var b = [UInt8](repeating: 0, count: 11)
    let e = unsafeBitCast(r, to: Transfer.self)(s, 0x37, 0, &b, 11)
    if CommandLine.arguments.contains("--probe") { print(code, a, e, b) }
    guard e == 0, b[0] == 0x6e, b[1] == 0x88, b[2] == 2, b[3] == 0, b[4] == code,
      b.reduce(0x50, ^) == 0
    else { return nil }
    let m = Int(b[6]) * 256 + Int(b[7])
    let v = Int(b[8]) * 256 + Int(b[9])
    return m > 0 && v <= m ? (v, m) : nil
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
func speaker(_ set: Float? = nil) -> Float? {
  var a = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
  var n: UInt32 = 0
  guard AudioObjectGetPropertyDataSize(1, &a, 0, nil, &n) == 0 else { return nil }
  var ids = [UInt32](repeating: 0, count: Int(n) / 4)
  guard AudioObjectGetPropertyData(1, &a, 0, nil, &n, &ids) == 0 else { return nil }
  for id in ids {
    a.mSelector = kAudioDevicePropertyTransportType
    a.mScope = kAudioObjectPropertyScopeGlobal
    var t: UInt32 = 0
    n = 4
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &t) == 0,
      t == kAudioDeviceTransportTypeBuiltIn
    else { continue }
    a.mScope = kAudioDevicePropertyScopeOutput
    a.mSelector = kAudioDevicePropertyVolumeScalar
    var writable: DarwinBoolean = false
    guard AudioObjectIsPropertySettable(id, &a, &writable) == 0, writable.boolValue else {
      continue
    }
    if var v = set, AudioObjectSetPropertyData(id, &a, 0, nil, n, &v) != 0 { return nil }
    var x: Float = 0
    if AudioObjectGetPropertyData(id, &a, 0, nil, &n, &x) == 0 { return x }
  }
  return nil
}
struct Curve {
  var r, g, b: [Float]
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
    _ title: String, _ icon: String, _ current: Double, _ min: Double = 0, _ max: Double = 100
  ) -> Level {
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 330, height: 34))
    let symbol = NSImageView(frame: NSRect(x: 13, y: 8, width: 18, height: 18))
    symbol.image = NSImage(systemSymbolName: icon, accessibilityDescription: title)
    symbol.contentTintColor = .secondaryLabelColor
    let tag = NSTextField(labelWithString: title)
    tag.font = .systemFont(ofSize: 12)
    tag.frame = NSRect(x: 36, y: 7, width: 81, height: 20)
    let b = Level(frame: NSRect(x: 117, y: 5, width: 148, height: 24))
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
    menu.addItem(row)
    return b
  }
  func controls(_ d: UInt32) {
    if CGDisplayIsBuiltin(d) != 0 {
      if let x = Hardware.light(d) {
        let b = level("亮度", "sun.max.fill", Double(x) * 100)
        b.commit = { [weak b] v in
          if Hardware.light(d, Float(v) / 100) == nil {
            b?.valueLabel.stringValue = "失败"
          } else if Studio.shared.hud {
            LevelHUD.shared.display(d, light: true, value: v)
          }
        }
      }
      if let base = curves[d] ?? Curve(d) {
        let b = level("软件对比度", "circle.lefthalf.filled", Double(contrast[d] ?? 100), 70, 130)
        b.toolTip = "100% 为原始曲线，退出时恢复。"
        b.commit = { [weak self, weak b] v in
          guard base.apply(d, Float(v) / 100) else {
            b?.valueLabel.stringValue = "失败"
            return
          }
          self?.curves[d] = v == 100 ? nil : base
          self?.contrast[d] = v
        }
      }
      if let v = speaker() {
        let b = level("内置扬声器", "speaker.wave.2.fill", Double(v) * 100)
        b.toolTip = "只调整 Mac 内置扬声器，不改变耳机音量或输出设备。"
        b.commit = { [weak b] v in
          if speaker(Float(v) / 100) == nil {
            b?.valueLabel.stringValue = "失败"
          } else if Studio.shared.hud {
            LevelHUD.shared.display(d, light: false, value: v)
          }
        }
      }
    } else if screens().filter({ screenKey($0) == screenKey(d) }).count > 1 {
      info(menu, "设备标识重复 · 暂停硬件控制", "exclamationmark.triangle")
    } else {
      for (code, title, icon) in [
        (16, "亮度", "sun.max.fill"), (18, "对比度", "circle.lefthalf.filled"),
        (98, "屏幕音量", "speaker.wave.2.fill"),
      ] {
        let b = level(title, icon, 0)
        channel(d, UInt8(code)).attach(b)
      }
    }
  }
  func channel(_ d: UInt32, _ code: UInt8) -> MonitorChannel {
    let key = "\(d)-\(screenKey(d))-\(code)"
    if let cached = channels[key] { return cached }
    let new = MonitorChannel(d, code)
    channels[key] = new
    return new
  }
  @objc func resetCurves() {
    for (d, base) in curves { _ = base.apply(d, 1) }
    curves.removeAll()
    contrast.removeAll()
  }
}
// One channel per physical display and VCP code. Menu views can disappear
// while the serial hardware queue is still serving an earlier request.
final class MonitorChannel {
  let d: UInt32, id: UInt8, identity: String
  weak var slider: Level?
  var last: (Int, Int)?
  var stamp = Date.distantPast
  var pending: Int?
  var active = false
  var failures = 0
  var generation = 0
  init(_ display: UInt32, _ code: UInt8) {
    d = display
    id = code
    identity = screenKey(display)
  }
  func attach(_ b: Level) {
    slider = b
    b.isContinuous = false
    b.toolTip = "DDC/CI · 松手写入，滚轮微调"
    b.commit = { [weak self] v in
      guard let self else { return }
      self.pending = v
      self.failures = 0
      self.refresh()
    }
    present()
    if Date().timeIntervalSince(stamp) > 0.8 {
      failures = 0
      refresh()
    }
  }
  func present() {
    guard let b = slider else { return }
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
    guard !active, CGDisplayIsOnline(d) != 0, screenKey(d) == identity,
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
          LevelHUD.shared.display(d, light: id == 16, value: 100 * x / m)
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
    } else {
      failures += 1
      stamp = .distantPast
    }
    present()
    if pending != nil {
      refresh()
      return
    }
    guard result == nil, failures < 4 else { return }
    let token = generation
    let retry = Timer(timeInterval: 0.25 * Double(failures), repeats: false) { [weak self] _ in
      guard let self, token == self.generation, self.slider != nil else { return }
      self.refresh()
    }
    RunLoop.main.add(retry, forMode: .common)
  }
}
