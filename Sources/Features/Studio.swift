import Carbon.HIToolbox
import SwiftUI

struct Memory: Codable {
  var width: Int, height: Int, pixels: Int, rate: Double
  var light: Float?, sound: Float?, tone: Int?
  func merging(_ newer: Memory) -> Memory {
    var merged = newer
    merged.light = newer.light ?? light
    merged.sound = newer.sound ?? sound
    merged.tone = newer.tone ?? tone
    return merged
  }
  var summary: String {
    var a = ["\(width) × \(height)", "\(Int(rate.rounded())) Hz"]
    if let light { a.append("亮度 \(Int((light*100).rounded()))%") }
    if let tone { a.append("对比 \(tone)%") }
    if let sound { a.append("音量 \(Int((sound*100).rounded()))%") }
    return a.joined(separator: "  ·  ")
  }
  func matches(_ m: CGDisplayMode) -> Bool {
    m.width == width && m.height == height && m.pixelWidth == pixels
      && abs(m.refreshRate - rate) < 0.01
  }
}
typealias SceneMap = [String: Memory]
let names = ["办公", "阅读", "影音"]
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
final class Studio: NSObject, ObservableObject {
  static let shared = Studio()
  let prefs = UserDefaults.standard
  @Published var scenes = [SceneMap](repeating: [:], count: 3)
  var busy = false
  @Published var status = "准备就绪"
  @Published var wake = true
  @Published var reconnect = true
  @Published var keys = true
  @Published var mediaKeys = false
  @Published var mediaMode = 0
  @Published var mediaFixedKey = ""
  @Published var mediaStatus = "未启用原生功能键"
  @Published var diagLines = [String]()
  @Published var copiedDiag = false
  @Published var iccProfiles = [ColorProfileInfo]()
  @Published var aliases = [String: String]()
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
    prefs.set(aliases, forKey: "displayAliases")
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
    let active = screens()
    let duplicates = Hardware.onlineDuplicateKeys()
    for d in active {
      let k = screenKey(d)
      guard !duplicates.contains(k), let m = CGDisplayCopyDisplayMode(d)
      else { continue }
      let local = builtin(d)
      result[k] = Memory(
        width: m.width, height: m.height, pixels: m.pixelWidth, rate: m.refreshRate,
        light: local ? Hardware.light(d) : await getDDC(d, 16).map { Float($0) / 100 },
        sound: local ? speaker() : await getDDC(d, 98).map { Float($0) / 100 },
        tone: local ? ColorEngine.shared.state(for: d).contrast : await getDDC(d, 18))
    }
    return result
  }
  func save() {
    prefs.set(try? JSONEncoder().encode(slots), forKey: "shortcuts")
    prefs.set(hud, forKey: "hud")
    prefs.set(try? JSONEncoder().encode(scenes), forKey: "profiles3")
    for (k, v) in [
      "wake": wake, "reconnect": reconnect, "keys": keys, "mediaKeys": mediaKeys,
    ] { prefs.set(v, forKey: k) }
    prefs.set(mediaMode, forKey: "mediaMode")
    prefs.set(mediaFixedKey, forKey: "mediaFixedKey")
    prefs.set(step, forKey: "step")
    prefs.set(target, forKey: "target")
    prefs.set(selected, forKey: "selected")
  }
  func start() {
    prefs.register(defaults: [
      "wake": true, "reconnect": true, "keys": true, "mediaKeys": false, "mediaMode": 0, "step": 5,
    ])
    hud = prefs.object(forKey: "hud") as? Bool ?? true
    if let data = prefs.data(forKey: "shortcuts"),
      let saved = try? JSONDecoder().decode([Shortcut].self, from: data), saved.count == 8
    {
      slots = saved
    }
    observers.append(
      NotificationCenter.default.addObserver(
        forName: NSWindow.willCloseNotification, object: nil, queue: .main
      ) { [weak self] n in
        if let self, let w = n.object as? NSWindow, w === self.window {
          self.stopRecording()
          self.window = nil
        }
      })
    observers.append(
      NotificationCenter.default.addObserver(
        forName: NSWindow.didResignKeyNotification, object: nil, queue: .main
      ) { [weak self] n in
        if let self, let w = n.object as? NSWindow, w === self.window { self.stopRecording() }
      })
    wake = prefs.bool(forKey: "wake")
    reconnect = prefs.bool(forKey: "reconnect")
    keys = prefs.bool(forKey: "keys")
    mediaKeys = prefs.bool(forKey: "mediaKeys")
    mediaMode = prefs.integer(forKey: "mediaMode")
    mediaFixedKey = prefs.string(forKey: "mediaFixedKey") ?? ""
    aliases = prefs.dictionary(forKey: "displayAliases") as? [String: String] ?? [:]
    selected = min(2, max(0, prefs.integer(forKey: "selected")))
    target = prefs.integer(forKey: "target")
    step = prefs.integer(forKey: "step")
    if let data = prefs.data(forKey: "profiles3"),
      let stored = try? JSONDecoder().decode([SceneMap].self, from: data), stored.count == 3
    {
      scenes = stored
    } else {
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
    binding = keys ? "已注册 \(hotkeys.count) / 8 组快捷键" : "已关闭全局快捷键"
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
      if let x = light ? Hardware.light(d) : speaker() {
        let v = max(0, min(1, x + Float(delta) / 100))
        if (light ? Hardware.light(d, v) : speaker(v)) != nil { actual = Int((v * 100).rounded()) }
      }
      if hud, let actual { LevelHUD.shared.display(d, light: light, value: actual) }
      status = "内建" + (light ? "亮度" : "音量") + (actual.map { " · \($0)%" } ?? "调整失败")
      return
    }
    let identity = screenKey(d)
    if Hardware.onlineDuplicateKeys().contains(identity) {
      status = "设备标识重复 · 暂停硬件控制"
      return
    }
    let code: UInt8 = light ? 16 : 98
    DDCCoordinator.shared.enqueueAdjust(
      display: d, identity: identity, code: code, delta: delta,
      onOptimistic: { [weak self] pct in
        guard let self else { return }
        if self.hud { LevelHUD.shared.display(d, light: light, value: pct) }
        self.status = "外接" + (light ? "亮度" : "音量") + " · \(pct)%"
      },
      onComplete: { [weak self] actual in
        guard let self else { return }
        if self.hud, let actual { LevelHUD.shared.display(d, light: light, value: actual) }
        self.status = "外接" + (light ? "亮度" : "音量") + (actual.map { " · \($0)%" } ?? "调整失败")
      }
    )
  }
  func woke() { if wake { schedule(known.union(screens().map(screenKey))) } }
  func changed(_ now: Set<String>) {
    let added = now.subtracting(known)
    known = now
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
    guard !busy else { return only ?? [] }
    busy = true
    defer { busy = false }
    status = "正在应用" + names[i]
    let active = screens()
    let duplicates = Hardware.onlineDuplicateKeys()
    var previous = [UInt32: CGDisplayMode]()
    var modeFailed = Set<String>()
    func rollback() {
      for (id, m) in previous where CGDisplayIsOnline(id) != 0 {
        if CGDisplaySetDisplayMode(id, m, nil) != .success { dial.warn("恢复失败，请检查系统显示设置。") }
      }
    }
    for d in active {
      let k = screenKey(d)
      guard !duplicates.contains(k) else {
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
      previous[d] = old
      guard CGDisplaySetDisplayMode(d, m, nil) == .success,
        CGDisplayCopyDisplayMode(d).map(v.matches) == true
      else {
        if CGDisplayIsOnline(d) != 0 { _ = CGDisplaySetDisplayMode(d, old, nil) }
        previous.removeValue(forKey: d)
        modeFailed.insert(k)
        continue
      }
    }
    if !previous.isEmpty && !dial.confirmMode("预设 · " + names[i]) {
      rollback()
      status = "已取消分辨率变更"
      return []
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
      guard v.matches(old) else {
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
      count == 0 ? "没有匹配的显示器" : names[i] + " · \(count) 台显示器" + (failed.isEmpty ? "已应用" : "部分参数未恢复")
    return failed
  }
  @objc func choose(_ sender: NSMenuItem) { apply(sender.tag) }
  @objc func show() {
    if window == nil {
      let w = NSWindow(
        contentViewController: NSHostingController(rootView: Preferences(model: self)))
      w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
      w.titlebarAppearsTransparent = true
      w.titleVisibility = .hidden
      w.isReleasedWhenClosed = false
      w.title = "ScreenDial 设置"
      w.center()
      window = w
    }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }
  func store(_ i: Int) {
    guard !busy else { return }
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
      status = "已保存当前参数到「" + names[i] + "」"
    }
  }
}
struct Preferences: View {
  @ObservedObject var model: Studio
  @ObservedObject var updater = Updater.shared
  @ObservedObject var color = ColorEngine.shared
  let titles = ["配置预设", "显示器", "键盘快捷键", "自动恢复", "软件更新", "诊断与关于"]
  let icons = [
    "square.grid.2x2", "display.2", "keyboard", "arrow.triangle.2.circlepath",
    "arrow.down.circle", "stethoscope",
  ]
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 9) {
          if let appIcon = NSApp.applicationIconImage {
            Image(nsImage: appIcon).resizable().frame(width: 28, height: 28)
          }
          Text("ScreenDial").font(.headline)
        }.padding(.bottom, 14)
        ForEach(0..<6, id: \.self) { i in
          Button {
            model.page = i
            if i == 1 && model.iccProfiles.isEmpty {
              model.iccProfiles = ColorEngine.installedProfiles(displayOnly: true)
            }
            if i == 5 {
              model.diagLines = Hardware.diagnoseLines()
              model.copiedDiag = false
            }
          } label: {
            Label(titles[i], systemImage: icons[i]).frame(maxWidth: .infinity, alignment: .leading)
              .padding(10).background(
                model.page == i ? Color.accentColor.opacity(0.16) : Color.clear,
                in: RoundedRectangle(cornerRadius: 9))
          }.buttonStyle(.plain)
        }
        Spacer()
        Text(
          "ScreenDial   "
            + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "3.3")
        ).font(.caption).foregroundStyle(.secondary)
      }.padding(16).padding(.top, 32).frame(width: 174).background(.regularMaterial)
      Divider()
      VStack(alignment: .leading, spacing: 14) {
        Text(titles[model.page]).font(.title2.bold())
        if model.page == 0 {
          Text("保存当前连接的屏幕参数。未连接的屏幕保留原记录。").foregroundStyle(.secondary)
          ForEach(0..<3, id: \.self) { i in
            GroupBox {
              VStack(alignment: .leading, spacing: 7) {
                HStack {
                  Label(names[i], systemImage: glyphs[i]).font(.headline).foregroundStyle(
                    Color.accentColor)
                  Spacer()
                  Button("保存当前") { model.store(i) }
                  Button("应用") { model.apply(i) }.buttonStyle(.borderedProminent)
                }
                ForEach(model.scenes[i].keys.sorted(), id: \.self) { k in
                  Label(
                    model.scenes[i][k]?.summary ?? "",
                    systemImage: k.hasPrefix("1552-") ? "laptopcomputer" : "display"
                  ).font(.system(size: 12).monospacedDigit())
                }
              }.padding(6)
            }
          }
        } else if model.page == 1 {
          let _ = color.profileRevision
          ScrollView {
            VStack(alignment: .leading, spacing: 12) {
              ForEach(NSScreen.screens.compactMap { s -> (UInt32, String, String)? in
                guard let id = s.deviceDescription[.init("NSScreenNumber")] as? UInt32 else {
                  return nil
                }
                let fallback = builtin(id) ? "内建 Retina 显示屏" : (s.localizedName.isEmpty ? "外接显示器 \(id)" : s.localizedName)
                let key = screenKey(id)
                return (id, fallback, key)
              }, id: \.0) { entry in
                let d = entry.0
                let fallback = entry.1
                let key = entry.2
                let displayTitle = model.displayName(for: key, fallback: fallback)
                let st = color.state(for: d)
                let hdr = HDRStatus.inspect(display: d)
                let modeLabel = CGDisplayCopyDisplayMode(d)?.label ?? "未知模式"
                let currentURL = ColorEngine.currentProfileURL(display: d)?.standardizedFileURL
                let currentICC = currentURL?.path ?? ""
                let activeGamut = ColorEngine.activeProfileName(display: d)
                let quickGamuts = Array(model.iccProfiles.prefix(5))
                GroupBox {
                  VStack(alignment: .leading, spacing: 8) {
                    HStack {
                      Label(displayTitle, systemImage: builtin(d) ? "laptopcomputer" : "display")
                        .font(.headline)
                      if CGDisplayIsMain(d) != 0 {
                        Text("主屏").font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                          .background(Color.accentColor.opacity(0.18), in: Capsule())
                      }
                      Spacer()
                      TextField("自定义名称", text: Binding(
                        get: { model.aliases[key] ?? "" },
                        set: { model.setAlias($0, for: key) }
                      )).textFieldStyle(.roundedBorder).frame(width: 124).controlSize(.small)
                      Button("恢复色彩") {
                        _ = color.reset(d)
                        model.status = "已恢复「\(displayTitle)」原始色彩"
                      }.controlSize(.small)
                    }
                    Text("\(modeLabel)  ·  \(hdr.summary)")
                      .font(.caption).foregroundStyle(hdr.supportsHDR ? .orange : .secondary)
                    VStack(alignment: .leading, spacing: 6) {
                      HStack {
                        Text("当前色域：\(activeGamut)").font(.caption.weight(.medium))
                        Spacer()
                        Button("恢复默认色域") {
                          let ok = ColorEngine.setCustomProfile(display: d, profileURL: nil)
                          model.status = ok ? "已恢复系统默认色域" : "恢复默认色域失败"
                        }.controlSize(.mini).disabled(currentURL == nil)
                      }
                      if !quickGamuts.isEmpty {
                        HStack(spacing: 6) {
                          ForEach(quickGamuts) { p in
                            let isSelected = currentURL == p.url.standardizedFileURL
                            Group {
                              if isSelected {
                                Button(p.shortLabel) {
                                  applyGamut(d, profile: p)
                                }.buttonStyle(.borderedProminent)
                              } else {
                                Button(p.shortLabel) {
                                  applyGamut(d, profile: p)
                                }.buttonStyle(.bordered)
                              }
                            }.controlSize(.small)
                          }
                        }
                      }
                      if !model.iccProfiles.isEmpty {
                        Picker("全部显示色域（ICC）", selection: Binding(
                          get: { currentICC },
                          set: { path in
                            let url = path.isEmpty ? nil : URL(fileURLWithPath: path)
                            let ok = ColorEngine.setCustomProfile(display: d, profileURL: url)
                            model.status = ok
                              ? (url == nil ? "已恢复系统默认色域" : "已切换色域 · " + ColorEngine.activeProfileName(display: d))
                              : "色域切换失败（可能需要系统权限）"
                          }
                        )) {
                          Text("系统默认（原生）").tag("")
                          if !currentICC.isEmpty,
                            !model.iccProfiles.contains(where: { $0.url.standardizedFileURL.path == currentICC })
                          {
                            Text("\(activeGamut)（当前）").tag(currentICC)
                          }
                          ForEach(model.iccProfiles) { p in
                            Text(p.shortLabel == p.name ? p.shortLabel : "\(p.shortLabel) · \(p.name)")
                              .tag(p.url.standardizedFileURL.path)
                          }
                        }.controlSize(.small)
                      }
                    }
                    Divider()
                    colorRow("超低亮度", value: st.brightnessDim, range: 20...100) {
                      _ = color.setDimming(d, $0)
                    }
                    colorRow("软件对比度", value: st.contrast, range: 70...130) {
                      _ = color.setContrast(d, $0)
                    }
                    colorRow("暖色温", value: st.warmth, range: 0...100) {
                      _ = color.setWarmth(d, $0)
                    }
                    colorRow("Gamma", value: st.gamma, range: 70...130) {
                      _ = color.setGamma(d, $0)
                    }
                    HStack(spacing: 10) {
                      rgbControl("R", value: st.redGain) { _ = color.setRGB(d, r: $0, g: st.greenGain, b: st.blueGain) }
                      rgbControl("G", value: st.greenGain) { _ = color.setRGB(d, r: st.redGain, g: $0, b: st.blueGain) }
                      rgbControl("B", value: st.blueGain) { _ = color.setRGB(d, r: st.redGain, g: st.greenGain, b: $0) }
                    }
                    if !builtin(d), let caps = color.ddcColorCaps[d] {
                      if let preset = caps.colorPreset {
                        Picker("硬件色彩预设（DDC 0x14）", selection: Binding(
                          get: { preset.value },
                          set: { code in
                            color.setDDCColorPreset(display: d, code: code) { ok in
                              model.status = ok
                                ? "硬件色彩预设 · " + ColorEngine.ddcColorPresetLabel(code)
                                : "硬件色彩预设切换失败"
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
                            ddcGainStepper("硬件 R", value: r.value, max: r.max) { v in
                              color.setDDCGain(display: d, vcp: 0x16, value: v)
                            }
                          }
                          if let g = caps.greenGain {
                            ddcGainStepper("硬件 G", value: g.value, max: g.max) { v in
                              color.setDDCGain(display: d, vcp: 0x18, value: v)
                            }
                          }
                          if let b = caps.blueGain {
                            ddcGainStepper("硬件 B", value: b.value, max: b.max) { v in
                              color.setDDCGain(display: d, vcp: 0x1A, value: v)
                            }
                          }
                        }
                      }
                    }
                    HStack {
                      if !builtin(d) {
                        Button("探测 DDC 色彩能力") {
                          color.probeDDCColor(display: d)
                        }.controlSize(.small)
                        if let caps = color.ddcColorCaps[d] {
                          Text(caps.summary).font(.caption).foregroundStyle(.secondary)
                        }
                      }
                      Spacer()
                      Button("系统显示设置（HDR）…") {
                        dial.settings()
                      }.controlSize(.small)
                    }
                  }.padding(8)
                }
              }
              Text("ICC 色域切换由 macOS ColorSync 管理（仅筛选显示器 RGB 描述文件，可一键恢复系统默认）；DDC 0x14 切换外屏固件色彩预设（具体档位随显示器型号而异）。HDR 开关因 macOS 无公开 API，保留状态检测与系统设置跳转。")
                .font(.caption).foregroundStyle(.secondary)
            }
          }
        } else if model.page == 2 {
          ScrollView {
            VStack(alignment: .leading, spacing: 12) {
              GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                  Toggle("接管原生亮度/音量/静音键（F1/F2/F10–F12）", isOn: $model.mediaKeys)
                    .onChange(of: model.mediaKeys) {
                      MediaKeyMonitor.shared.enabled = model.mediaKeys
                      model.save()
                    }
                  Picker("原生功能键目标", selection: $model.mediaMode) {
                    Text("鼠标所在外屏（内屏保留系统原生）").tag(0)
                    Text("固定显示器").tag(1)
                    Text("多屏同步").tag(2)
                  }.onChange(of: model.mediaMode) { model.save() }
                  if model.mediaMode == 1 {
                    Picker("固定目标", selection: $model.mediaFixedKey) {
                      Text("未选择").tag("")
                      ForEach(NSScreen.screens.compactMap { s -> (String, String)? in
                        guard let id = s.deviceDescription[.init("NSScreenNumber")] as? UInt32 else {
                          return nil
                        }
                        return (screenKey(id), s.localizedName.isEmpty ? "显示器 \(id)" : s.localizedName)
                      }, id: \.0) { item in
                        Text(item.1).tag(item.0)
                      }
                    }.onChange(of: model.mediaFixedKey) { model.save() }
                  }
                  HStack {
                    Text(model.mediaStatus).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if !MediaKeyMonitor.hasPermission() {
                      Button("授权辅助功能…") { MediaKeyMonitor.openPermissionSettings() }
                        .controlSize(.small)
                    }
                  }
                }.padding(6)
              }
              Toggle("启用自定义全局快捷键", isOn: $model.keys).onChange(of: model.keys) {
                model.bind()
                model.save()
              }
              Picker("自定义快捷键目标", selection: $model.target) {
                Text("鼠标所在屏幕").tag(0)
                Text("内建显示屏").tag(1)
                Text("外接显示器").tag(2)
              }.onChange(of: model.target) { model.save() }
              Stepper("每次调整 \(model.step)%", value: $model.step, in: 1...15).onChange(of: model.step) {
                model.save()
              }
              Toggle("在目标屏幕显示亮度和音量", isOn: $model.hud).onChange(of: model.hud) { model.save() }
              GroupBox {
                Grid(horizontalSpacing: 16, verticalSpacing: 10) {
                  ForEach(0..<4, id: \.self) { row in
                    GridRow {
                      ForEach(0..<2, id: \.self) { col in
                        let i = row * 2 + col
                        HStack {
                          Text(Shortcut.titles[i]).font(.callout)
                          Spacer()
                          Button(model.recording == i ? "请按键…" : model.slots[i].title) {
                            model.record(i)
                          }.frame(minWidth: 88)
                        }
                      }
                    }
                  }
                }.padding(8)
              }
              HStack {
                Text(model.binding).foregroundStyle(.secondary)
                Spacer()
                Button("恢复默认快捷键") {
                  model.stopRecording()
                  model.slots = Shortcut.defaults
                  model.bind()
                  model.save()
                }
              }
            }
          }
        } else if model.page == 3 {
          GroupBox {
            VStack(alignment: .leading, spacing: 20) {
              Toggle("Mac 或显示器唤醒后恢复", isOn: $model.wake).onChange(of: model.wake) {
                model.cancel()
                model.save()
              }
              Toggle("重新连接时仅恢复接入的屏幕", isOn: $model.reconnect).onChange(of: model.reconnect) {
                model.cancel()
                model.save()
              }
              Picker("恢复预设", selection: $model.selected) {
                ForEach(0..<3, id: \.self) { i in Text(names[i]).tag(i) }
              }.onChange(of: model.selected) { model.save() }
            }.padding(12)
          }
          Text("连接稳定后等待 2.5 秒再恢复。读取失败时重试一次。分辨率、刷新率、亮度、对比度与音量均采用所选预设。").foregroundStyle(.secondary)
          Button("立即恢复") { model.apply(model.selected) }
        } else if model.page == 4 {
          GroupBox {
            VStack(alignment: .leading, spacing: 14) {
              HStack {
                Label("当前版本 \(UpdaterCore.currentVersion())", systemImage: "app.badge")
                  .font(.headline)
                Spacer()
                Button("检查更新") { Task { await updater.check(silent: false) } }
                  .disabled(updater.phase == .checking || updater.phase == .downloading || updater.phase == .verifying)
              }
              Toggle("启动时自动检查 GitHub Releases（每 24 小时）", isOn: $updater.autoCheck)
              Text(updater.message).foregroundStyle(.secondary)
              if updater.phase == .downloading {
                ProgressView(value: updater.progress)
              }
              if let release = updater.latest, updater.phase == .available || updater.phase == .readyToRelaunch {
                if !release.notes.isEmpty {
                  ScrollView {
                    Text(release.notes).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                  }.frame(maxHeight: 150)
                }
                HStack {
                  if updater.phase == .available {
                    Button("下载并安装 \(release.tag)") { Task { await updater.installLatest() } }
                      .buttonStyle(.borderedProminent)
                  } else if updater.phase == .readyToRelaunch {
                    Button("立即重启并完成更新") { updater.relaunch() }
                      .buttonStyle(.borderedProminent)
                  }
                  if let dmg = release.dmgURL {
                    Button("下载 DMG 安装包") { NSWorkspace.shared.open(dmg) }
                  }
                  Button("打开 Release 页面") { NSWorkspace.shared.open(release.htmlURL) }
                }
              }
            }.padding(10)
          }
          Text("更新前自动校验 SHA256SUMS、包标识、版本号与代码签名，并在原目录原子替换（失败自动回滚）。当前采用临时签名；未来接入 Developer ID 后可平滑迁移至 Sparkle 2 EdDSA 更新。")
            .font(.caption).foregroundStyle(.secondary)
        } else {
          let backupCount = screens().compactMap(Profile.init).filter(\.hasBackup).count
          let axStatus = MediaKeyMonitor.hasPermission() ? "已授权" : "未授权"
          let sysLine = "macOS " + ProcessInfo.processInfo.operatingSystemVersionString
          let hdrProbe = ColorEngine.hdrSymbolProbe()
          let hdrSummaries = Hardware.onlineDisplays().map {
            (builtin($0) ? "内屏: " : "外屏: ") + HDRStatus.inspect(display: $0).summary
          }
          let reportText =
            (["ScreenDial \(UpdaterCore.currentVersion())", sysLine, "辅助功能权限: \(axStatus)",
              "已备份 HiDPI 配置的在线屏幕: \(backupCount)"]
              + (model.diagLines.isEmpty ? Hardware.diagnoseLines() : model.diagLines)
              + hdrSummaries + [hdrProbe])
            .joined(separator: "\n")
          GroupBox {
            HStack(spacing: 14) {
              if let appIcon = NSApp.applicationIconImage {
                Image(nsImage: appIcon).resizable().frame(width: 52, height: 52)
              }
              VStack(alignment: .leading, spacing: 4) {
                Text("ScreenDial \(UpdaterCore.currentVersion())").font(.headline)
                Text("轻量原生 macOS 显示器管理工具 · MITNC-1.1")
                  .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                  Button("GitHub 仓库") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/vlv-squid/ScreenDial")!)
                  }.controlSize(.small)
                  Button("反馈问题") {
                    NSWorkspace.shared.open(
                      URL(string: "https://github.com/vlv-squid/ScreenDial/issues/new/choose")!)
                  }.controlSize(.small)
                }.padding(.top, 2)
              }
              Spacer()
            }.padding(8)
          }
          GroupBox {
            VStack(alignment: .leading, spacing: 8) {
              HStack {
                Label("只读环境诊断（不含序列号）", systemImage: "waveform.path.ecg")
                  .font(.headline)
                Spacer()
                Button("刷新") {
                  model.diagLines = Hardware.diagnoseLines()
                  model.copiedDiag = false
                }.controlSize(.small)
                Button(model.copiedDiag ? "已复制" : "复制信息") {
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
          Text("提交故障反馈时可直接粘贴上方脱敏诊断信息。命令行也支持只读执行 `ScreenDial --diagnose`。")
            .font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Divider()
        Label(model.status, systemImage: "info.circle").foregroundStyle(.secondary)
      }.padding(26).padding(.top, 16).frame(maxWidth: .infinity, alignment: .leading)
    }.frame(width: 780, height: 560).ignoresSafeArea()
  }
  private func applyGamut(_ d: UInt32, profile p: ColorProfileInfo) {
    let ok = ColorEngine.setCustomProfile(display: d, profileURL: p.url)
    model.status = ok ? "已切换色域 · \(p.shortLabel)" : "色域切换失败（可能需要系统权限）"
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
      Text(label).font(.caption).frame(width: 70, alignment: .leading)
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
