import Carbon.HIToolbox
import SwiftUI

struct Memory: Codable {
  var width: Int, height: Int, pixels: Int, rate: Double
  var light: Float?, sound: Float?, tone: Int?
  var softwareLight: Int?, softwareTone: Int?
  var hdrEnabled: Bool?
  var rotation: Int?
  var position: SavedPosition?
  func merging(_ newer: Memory) -> Memory {
    var merged = newer
    merged.light = newer.softwareLight == nil ? (newer.light ?? light) : nil
    merged.sound = newer.sound ?? sound
    merged.tone = newer.softwareTone == nil ? (newer.tone ?? tone) : nil
    return merged
  }
  var summary: String {
    var a = ["\(width) × \(height)", "\(Int(rate.rounded())) Hz"]
    if let position { a.append(position.primary ? L10n.t("主屏","Main") : "(\(position.x), \(position.y))") }
    if let rotation { a.append("\(rotation)°") }
    if let hdrEnabled { a.append(hdrEnabled ? "HDR10" : "SDR") }
    if let softwareLight { a.append(L10n.t("软件亮度", "Dimming") + " \(softwareLight)%") }
    if let softwareTone { a.append(L10n.t("软件对比", "SW contrast") + " \(softwareTone)%") }
    if let light { a.append(L10n.t("亮度", "Bright") + " \(Int((light*100).rounded()))%") }
    if let tone { a.append(L10n.t("对比", "Contrast") + " \(tone)%") }
    if let sound { a.append(L10n.t("音量", "Vol") + " \(Int((sound*100).rounded()))%") }
    return a.joined(separator: "  ·  ")
  }
  func matches(_ m: CGDisplayMode) -> Bool {
    m.width == width && m.height == height && m.pixelWidth == pixels
      && abs(m.refreshRate - rate) < 0.01
  }
}
typealias SceneMap = [String: Memory]
var names: [String] { [L10n.t("办公", "Office"), L10n.t("阅读", "Reading"), L10n.t("影音", "Cinema")] }
let glyphs = ["desktopcomputer", "book", "film"]
func screenKey(_ d: UInt32) -> String {
  "\(CGDisplayVendorNumber(d))-\(CGDisplayModelNumber(d))-\(CGDisplaySerialNumber(d))"
}
func screens() -> [UInt32] {
  NSScreen.screens.compactMap { $0.deviceDescription[.init("NSScreenNumber")] as? UInt32 }
}
func builtin(_ d: UInt32) -> Bool { CGDisplayIsBuiltin(d) != 0 }
func getDDC(_ d: UInt32, _ code: UInt8, _ value: Int? = nil, delta: Int? = nil) async -> Int? {
  let key = screenKey(d)
  guard !builtin(d) else { return nil }
  return await withCheckedContinuation { continuation in
    Dial.bus.async {
      func transfer() -> (Int, Int)? {
        guard CGDisplayIsOnline(d) != 0, screenKey(d) == key else { return nil }
        guard let s = Hardware.service(d), let (x, m) = Hardware.ddc(s, code), m > 0 else {
          return nil
        }
        let currentPct = Hardware.percent(from: x, max: m)
        let desiredPct = delta.map { min(100, max(0, currentPct + $0)) } ?? value
        guard let pct = desiredPct else { return (x, m) }
        let raw = Hardware.rawValue(fromPercent: pct, max: m)
        guard x != raw else { return (x, m) }
        guard (0...100).contains(pct), Hardware.ddc(s, code, raw) != nil else { return nil }
        usleep(160000)
        return Hardware.ddc(s, code)
      }
      let result = transfer()
      if let (x, m) = result {
        RunLoop.main.perform(inModes: [.common, .eventTracking, .modalPanel]) {
          DDCCoordinator.shared.record(d, key, code, value: x, max: m)
          DDCCoordinator.shared.onSync?(DDCCoordinator.key(d, key, code), x, m)
        }
      }
      continuation.resume(returning: result.map { Hardware.percent(from: $0.0, max: $0.1) })
    }
  }
}
final class Studio: NSObject, ObservableObject, NSWindowDelegate {
  static let shared = Studio()
  let prefs = UserDefaults.standard
  var recallTask: Task<Void,Never>?
  @Published var remembered = [RememberedDesktop]() {
    didSet { prefs.set(try? JSONEncoder().encode(remembered),forKey:"layouts313") }
  }
  @Published var recallEnabled = false {
    didSet {
      prefs.set(recallEnabled,forKey:"layoutRecall313")
      if !recallEnabled { cancelRecall() }
    }
  }
  @Published var menuOrder = MenuOrder() {
    didSet {
      prefs.set(menuOrder.order.map(\.rawValue),forKey:"menuOrder313")
      prefs.set(menuOrder.hidden.map(\.rawValue),forKey:"hiddenMenu313")
    }
  }
  @Published var presetLabels = [String]()
  @Published var scenes = [SceneMap](repeating: [:], count: 3)
  @Published var busy = false
  @Published var status = "准备就绪"
  @Published var wake = true
  @Published var reconnect = true
  @Published var keys = true
  @Published var followBrightness = true
  @Published var brightnessFeedback = ""
  @Published var followStatus = ""
  @Published var followNeedsAccess = false
  @Published var mediaKeys = false
  @Published var mediaMode = 0
  @Published var mediaFixedKey = ""
  @Published var mediaStatus = "未启用原生功能键"
  @Published var diagLines = [String]()
  @Published var diagReportText = ""
  @Published var copiedDiag = false
  @Published var iccProfiles = [ColorProfileInfo]()
  @Published var aliases = [String: String]()
  private var aliasSaveWork: DispatchWorkItem?
  @Published var step = 5
  func displayName(for key: String, fallback: String) -> String {
    guard let custom = aliases[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
      !custom.isEmpty
    else { return fallback }
    return custom
  }
  func setAlias(_ raw: String, for key: String) {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { aliases.removeValue(forKey: key) } else { aliases[key] = trimmed }
    aliasSaveWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.prefs.set(self.aliases, forKey: "displayAliases")
      self.aliasSaveWork = nil
    }
    aliasSaveWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
  }
  func flushAliasSave() {
    guard let work = aliasSaveWork else { return }
    work.cancel()
    aliasSaveWork = nil
    prefs.set(aliases, forKey: "displayAliases")
  }
  func refreshDiagnostics() {
    diagLines = Hardware.diagnoseLines()
    copiedDiag = false
    let backupCount = screens().compactMap { Profile($0, modes: dial.catalogs[$0]) }.filter(\.hasBackup).count
    let axStatus = MediaKeyMonitor.hasPermission() ? L10n.t("已授权", "Granted") : L10n.t("未授权", "Not Granted")
    let sysLine = "macOS " + ProcessInfo.processInfo.operatingSystemVersionString
    let hdrProbe = ColorEngine.hdrSymbolProbe()
    let hdrSummaries = Hardware.onlineDisplays().map {
      (builtin($0) ? L10n.t("内屏: ", "Built-in: ") : L10n.t("外屏: ", "External: "))
        + (builtin($0) ? "" : HDRLink.output($0) + " · ") + HDRStatus.inspect(display: $0).summary
    }
    diagReportText =
      ([
        "ScreenDial \(UpdaterCore.currentVersion())",
        sysLine,
        L10n.t("辅助功能权限: ", "Accessibility: ") + axStatus,
        L10n.t("亮度键跟随: ", "Brightness follow: ") + (followBrightness ? followStatus : L10n.t("已关闭", "Off")),
        L10n.t("已备份 HiDPI 配置的在线屏幕: ", "Backed-up HiDPI online displays: ") + "\(backupCount)",
      ] + diagLines + hdrSummaries + [hdrProbe])
      .joined(separator: "\n")
  }
  func refreshLanguageText() {
    MediaKeyMonitor.shared.refreshStatusText()
    Updater.shared.refreshLanguage()
    binding = keys
      ? L10n.t("已注册 \(hotkeys.count) / 8 组快捷键", "Registered \(hotkeys.count) / 8 shortcuts")
      : L10n.t("已关闭全局快捷键", "Global shortcuts disabled")
    if status == "准备就绪" || status == "Ready" {
      status = L10n.t("准备就绪", "Ready")
    }
    ColorEngine.shared.invalidateMeta()
    if page == 5 { refreshDiagnostics() }
  }
  @Published var target = 0
  @Published var selected = 0
  @Published var page = 0
  @Published var binding = "未注册"
  var window: NSWindow?
  var hotkeys = [EventHotKeyRef]()
  var known = Set<String>()
  var pending = Set<String>()
  var work: DispatchWorkItem?
  var observers = [NSObjectProtocol]()
  @Published var slots = Shortcut.defaults
  @Published var recording: Int?
  @Published var hud = true
  var registered = Set<Int>()
  var monitor: Any?
  @MainActor func capture() async -> SceneMap {
    var result = SceneMap()
    let layout = DesktopLayout.read()
    let active = screens()
    let duplicates = Hardware.onlineDuplicateKeys()
    for d in active {
      let k = screenKey(d)
      guard !duplicates.contains(k), let m = CGDisplayCopyDisplayMode(d)
      else { continue }
      let local = builtin(d)
      let softLight = !local && dial.channel(d, 16).usesSoftware
      let softTone = !local && dial.channel(d, 18).usesSoftware
      let state = ColorEngine.shared.state(for: d)
      result[k] = Memory(
        width: m.width, height: m.height, pixels: m.pixelWidth, rate: m.refreshRate,
        light: local ? Hardware.light(d) : softLight ? nil : await getDDC(d, 16).map { Float($0) / 100 },
        sound: local ? speaker() : await getDDC(d, 98).map { Float($0) / 100 },
        tone: local ? state.contrast : softTone ? nil : await getDDC(d, 18),
        softwareLight: softLight ? state.brightnessDim : nil,
        softwareTone: softTone ? state.contrast : nil,
        hdrEnabled: HDRLink.target(d) == nil ? nil : HDRLink.read(d)?.enabled,
        rotation: Rotation.supported(d) ? Rotation.current(d) : nil,
        position: layout?.saved(d))
    }
    return result
  }
  func save() {
    prefs.set(try? JSONEncoder().encode(slots), forKey: "shortcuts")
    prefs.set(hud, forKey: "hud")
    prefs.set(try? JSONEncoder().encode(Array(scenes.prefix(3))),forKey:"profiles3")
    prefs.set(try? JSONEncoder().encode(Array(scenes.dropFirst(3))),forKey:"presetCopies313")
    prefs.set(presetLabels,forKey:"presetLabels313")
    for (k, v) in [
      "wake": wake, "reconnect": reconnect, "keys": keys, "mediaKeys": mediaKeys, "followBrightness": followBrightness,
    ] { prefs.set(v, forKey: k) }
    prefs.set(mediaMode, forKey: "mediaMode")
    prefs.set(mediaFixedKey, forKey: "mediaFixedKey")
    prefs.set(step, forKey: "step")
    prefs.set(target, forKey: "target")
    prefs.set(selected, forKey: "selected")
  }
  func windowWillClose(_ notification: Notification) {
    guard let w = notification.object as? NSWindow, w === window else { return }
    flushAliasSave()
    stopRecording()
    w.contentViewController = nil
    window = nil
    iccProfiles = []
    diagLines = []
    diagReportText = ""
  }
  func windowDidResignKey(_ notification: Notification) {
    guard let w = notification.object as? NSWindow, w === window else { return }
    stopRecording()
  }
  func start() {
    prefs.register(defaults: [
      "wake": true, "reconnect": true, "keys": true, "mediaKeys": false, "followBrightness": true, "mediaMode": 0, "step": 5,
    ])
    hud = prefs.object(forKey: "hud") as? Bool ?? true
    if let data = prefs.data(forKey: "shortcuts"),
      let saved = try? JSONDecoder().decode([Shortcut].self, from: data), saved.count == 8
    {
      slots = saved
    }
    observers.append(
      NotificationCenter.default.addObserver(
        forName: NSApplication.willTerminateNotification, object: nil, queue: .main
      ) { [weak self] _ in
        self?.flushAliasSave()
      })
    wake = prefs.bool(forKey: "wake")
    reconnect = prefs.bool(forKey: "reconnect")
    keys = prefs.bool(forKey: "keys")
    followBrightness = prefs.bool(forKey: "followBrightness")
    mediaKeys = prefs.bool(forKey: "mediaKeys")
    mediaMode = prefs.integer(forKey: "mediaMode")
    mediaFixedKey = prefs.string(forKey: "mediaFixedKey") ?? ""
    aliases = prefs.dictionary(forKey: "displayAliases") as? [String: String] ?? [:]
    loadPersonalization()
    target = prefs.integer(forKey: "target")
    step = prefs.integer(forKey: "step")
    if !loadLibrary() {
      busy = true
      Task { @MainActor in
        defer { busy = false }
        let now = await capture()
        scenes = [
          now,
          now.mapValues {
            var a = $0
            a.light = 0.55
            return a
          },
          now.mapValues {
            var a = $0
            a.light = 0.75
            return a
          },
        ]
        save()
      }
    }
    known = Set(screens().map(screenKey))
    queueRecall(known)
    dial.probeExternalControls()
    let center = NSWorkspace.shared.notificationCenter
    for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
      observers.append(
        center.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.woke() })
    }
    observers.append(
      NotificationCenter.default.addObserver(
        forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.changed(Set(screens().map(screenKey))) })
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, _ in
        var id = EventHotKeyID()
        guard
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == 0x5344_4941
        else { return OSStatus(eventNotHandledErr) }
        Studio.shared.press(Int(id.id))
        return noErr
      }, 1, &spec, nil, nil)
    bind()
    MediaKeyMonitor.shared.enabled = mediaKeys
    observers.append(NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { _ in
      BrightnessFollower.shared.configure()
    })
    Task { @MainActor in Updater.shared.checkIfDue() }
  }
  func unbind() {
    hotkeys.forEach { UnregisterEventHotKey($0) }
    hotkeys = []
    registered = []
  }
  func bind() {
    unbind()
    if keys {
      for (i, key) in slots.enumerated() {
        var ref: EventHotKeyRef?
        if RegisterEventHotKey(
          key.key, key.modifiers,
          EventHotKeyID(signature: 0x5344_4941, id: UInt32(i)), GetApplicationEventTarget(), 0, &ref
        ) == noErr, let ref {
          hotkeys.append(ref)
          registered.insert(i)
        }
      }
    }
    binding = keys
      ? L10n.t("已注册 \(hotkeys.count) / 8 组快捷键", "Registered \(hotkeys.count) / 8 shortcuts")
      : L10n.t("已关闭全局快捷键", "Global shortcuts disabled")
  }
  func press(_ i: Int) {
    Task { @MainActor in await handle(i) }
  }
  @MainActor func handle(_ i: Int) async {
    guard recording == nil, slots.indices.contains(i) else { return }
    if i == 7 {
      show()
      return
    }
    if i >= 4 {
      apply(i - 4)
      return
    }
    guard !busy else { return }
    cancel()
    let pointer =
      NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }?.deviceDescription[
        .init("NSScreenNumber")] as? UInt32
    let active = screens()
    let ds = active.filter { d in
      (target == 0 ? d == pointer : target == 1 ? builtin(d) : !builtin(d))
    }
    guard let d = ds.count == 1 ? ds.first : ds.first(where: { $0 == pointer }) else {
      status =
        (target == 2 && ds.count > 1) ? "请将鼠标移至目标外接显示器" : "目标屏幕未连接"
      return
    }
    let light = i < 2
    let delta = (i == 0 || i == 3) ? step : -step
    if builtin(d) {
      var actual: Int?
      var mutedNow = false
      if light {
        if let x = Hardware.light(d) {
          let v = max(0, min(1, x + Float(delta) / 100))
          if Hardware.light(d, v) != nil { actual = Int((v * 100).rounded()) }
        }
      } else {
        if delta > 0 && (defaultOutputMute() ?? false) { _ = defaultOutputMute(false) }
        if let x = defaultOutputVolume() {
          let v = max(0, min(1, x + Float(delta) / 100))
          if let out = defaultOutputVolume(v) {
            actual = Int((out * 100).rounded())
            mutedNow = defaultOutputMute() ?? false
          }
        } else if let x = speaker() {
          let v = max(0, min(1, x + Float(delta) / 100))
          if speaker(v) != nil { actual = Int((v * 100).rounded()) }
        }
      }
      if hud, let actual {
        LevelHUD.shared.display(d, light: light, value: mutedNow ? 0 : actual, muted: mutedNow)
      }
      status =
        mutedNow
        ? L10n.t("系统音量 · 已静音", "System Audio · Muted")
        : (L10n.t("内建", "Built-in ") + (light ? L10n.t("亮度", "Brightness") : L10n.t("音量", "Volume"))
          + (actual.map { " · \($0)%" } ?? L10n.t("调整失败", " failed")))
      dial.syncLiveControls()
      return
    }
    let identity = screenKey(d)
    if Hardware.onlineDuplicateKeys().contains(identity) {
      status = "设备标识重复 · 暂停硬件控制"
      return
    }
    if light && dial.channel(d, 16).usesSoftware {
      dial.channel(d, 16).adjustDimming(delta)
      return
    }
    if !light && dial.channel(d, 98).fallback {
      if let cur = defaultOutputVolume() {
        if delta > 0 && defaultOutputMute() == true { _ = defaultOutputMute(false) }
        if let next = defaultOutputVolume(max(0, min(1, cur + Float(delta) / 100))) {
          let pct = Int((next * 100).rounded())
          let muted = defaultOutputMute() ?? false
          if hud { LevelHUD.shared.display(d, light: false, value: muted ? 0 : pct, muted: muted) }
          dial.syncLiveControls()
          return
        }
      }
      status = L10n.t("系统音量不可调", "System volume unavailable")
      return
    }
    let code: UInt8 = light ? 16 : 98
    DDCCoordinator.shared.enqueueAdjust(
      display: d, identity: identity, code: code, delta: delta,
      onOptimistic: { [weak self] pct in
        guard let self else { return }
        dial.channels[DDCCoordinator.key(d, identity, code)]?.previewOptimistic(pct)
        if self.hud { LevelHUD.shared.display(d, light: light, value: pct) }
        self.status = "外接" + (light ? "亮度" : "音量") + " · \(pct)%"
      },
      onComplete: { [weak self] actual in
        guard let self else { return }
        if let actual {
          if self.hud { LevelHUD.shared.display(d, light: light, value: actual) }
          self.status =
            L10n.t("外接", "External ") + (light ? L10n.t("亮度", "Brightness") : L10n.t("音量", "Volume")) + " · \(actual)%"
        } else if !light {
          if delta > 0 && (defaultOutputMute() ?? false) { _ = defaultOutputMute(false) }
          if let cur = defaultOutputVolume(),
            let next = defaultOutputVolume(max(0, min(1, cur + Float(delta) / 100)))
          {
            let pct = Int((next * 100).rounded())
            let mutedNow = defaultOutputMute() ?? false
            if self.hud {
              LevelHUD.shared.display(d, light: false, value: mutedNow ? 0 : pct, muted: mutedNow)
            }
            self.status = mutedNow
              ? L10n.t("系统音量 · 已静音", "System Audio · Muted")
              : L10n.t("系统音量 · \(pct)%", "System Audio · \(pct)%")
            dial.syncLiveControls()
          } else {
            self.status = L10n.t("外接音量调整失败", "External volume failed")
          }
        } else {
          self.status = L10n.t("外接亮度调整失败", "External brightness failed")
        }
      }
    )
  }
  func woke() { queueRecall(Set(screens().map(screenKey))); BrightnessFollower.shared.configure(); if wake { schedule(known.union(screens().map(screenKey))) } }
  func changed(_ now: Set<String>) {
    let added = now.subtracting(known)
    if now != known { queueRecall(now) }
    known = now
    objectWillChange.send()
    BrightnessFollower.shared.configure()
    if !added.isEmpty { dial.probeExternalControls() }
    if reconnect && !added.isEmpty { schedule(added) }
  }
  func schedule(_ ids: Set<String>, retry: Bool = true) {
    pending.formUnion(ids)
    work?.cancel()
    let item = DispatchWorkItem { [weak self] in
      guard let self else { return }
      let set = self.pending
      self.pending = []
      Task { @MainActor in
        let failed = await self.runPreset(self.selected, only: set)
        if retry && !failed.isEmpty { self.schedule(failed, retry: false) }
      }
    }
    work = item
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: item)
  }
  func cancel() {
    work?.cancel()
    pending = []
  }
  func apply(_ i: Int) {
    cancel()
    Task { @MainActor in _ = await runPreset(i) }
  }
  static func presetOutcome(
    targets: [String], available: Set<String>, modeFailed: Set<String>, paramFailed: Set<String>
  ) -> Set<String> {
    let missing = Set(targets).subtracting(available)
    return missing.union(modeFailed).union(paramFailed)
  }
  @MainActor func runPreset(_ i: Int, only: Set<String>? = nil) async -> Set<String> {
    guard scenes.indices.contains(i), !busy else { return only ?? [] }
    busy = true
    defer { busy = false }
    if only == nil { cancelRecall() }
    status = "正在应用" + presetNames[i]
    let active = screens()
    let duplicates = Hardware.onlineDuplicateKeys()
    var previous = [UInt32: CGDisplayMode]()
    var modeFailed = Set<String>()
    let layoutBefore = DesktopLayout.read()
    var turned = [(UInt32,String,Int)]()
    let original = Dictionary(uniqueKeysWithValues:active.map { ($0,screenKey($0)) })
    func rollback() async {
      for (id,key,angle) in turned.reversed() {
        if !(await Rotation.apply(id,key:key,angle:angle)) { dial.warn("未能恢复原方向，请检查系统显示设置。") }
      }
      for (id, m) in previous where CGDisplayIsOnline(id) != 0 && original[id] == screenKey(id) {
        if CGDisplaySetDisplayMode(id, m, nil) != .success { dial.warn("恢复失败，请检查系统显示设置。") }
      }
      if let layoutBefore, layoutBefore.panels.count > 1, DesktopLayout.read() != layoutBefore,
         !(await layoutBefore.write()) { dial.warn("未能恢复原排列，请检查系统显示设置。") }
    }
    // Only an explicit Apply may change orientation or move the desktop.
    if only == nil {
      for d in active {
        let k = screenKey(d)
        guard !duplicates.contains(k), let angle = scenes[i][k]?.rotation,
              angle != Rotation.current(d) else { continue }
        guard Rotation.angles.contains(angle), Rotation.supported(d),
              let old = CGDisplayCopyDisplayMode(d) else { modeFailed.insert(k); continue }
        previous[d] = old
        turned.append((d,k,Rotation.current(d)))
        if !(await Rotation.apply(d,key:k,angle:angle)) {
          await rollback()
          status = "旋转失败，已尝试恢复"
          return [k]
        }
      }
    }
    for d in active {
      let k = screenKey(d)
      guard original[d] == k, !modeFailed.contains(k), !duplicates.contains(k) else {
        if only?.contains(k) ?? true, scenes[i][k] != nil { modeFailed.insert(k) }
        continue
      }
      guard only?.contains(k) ?? true, let v = scenes[i][k], let old = CGDisplayCopyDisplayMode(d),
        !v.matches(old)
      else { continue }
      let modes =
        CGDisplayCopyAllDisplayModes(
          d, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode]
      guard let m = modes?.first(where: { $0.isUsableForDesktopGUI() && v.matches($0) }) else {
        // Isolate unavailable mode to this display so healthy displays can still restore.
        modeFailed.insert(k)
        continue
      }
      if previous[d] == nil { previous[d] = old }
      guard CGDisplaySetDisplayMode(d, m, nil) == .success,
        CGDisplayCopyDisplayMode(d).map(v.matches) == true
      else {
        if CGDisplayIsOnline(d) != 0 { _ = CGDisplaySetDisplayMode(d, old, nil) }
        if !turned.contains(where:{$0.0 == d}) { previous.removeValue(forKey:d) }
        modeFailed.insert(k)
        continue
      }
    }
    if turned.contains(where:{ modeFailed.contains($0.1) }) {
      await rollback()
      status = L10n.t("旋转后无法匹配预设分辨率，已尝试恢复","Preset resolution unavailable after rotation. Attempted rollback.")
      return modeFailed
    }
    var proposed: DesktopLayout?
    var skippedLayout = false
    if only == nil, active.contains(where:{ scenes[i][screenKey($0)]?.position != nil }) {
      if modeFailed.isEmpty, let current = DesktopLayout.read(), let target = current.restoring(scenes[i]) {
        if current != target {
          guard await target.write() else {
            await rollback()
            status = "排列失败，已尝试恢复"
            return Set(target.members)
          }
          proposed = target
        }
      } else { skippedLayout = true }
    }
    if !previous.isEmpty || proposed != nil {
      guard dial.confirmMode("预设 · " + presetNames[i]) else {
        await rollback()
        status = "已取消显示变更"
        return []
      }
      if let target = proposed {
        guard DesktopLayout.read() == target, await target.write(.permanently) else {
          await rollback()
          status = "未能保存显示器排列"
          return Set(target.members)
        }
        rememberIfEnabled(target)
      }
    }
    let currentScreens = screens()
    let currentKeys = Set(currentScreens.map(screenKey))
    let expected = Array((only ?? Set(scenes[i].keys)).intersection(scenes[i].keys))
    var paramFailed = Set<String>()
    var count = 0
    for d in currentScreens {
      let k = screenKey(d)
      guard !duplicates.contains(k) else {
        if only?.contains(k) ?? true, scenes[i][k] != nil { paramFailed.insert(k) }
        continue
      }
      guard only?.contains(k) ?? true, let v = scenes[i][k], let old = CGDisplayCopyDisplayMode(d)
      else { continue }
      count += 1
      guard !modeFailed.contains(k), v.matches(old) else {
        modeFailed.insert(k)
        continue
      }
      if builtin(d) {
        if let x = v.light, Hardware.light(d, x) == nil { paramFailed.insert(k) }
        if let x = v.sound, speaker(x) == nil { paramFailed.insert(k) }
        if let x = v.tone, x != 100 || ColorEngine.shared.hasActiveAdjustments {
          if !ColorEngine.shared.setContrast(d, x) { paramFailed.insert(k) }
        }
      } else {
        if let desired = v.hdrEnabled, !(await HDRLink.change(d, to: desired, confirm: only == nil)) {
          paramFailed.insert(k)
          continue
        }
        if let value = v.softwareLight, !ColorEngine.shared.setDimming(d, value) { paramFailed.insert(k) }
        if let value = v.softwareTone, !ColorEngine.shared.setContrast(d, value) { paramFailed.insert(k) }
        dial.channels.values.filter { $0.d == d }.forEach { $0.syncSoftware() }
        for (code, n) in [
          (16, v.light.map { Int(($0 * 100).rounded()) }), (18, v.tone),
          (98, v.sound.map { Int(($0 * 100).rounded()) }),
        ] {
          if let x = n {
            let actual = await getDDC(d, UInt8(code), x)
            if actual == nil || abs(actual! - x) > 1 { paramFailed.insert(k) }
          }
        }
      }
    }
    let failed = Self.presetOutcome(
      targets: expected, available: currentKeys, modeFailed: modeFailed, paramFailed: paramFailed)
    status =
      count == 0 ? "没有匹配的显示器" : presetNames[i] + " · \(count) 台显示器" + (failed.isEmpty ? "已应用" : "部分参数未恢复")
    if skippedLayout { status += L10n.t(" · 屏幕组合不匹配，已跳过排列"," · Layout skipped for this display set") }
    return failed
  }
  @objc func choose(_ sender: NSMenuItem) { apply(sender.tag) }
  @objc func show() {
    BrightnessFollower.shared.configure()
    if window == nil {
      let w = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 820, height: 620),
        styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
        backing: .buffered, defer: false)
      w.contentViewController = NSHostingController(rootView: Preferences(model: self))
      w.delegate = self
      w.setContentSize(NSSize(width: 820, height: 620))
      w.titlebarAppearsTransparent = true
      w.titleVisibility = .hidden
      w.isMovableByWindowBackground = true
      w.isReleasedWhenClosed = false
      w.backgroundColor = .windowBackgroundColor
      w.title = L10n.t("ScreenDial 设置", "ScreenDial Settings")
      w.center()
      window = w
      if page == 1 && iccProfiles.isEmpty {
        iccProfiles = ColorEngine.installedProfiles(displayOnly: true)
        ColorEngine.shared.invalidateMeta()
      }
      if page == 5 { refreshDiagnostics() }
    }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }
  func store(_ i: Int) {
    guard scenes.indices.contains(i), !busy else { return }
    busy = true
    status = "正在读取显示器…"
    Task { @MainActor in
      defer { busy = false }
      let snap = await capture()
      guard !snap.isEmpty else {
        status = "未读取到显示器"
        return
      }
      scenes[i].merge(snap) { old, new in old.merging(new) }
      save()
      status = "已保存当前参数到「" + presetNames[i] + "」"
    }
  }
}
struct Preferences: View {
  @ObservedObject var model: Studio
  @ObservedObject var updater = Updater.shared
  @ObservedObject var color = ColorEngine.shared
  @ObservedObject var l10n = L10n.shared
  var titles: [String] {
    [
      L10n.t("配置预设", "Presets"),
      L10n.t("显示器", "Displays"),
      L10n.t("键盘快捷键", "Shortcuts"),
      L10n.t("自动恢复", "Recovery"),
      L10n.t("软件更新", "Updates"),
      L10n.t("诊断与关于", "Diagnostics & About"),
      L10n.t("菜单定制","Menu Layout"),
    ]
  }
  let icons = [
    "square.grid.2x2", "display.2", "keyboard", "arrow.triangle.2.circlepath",
    "arrow.down.circle", "stethoscope", "list.bullet.indent",
  ]
  var body: some View {
    HStack(spacing: 0) {
      // Full-height sidebar (flush edge-to-edge, zero bottom gap)
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 10) {
          if let appIcon = NSApp.applicationIconImage {
            Image(nsImage: appIcon).resizable().frame(width: 26, height: 26)
          }
          Text("ScreenDial").font(.headline)
        }
        .padding(.horizontal, 18)
        .padding(.top, 46)
        .padding(.bottom, 18)

        VStack(spacing: 4) {
          ForEach([0,1,6,2,3,4,5], id: \.self) { i in
            Button {
              model.page = i
              if i == 1 {
                if model.iccProfiles.isEmpty {
                  model.iccProfiles = ColorEngine.installedProfiles(displayOnly: true)
                }
                ColorEngine.shared.invalidateMeta()
              }
              if i == 5 {
                model.refreshDiagnostics()
              }
            } label: {
              HStack(spacing: 10) {
                Image(systemName: icons[i])
                  .font(.system(size: 13.5, weight: model.page == i ? .semibold : .regular))
                  .foregroundStyle(model.page == i ? Color.accentColor : .secondary)
                  .frame(width: 18, alignment: .center)
                Text(titles[i])
                  .font(.system(size: 13, weight: model.page == i ? .medium : .regular))
                  .foregroundStyle(model.page == i ? Color.primary : Color.primary.opacity(0.86))
                  .lineLimit(1)
                Spacer(minLength: 0)
              }
              .padding(.horizontal, 10)
              .padding(.vertical, 8)
              .background(
                model.page == i ? Color.accentColor.opacity(0.16) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, 12)

        Spacer(minLength: 0)

        Divider().opacity(0.5)
        HStack(spacing: 8) {
          Text("ScreenDial \(UpdaterCore.currentVersion())")
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
          Spacer(minLength: 0)
          Button {
            L10n.toggle()
            model.refreshLanguageText()
          } label: {
            Text(l10n.resolvedIsEnglish ? "中" : "EN")
              .font(.system(size: 11, weight: .semibold))
              .padding(.horizontal, 7)
              .padding(.vertical, 3)
              .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
          }
          .buttonStyle(.plain)
          .help(L10n.t("切换为 English", "Switch to 简体中文"))
        }
        .padding(.horizontal, 18)
        .frame(height: 44)
      }
      .frame(width: 204)
      .frame(maxHeight: .infinity, alignment: .topLeading)
      .background(.regularMaterial)

      Divider()

      // Full-height detail pane aligned to sidebar header & footer baselines
      VStack(alignment: .leading, spacing: 0) {
        Text(titles[model.page])
          .font(.title2.bold())
          .padding(.horizontal, 28)
          .padding(.top, 44)
          .padding(.bottom, 14)

        Group {
          if model.page == 0 {
            presetsPage
          } else if model.page == 1 {
            displaysPage
          } else if model.page == 6 {
            MenuPreferences(model:model)
          } else if model.page == 2 {
            ScrollView { shortcutsPage }
          } else if model.page == 3 {
            ScrollView { recoveryPage }
          } else if model.page == 4 {
            updatesPage
          } else {
            aboutPage
          }
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        Divider().opacity(0.5)
        HStack(spacing: 7) {
          Image(systemName: "info.circle")
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
          Text(model.status == "准备就绪" ? L10n.t("准备就绪", "Ready") : model.status)
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .frame(height: 44)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Color(nsColor: .windowBackgroundColor))
    }
    .frame(minWidth: 820, minHeight: 620)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .ignoresSafeArea()
  }

  private var presetsPage: some View {
    ScrollView {
    VStack(alignment: .leading, spacing: 14) {
      Text(L10n.t("点击铅笔修改名称，点击叠加图标创建独立副本。手动应用可恢复旋转与排列。", "Rename with the pencil or duplicate with the plus icon. Apply manually to restore rotation and layout."))
        .foregroundStyle(.secondary)
      ForEach(model.scenes.indices, id: \.self) { i in
        GroupBox {
          VStack(alignment: .leading, spacing: 9) {
            HStack {
              HStack(spacing: 8) {
                Image(systemName: presetGlyph(i))
                  .font(.system(size: 14, weight: .medium))
                  .foregroundStyle(Color.accentColor)
                  .frame(width: 18, alignment: .center)
                Text(model.presetNames[i]).font(.headline).foregroundStyle(Color.accentColor).lineLimit(1)
                  .help(model.presetNames[i])
                Button { model.renameDialog(i) } label:{ Image(systemName:"pencil") }
                  .buttonStyle(.borderless).help(L10n.t("重命名","Rename"))
                Button { model.duplicatePreset(i) } label:{ Image(systemName:"plus.square.on.square") }
                  .buttonStyle(.borderless).help(L10n.t("复制为新预设","Duplicate preset"))
                if i >= 3 {
                  Button { model.deleteCopy(i) } label:{ Image(systemName:"trash") }
                    .buttonStyle(.borderless).help(L10n.t("删除副本","Delete copy"))
                }
              }
              Spacer()
              if i == model.selected {
                Image(systemName:"arrow.triangle.2.circlepath").foregroundStyle(.secondary)
                  .help(L10n.t("自动恢复所用预设","Selected for automatic recovery"))
              }
              Button(L10n.t("保存当前", "Save Current")) { model.store(i) }
              Button(L10n.t("应用", "Apply")) { model.apply(i) }.buttonStyle(.borderedProminent)
            }
            VStack(alignment: .leading, spacing: 5) {
              ForEach(model.scenes[i].keys.sorted(), id: \.self) { k in
                HStack(spacing: 8) {
                  Image(systemName: k.hasPrefix("1552-") ? "laptopcomputer" : "display")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, alignment: .center)
                  Text(model.scenes[i][k]?.summary ?? "")
                    .font(.system(size: 12).monospacedDigit())
                }
              }
            }
          }
          .padding(8)
        }
      }
      Spacer(minLength: 0)
    }
  }

  }

  private var displaysPage: some View {
    let _ = color.profileRevision
    return ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        ArrangementView(model:model)
        ForEach(NSScreen.screens.compactMap { s -> (UInt32, String, String)? in
          guard let id = s.deviceDescription[.init("NSScreenNumber")] as? UInt32 else { return nil }
          let fallback = builtin(id)
            ? L10n.t("内建 Retina 显示屏", "Built-in Retina Display")
            : (s.localizedName.isEmpty ? L10n.t("外接显示器 \(id)", "External Display \(id)") : s.localizedName)
          return (id, fallback, screenKey(id))
        }, id: \.0) { entry in
          let d = entry.0
          let fallback = entry.1
          let key = entry.2
          let displayTitle = model.displayName(for: key, fallback: fallback)
          let st = color.state(for: d)
          let meta = color.cachedMeta(display: d)
          let hdr = meta.hdr
          let modeLabel = meta.modeLabel
          let currentURL = meta.currentURL
          let currentICC = currentURL?.path ?? ""
          let activeGamut = meta.activeName
          let quickGamuts = Array(model.iccProfiles.prefix(5))
          GroupBox {
            VStack(alignment: .leading, spacing: 8) {
              HStack(spacing: 8) {
                Image(systemName: builtin(d) ? "laptopcomputer" : "display")
                  .font(.system(size: 14, weight: .medium))
                  .frame(width: 18, alignment: .center)
                Text(displayTitle).font(.headline).lineLimit(1)
                if CGDisplayIsMain(d) != 0 {
                  Text(L10n.t("主屏", "Main")).font(.caption2)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.18), in: Capsule())
                }
                Spacer(minLength: 8)
                TextField(L10n.t("自定义名称", "Custom Name"), text: Binding(
                  get: { model.aliases[key] ?? "" },
                  set: { model.setAlias($0, for: key) }
                )).textFieldStyle(.roundedBorder).frame(width: 120).controlSize(.small)
                Button(L10n.t("恢复色彩", "Reset Color")) {
                  _ = color.reset(d)
                  model.status = L10n.t("已恢复「\(displayTitle)」原始色彩", "Reset color for \(displayTitle)")
                }.controlSize(.small)
              }
              if !builtin(d) { SignalControl(display: d, model: model); RotationControl(display: d, model: model) }
              else if hdr.supportsHDR {
                Label(L10n.t("内屏 HDR 播放由 macOS 自动管理", "macOS manages HDR playback on the built-in display"), systemImage: "play.rectangle.fill")
                  .font(.caption.weight(.medium)).foregroundStyle(.secondary)
              }
              Text("\(modeLabel)  ·  \(hdr.summary)")
                .font(.caption).foregroundStyle(hdr.supportsHDR ? .orange : .secondary)
              VStack(alignment: .leading, spacing: 6) {
                HStack {
                  Text(L10n.t("当前色域：", "Gamut: ") + activeGamut).font(.caption.weight(.medium))
                  Spacer()
                  Button(L10n.t("恢复默认色域", "Default Gamut")) {
                    let ok = ColorEngine.setCustomProfile(display: d, profileURL: nil)
                    model.status = ok
                      ? L10n.t("已恢复系统默认色域", "Restored system default gamut")
                      : L10n.t("恢复默认色域失败", "Failed to restore default gamut")
                  }.controlSize(.mini).disabled(currentURL == nil)
                }
                if !quickGamuts.isEmpty {
                  HStack(spacing: 6) {
                    ForEach(quickGamuts) { p in
                      let isSelected = currentURL == p.url.standardizedFileURL
                      Group {
                        if isSelected {
                          Button(p.shortLabel) { applyGamut(d, profile: p) }.buttonStyle(.borderedProminent)
                        } else {
                          Button(p.shortLabel) { applyGamut(d, profile: p) }.buttonStyle(.bordered)
                        }
                      }.controlSize(.small)
                    }
                  }
                }
                if !model.iccProfiles.isEmpty {
                  Picker(L10n.t("全部显示色域（ICC）", "All Display Gamuts (ICC)"), selection: Binding(
                    get: { currentICC },
                    set: { path in
                      let url = path.isEmpty ? nil : URL(fileURLWithPath: path)
                      let ok = ColorEngine.setCustomProfile(display: d, profileURL: url)
                      model.status = ok
                        ? (url == nil
                          ? L10n.t("已恢复系统默认色域", "Restored system default gamut")
                          : L10n.t("已切换色域 · ", "Gamut · ") + ColorEngine.activeProfileName(display: d))
                        : L10n.t("色域切换失败（可能需要系统权限）", "Gamut switch failed")
                    }
                  )) {
                    Text(L10n.t("系统默认（原生）", "System Default (Native)")).tag("")
                    if !currentICC.isEmpty,
                      !model.iccProfiles.contains(where: { $0.url.standardizedFileURL.path == currentICC })
                    {
                      Text(activeGamut + L10n.t("（当前）", " (Current)")).tag(currentICC)
                    }
                    ForEach(model.iccProfiles) { p in
                      Text(p.shortLabel == p.name ? p.shortLabel : "\(p.shortLabel) · \(p.name)")
                        .tag(p.url.standardizedFileURL.path)
                    }
                  }.controlSize(.small)
                }
              }
              Divider()
              colorRow(L10n.t("超低亮度", "Dimming"), value: st.brightnessDim, range: 20...100) {
                _ = color.setDimming(d, $0)
              }
              colorRow(L10n.t("软件对比度", "Contrast"), value: st.contrast, range: 70...130) {
                _ = color.setContrast(d, $0)
              }
              colorRow(L10n.t("暖色温", "Warmth"), value: st.warmth, range: 0...100) {
                _ = color.setWarmth(d, $0)
              }
              colorRow("Gamma", value: st.gamma, range: 70...130) {
                _ = color.setGamma(d, $0)
              }
              HStack(spacing: 12) {
                rgbControl("R", value: st.redGain) { _ = color.setRGB(d, r: $0, g: st.greenGain, b: st.blueGain) }
                rgbControl("G", value: st.greenGain) { _ = color.setRGB(d, r: st.redGain, g: $0, b: st.blueGain) }
                rgbControl("B", value: st.blueGain) { _ = color.setRGB(d, r: st.redGain, g: st.greenGain, b: $0) }
              }
              if !builtin(d), let caps = color.ddcColorCaps[d] {
                if let preset = caps.colorPreset {
                  Picker(L10n.t("硬件色彩预设（DDC 0x14）", "Hardware Preset (DDC 0x14)"), selection: Binding(
                    get: { preset.value },
                    set: { code in
                      color.setDDCColorPreset(display: d, code: code) { ok in
                        model.status = ok
                          ? L10n.t("硬件色彩预设 · ", "DDC Preset · ") + ColorEngine.ddcColorPresetLabel(code)
                          : L10n.t("硬件色彩预设切换失败", "Failed to switch DDC preset")
                      }
                    }
                  )) {
                    ForEach(ColorEngine.ddcColorPresetOptions(max: preset.max), id: \.self) { code in
                      Text(ColorEngine.ddcColorPresetLabel(code)).tag(code)
                    }
                  }.controlSize(.small)
                }
                if caps.supportsRGB {
                  HStack(spacing: 10) {
                    if let r = caps.redGain {
                      ddcGainStepper(L10n.t("硬件 R", "HW R"), value: r.value, max: r.max) { v in
                        color.setDDCGain(display: d, vcp: 0x16, value: v)
                      }
                    }
                    if let g = caps.greenGain {
                      ddcGainStepper(L10n.t("硬件 G", "HW G"), value: g.value, max: g.max) { v in
                        color.setDDCGain(display: d, vcp: 0x18, value: v)
                      }
                    }
                    if let b = caps.blueGain {
                      ddcGainStepper(L10n.t("硬件 B", "HW B"), value: b.value, max: b.max) { v in
                        color.setDDCGain(display: d, vcp: 0x1A, value: v)
                      }
                    }
                  }
                }
              }
              HStack {
                if !builtin(d) {
                  Button(L10n.t("探测 DDC 色彩能力", "Probe DDC Color")) {
                    color.probeDDCColor(display: d)
                  }.controlSize(.small)
                  if let caps = color.ddcColorCaps[d] {
                    Text(caps.summary).font(.caption).foregroundStyle(.secondary)
                  }
                }
                Spacer()
                Button(L10n.t("系统显示设置（HDR）…", "System Displays (HDR)…")) {
                  dial.settings()
                }.controlSize(.small)
              }
            }.padding(8)
          }
        }
        Text(L10n.t(
          "ICC 色域切换由 macOS ColorSync 管理（仅筛选显示器 RGB 描述文件，可一键恢复系统默认）；DDC 0x14 切换外屏固件色彩预设。HDR 切换使用系统私有接口，需匹配分辨率、刷新率和信号编码。软件调光可能降低 HDR 动态范围。",
          "ICC gamut switching uses macOS ColorSync (display RGB profiles only, one-click reset). DDC 0x14 switches firmware presets. HDR uses private APIs and requires matching resolution, refresh rate and encoding. Software dimming may reduce HDR range."
        ))
        .font(.caption).foregroundStyle(.secondary)
        .padding(.bottom, 8)
      }
      .padding(.trailing, 4)
    }
  }

  private var shortcutsPage: some View {
    VStack(alignment: .leading, spacing: 12) {
      GroupBox {
        VStack(alignment: .leading, spacing: 10) {
          Toggle(L10n.t("软件亮度跟随系统亮度键（F1/F2）", "Follow brightness keys for software dimming (F1/F2)"), isOn: $model.followBrightness)
            .onChange(of: model.followBrightness) {
              BrightnessFollower.shared.configure()
              model.save()
            }
          if model.followBrightness {
            HStack {
              if !model.brightnessFeedback.isEmpty && !model.mediaKeys {
                Text(model.brightnessFeedback).font(.caption).foregroundStyle(.secondary)
              }
              Text(model.followStatus).font(.caption).foregroundStyle(.secondary)
              Spacer()
              if model.followNeedsAccess {
                Button(L10n.t("启用独立助手…", "Enable ScreenDialKeys…")) {
                  BrightnessFollower.shared.requestAccess()
                }.controlSize(.small).buttonStyle(.borderedProminent)
                .help(L10n.t("首次启用请允许 ScreenDialKeys 输入监控。升级主程序时将保留该助手。","Allow ScreenDialKeys in Input Monitoring once. App upgrades retain the installed helper."))
              }
            }
          }
          Toggle(L10n.t("接管原生亮度/音量/静音键（F1/F2/F10–F12）", "Capture Native Media Keys (F1/F2/F10–F12)"), isOn: $model.mediaKeys)
            .onChange(of: model.mediaKeys) {
              MediaKeyMonitor.shared.enabled = model.mediaKeys
              model.save()
            }
          Picker(L10n.t("原生功能键目标", "Media Key Target"), selection: $model.mediaMode) {
            Text(L10n.t("鼠标所在外屏（内屏保留系统原生）", "External under Cursor (Native Built-in)")).tag(0)
            Text(L10n.t("固定显示器", "Fixed Display")).tag(1)
            Text(L10n.t("多屏同步", "Sync All Displays")).tag(2)
          }.onChange(of: model.mediaMode) { model.save() }
          if model.mediaMode == 1 {
            Picker(L10n.t("固定目标", "Target Display"), selection: $model.mediaFixedKey) {
              Text(L10n.t("未选择", "None")).tag("")
              ForEach(NSScreen.screens.compactMap { s -> (String, String)? in
                guard let id = s.deviceDescription[.init("NSScreenNumber")] as? UInt32 else { return nil }
                return (screenKey(id), s.localizedName.isEmpty ? L10n.t("显示器 \(id)", "Display \(id)") : s.localizedName)
              }, id: \.0) { item in
                Text(item.1).tag(item.0)
              }
            }.onChange(of: model.mediaFixedKey) { model.save() }
          }
          HStack {
            Text(model.mediaStatus == "未启用原生功能键" ? L10n.t("未启用原生功能键", "Media keys inactive") : model.mediaStatus)
              .font(.caption).foregroundStyle(.secondary)
            Spacer()
            if model.mediaKeys && !MediaKeyMonitor.hasPermission() {
              Button(L10n.t("授权辅助功能…", "Grant Accessibility…")) {
                MediaKeyMonitor.requestPermission()
              }
              .buttonStyle(.borderedProminent)
              .controlSize(.small)
            }
          }
          Text(L10n.t(
            "仅跟随模式只调整使用软件调光的外屏。完整接管优先，需辅助功能权限。两种模式共用目标和步长。",
            "Follow mode affects only software-dimmed external displays. Full capture takes priority and requires Accessibility. Both use the same target and step."
          )).font(.caption2).foregroundStyle(.secondary)
        }.padding(8)
      }
      VStack(alignment: .leading, spacing: 9) {
        Toggle(L10n.t("启用自定义全局快捷键", "Enable Custom Global Shortcuts"), isOn: $model.keys)
          .onChange(of: model.keys) {
            model.bind()
            model.save()
          }
        HStack(spacing: 24) {
          Picker(L10n.t("控制目标", "Target"), selection: $model.target) {
            Text(L10n.t("鼠标所在屏幕", "Under Cursor")).tag(0)
            Text(L10n.t("内建显示屏", "Built-in")).tag(1)
            Text(L10n.t("外接显示器", "External")).tag(2)
          }.frame(maxWidth: 260).onChange(of: model.target) { model.save() }
          Stepper(L10n.t("步长 \(model.step)%", "Step \(model.step)%"), value: $model.step, in: 1...15)
            .onChange(of: model.step) { model.save() }
        }
        Toggle(L10n.t("在目标屏幕显示亮度和音量 HUD", "Show Brightness & Volume HUD"), isOn: $model.hud)
          .onChange(of: model.hud) { model.save() }
      }
      GroupBox {
        Grid(horizontalSpacing: 20, verticalSpacing: 10) {
          ForEach(0..<4, id: \.self) { row in
            GridRow {
              ForEach(0..<2, id: \.self) { col in
                let i = row * 2 + col
                HStack {
                  Text(Shortcut.titles[i]).font(.callout)
                  Spacer()
                  Button(model.recording == i ? L10n.t("请按键…", "Press key…") : model.slots[i].title) {
                    model.record(i)
                  }.frame(minWidth: 92)
                }
              }
            }
          }
        }.padding(10)
      }
      HStack {
        Text(model.binding).foregroundStyle(.secondary).font(.callout)
        Spacer()
        Button(L10n.t("恢复默认快捷键", "Restore Defaults")) {
          model.stopRecording()
          model.slots = Shortcut.defaults
          model.bind()
          model.save()
        }
      }
      Spacer(minLength: 0)
    }
  }

  private var recoveryPage: some View {
    VStack(alignment: .leading, spacing: 14) {
      RecallSettings(model:model)
      GroupBox {
        VStack(alignment: .leading, spacing: 18) {
          Toggle(L10n.t("Mac 或显示器唤醒后恢复", "Restore after wake"), isOn: $model.wake).onChange(of: model.wake) {
            model.cancel()
            model.save()
          }
          Toggle(L10n.t("重新连接时仅恢复接入的屏幕", "Restore only reconnected displays"), isOn: $model.reconnect)
            .onChange(of: model.reconnect) {
              model.cancel()
              model.save()
            }
          Picker(L10n.t("恢复预设", "Restore Preset"), selection: $model.selected) {
            ForEach(model.scenes.indices, id: \.self) { i in Text(model.presetNames[i]).tag(i) }
          }.onChange(of: model.selected) { model.save() }
        }.padding(12)
      }
      Text(L10n.t(
        "连接稳定后等待 2.5 秒再恢复。读取失败时重试一次。分辨率、刷新率、亮度、对比度与音量均采用所选预设。",
        "Waits 2.5s after display link stabilizes and retries once if readback fails. Applies mode, refresh rate, brightness, contrast, and volume."
      )).foregroundStyle(.secondary)
      Button(L10n.t("立即恢复", "Restore Now")) { model.apply(model.selected) }
      Spacer(minLength: 0)
    }
  }

  private var updatesPage: some View {
    VStack(alignment: .leading, spacing: 14) {
      GroupBox {
        VStack(alignment: .leading, spacing: 14) {
          HStack {
            HStack(spacing: 8) {
              Image(systemName: "app.badge").frame(width: 18, alignment: .center)
              Text(L10n.t("当前版本 ", "Current Version ") + UpdaterCore.currentVersion()).font(.headline)
            }
            Spacer()
            Button(L10n.t("检查更新", "Check for Updates")) { Task { await updater.check(silent: false) } }
              .disabled(updater.phase == .checking || updater.phase == .downloading || updater.phase == .verifying)
          }
          Toggle(L10n.t("启动时自动检查 GitHub Releases（每 24 小时）", "Auto-check GitHub Releases every 24h"), isOn: $updater.autoCheck)
          Text(updater.message).foregroundStyle(.secondary)
          if updater.phase == .downloading {
            ProgressView(value: updater.progress)
          }
          if let release = updater.latest, updater.phase == .available || updater.phase == .readyToRelaunch {
            if !release.notes.isEmpty {
              ScrollView {
                Text(release.notes).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
              }.frame(maxHeight: 160)
            }
            HStack {
              if updater.phase == .available {
                Button(L10n.t("下载并安装 \(release.tag)", "Download & Install \(release.tag)")) {
                  Task { await updater.installLatest() }
                }.buttonStyle(.borderedProminent)
              } else if updater.phase == .readyToRelaunch {
                Button(L10n.t("立即重启并完成更新", "Relaunch to Finish")) { updater.relaunch() }
                  .buttonStyle(.borderedProminent)
              }
              if let dmg = release.dmgURL {
                Button(L10n.t("下载 DMG 安装包", "Download DMG")) { NSWorkspace.shared.open(dmg) }
              }
              Button(L10n.t("打开 Release 页面", "Open Release")) { NSWorkspace.shared.open(release.htmlURL) }
            }
          }
        }.padding(10)
      }
      Text(L10n.t(
        "更新前自动校验 SHA256SUMS、包标识、版本号与代码签名，并在原目录原子替换（失败自动回滚）。当前采用临时签名；未来接入 Developer ID 后可平滑迁移至 Sparkle 2 EdDSA 更新。",
        "Verifies SHA256SUMS, bundle ID, version, and codesign before atomic replacement with rollback. Releases are currently ad-hoc signed; Sparkle 2 EdDSA can be added with Developer ID."
      )).font(.caption).foregroundStyle(.secondary)
      Spacer(minLength: 0)
    }
  }

  private var aboutPage: some View {
    let reportText = model.diagReportText
    return VStack(alignment: .leading, spacing: 12) {
      GroupBox {
        HStack(spacing: 14) {
          if let appIcon = NSApp.applicationIconImage {
            Image(nsImage: appIcon).resizable().frame(width: 52, height: 52)
          }
          VStack(alignment: .leading, spacing: 4) {
            Text("ScreenDial \(UpdaterCore.currentVersion())").font(.headline)
            Text(L10n.t("轻量原生 macOS 显示器管理工具 · MITNC-1.1", "Lightweight native macOS display manager · MITNC-1.1"))
              .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 10) {
              Button(L10n.t("GitHub 仓库", "GitHub Repo")) {
                NSWorkspace.shared.open(URL(string: "https://github.com/vlv-squid/ScreenDial")!)
              }.controlSize(.small)
              Button(L10n.t("反馈问题", "Report Issue")) {
                NSWorkspace.shared.open(
                  URL(string: "https://github.com/vlv-squid/ScreenDial/issues/new/choose")!)
              }.controlSize(.small)
            }.padding(.top, 2)
          }
          Spacer()
        }.padding(8)
      }
      GroupBox {
        Picker(L10n.t("界面语言 / Language", "Language / 界面语言"), selection: $l10n.language) {
          ForEach(AppLanguage.allCases) { lang in
            Text(lang.label).tag(lang)
          }
        }
        .pickerStyle(.segmented)
        .onChange(of: l10n.language) {
          model.refreshLanguageText()
        }
        .padding(8)
      }
      GroupBox {
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            HStack(spacing: 8) {
              Image(systemName: "waveform.path.ecg").frame(width: 18, alignment: .center)
              Text(L10n.t("只读环境诊断（不含序列号）", "Read-Only Diagnostics (No Serials)")).font(.headline)
            }
            Spacer()
            Button(L10n.t("刷新", "Refresh")) {
              model.refreshDiagnostics()
            }.controlSize(.small)
            Button(model.copiedDiag ? L10n.t("已复制", "Copied") : L10n.t("复制信息", "Copy")) {
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString(reportText, forType: .string)
              model.copiedDiag = true
            }.controlSize(.small)
          }
          Text(reportText)
            .font(.system(size: 12, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }.padding(8)
      }
      Text(L10n.t(
        "提交故障反馈时可直接粘贴上方脱敏诊断信息。命令行也支持只读执行 `ScreenDial --diagnose`。",
        "Paste this privacy-safe report when filing an issue. You can also run `ScreenDial --diagnose`."
      )).font(.caption).foregroundStyle(.secondary)
      Spacer(minLength: 0)
    }
  }

  private func applyGamut(_ d: UInt32, profile p: ColorProfileInfo) {
    let ok = ColorEngine.setCustomProfile(display: d, profileURL: p.url)
    model.status = ok
      ? L10n.t("已切换色域 · ", "Gamut · ") + p.shortLabel
      : L10n.t("色域切换失败（可能需要系统权限）", "Gamut switch failed")
  }
  private func ddcGainStepper(
    _ label: String, value: Int, max maximum: Int, onChange: @escaping (Int) -> Void
  ) -> some View {
    Stepper(
      "\(label) \(value)",
      value: Binding(
        get: { value },
        set: { onChange(min(maximum, max(0, $0))) }
      ),
      in: 0...max(1, maximum)
    ).font(.caption.monospacedDigit()).controlSize(.small)
  }
  private func colorRow(
    _ label: String, value: Int, range: ClosedRange<Int>, onChange: @escaping (Int) -> Void
  ) -> some View {
    HStack(spacing: 10) {
      Text(label).font(.caption).frame(width: 72, alignment: .leading)
      Slider(
        value: Binding(
          get: { Double(value) },
          set: { onChange(Int($0.rounded())) }
        ),
        in: Double(range.lowerBound)...Double(range.upperBound)
      )
      Text("\(value)%").font(.caption.monospacedDigit()).frame(width: 40, alignment: .trailing)
    }
  }
  private func rgbControl(
    _ channel: String, value: Int, onChange: @escaping (Int) -> Void
  ) -> some View {
    HStack(spacing: 4) {
      Text(channel).font(.caption.bold()).frame(width: 14)
      Slider(
        value: Binding(
          get: { Double(value) },
          set: { onChange(Int($0.rounded())) }
        ),
        in: 50...100
      )
      Text("\(value)").font(.caption2.monospacedDigit()).frame(width: 24, alignment: .trailing)
    }
  }
}

private struct SignalControl: View {
  let display: UInt32
  @ObservedObject var model: Studio
  var body: some View {
    let signal = HDRLink.read(display)
    let available = HDRLink.target(display) != nil && !Hardware.onlineDuplicateKeys().contains(screenKey(display))
    HStack(spacing: 10) {
      Image(systemName: "sun.max.fill").foregroundStyle(signal?.enabled == true ? Color.orange : Color.secondary)
      VStack(alignment: .leading, spacing: 2) {
        Text(HDRLink.output(display)).font(.system(.body, design: .rounded).weight(.semibold))
        Text(available ? L10n.t("HDR 与 SDR 分别记忆软件亮度、对比度", "Separate software brightness and contrast per signal")
                       : L10n.t("没有匹配的输出模式，请使用系统显示设置", "No matching mode. Use System Settings."))
          .font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      if available {
        Toggle("HDR", isOn: Binding(get: { signal?.enabled == true },
          set: { model.toggleHDR(display, enabled: $0) }))
          .toggleStyle(.switch).controlSize(.small).disabled(model.busy)
      } else {
        Button(L10n.t("系统设置", "Settings")) { dial.settings() }.controlSize(.small)
      }
    }.padding(9).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
  }
}
