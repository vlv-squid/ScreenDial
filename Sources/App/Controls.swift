import AppKit
import Carbon.HIToolbox
import SwiftUI

struct Shortcut: Codable, Equatable {
  let key: UInt32
  let modifiers: UInt32
  let symbol: String
  static var titles: [String] {
    [
      L10n.t("提高亮度", "Brightness Up"),
      L10n.t("降低亮度", "Brightness Down"),
      L10n.t("降低音量", "Volume Down"),
      L10n.t("提高音量", "Volume Up"),
      L10n.t("办公模式", "Office Preset"),
      L10n.t("阅读模式", "Reading Preset"),
      L10n.t("影音模式", "Cinema Preset"),
      L10n.t("打开设置", "Open Settings"),
    ]
  }
  static let defaults = [126, 125, 123, 124, 18, 19, 20, 43].enumerated().map {
    Shortcut(
      key: UInt32($0.element), modifiers: UInt32(controlKey | optionKey | cmdKey),
      symbol: ["↑", "↓", "←", "→", "1", "2", "3", ","][$0.offset])
  }
  var title: String {
    [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].filter {
      modifiers & UInt32($0.0) != 0
    }.map { $0.1 }.joined() + symbol
  }
  static func parse(_ event: NSEvent) -> Shortcut? {
    let flags = event.modifierFlags
    var mask: UInt32 = 0
    for (flag, bit) in [
      (NSEvent.ModifierFlags.command, cmdKey), (.option, optionKey), (.control, controlKey),
      (.shift, shiftKey),
    ] where flags.contains(flag) { mask |= UInt32(bit) }
    let fn = [
      122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ].firstIndex(of: Int(event.keyCode))
    guard fn != nil || mask & UInt32(controlKey | cmdKey | optionKey) != 0 else { return nil }
    let specials: [UInt16: String] = [
      126: "↑", 125: "↓", 123: "←", 124: "→", 49: "空格", 36: "↩", 48: "⇥", 51: "⌫",
    ]
    let name =
      fn.map { "F\($0+1)" } ?? specials[event.keyCode] ?? event.characters(byApplyingModifiers: [])?
      .uppercased() ?? ""
    guard !name.isEmpty else { return nil }
    return Shortcut(key: UInt32(event.keyCode), modifiers: mask, symbol: name)
  }
}
extension Studio {
  func stopRecording() {
    if let monitor {
      NSEvent.removeMonitor(monitor)
      self.monitor = nil
    }
    let wasRecording = recording != nil
    recording = nil
    if wasRecording { bind() }
  }
  func record(_ i: Int) {
    let was = recording
    stopRecording()
    guard was != i else {
      status = "已取消录制"
      return
    }
    recording = i
    unbind()
    status = "按下组合键或 F 键，Esc 取消"
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, self.recording == i, self.window?.isKeyWindow == true else { return e }
      if e.keyCode == 53 {
        self.stopRecording()
        self.status = "已取消录制"
        return nil
      }
      guard !e.isARepeat, let shortcut = Shortcut.parse(e) else {
        self.status = "请加上 ⌃、⌥ 或 ⌘ 修饰键"
        return nil
      }
      self.assign(shortcut, i)
      return nil
    }
  }
  func assign(_ shortcut: Shortcut, _ i: Int) {
    if let other = slots.indices.first(where: {
      $0 != i && slots[$0].key == shortcut.key && slots[$0].modifiers == shortcut.modifiers
    }) {
      status = "与「" + Shortcut.titles[other] + "」冲突，请重新录制"
      return
    }
    let before = slots
    slots[i] = shortcut
    bind()
    if keys && !registered.contains(i) {
      slots = before
      unbind()
      status = "快捷键已占用，原组合已保留"
      return
    }
    stopRecording()
    save()
    status = Shortcut.titles[i] + " · " + shortcut.title
  }
}
final class LevelHUD: NSPanel {
  static let shared = LevelHUD()
  let icon = NSImageView(frame: NSRect(x: 19, y: 20, width: 30, height: 30))
  let label = NSTextField(labelWithString: "")
  let percent = NSTextField(labelWithString: "")
  let rail = NSView(frame: NSRect(x: 64, y: 19, width: 204, height: 6))
  let fill = NSView()
  var expiry: Timer?
  init() {
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 288, height: 72),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    level = .statusBar
    ignoresMouseEvents = true
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    let glass = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 288, height: 72))
    glass.material = .hudWindow
    glass.state = .active
    glass.blendingMode = .behindWindow
    glass.wantsLayer = true
    glass.layer?.cornerRadius = 21
    glass.layer?.masksToBounds = true
    contentView = glass
    label.frame = NSRect(x: 64, y: 33, width: 152, height: 21)
    label.font = .systemFont(ofSize: 13, weight: .semibold)
    percent.frame = NSRect(x: 215, y: 33, width: 54, height: 21)
    percent.alignment = .right
    percent.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    for v in [rail, fill] {
      v.wantsLayer = true
      v.layer?.cornerRadius = 3
    }
    rail.addSubview(fill)
    for v in [icon, label, percent, rail] as [NSView] { glass.addSubview(v) }
  }
  func display(_ d: UInt32, light: Bool, value: Int) {
    guard
      let screen = NSScreen.screens.first(where: {
        ($0.deviceDescription[.init("NSScreenNumber")] as? UInt32) == d
      })
    else { return }
    let x = min(100, max(0, value))
    label.stringValue =
      (builtin(d) ? L10n.t("内建显示屏", "Built-in Display") : L10n.t("外接显示器", "External Display"))
      + (light ? L10n.t(" · 亮度", " · Brightness") : L10n.t(" · 音量", " · Volume"))
    percent.stringValue = "\(x)%"
    icon.image = NSImage(
      systemSymbolName: light
        ? "sun.max.fill"
        : x == 0 ? "speaker.slash.fill" : x < 50 ? "speaker.wave.1.fill" : "speaker.wave.3.fill",
      accessibilityDescription: label.stringValue)
    rail.effectiveAppearance.performAsCurrentDrawingAppearance {
      rail.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.18).cgColor
      fill.layer?.backgroundColor = NSColor.labelColor.cgColor
    }
    fill.frame = NSRect(x: 0, y: 0, width: 204 * CGFloat(x) / 100, height: 6)
    setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 144, y: screen.visibleFrame.minY + 64))
    orderFrontRegardless()
    expiry?.invalidate()
    let t = Timer(timeInterval: 1.25, repeats: false) { [weak self] _ in self?.orderOut(nil) }
    RunLoop.main.add(t, forMode: .common)
    expiry = t
  }
}
