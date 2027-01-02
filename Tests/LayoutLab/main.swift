// Opt-in integration test. Temporarily changes the session layout on a single-screen Mac.
import AppKit
import SwiftUI
@_silgen_name("attachScreen") func attachScreen() -> Int32
@_silgen_name("detachScreen") func detachScreen()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let dial = Dial()
let studio = Studio.shared
func wait(_ seconds:Double) async { try? await Task.sleep(nanoseconds:UInt64(seconds*1e9)) }

@MainActor func snapshot(_ page:Int,_ name:String) {
  studio.page = page
  let root = Preferences(model:studio).frame(width:820,height:620)
  let host = NSHostingView(rootView:root)
  host.frame=NSRect(x:0,y:0,width:820,height:620)
  host.layoutSubtreeIfNeeded()
  if let rep=host.bitmapImageRepForCachingDisplay(in:host.bounds) {
    host.cacheDisplay(in:host.bounds,to:rep)
    try? rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/v313/\(name).png"))
  }
}

if CommandLine.arguments.contains("--reload") {
  studio.loadPersonalization()
  precondition(studio.loadLibrary() && studio.selected == 3 && studio.scenes.count == 4)
  precondition(studio.presetNames[3] == "夜间设计" && studio.presetNames[0] == "设计工作")
  precondition(studio.menuOrder.order.first == .rates && studio.menuOrder.hidden == [.info,.contrast])
  precondition(studio.recallEnabled && studio.remembered.count == 1)
  precondition(Shortcut.titles[4] == studio.presetNames[0])
  print("PASS: preferences survived process restart")
  exit(0)
}
Task { @MainActor in
  guard let start = DesktopLayout.read(),start.panels.count==1,builtin(CGMainDisplayID()) else { exit(2) }
  studio.presetLabels = []
  studio.reconnect = false
  studio.followBrightness = false
  studio.keys = false
  studio.known = Set(start.members)
  studio.remembered = []
  studio.recallEnabled = false
  let observer = NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main) { _ in
    studio.changed(Set(screens().map(screenKey)))
  }
  let original = await studio.capture()
  studio.scenes = [original,original,original]
  precondition(studio.renamePreset(0,to:"  设计工作  "))
  studio.duplicatePreset(0)
  precondition(studio.renamePreset(3,to:"夜间设计"))
  studio.scenes[3].removeAll()
  precondition(studio.scenes[0].count == 1 && studio.presetNames[0] == "设计工作")
  studio.scenes[3] = original
  studio.status = L10n.t("预设已保存","Preset saved")
  studio.selected = 3
  studio.save()
  studio.menuOrder = MenuOrder(order:["rates","favorites"],hidden:["info","contrast"])
  dial.menuNeedsUpdate(dial.menu)
  let rows = dial.menu.items
  precondition(rows[1].title.contains(MenuFeature.rates.title))
  precondition(!rows.contains { $0.title == MenuFeature.info.title })
  precondition(rows.contains { $0.submenu?.items.last?.title == "夜间设计" })
  print("PASS menu order, hide, rename, independent copy")
  snapshot(6,"menu")
  snapshot(0,"presets")
  guard attachScreen()==1 else {exit(3)}
  await wait(1.5)
  guard let base = DesktopLayout.read(),base.panels.count==2,
    let ext = base.panels.first(where:{!builtin($0.id)}) else { exit(4) }
  let below = base.moving(ext.id,to:CGPoint(x:0,y:start.bounds.height)).selecting(ext.id)
  guard await below.write() else {exit(5)}
  studio.remember(below)
  let record = studio.remembered[0]
  snapshot(3,"recall")
  snapshot(1,"arrange")
  guard await base.write() else {exit(6)}
  detachScreen()
  await wait(1.6)
  guard DesktopLayout.read() == start,studio.known == Set(start.members) else {exit(7)}
  guard attachScreen()==1 else {exit(8)}
  await wait(1)
  let before = DesktopLayout.read()
  print("reconnect",before as Any)
  await wait(4)
  let after = DesktopLayout.read()
  let matched = after != nil && after == after.flatMap { record.target(for:$0) }
  print("restored",after as Any,studio.status)
  if let before { _ = await before.write() }
  detachScreen()
  await wait(1.5)
  NotificationCenter.default.removeObserver(observer)
  let clean = DesktopLayout.read() == start
  print("original restored",clean)
  guard matched, before != after, clean else {exit(9)}
  studio.prefs.synchronize()
  print("PASS reconnect layout and main display")
  exit(0)
}
app.run()
