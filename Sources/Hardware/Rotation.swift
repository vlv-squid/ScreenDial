import AppKit
import SwiftUI

enum Rotation {
  static let angles = [0,90,180,270]
  static func current(_ d: UInt32) -> Int { Int(CGDisplayRotation(d).rounded()) }
  static func eligible(_ d: UInt32) -> Bool {
    CGDisplayIsOnline(d) != 0 && !builtin(d) && CGDisplayIsInMirrorSet(d) == 0
      && !Hardware.onlineDuplicateKeys().contains(screenKey(d))
  }
  private static let loaded = Bundle(path:"/System/Library/PrivateFrameworks/MonitorPanel.framework")?.load() == true
  private static func panel(_ d: UInt32) -> NSObject? {
    let shared = NSSelectorFromString("sharedMgr"), lookup = NSSelectorFromString("displayWithID:")
    let setter = NSSelectorFromString("setOrientation:")
    guard eligible(d), loaded, let cls = NSClassFromString("MPDisplayMgr") as? NSObject.Type,
          cls.responds(to:shared), let mgr = cls.perform(shared)?.takeUnretainedValue() as? NSObject,
          let method = class_getInstanceMethod(type(of:mgr),lookup),
          let encoding = method_getTypeEncoding(method), String(cString:encoding) == "@20@0:8i16"
    else { return nil }
    typealias Get = @convention(c) (NSObject,Selector,Int32) -> Unmanaged<NSObject>?
    let get = unsafeBitCast(method_getImplementation(method),to:Get.self)
    guard let panel = get(mgr,lookup,Int32(bitPattern:d))?.takeUnretainedValue(),
          panel.responds(to:NSSelectorFromString("canChangeOrientation")),
          (panel.value(forKey:"canChangeOrientation") as? NSNumber)?.boolValue == true,
          let change = class_getInstanceMethod(type(of:panel),setter),
          let signature = method_getTypeEncoding(change), String(cString:signature) == "v20@0:8i16"
    else { return nil }
    return panel
  }
  static func supported(_ d: UInt32) -> Bool { panel(d) != nil && angles.contains(current(d)) }
  @MainActor static func apply(_ d: UInt32, key: String, angle: Int) async -> Bool {
    guard angles.contains(angle), key == screenKey(d), let obj = panel(d) else { return false }
    typealias SetAngle = @convention(c) (NSObject,Selector,Int32) -> Void
    let sel = NSSelectorFromString("setOrientation:")
    let set = unsafeBitCast(obj.method(for:sel),to:SetAngle.self)
    set(obj,sel,Int32(angle))
    var stable = 0
    for _ in 0..<50 {
      try? await Task.sleep(nanoseconds:200_000_000)
      if CGDisplayIsOnline(d) != 0 && screenKey(d) == key && current(d) == angle {
        stable += 1
        if stable == 3 { return true }
      } else { stable = 0 }
    }
    return false
  }
  @MainActor static func change(_ d: UInt32, key: String, angle: Int) async {
    let model = Studio.shared
    let old = current(d)
    guard !model.busy, key == screenKey(d), supported(d), angles.contains(angle), old != angle else { return }
    model.busy = true
    defer { model.busy = false; model.objectWillChange.send() }
    let title = L10n.t("屏幕旋转","Rotation")
    if await apply(d,key:key,angle:angle), dial.confirmMode("\(title) · \(angle)°"),
       screenKey(d) == key, current(d) == angle {
      model.status = "\(title) · \(angle)°"
      return
    }
    if await apply(d,key:key,angle:old) {
      model.status = L10n.t("已恢复原方向","Orientation restored")
    } else {
      dial.warn(L10n.t("未能确认方向已恢复，请检查系统显示设置。","Check orientation in System Settings → Displays."))
    }
  }
}

extension Dial {
  func rotationMenu(_ menu: NSMenu,_ d: UInt32) {
    let child = group(menu,L10n.t("屏幕旋转","Rotation") + "  ·  \(Rotation.current(d))°","rotate.right")
    guard Rotation.supported(d) else {
      action(child,L10n.t("系统显示设置…","Display Settings…"),"display",#selector(settings))
      return
    }
    for angle in Rotation.angles {
      let item = action(child,"\(angle)°",angle == 270 ? "rotate.left" : "rotate.right",#selector(turnDisplay(_:)))
      item.representedObject = (d,screenKey(d),angle)
      item.state = Rotation.current(d) == angle ? .on : .off
    }
  }
  @objc func turnDisplay(_ row:NSMenuItem) {
    guard let (d,key,angle) = row.representedObject as? (UInt32,String,Int) else { return }
    Task { @MainActor in await Rotation.change(d,key:key,angle:angle) }
  }
}

struct RotationControl: View {
  let display: UInt32
  @ObservedObject var model: Studio
  var body: some View {
    let key = screenKey(display)
    HStack {
      Label(L10n.t("屏幕旋转","Rotation"),systemImage:"rotate.right")
      Spacer()
      if Rotation.supported(display) {
        Picker("",selection:Binding(get:{ Rotation.current(display) },set:{ angle in
          Task { @MainActor in await Rotation.change(display,key:key,angle:angle) }
        })) {
          ForEach(Rotation.angles,id:\.self) { angle in Text("\(angle)°").tag(angle) }
        }.labelsHidden().pickerStyle(.segmented).frame(width:236).disabled(model.busy)
      } else {
        Text(L10n.t("此配置不支持旋转","Unavailable for this configuration")).foregroundStyle(.secondary)
      }
    }.font(.caption)
  }
}
