import AppKit

extension CGDisplayMode {
  var sizeLabel: String { "\(width) × \(height)" }
  var density: String { pixelWidth > width ? "HiDPI" : "标准" }
  var hz: String {
    refreshRate == 0
      ? "自动" : refreshRate.formatted(.number.precision(.fractionLength(0...3))) + " Hz"
  }
  var label: String { "\(sizeLabel) · \(density) · \(hz)" }
}

class Dial: NSObject, NSMenuDelegate {
  var channels = [String: MonitorChannel]()
  var catalogs = [UInt32: [CGDisplayMode]]()
  var builders = [ObjectIdentifier: () -> Void]()
  @objc func invalidateCatalogs() {
    catalogs.removeAll()
    channels.removeAll()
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
    item.menu = menu
  }
  @discardableResult func action(
    _ parent: NSMenu, _ title: String, _ symbol: String, _ selector: Selector?
  ) -> NSMenuItem {
    let row = parent.addItem(withTitle: title, action: selector, keyEquivalent: "")
    row.target = self
    row.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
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
    entry.image = NSImage(
      systemSymbolName: title.hasSuffix("Hz")
        ? "speedometer" : mode.density == "HiDPI" ? "sparkles" : "rectangle",
      accessibilityDescription: nil)
    entry.target = self
    entry.representedObject = (d, mode)
    if mode.label == current.label { entry.state = .on }
  }
  var tracking = false
  func menuWillOpen(_ opening: NSMenu) { if opening === menu { tracking = true } }
  func menuDidClose(_ closed: NSMenu) {
    guard closed === menu else { return }
    tracking = false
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
    builders.removeAll()
    menu.removeAllItems()
    for s in NSScreen.screens {
      guard let d = s.deviceDescription[.init("NSScreenNumber")] as? UInt32,
        let c = CGDisplayCopyDisplayMode(d)
      else { continue }
      let name = s.localizedName.isEmpty ? "外接显示器 \(d)" : s.localizedName
      let builtIn = CGDisplayIsBuiltin(d) != 0
      let key =
        screenKey(d)
        + (screens().filter { screenKey($0) == screenKey(d) }.count > 1 ? "-session-\(d)" : "")
      let closed = UserDefaults.standard.bool(forKey: "fold." + key)
      let title =
        (builtIn ? "内建 Retina 显示屏" : (s.localizedName.isEmpty ? "外接显示器 \(d)" : name))
        + (CGDisplayIsMain(d) != 0 ? "  ·  主屏" : "")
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
      controls(d)
      let start = menu.items.count
      quickScale(d, c, list)
      if start == menu.items.count { info(menu, c.label, "rectangle") }
      let fav = group(menu, "常用与收藏", "star")
      let saved = UserDefaults.standard.stringArray(forKey: "fav." + key) ?? []
      let pinned = saved.contains(c.label)
      action(
        fav, pinned ? "取消收藏当前模式" : "收藏当前模式", pinned ? "star.slash" : "star.fill", #selector(pin(_:))
      ).representedObject = ("fav." + key, c.label)
      let usual = CGDisplayIsBuiltin(d) != 0 ? 1540 : 1728
      if Profile(d) != nil,
        let m = list.first(where: {
          $0.width == usual && $0.height == Profile(d)?.height(usual) && $0.density == "HiDPI"
            && $0.refreshRate == c.refreshRate
        })
      {
        choice(fav, "常用 · " + m.label, d, m, c)
      }
      if let p = Profile(d), let data = try? Data(contentsOf: URL(fileURLWithPath: p.path)),
        let dict = try? PropertyListSerialization.propertyList(from: data, format: nil)
          as? [String: Any],
        let blobs = dict["scale-resolutions"] as? [Data]
      {
        for m in list
        where m.density == "HiDPI" && m.refreshRate == c.refreshRate
          && (m.width - p.low) % (builtIn ? 20 : 16) != 0
          && blobs.contains(p.record([2 * m.width, 2 * m.height, 9, 0x200000]))
        {
          choice(fav, "自定义 · " + m.label, d, m, c)
        }
      }
      for m in list where !saved.isEmpty && saved.contains(m.label) {
        choice(fav, m.label, d, m, c)
      }
      let modeMenu = group(menu, "显示模式 · " + c.sizeLabel, "rectangle.on.rectangle")
      if let other = list.first(where: {
        $0.width == c.width && $0.height == c.height && $0.refreshRate == c.refreshRate
          && $0.density != c.density
      }) {
        choice(modeMenu, "切换到" + other.density + " · " + other.sizeLabel, d, other, c)
      }
      let scale = action(modeMenu, "缩放与自定义 HiDPI…", "slider.horizontal.3", #selector(showPanel(_:)))
      scale.representedObject = (d, list, name)
      let rates = group(menu, "刷新率 · " + c.hz, "waveform.path.ecg")
      for m in list where m.sizeLabel == c.sizeLabel && m.density == c.density {
        choice(rates, m.hz, d, m, c)
      }
      let details = group(menu, "显示器信息", "info.circle")
      info(details, "桌面 · " + c.sizeLabel, "macwindow")
      info(details, "渲染 · \(c.pixelWidth) × \(c.pixelHeight)", "square.grid.3x3")
      info(details, "色彩 · " + (s.colorSpace?.localizedName ?? "系统默认"), "paintpalette")
      info(details, CGDisplayIsInMirrorSet(d) != 0 ? "正在镜像" : "独立桌面", "rectangle.on.rectangle")
      action(details, "复制显示参数", "doc.on.doc", #selector(copyInfo(_:))).representedObject =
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
              range.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
              if part.contains(where: { $0.label == c.label }) { range.state = .on }
            }
            for m in part { self.choice(target, m.sizeLabel, d, m, c) }
          }
        }
        if #available(macOS 27.0, *) { self.showIcons(modeMenu) }
      }
      menu.addItem(.separator())
    }
    if !curves.isEmpty { action(menu, "恢复原始对比度", "arrow.counterclockwise", #selector(resetCurves)) }
    if !Studio.shared.scenes.isEmpty { info(menu, Studio.shared.status, "info.circle") }
    let presets = group(menu, "配置预设", "square.grid.2x2")
    for i in names.indices {
      let item = action(presets, names[i], glyphs[i], #selector(Studio.choose(_:)))
      item.target = Studio.shared
      item.tag = i
    }
    let prefs = action(menu, "ScreenDial 设置…", "slider.horizontal.3", #selector(Studio.show))
    prefs.target = Studio.shared
    prefs.keyEquivalent = ","
    action(menu, "系统显示设置…", "gearshape", #selector(settings))
    menu.addItem(
      withTitle: "退出 ScreenDial", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
    ).image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
    if #available(macOS 27.0, *) {
      showIcons(menu)
    }
  }
  @available(macOS 27.0, *)
  func showIcons(_ menu: NSMenu) {
    func reveal(_ menu: NSMenu) {
      for row in menu.items {
        #if compiler(>=6.4)
          if row.image != nil { row.preferredImageVisibility = .visible }
        #endif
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
    alert.messageText = "保留新显示模式？"
    alert.informativeText = label + "\n15 秒内未确认将尝试恢复原模式"
    alert.addButton(withTitle: "恢复")
    alert.addButton(withTitle: "保留")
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
  let vendor: Int, product: Int, x: Int, y: Int, low: Int, high: Int
  init?(_ d: UInt32) {
    vendor = Int(CGDisplayVendorNumber(d))
    product = Int(CGDisplayModelNumber(d))
    switch (vendor, product) {
    case (19083, 0): (x, y, low, high) = (8, 5, 1152, 2560)
    case (1552, 41058): (x, y, low, high) = (20, 13, 1120, 2560)
    default: return nil
    }
  }
  func height(_ w: Int) -> Int { (w * y + x / 2) / x }
  var dir: String {
    "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-" + String(vendor, radix: 16)
  }
  var path: String { dir + "/DisplayProductID-" + String(product, radix: 16) }
  var backup: String {
    "/Library/Application Support/ScreenDial/" + String(vendor) + "-" + String(product)
  }
  func generate(_ w: Int) throws -> Data {
    guard (low...high).contains(w), w % 2 == 0 else { throw CocoaError(.fileWriteUnknown) }
    var widths = Set(stride(from: low, through: high, by: vendor == 1552 ? 20 : 16))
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
    if let p = Profile(d) {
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
    if let p = Profile(d) {
      put(NSTextField(labelWithString: "生成独立 HiDPI 配置"), 24, 128, 280)
      input.stringValue = String(min(p.high, max(p.low, c.width / 2 * 2)))
      put(input, 24, 92, 90)
      put(NSTextField(labelWithString: "逻辑宽度 \(p.low)–\(p.high)，步长 2，高度按比例计算"), 123, 91, 330)
      put(
        NSButton(title: "生成并安装…", target: self, action: #selector(installProfile)), 20, 40, 140, 34)
      let restore = NSButton(title: "恢复原配置…", target: self, action: #selector(restoreProfile))
      restore.isEnabled = [p.backup, p.backup + ".none"].contains {
        FileManager.default.fileExists(atPath: $0)
      }
      put(restore, 300, 40, 150, 34)
      put(NSTextField(labelWithString: "系统级配置 · 需要管理员授权和重启 · 相同型号共用"), 24, 9, 435)
    } else {
      put(NSTextField(labelWithString: "此型号暂仅支持已有模式。"), 24, 100, 420)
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
  @objc func restoreProfile() { configure(true) }
  @objc func installProfile() { configure(false) }
  func configure(_ restore: Bool) {
    guard let p = Profile(display), CGDisplayIsOnline(display) != 0 else {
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
  func quickScale(_ d: UInt32, _ c: CGDisplayMode, _ list: [CGDisplayMode]) {
    let modes = list.filter { m in
      guard m.density == "HiDPI", m.refreshRate == c.refreshRate, m.width > 0 else { return false }
      if let p = Profile(d) {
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

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let dial = Dial()
if CommandLine.arguments.contains("--check") {
  dial.menuNeedsUpdate(dial.menu)
  func flatten(_ menu: NSMenu) -> [NSMenuItem] {
    menu.items.flatMap { [$0] + ($0.submenu.map(flatten) ?? []) }
  }
  let all = flatten(dial.menu)
  print(
    "Missing icons", all.filter { !$0.isSeparatorItem && $0.view == nil && $0.image == nil }.count)
  print(all.filter { $0.title.hasPrefix("自定义") || $0.title.hasPrefix("切换到") }.map { $0.title })
  for entry in all {
    guard let (d, _, name) = entry.representedObject as? (UInt32, [CGDisplayMode], String),
      let p = Profile(d)
    else { continue }
    let w = p.vendor == 1552 ? 1552 : 1736
    let bars = dial.menu.items.flatMap { $0.view?.subviews ?? [] }.compactMap { $0 as? QuickScale }
      .filter { $0.screenID == d }
    for bar in bars {
      print(
        "Slider", bar.modes.count, bar.modes[bar.index].label, "new:",
        bar.modes.contains { $0.width == w })
    }
    let data = try p.generate(w)
    let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
    let records = dict["scale-resolutions"] as! [Data]
    let base = p.vendor == 1552 ? 1540 : 1728
    precondition(records.contains(p.record([base * 2, p.height(base) * 2, 9, 0x200000])))
    precondition(records.contains(p.record([w * 2, p.height(w) * 2, 9, 0x200000])))
    precondition((try? p.generate(Int.max)) == nil)
    print(name, w, p.height(w), records.count)
    if CommandLine.arguments.contains("--export-test") {
      try data.write(to: URL(fileURLWithPath: "test-\(p.vendor).plist"))
    }
  }
} else {
  Studio.shared.start()
  app.run()
}
