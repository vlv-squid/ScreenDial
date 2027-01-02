import AppKit
import CoreGraphics

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let dial = Dial()
if CommandLine.arguments.contains("--check-brightness-keys") {
  let follow = BrightnessFollower.shared
  Studio.shared.followBrightness = UserDefaults.standard.object(forKey: "followBrightness") as? Bool ?? true
  follow.configure()
  let end = Date().addingTimeInterval(5)
  while KeyAgent.shared.installed && !KeyAgent.shared.ready && !KeyAgent.shared.unavailable && Date() < end {
    RunLoop.main.run(until:Date().addingTimeInterval(0.05))
  }
  print("Helper ready:",KeyAgent.shared.ready)
  print("Input monitoring:", CGPreflightListenEventAccess(), "Passive tap:", follow.listening, "Brightness HID:", BrightnessHID.shared.active)
  print(Studio.shared.followStatus)
  exit(0)
}
if CommandLine.arguments.contains("--check-menu-icons") {
  guard #available(macOS 27.0, *) else { print("System default icon policy"); exit(0) }
  dial.menuNeedsUpdate(dial.menu)
  func rows(_ menu:NSMenu) -> [NSMenuItem] {
    menu.items.flatMap { [$0] + ($0.submenu.map(rows) ?? []) }
  }
  let icons = rows(dial.menu).filter { $0.image != nil }
  let visible = icons.filter {
    $0.responds(to:NSSelectorFromString("preferredImageVisibility")) &&
      ($0.value(forKey:"preferredImageVisibility") as? NSNumber)?.intValue == 1
  }
  print("Menu items requesting visible icons:",visible.count,"of",icons.count)
  exit(!icons.isEmpty && visible.count == icons.count ? 0 : 1)
}
if CommandLine.arguments.contains("--diagnose") {
  for line in Hardware.diagnoseLines() { print(line) }
  for d in Hardware.onlineDisplays() {
    let kind = builtin(d) ? "Builtin" : "External"
    if !builtin(d) { print("Output:", HDRLink.output(d), "Rotation:",Rotation.current(d),"Available:",Rotation.supported(d)) }
    print("\(kind) display: \(HDRStatus.inspect(display: d).summary)")
  }
  print("HDR probe: \(ColorEngine.hdrSymbolProbe())")
  exit(0)
}
if CommandLine.arguments.contains("--check-controls") {
  let deadline = Date().addingTimeInterval(10)
  dial.probeExternalControls()
  dial.menuNeedsUpdate(dial.menu)
  while dial.channels.values.contains(where: { !$0.fallback && $0.last == nil }) && Date() < deadline {
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
  }
  for ch in dial.channels.values {
    print("VCP", ch.id, ch.fallback ? (ch.usesSoftware ? "software" : "unavailable") : (ch.last == nil ? "pending" : "hardware"))
  }
  for item in dial.menu.items where !item.isHidden {
    for case let slider as Level in item.view?.subviews ?? [] {
      print(slider.caption?.stringValue ?? "", slider.valueLabel.stringValue, slider.isEnabled)
    }
  }
  exit(dial.channels.values.contains { !$0.fallback && $0.last == nil } ? 1 : 0)
}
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
    let w = p.verified ? (p.vendor == 1552 ? 1552 : 1736) : ((p.low + p.high) / 2 / 2 * 2)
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
    if p.verified {
      let base = p.vendor == 1552 ? 1540 : 1728
      precondition(records.contains(p.record([base * 2, p.height(base) * 2, 9, 0x200000])))
    }
    precondition(records.contains(p.record([w * 2, p.height(w) * 2, 9, 0x200000])))
    precondition((try? p.generate(Int.max)) == nil)
    print(name, p.verified ? "verified" : "universal", w, p.height(w), records.count)
    if CommandLine.arguments.contains("--export-test") {
      try data.write(to: URL(fileURLWithPath: "test-\(p.vendor).plist"))
    }
  }
} else {
  Studio.shared.start()
  app.run()
}
