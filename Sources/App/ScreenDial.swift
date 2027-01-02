import AppKit
import CoreAudio

extension CGDisplayMode {
  var sizeLabel: String { "\(width) × \(height)" }
  var density: String { pixelWidth > width ? "HiDPI" : "标准" }
  var hz: String {
    refreshRate == 0
      ? "自动" : refreshRate.formatted(.number.precision(.fractionLength(0...3))) + " Hz"
  }
  var label: String { "\(sizeLabel) · \(density) · \(hz)" }
}

class Dial: NSObject, NSMenuDelegate, NSWindowDelegate {
  var channels = [String: MonitorChannel]()
  var catalogs = [UInt32: [CGDisplayMode]]()
  var builders = [ObjectIdentifier: () -> Void]()
  var overrideCache = [String: (mtime: Date?, size: Int?, records: Set<Data>)]()
  final class WeakLevel {
    weak var slider: Level?
    init(_ slider: Level) { self.slider = slider }
  }
  final class WeakAudio {
    weak var slider: Level?
    weak var icon: NSImageView?
    let display: UInt32
    var deviceID: AudioObjectID
    init(slider: Level, icon: NSImageView?, display: UInt32, deviceID: AudioObjectID) {
      self.slider = slider
      self.icon = icon
      self.display = display
      self.deviceID = deviceID
    }
  }
  var liveBrightness = [UInt32: WeakLevel]()
  var liveAudio: WeakAudio?
  var liveSyncTimer: Timer?
  var audioListeners = [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)]()
  var trackedAudioDevice: AudioObjectID = kAudioObjectUnknown
  func symbol(_ name: String) -> NSImage? { SymbolCache.image(name) }
  func registerLiveBrightness(display d: UInt32, slider: Level) {
    liveBrightness[d] = WeakLevel(slider)
  }
  func registerLiveAudio(slider: Level, icon: NSImageView?, display: UInt32, deviceID: AudioObjectID) {
    liveAudio = WeakAudio(slider: slider, icon: icon, display: display, deviceID: deviceID)
  }
  static func applyBrightnessValue(_ slider: Level, value: Float) {
    guard slider.cell?.isHighlighted != true else { return }
    let pct = min(100, max(0, Int((value * 100).rounded())))
    if Int(slider.doubleValue.rounded()) != pct {
      slider.doubleValue = Double(pct)
      slider.render()
    }
  }
  static func applyAudioState(_ slider: Level, icon: NSImageView?, volume: Float, muted: Bool) {
    guard slider.cell?.isHighlighted != true else { return }
    let pct = min(100, max(0, Int((volume * 100).rounded())))
    let targetVal = muted ? 0 : pct
    if Int(slider.doubleValue.rounded()) != targetVal {
      slider.doubleValue = Double(targetVal)
    }
    slider.valueLabel.stringValue = muted ? L10n.t("静音", "Muted") : "\(pct)%"
    icon?.image = SymbolCache.image(Hardware.audioIconName(volumePercent: pct, muted: muted))
  }
  @objc func toggleSystemMute() {
    guard let cur = defaultOutputMute() else { return }
    let next = defaultOutputMute(!cur) ?? !cur
    if let live = liveAudio, Studio.shared.hud {
      let pct = next ? 0 : Int(((defaultOutputVolume() ?? 0) * 100).rounded())
      LevelHUD.shared.display(live.display, light: false, value: pct, muted: next)
    }
    syncLiveControls()
  }
  private func addAudioListener(
    objectID: AudioObjectID, selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope, element: AudioObjectPropertyElement
  ) {
    var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    guard AudioObjectHasProperty(objectID, &addr) else { return }
    let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      self?.syncLiveControls()
    }
    if AudioObjectAddPropertyListenerBlock(objectID, &addr, DispatchQueue.main, block) == 0 {
      audioListeners.append((objectID, addr, block))
    }
  }
  private func removeAudioListeners() {
    for (objID, var addr, block) in audioListeners {
      AudioObjectRemovePropertyListenerBlock(objID, &addr, DispatchQueue.main, block)
    }
    audioListeners.removeAll()
    trackedAudioDevice = kAudioObjectUnknown
  }
  private func attachAudioDeviceListeners(for deviceID: AudioObjectID) {
    guard deviceID != kAudioObjectUnknown else { return }
    trackedAudioDevice = deviceID
    for el in [UInt32(kAudioObjectPropertyElementMain), 1, 2] {
      addAudioListener(
        objectID: deviceID, selector: kAudioDevicePropertyVolumeScalar,
        scope: kAudioDevicePropertyScopeOutput, element: el)
    }
    addAudioListener(
      objectID: deviceID, selector: kAudioDevicePropertyMute,
      scope: kAudioDevicePropertyScopeOutput, element: kAudioObjectPropertyElementMain)
  }
  func startLiveSync() {
    stopLiveSync()
    guard tracking, (!liveBrightness.isEmpty || liveAudio != nil) else { return }
    if let audio = liveAudio {
      addAudioListener(
        objectID: AudioObjectID(kAudioObjectSystemObject),
        selector: kAudioHardwarePropertyDefaultOutputDevice,
        scope: kAudioObjectPropertyScopeGlobal,
        element: kAudioObjectPropertyElementMain)
      attachAudioDeviceListeners(for: audio.deviceID)
    }
    let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
      self?.syncLiveControls()
    }
    RunLoop.main.add(timer, forMode: .eventTracking)
    RunLoop.main.add(timer, forMode: .common)
    liveSyncTimer = timer
  }
  func stopLiveSync() {
    liveSyncTimer?.invalidate()
    liveSyncTimer = nil
    removeAudioListeners()
  }
  func syncLiveControls() {
    for ch in channels.values where ch.usesSoftware { ch.syncSoftware() }
    for (d, ref) in liveBrightness {
      guard let slider = ref.slider, CGDisplayIsOnline(d) != 0, let x = Hardware.light(d) else {
        continue
      }
      Self.applyBrightnessValue(slider, value: x)
    }
    if let audio = liveAudio, let slider = audio.slider {
      if let state = defaultOutputState() {
        if state.id != audio.deviceID && trackedAudioDevice != kAudioObjectUnknown {
          audio.deviceID = state.id
          slider.toolTip = state.name + L10n.t(" · 与系统音量/静音键实时同步（点喇叭静音）", " · Synced with system volume & mute keys (click icon to mute)")
          removeAudioListeners()
          addAudioListener(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            selector: kAudioHardwarePropertyDefaultOutputDevice,
            scope: kAudioObjectPropertyScopeGlobal,
            element: kAudioObjectPropertyElementMain)
          attachAudioDeviceListeners(for: state.id)
        }
        Self.applyAudioState(slider, icon: audio.icon, volume: state.volume, muted: state.muted)
      }
    }
  }
  deinit {
    stopLiveSync()
  }
  func overrideRecords(_ p: Profile) -> Set<Data> {
    let attrs = try? FileManager.default.attributesOfItem(atPath: p.path)
    let mtime = attrs?[.modificationDate] as? Date
    let size = (attrs?[.size] as? NSNumber)?.intValue
    if let cached = overrideCache[p.path], cached.mtime == mtime, cached.size == size {
      return cached.records
    }
    let records: Set<Data>
    if let data = try? Data(contentsOf: URL(fileURLWithPath: p.path)),
      let dict = try? PropertyListSerialization.propertyList(from: data, format: nil)
        as? [String: Any],
      let blobs = dict["scale-resolutions"] as? [Data]
    {
      records = Set(blobs)
    } else {
      records = []
    }
    overrideCache[p.path] = (mtime, size, records)
    return records
  }
  @objc func invalidateCatalogs() {
    catalogs.removeAll()
    let online = Hardware.onlineDisplays()
    let validPrefixes = Set(online.map { "\($0)-\(screenKey($0))-" })
    channels = channels.filter { key, _ in validPrefixes.contains { key.hasPrefix($0) } }
    DDCCoordinator.shared.prune(keeping: Set(channels.keys))
    ColorEngine.shared.pruneOffline(Set(online))
    ColorEngine.shared.invalidateMeta()
  }
  func windowWillClose(_ notification: Notification) {
    if let w = notification.object as? NSWindow, w === panel {
      w.contentView = nil
      panel = nil
    }
  }
  var curves = [UInt32: Curve]()
  var contrast = [UInt32: Int]()
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  var panel: NSWindow?
  var display: UInt32 = 0
  var options: [CGDisplayMode] = []
  let slider = ScaleSlider()
  let preview = NSTextField(labelWithString: "")
  let input = NSTextField()
  let menu = NSMenu()
  override init() {
    super.init()
    let logo = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { _ in
      NSColor.black.set()
      let frame = NSBezierPath(
        roundedRect: NSRect(x: 1.5, y: 4, width: 19, height: 13), xRadius: 2.6, yRadius: 2.6)
      frame.lineWidth = 1.55
      frame.stroke()
      NSBezierPath(
        roundedRect: NSRect(x: 7, y: 0.6, width: 8, height: 1.6), xRadius: 0.8, yRadius: 0.8
      ).fill()
      NSBezierPath(rect: NSRect(x: 4.5, y: 9.8, width: 13, height: 1.4)).fill()
      NSBezierPath(ovalIn: NSRect(x: 11, y: 8, width: 5, height: 5)).fill()
      return true
    }
    logo.isTemplate = true
    item.button?.image = logo
    item.button?.toolTip = "ScreenDial · 显示模式"
    NotificationCenter.default.addObserver(
      self, selector: #selector(invalidateCatalogs),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    menu.delegate = self
    NotificationCenter.default.addObserver(
      self, selector: #selector(resetCurves), name: NSApplication.willTerminateNotification,
      object: nil)
    DDCCoordinator.shared.onSync = { [weak self] key, value, max in
      self?.channels[key]?.syncFromHardware(value, max: max)
    }
    item.menu = menu
  }
  @discardableResult func action(
    _ parent: NSMenu, _ title: String, _ symbolName: String, _ selector: Selector?
  ) -> NSMenuItem {
    let row = parent.addItem(withTitle: title, action: selector, keyEquivalent: "")
    row.target = self
    row.image = symbol(symbolName)
    return row
  }
  func info(_ menu: NSMenu, _ title: String, _ icon: String) { action(menu, title, icon, nil) }
  func group(_ parent: NSMenu, _ title: String, _ symbol: String) -> NSMenu {
    let child = NSMenu()
    action(parent, title, symbol, nil).submenu = child
    return child
  }
  @objc func fold(_ row: NSMenuItem) {
    guard let key = row.representedObject as? String else { return }
    let prefs = UserDefaults.standard
    prefs.set(!prefs.bool(forKey: key), forKey: key)
    DispatchQueue.main.async { self.item.button?.performClick(nil) }
  }
  @objc func pin(_ row: NSMenuItem) {
    guard let (key, label) = row.representedObject as? (String, String) else { return }
    let prefs = UserDefaults.standard
    var saved = prefs.stringArray(forKey: key) ?? []
    if saved.contains(label) { saved.removeAll { $0 == label } } else { saved.append(label) }
    prefs.set(saved, forKey: key)
  }
  @objc func copyInfo(_ row: NSMenuItem) {
    guard let value = row.representedObject as? String else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value, forType: .string)
  }
  @objc func settings() {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension")!)
  }
  func choice(
    _ menu: NSMenu, _ title: String, _ d: UInt32, _ mode: CGDisplayMode, _ current: CGDisplayMode
  ) {
    let entry = menu.addItem(withTitle: title, action: #selector(change(_:)), keyEquivalent: "")
    entry.image = symbol(
      title.hasSuffix("Hz") ? "speedometer" : mode.density == "HiDPI" ? "sparkles" : "rectangle")
    entry.target = self
    entry.representedObject = (d, mode)
    if mode.label == current.label { entry.state = .on }
  }
  var tracking = false
  func menuWillOpen(_ opening: NSMenu) {
    guard opening === menu else { return }
    // AppKit can build the rows before entering event tracking.
    tracking = true
    startLiveSync()
    syncLiveControls()
  }
  func menuDidClose(_ closed: NSMenu) {
    guard closed === menu else { return }
    tracking = false
    stopLiveSync()
    liveBrightness.removeAll()
    liveAudio = nil
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.tracking else { return }
      self.builders.removeAll()
      self.menu.removeAllItems()
    }
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    if menu !== self.menu {
      builders.removeValue(forKey: ObjectIdentifier(menu))?()
      return
    }
    stopLiveSync()
    liveBrightness.removeAll()
    liveAudio = nil
    builders.removeAll()
    menu.removeAllItems()
    let order = Studio.shared.menuOrder.displayed(revealHidden:NSEvent.modifierFlags.contains(.option))
    let activeScreens = NSScreen.screens
    let onlineDuplicates = Hardware.onlineDuplicateKeys()
    let hasBuiltinOnline = activeScreens.contains {
      guard let id = $0.deviceDescription[.init("NSScreenNumber")] as? UInt32 else { return false }
      return builtin(id)
    }
    var systemAudioPlaced = false
    for s in activeScreens {
      guard let d = s.deviceDescription[.init("NSScreenNumber")] as? UInt32,
        let c = CGDisplayCopyDisplayMode(d)
      else { continue }
      let name = s.localizedName.isEmpty ? "外接显示器 \(d)" : s.localizedName
      let builtIn = builtin(d)
      let baseKey = screenKey(d)
      let key = baseKey + (onlineDuplicates.contains(baseKey) ? "-session-\(d)" : "")
      let closed = UserDefaults.standard.bool(forKey: "fold." + key)
      let fallbackName = builtIn ? L10n.t("内建 Retina 显示屏", "Built-in Retina Display") : name
      let displayTitle = Studio.shared.displayName(for: baseKey, fallback: fallbackName)
      let title = displayTitle + (CGDisplayIsMain(d) != 0 ? L10n.t("  ·  主屏", "  ·  Main") : "")
      let header = action(
        menu, title + (closed ? "    ▸" : "    ▾"), builtIn ? "laptopcomputer" : "display",
        #selector(fold(_:)))
      header.representedObject = "fold." + key
      header.attributedTitle = NSAttributedString(
        string: header.title, attributes: [.font: NSFont.boldSystemFont(ofSize: 14)])
      header.toolTip = closed ? "展开显示控制" : "收起显示控制"
      if closed {
        menu.addItem(.separator())
        continue
      }
      let section = MenuSection(menu)
      if activeScreens.count > 1, CGDisplayIsMain(d) == 0, DesktopLayout.read() != nil {
        action(menu,L10n.t("设为主屏","Make Main Display"),"menubar.rectangle",#selector(makePrimary(_:))).representedObject = (d,baseKey)
      }
      section.mark(.primary)
      let list: [CGDisplayMode]
      if let cached = catalogs[d] {
        list = cached
      } else {
        let modes =
          CGDisplayCopyAllDisplayModes(
            d, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary)
          as? [CGDisplayMode] ?? []
        let sorted = modes.filter { $0.isUsableForDesktopGUI() }.sorted {
          ($0.width, $0.height, $0.refreshRate) < ($1.width, $1.height, $1.refreshRate)
        }
        var seen = Set<String>()
        list = sorted.filter { seen.insert($0.label).inserted }
        if !list.isEmpty { catalogs[d] = list }
      }
      let profile = Profile(d, modes: list)
      let placeAudioHere =
        !systemAudioPlaced
        && (builtIn || (!hasBuiltinOnline && (CGDisplayIsMain(d) != 0 || s === activeScreens.first)))
      if placeAudioHere { systemAudioPlaced = true }
      controls(d, includeSystemAudio: placeAudioHere, section:section)
      let start = menu.items.count
      quickScale(d, c, list, profile: profile)
      if start == menu.items.count { info(menu, c.label, "rectangle") }
      section.mark(.scale)
      let fav = group(menu, L10n.t("常用与收藏", "Favorites"), "star")
      let saved = UserDefaults.standard.stringArray(forKey: "fav." + key) ?? []
      let pinned = saved.contains(c.label)
      action(
        fav,
        pinned ? L10n.t("取消收藏当前模式", "Unpin Current Mode") : L10n.t("收藏当前模式", "Pin Current Mode"),
        pinned ? "star.slash" : "star.fill", #selector(pin(_:))
      ).representedObject = ("fav." + key, c.label)
      let usual = builtIn ? 1540 : 1728
      if let p = profile, p.verified,
        let m = list.first(where: {
          $0.width == usual && $0.height == p.height(usual) && $0.density == "HiDPI"
            && $0.refreshRate == c.refreshRate
        })
      {
        choice(fav, "常用 · " + m.label, d, m, c)
      }
      if let p = profile {
        let blobs = overrideRecords(p)
        if !blobs.isEmpty {
          for m in list
          where m.density == "HiDPI" && m.refreshRate == c.refreshRate
            && (m.width - p.low) % p.step != 0
            && blobs.contains(p.record([2 * m.width, 2 * m.height, 9, 0x200000]))
          {
            choice(fav, "自定义 · " + m.label, d, m, c)
          }
        }
      }
      for m in list where !saved.isEmpty && saved.contains(m.label) {
        choice(fav, m.label, d, m, c)
      }
      section.mark(.favorites)
      let modeMenu = group(menu, L10n.t("显示模式 · ", "Display Mode · ") + c.sizeLabel, "rectangle.on.rectangle")
      if let other = list.first(where: {
        $0.width == c.width && $0.height == c.height && $0.refreshRate == c.refreshRate
          && $0.density != c.density
      }) {
        choice(modeMenu, L10n.t("切换到", "Switch to ") + other.density + " · " + other.sizeLabel, d, other, c)
      }
      let scale = action(
        modeMenu, L10n.t("缩放与自定义 HiDPI…", "Scaling & Custom HiDPI…"), "slider.horizontal.3",
        #selector(showPanel(_:)))
      scale.representedObject = (d, list, name)
      if let p = profile, p.hasBackup {
        let restoreItem = action(
          modeMenu, L10n.t("一键恢复原始 HiDPI 配置…", "Restore Original HiDPI Profile…"),
          "arrow.uturn.backward.circle", #selector(quickRestore(_:)))
        restoreItem.representedObject = (d, name)
      }
      section.mark(.modes)
      let rates = group(menu, L10n.t("刷新率 · ", "Refresh Rate · ") + c.hz, "waveform.path.ecg")
      for m in list where m.sizeLabel == c.sizeLabel && m.density == c.density {
        choice(rates, m.hz, d, m, c)
      }
      section.mark(.rates)
      let details = group(menu, L10n.t("显示器信息", "Display Info"), "info.circle")
      info(details, L10n.t("桌面 · ", "Desktop · ") + c.sizeLabel, "macwindow")
      info(details, L10n.t("渲染 · ", "Render · ") + "\(c.pixelWidth) × \(c.pixelHeight)", "square.grid.3x3")
      info(details, L10n.t("色彩 · ", "Color · ") + ColorEngine.activeProfileName(display: d), "paintpalette")
      info(
        details,
        CGDisplayIsInMirrorSet(d) != 0 ? L10n.t("正在镜像", "Mirrored") : L10n.t("独立桌面", "Extended"),
        "rectangle.on.rectangle")
      action(details, L10n.t("复制显示参数", "Copy Display Info"), "doc.on.doc", #selector(copyInfo(_:))).representedObject =
        title + "\n" + c.label + "\n" + details.items.map { $0.title }.joined(separator: "\n")
      modeMenu.delegate = self
      builders[ObjectIdentifier(modeMenu)] = { [weak self, weak modeMenu] in
        guard let self, let modeMenu else { return }
        for kind in ["HiDPI", "标准"] {
          let group = list.filter { $0.density == kind && $0.refreshRate == c.refreshRate }
          if group.isEmpty { continue }
          let root = self.group(
            modeMenu, kind + " 分辨率", kind == "HiDPI" ? "sparkles" : "rectangle.dashed")
          if kind == "HiDPI" {
            for m in group.filter({
              abs($0.width - c.width) <= 160 && $0.width % 80 == 0
                && abs(Double($0.height) / Double($0.width) - Double(c.height) / Double(c.width))
                  < 0.01
            }) {
              self.choice(root, m.sizeLabel, d, m, c)
            }
            if root.items.count > 0 { root.addItem(.separator()) }
          }
          for i in stride(from: 0, to: group.count, by: 22) {
            let part = group[i..<min(i + 22, group.count)]
            var target = root
            if group.count > 22 {
              target = NSMenu()
              let range = root.addItem(
                withTitle: "\(part.first!.width) – \(part.last!.width) px", action: nil,
                keyEquivalent: "")
              range.submenu = target
              range.image = symbol("folder")
              if part.contains(where: { $0.label == c.label }) { range.state = .on }
            }
            for m in part { self.choice(target, m.sizeLabel, d, m, c) }
          }
        }
        if #available(macOS 27.0, *) { self.showIcons(modeMenu) }
      }
      section.mark(.info)
      section.finish(order)
      menu.addItem(.separator())
    }
    if ColorEngine.shared.hasActiveAdjustments || !curves.isEmpty {
      action(
        menu, L10n.t("恢复原始色彩与对比度", "Reset Color & Contrast"), "arrow.counterclockwise",
        #selector(resetCurves))
    }
    let sharedTools = MenuSection(menu)
    if !Studio.shared.scenes.isEmpty { info(menu, Studio.shared.status, "info.circle") }
    sharedTools.mark(.status)
    let presets = group(menu, L10n.t("配置预设", "Presets"), "square.grid.2x2")
    let names = Studio.shared.presetNames
    for i in names.indices {
      let item = action(presets, names[i], presetGlyph(i), #selector(Studio.choose(_:)))
      item.target = Studio.shared
      item.tag = i
    }
    sharedTools.mark(.presets)
    if activeScreens.count > 1 {
      action(menu,L10n.t("排列显示器…","Arrange Displays…"),"rectangle.3.group",#selector(arrangeScreens))
    }
    sharedTools.mark(.arrangement)
    action(menu, L10n.t("系统显示设置…", "System Display Settings…"), "gearshape", #selector(settings))
    sharedTools.mark(.systemSettings)
    sharedTools.finish(order)
    let prefs = action(
      menu, L10n.t("ScreenDial 设置…", "ScreenDial Settings…"), "slider.horizontal.3",
      #selector(Studio.show))
    prefs.target = Studio.shared
    prefs.keyEquivalent = ","
    menu.addItem(
      withTitle: L10n.t("退出 ScreenDial", "Quit ScreenDial"),
      action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
    ).image = symbol("power")
    if #available(macOS 27.0, *) {
      showIcons(menu)
    }
    if tracking { startLiveSync() }
  }
  @available(macOS 27.0, *)
  func showIcons(_ menu: NSMenu) {
    func reveal(_ menu: NSMenu) {
      for row in menu.items {
        // The release runner may use a pre-27 SDK. AppKit 27 exposes
        // NSMenuItem.preferredImageVisibility at runtime (visible = 1).
        if row.image != nil, row.responds(to:NSSelectorFromString("setPreferredImageVisibility:")) {
          row.setValue(NSNumber(value:1),forKey:"preferredImageVisibility")
        }
        if let child = row.submenu { reveal(child) }
      }
    }
    reveal(menu)
  }
  func warn(_ message: String) {
    let alert = NSAlert()
    alert.messageText = message
    alert.runModal()
  }
  @objc func change(_ sender: NSMenuItem) {
    guard let (d, m) = sender.representedObject as? (UInt32, CGDisplayMode),
      let old = CGDisplayCopyDisplayMode(d), old.label != m.label
    else { return }
    guard CGDisplaySetDisplayMode(d, m, nil) == .success else {
      warn("无法切换，请重新打开菜单。")
      return
    }
    if !confirmMode(m.label) && CGDisplaySetDisplayMode(d, old, nil) != .success {
      warn("恢复失败，请在系统设置的显示器中重新选择分辨率。")
    }
  }
  func confirmMode(_ label: String) -> Bool {
    let alert = NSAlert()
    alert.messageText = L10n.t("保留新显示模式？", "Keep this display mode?")
    alert.informativeText = label + L10n.t("\n15 秒内未确认将尝试恢复原模式", "\nThe previous mode will be restored in 15 seconds unless confirmed.")
    alert.addButton(withTitle: L10n.t("恢复", "Revert"))
    alert.addButton(withTitle: L10n.t("保留", "Keep"))
    let timer = Timer(timeInterval: 15, repeats: false) { _ in NSApp.abortModal() }
    RunLoop.main.add(timer, forMode: .modalPanel)
    NSApp.activate(ignoringOtherApps: true)
    let answer = alert.runModal()
    timer.invalidate()
    alert.window.orderOut(nil)
    return answer == .alertSecondButtonReturn
  }
}
class ScaleSlider: NSSlider {
  var trackingMouse = false
  override func mouseDown(with event: NSEvent) {
    trackingMouse = true
    super.mouseDown(with: event)
    trackingMouse = false
    (target as? Dial)?.applySelection()
  }
}
struct Profile {
  let vendor: Int, product: Int, x: Int, y: Int, low: Int, high: Int, step: Int, verified: Bool
  init(
    vendor: Int, product: Int, x: Int, y: Int, low: Int, high: Int, step: Int, verified: Bool
  ) {
    self.vendor = vendor
    self.product = product
    self.x = x
    self.y = y
    self.low = low
    self.high = high
    self.step = step
    self.verified = verified
  }
  static func gcd(_ a: Int, _ b: Int) -> Int {
    var m = abs(a)
    var n = abs(b)
    while n != 0 {
      let r = m % n
      m = n
      n = r
    }
    return max(1, m)
  }
  static func derive(vendor: Int, product: Int, pixelWidth: Int, pixelHeight: Int) -> Profile? {
    switch (vendor, product) {
    case (19083, 0):
      return Profile(
        vendor: vendor, product: product, x: 8, y: 5, low: 1152, high: 2560, step: 16, verified: true
      )
    case (1552, 41058):
      return Profile(
        vendor: vendor, product: product, x: 20, y: 13, low: 1120, high: 2560, step: 20,
        verified: true)
    default: break
    }
    guard vendor > 0, product >= 0, pixelWidth >= 1280, pixelHeight >= 720 else { return nil }
    let ratio = Double(pixelWidth) / Double(pixelHeight)
    guard (1.0...4.0).contains(ratio) else { return nil }
    let g = gcd(pixelWidth, pixelHeight)
    let x = pixelWidth / g
    let y = pixelHeight / g
    let low = max(1024, (pixelWidth / 3) / 16 * 16)
    let high = min(3840, pixelWidth / 2 * 2)
    guard high > low else { return nil }
    let step = pixelWidth >= 3200 ? 32 : 16
    return Profile(
      vendor: vendor, product: product, x: x, y: y, low: low, high: high, step: step,
      verified: false)
  }
  init?(_ d: UInt32, modes cachedModes: [CGDisplayMode]? = nil) {
    let v = Int(CGDisplayVendorNumber(d))
    let p = Int(CGDisplayModelNumber(d))
    if let known = Self.derive(vendor: v, product: p, pixelWidth: 0, pixelHeight: 0) {
      self = known
      return
    }
    let modes =
      cachedModes
      ?? (CGDisplayCopyAllDisplayModes(
        d, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode]
      ?? [])
    let nativeFlag = UInt32(kDisplayModeNativeFlag)
    let best =
      modes.first(where: { ($0.ioFlags & nativeFlag) != 0 && $0.pixelWidth >= 1280 })
      ?? modes.max(by: { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight })
    guard let best,
      let derived = Self.derive(
        vendor: v, product: p, pixelWidth: best.pixelWidth, pixelHeight: best.pixelHeight)
    else { return nil }
    self = derived
  }
  func height(_ w: Int) -> Int { (w * y + x / 2) / x }
  var dir: String {
    "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-" + String(vendor, radix: 16)
  }
  var path: String { dir + "/DisplayProductID-" + String(product, radix: 16) }
  var backup: String {
    "/Library/Application Support/ScreenDial/" + String(vendor) + "-" + String(product)
  }
  var hasBackup: Bool {
    [backup, backup + ".none"].contains { FileManager.default.fileExists(atPath: $0) }
  }
  func generate(_ w: Int) throws -> Data {
    guard (low...high).contains(w), w % 2 == 0 else { throw CocoaError(.fileWriteUnknown) }
    var widths = Set(stride(from: low, through: high, by: step))
    widths.insert(w)
    // Use 8-byte big-endian dimensions and an explicit HiDPI record at 2×.
    var blobs = [Data]()
    var sizes = Set<Int>()
    for a in widths.sorted() {
      sizes.insert(a)
      sizes.insert(a * 2)
      blobs.append(record([2 * a, 2 * height(a), 9, 0x200000]))
    }
    for a in sizes.sorted() { blobs.append(record([a, height(a)])) }
    return try PropertyListSerialization.data(
      fromPropertyList: [
        "DisplayVendorID": vendor, "DisplayProductID": product, "scale-resolutions": blobs,
      ] as [String: Any], format: .binary, options: 0)
  }
  func record(_ values: [Int]) -> Data {
    values.map { UInt32($0).bigEndian }.withUnsafeBytes { Data($0) }
  }
  func install(_ data: Data?) throws {
    // Only fixed paths and base64 from the generated plist enter the privileged command.
    var command = """
      set -eu
      f='\(path)'
      b='\(backup)'
      for parent in /Library/Displays /Library/Displays/Contents /Library/Displays/Contents/Resources /Library/Displays/Contents/Resources/Overrides '\(dir)' '/Library/Application Support/ScreenDial'; do
        test ! -L "$parent"
        if test ! -d "$parent"; then /bin/mkdir -m 755 "$parent"; fi
        test "$(/usr/bin/stat -f %u "$parent")" = 0
      done
      test ! -L "$f" && test ! -L "$b" || exit 2
      tmp=$(/usr/bin/mktemp "$f.XXXXXX")
      trap '/bin/rm -f "$tmp"' EXIT
      """
    if let data {
      command += """

        if test ! -e "$b" && test ! -e "$b.none"; then
          if test -f "$f"; then /bin/cp -p "$f" "$b"; else /usr/bin/touch "$b.none"; fi
        fi
        /bin/echo '\(data.base64EncodedString())' | /usr/bin/base64 -D > "$tmp"
        """
    } else {
      command += """

        if test -f "$b.none"; then /bin/rm -f "$f"; exit 0; fi
        /bin/cp "$b" "$tmp"
        """
    }
    command += """

      /usr/bin/plutil -lint "$tmp"
      /bin/chmod 644 "$tmp"
      /usr/sbin/chown root:wheel "$tmp"
      /bin/mv -f "$tmp" "$f"
      """
    let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(
      of: "\"", with: "\\\"")
    var error: NSDictionary?
    guard
      let script = NSAppleScript(
        source: "do shell script \"\(escaped)\" with administrator privileges")
    else { throw CocoaError(.executableLoad) }
    script.executeAndReturnError(&error)
    if let error {
      throw NSError(
        domain: "ScreenDial", code: 1,
        userInfo: [
          NSLocalizedDescriptionKey: error[NSAppleScript.errorMessage] as? String ?? "未完成安装"
        ])
    }
  }
}

extension Dial {
  @objc func showPanel(_ sender: NSMenuItem) {
    guard let (d, modes, name) = sender.representedObject as? (UInt32, [CGDisplayMode], String),
      let c = CGDisplayCopyDisplayMode(d)
    else { return }
    display = d
    options = modes.filter {
      $0.density == "HiDPI" && $0.refreshRate == c.refreshRate
        && abs(Double($0.height) / Double($0.width) - Double(c.height) / Double(c.width)) < 0.001
    }
    if let p = Profile(d, modes: modes), p.verified {
      options = modes.filter {
        $0.density == "HiDPI" && $0.refreshRate == c.refreshRate && p.height($0.width) == $0.height
      }
    }
    guard !options.isEmpty else {
      warn("当前刷新率下没有匹配的 HiDPI 模式。")
      return
    }
    panel?.close()
    let win = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 470, height: 340), styleMask: [.titled, .closable],
      backing: .buffered, defer: false)
    panel = win
    win.delegate = self
    win.isReleasedWhenClosed = false
    win.title = "ScreenDial   /   " + name
    func put(_ v: NSView, _ x: Int, _ y: Int, _ w: Int, _ h: Int = 24) {
      v.frame = NSRect(x: x, y: y, width: w, height: h)
      win.contentView!.addSubview(v)
    }
    preview.font = .monospacedDigitSystemFont(ofSize: 23, weight: .medium)
    put(preview, 24, 282, 430, 36)
    slider.minValue = Double(options.first!.width)
    slider.maxValue = Double(options.last!.width)
    slider.doubleValue = Double(c.width)
    slider.target = self
    slider.action = #selector(slide)
    slider.isContinuous = true
    put(slider, 22, 244, 426)
    put(NSTextField(labelWithString: "更大文字"), 24, 215, 110)
    put(NSTextField(labelWithString: "更多空间"), 385, 215, 80)
    put(NSTextField(labelWithString: "拖动预览，松手试用 15 秒。仅切换已有模式。"), 24, 183, 430)
    let line = NSBox()
    line.boxType = .separator
    put(line, 24, 166, 422, 1)
    if let p = Profile(d, modes: modes) {
      put(
        NSTextField(
          labelWithString: p.verified ? "生成独立 HiDPI 配置（已验证型号）" : "生成通用 HiDPI 配置（实验性）"), 24, 128, 340)
      input.stringValue = String(min(p.high, max(p.low, c.width / 2 * 2)))
      put(input, 24, 92, 90)
      put(NSTextField(labelWithString: "逻辑宽度 \(p.low)–\(p.high)，步长 2，高度按比例计算"), 123, 91, 330)
      put(
        NSButton(title: "生成并安装…", target: self, action: #selector(installProfile)), 20, 40, 140, 34)
      let restore = NSButton(title: "恢复原配置…", target: self, action: #selector(restoreProfile))
      restore.isEnabled = p.hasBackup
      put(restore, 300, 40, 150, 34)
      put(
        NSTextField(
          labelWithString: p.verified
            ? "系统级配置 · 需要管理员授权和重启 · 相同型号共用"
            : "按原生比例 \(p.x):\(p.y) 派生 · 首次写入自动备份，可随时恢复"), 24, 9, 435)
    } else {
      put(NSTextField(labelWithString: "无法从当前模式推导比例，暂仅支持已有模式。"), 24, 100, 420)
    }
    updatePreview()
    win.center()
    NSApp.activate(ignoringOtherApps: true)
    win.makeKeyAndOrderFront(nil)
  }
  var selected: CGDisplayMode {
    options.min {
      abs(Double($0.width) - slider.doubleValue) < abs(Double($1.width) - slider.doubleValue)
    }!
  }
  func updatePreview() { preview.stringValue = selected.label }
  @objc func slide() {
    updatePreview()
    if slider.trackingMouse { return }
    applySelection()
  }
  @objc func applySelection() {
    guard let c = CGDisplayCopyDisplayMode(display), c.hz == selected.hz else {
      panel?.close()
      warn("显示配置已改变，请重新选择屏幕。")
      return
    }
    let entry = NSMenuItem()
    entry.representedObject = (display, selected)
    change(entry)
    if let c = CGDisplayCopyDisplayMode(display) {
      slider.doubleValue = Double(c.width)
      updatePreview()
    }
  }
  @objc func quickRestore(_ sender: NSMenuItem) {
    guard let (d, _) = sender.representedObject as? (UInt32, String) else { return }
    display = d
    configure(true)
  }
  @objc func restoreProfile() { configure(true) }
  @objc func installProfile() { configure(false) }
  func configure(_ restore: Bool) {
    guard let p = Profile(display, modes: catalogs[display]), CGDisplayIsOnline(display) != 0 else {
      warn("请重新选择屏幕。")
      return
    }
    let w = Int(input.stringValue) ?? 0
    if !restore && (!(p.low...p.high).contains(w) || w % 2 != 0) {
      warn("请输入范围内的偶数。")
      return
    }
    let alert = NSAlert()
    alert.messageText = restore ? "恢复首次安装前的系统配置？" : "安装 \(w) × \(p.height(w)) 和整组 HiDPI 档位？"
    alert.informativeText =
      "将替换该型号的系统显示配置。首次安装会备份原文件。自定义档位不会累积，macOS 可能过滤部分模式。请先退出 BetterDisplay，安装后手动重启。"
    alert.addButton(withTitle: "取消")
    alert.addButton(withTitle: "继续")
    guard alert.runModal() == .alertSecondButtonReturn else { return }
    do {
      try p.install(restore ? nil : p.generate(w))
      panel?.close()
      warn("配置已写入。请保存工作并重启 Mac，然后检查 HiDPI 模式。")
    } catch { warn(error.localizedDescription) }
  }
}

final class QuickScale: NSSlider {
  var modes: [CGDisplayMode] = []
  var screenID: UInt32 = 0
  weak var dial: Dial?
  weak var caption: NSTextField?
  var index: Int { max(0, min(modes.count - 1, Int(doubleValue.rounded()))) }
  @objc func previewMode() { caption?.stringValue = modes[index].label }
  override func mouseDown(with event: NSEvent) {
    super.mouseDown(with: event)
    let mode = modes[index]
    let id = screenID
    dial?.menu.cancelTracking()
    DispatchQueue.main.async { [weak owner = dial] in
      guard let owner, CGDisplayCopyDisplayMode(id)?.hz == mode.hz else { return }
      let entry = NSMenuItem()
      entry.representedObject = (id, mode)
      owner.change(entry)
    }
  }
}
extension Dial {
  func quickScale(
    _ d: UInt32, _ c: CGDisplayMode, _ list: [CGDisplayMode], profile: Profile? = nil
  ) {
    let p = profile ?? Profile(d)
    let modes = list.filter { m in
      guard m.density == "HiDPI", m.refreshRate == c.refreshRate, m.width > 0 else { return false }
      if let p, p.verified {
        return p.height(m.width) == m.height && (p.low...p.high).contains(m.width)
      }
      return abs(Double(m.height) / Double(m.width) - Double(c.height) / Double(c.width)) < 0.001
    }
    guard modes.count > 1 else { return }
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 330, height: 62))
    let caption = NSTextField(labelWithString: c.label)
    caption.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    caption.frame = NSRect(x: 12, y: 36, width: 306, height: 21)
    caption.alignment = .right
    let tag = NSTextField(labelWithString: "缩放")
    tag.frame = NSRect(x: 14, y: 36, width: 54, height: 21)
    tag.textColor = .secondaryLabelColor
    view.addSubview(tag)
    caption.textColor = .controlAccentColor
    view.addSubview(caption)
    let bar = QuickScale()
    bar.frame = NSRect(x: 42, y: 7, width: 246, height: 25)
    bar.modes = modes
    bar.dial = self
    bar.screenID = d
    bar.caption = caption
    bar.minValue = 0
    bar.maxValue = Double(modes.count - 1)
    bar.doubleValue = Double(
      modes.indices.min { abs(modes[$0].width - c.width) < abs(modes[$1].width - c.width) } ?? 0)
    bar.isContinuous = true
    bar.target = bar
    bar.action = #selector(QuickScale.previewMode)
    bar.toolTip = "向左放大文字，向右增加空间。松手试用 15 秒。"
    view.addSubview(bar)
    for (x, size) in [(13, 21), (294, 13)] {
      let a = NSTextField(labelWithString: "A")
      a.font = .systemFont(ofSize: CGFloat(size), weight: .medium)
      a.textColor = .secondaryLabelColor
      a.frame = NSRect(x: x, y: 6, width: 23, height: 26)
      view.addSubview(a)
    }
    let row = NSMenuItem()
    row.view = view
    menu.addItem(row)
  }
}
