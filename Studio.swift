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
      func transfer() -> Int? {
        guard CGDisplayIsOnline(d) != 0, screenKey(d) == key else { return nil }
        guard let s = Hardware.service(d), let (x, m) = Hardware.ddc(s, code), m == 100 else {
          return nil
        }
        let desired = delta.map { min(100, max(0, x + $0)) } ?? value
        guard let v = desired, x != v else { return x }
        guard (0...100).contains(v), Hardware.ddc(s, code, v) != nil else { return nil }
        usleep(160000)
        return Hardware.ddc(s, code)?.0
      }
      continuation.resume(returning: transfer())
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
  @Published var step = 5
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
    for d in screens() {
      let k = screenKey(d)
      guard screens().filter({ screenKey($0) == k }).count == 1, let m = CGDisplayCopyDisplayMode(d)
      else { continue }
      let local = builtin(d)
      result[k] = Memory(
        width: m.width, height: m.height, pixels: m.pixelWidth, rate: m.refreshRate,
        light: local ? Hardware.light(d) : await getDDC(d, 16).map { Float($0) / 100 },
        sound: local ? speaker() : await getDDC(d, 98).map { Float($0) / 100 },
        tone: local ? (dial.contrast[d] ?? 100) : await getDDC(d, 18))
    }
    return result
  }
  func save() {
    prefs.set(try? JSONEncoder().encode(slots), forKey: "shortcuts")
    prefs.set(hud, forKey: "hud")
    prefs.set(try? JSONEncoder().encode(scenes), forKey: "profiles3")
    for (k, v) in ["wake": wake, "reconnect": reconnect, "keys": keys] { prefs.set(v, forKey: k) }
    prefs.set(step, forKey: "step")
    prefs.set(target, forKey: "target")
    prefs.set(selected, forKey: "selected")
  }
  func start() {
    prefs.register(defaults: ["wake": true, "reconnect": true, "keys": true, "step": 5])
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
  }
  func bind() {
    hotkeys.forEach { UnregisterEventHotKey($0) }
    hotkeys = []
    registered = []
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
    let ds = screens().filter { d in
      (target == 0 ? d == pointer : target == 1 ? builtin(d) : !builtin(d))
    }
    guard let d = ds.count == 1 ? ds.first : ds.first(where: { $0 == pointer }) else {
      status = "目标屏幕未连接"
      return
    }
    let light = i < 2
    let delta = (i == 0 || i == 3) ? step : -step
    var actual: Int?
    if builtin(d) {
      if let x = light ? Hardware.light(d) : speaker() {
        let v = max(0, min(1, x + Float(delta) / 100))
        if (light ? Hardware.light(d, v) : speaker(v)) != nil { actual = Int((v * 100).rounded()) }
      }
    } else {
      let code: UInt8 = light ? 16 : 98
      actual = await getDDC(d, code, delta: delta)
    }
    if hud, let actual { LevelHUD.shared.display(d, light: light, value: actual) }
    status =
      (builtin(d) ? "内建" : "外接") + (light ? "亮度" : "音量") + (actual.map { " · \($0)%" } ?? "调整失败")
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
  @MainActor func runPreset(_ i: Int, only: Set<String>? = nil) async -> Set<String> {
    guard !busy else { return only ?? [] }
    busy = true
    defer { busy = false }
    status = "正在应用" + names[i]
    var previous = [UInt32: CGDisplayMode]()
    func rollback() {
      for (id, m) in previous where CGDisplayIsOnline(id) != 0 {
        if CGDisplaySetDisplayMode(id, m, nil) != .success { dial.warn("恢复失败，请检查系统显示设置。") }
      }
    }
    for d in screens() {
      let k = screenKey(d)
      guard screens().filter({ screenKey($0) == k }).count == 1 else { continue }
      guard only?.contains(k) ?? true, let v = scenes[i][k], let old = CGDisplayCopyDisplayMode(d),
        !v.matches(old)
      else { continue }
      let modes =
        CGDisplayCopyAllDisplayModes(
          d, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode]
      guard let m = modes?.first(where: { $0.isUsableForDesktopGUI() && v.matches($0) }) else {
        rollback()
        status = "目标模式不可用，已取消"
        return only ?? [k]
      }
      previous[d] = old
      guard CGDisplaySetDisplayMode(d, m, nil) == .success,
        CGDisplayCopyDisplayMode(d).map(v.matches) == true
      else {
        rollback()
        status = "切换失败，已尝试恢复"
        return only ?? [k]
      }
    }
    if !previous.isEmpty && !dial.confirmMode("预设 · " + names[i]) {
      rollback()
      status = "已取消分辨率变更"
      return []
    }
    var failed = (only ?? []).intersection(scenes[i].keys).subtracting(
      Set(screens().map(screenKey)))
    var count = 0
    for d in screens() {
      let k = screenKey(d)
      guard screens().filter({ screenKey($0) == k }).count == 1 else {
        failed.insert(k)
        continue
      }
      guard only?.contains(k) ?? true, let v = scenes[i][k], let old = CGDisplayCopyDisplayMode(d)
      else { continue }
      count += 1
      guard v.matches(old) else {
        failed.insert(k)
        continue
      }
      if builtin(d) {
        if let x = v.light, Hardware.light(d, x) == nil { failed.insert(k) }
        if let x = v.sound, speaker(x) == nil { failed.insert(k) }
        if let x = v.tone, x != 100 || dial.curves[d] != nil {
          if let base = dial.curves[d] ?? Curve(d), base.apply(d, Float(x) / 100) {
            dial.curves[d] = x == 100 ? nil : base
            dial.contrast[d] = x
          } else {
            failed.insert(k)
          }
        }
      } else {
        for (code, n) in [
          (16, v.light.map { Int(($0 * 100).rounded()) }), (18, v.tone),
          (98, v.sound.map { Int(($0 * 100).rounded()) }),
        ] {
          if let x = n, await getDDC(d, UInt8(code), x) != x { failed.insert(k) }
        }
      }
    }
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
  let titles = ["配置预设", "键盘快捷键", "自动恢复"]
  let icons = ["square.grid.2x2", "keyboard", "arrow.triangle.2.circlepath"]
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        Label("ScreenDial", systemImage: "display").font(.headline).padding(.bottom, 15)
        ForEach(0..<3, id: \.self) { i in
          Button {
            model.page = i
          } label: {
            Label(titles[i], systemImage: icons[i]).frame(maxWidth: .infinity, alignment: .leading)
              .padding(10).background(
                model.page == i ? Color.accentColor.opacity(0.16) : Color.clear,
                in: RoundedRectangle(cornerRadius: 9))
          }.buttonStyle(.plain)
        }
        Spacer()
        Text("ScreenDial   3.3").font(.caption).foregroundStyle(.secondary)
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
          Toggle("启用全局快捷键", isOn: $model.keys).onChange(of: model.keys) {
            model.bind()
            model.save()
          }
          Picker("控制目标", selection: $model.target) {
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
        } else {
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
        }
        Spacer()
        Divider()
        Label(model.status, systemImage: "info.circle").foregroundStyle(.secondary)
      }.padding(26).padding(.top, 16).frame(maxWidth: .infinity, alignment: .leading)
    }.frame(width: 760, height: 540).ignoresSafeArea()
  }
}
