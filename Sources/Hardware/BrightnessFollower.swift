import AppKit

/// A listen-only tap never consumes a system event. The active media-key
/// monitor takes precedence whenever it is installed.
final class BrightnessFollower {
  static let shared = BrightnessFollower()
  private var port: CFMachPort?
  private var source: CFRunLoopSource?
  var listening: Bool { port.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }
  private var edges = BrightnessEdges()
  private var pending = [String:Int]()

  static func delta(for event: MediaKeyEvent, step: Int) -> Int? {
    guard event.isDown, !event.isRepeat else { return nil }
    let amount = min(15, max(1, step))
    switch event.kind {
    case .brightnessUp: return amount
    case .brightnessDown: return -amount
    default: return nil
    }
  }

  func requestAccess() {
    let agent = KeyAgent.shared
    do {
      if !agent.installed || !FileManager.default.fileExists(atPath:KeyAgent.location.path) { try agent.install() }
      agent.start(request:true)
      configure()
      NSWorkspace.shared.activateFileViewerSelecting([KeyAgent.location])
      if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
        NSWorkspace.shared.open(url)
      }
    } catch { dial.warn(error.localizedDescription) }
  }

  func updateStatus() {
    let studio = Studio.shared
    let external = screens().filter { !builtin($0) }
    let active = MediaKeyMonitor.shared.isActive
    let shouldListen = studio.followBrightness && !active && !external.isEmpty
    let agent = KeyAgent.shared
    let message: String
    if !studio.followBrightness { message = "" }
    else if external.isEmpty { message = L10n.t("等待外接显示器","Waiting for external display") }
    else if active { message = L10n.t("由原生功能键接管处理","Full capture active") }
    else if agent.ready { message = L10n.t("独立助手已连接","ScreenDialKeys connected") }
    else if agent.installed && !agent.unavailable { message = L10n.t("正在连接助手…","Connecting…") }
    else if listening || BrightnessHID.shared.active { message = L10n.t("主程序监听中","App listener active") }
    else { message = L10n.t("请允许 ScreenDialKeys 输入监控","Allow Input Monitoring for ScreenDialKeys") }
    if studio.followStatus != message { studio.followStatus = message }
    let needsAccess = shouldListen && !agent.ready
    if studio.followNeedsAccess != needsAccess { studio.followNeedsAccess = needsAccess }
  }

  func configure() {
    let studio = Studio.shared
    let external = screens().filter { !builtin($0) }
    let agent = KeyAgent.shared
    let enabled = studio.followBrightness && !MediaKeyMonitor.shared.isActive && !external.isEmpty
    defer { updateStatus() }
    if !enabled { agent.stop() }
    else if agent.installed { agent.start() }
    let shouldListen = enabled && !agent.installed
    if !shouldListen { BrightnessHID.shared.stop() }
    if !shouldListen || (port != nil && !listening) {
      if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
      if let port { CFMachPortInvalidate(port) }
      port = nil
      source = nil
      if !enabled { pending.removeAll() }
      if !enabled { return }
    }
    let valid = Set(external.map { DDCCoordinator.key($0,screenKey($0),16) })
    pending = pending.filter { valid.contains($0.key) }
    guard shouldListen else { return }
    if let port { CGEvent.tapEnable(tap: port, enable: true); return }
    guard CGPreflightListenEventAccess() || AXIsProcessTrusted() else { return }
    BrightnessHID.shared.onPress = { [weak self] sign in
      self?.submit(sign * Studio.shared.step, hardware:true)
    }
    BrightnessHID.shared.start()
    guard let tap = CGEvent.tapCreate(
      tap: .cghidEventTap, place: .headInsertEventTap, options: .listenOnly,
      eventsOfInterest: 1 << 14,
      callback: { _, type, event, _ in
        let monitor = BrightnessFollower.shared
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
          if let port = monitor.port { CGEvent.tapEnable(tap: port, enable: true) }
        } else if type.rawValue == 14 {
          monitor.receive(event)
        }
        return Unmanaged.passUnretained(event)
      }, userInfo: nil),
      let src = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return }
    port = tap
    source = src
    CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
  }

  func receive(_ event: CGEvent) {
    guard event.type.rawValue == 14, let ns = NSEvent(cgEvent: event),
          let parsed = MediaKeyEvent.parse(subtype: Int(ns.subtype.rawValue), data1: ns.data1),
          let delta = Self.delta(for: parsed, step: Studio.shared.step) else { return }
    submit(delta, hardware:false)
  }

  func submit(_ delta: Int, hardware: Bool) {
    guard edges.accept(delta.signum(), hardware:hardware, at:ProcessInfo.processInfo.systemUptime) else { return }
    RunLoop.main.perform(inModes: [.common,.eventTracking,.modalPanel]) { self.follow(delta) }
  }

  private func follow(_ delta: Int) {
    let studio = Studio.shared
    guard studio.followBrightness, !MediaKeyMonitor.shared.isActive, studio.recording == nil else { return }
    studio.brightnessFeedback = delta > 0 ? L10n.t("已收到调亮键", "Brightness up received") : L10n.t("已收到调暗键", "Brightness down received")
    let ids = screens()
    let pointer = ids.count == 1 ? ids.first : NSScreen.screens.first {
      $0.frame.contains(NSEvent.mouseLocation)
    }?.deviceDescription[.init("NSScreenNumber")] as? UInt32
    let route = MediaKeyRouter.route(kind: delta > 0 ? .brightnessUp : .brightnessDown,
      mode: studio.mediaMode, fixedKey: studio.mediaFixedKey, pointerDisplay: pointer,
      displays: ids.map { ($0,screenKey($0),builtin($0)) }, duplicates: Hardware.onlineDuplicateKeys(ids))
    guard case .intercept(let targets) = route else { return }
    for d in targets where !builtin(d) {
      let ch = dial.channel(d,16)
      if ch.usesSoftware {
        ch.adjustDimming(delta)
      } else if ch.last == nil {
        let key = DDCCoordinator.key(d,ch.identity,16)
        pending[key] = min(80,max(-80,(pending[key] ?? 0) + delta))
        if !ch.active { ch.refresh() }
      }
    }
  }

  func resolved(_ ch: MonitorChannel) {
    guard ch.id == 16, ch.last != nil || ch.fallback else { return }
    let key = DDCCoordinator.key(ch.d,ch.identity,16)
    guard let delta = pending.removeValue(forKey:key), delta != 0, ch.usesSoftware,
          dial.channels[key] === ch, Studio.shared.followBrightness,
          !MediaKeyMonitor.shared.isActive else { return }
    ch.adjustDimming(delta)
  }
}
