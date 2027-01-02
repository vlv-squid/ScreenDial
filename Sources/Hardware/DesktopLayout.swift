import AppKit

struct SavedPosition: Codable, Equatable {
  let x, y: Int
  let members: [String]
  var primary: Bool { x == 0 && y == 0 }
}

struct DesktopLayout: Equatable {
  struct Panel: Equatable, Identifiable {
    let id: UInt32
    let key: String
    var rect: CGRect
  }
  var panels: [Panel]
  var primary: UInt32? { panels.first { $0.rect.origin == .zero }?.id }
  var members: [String] { panels.map(\.key).sorted() }
  var bounds: CGRect { panels.reduce(CGRect.null) { $0.union($1.rect) } }
  static func read() -> Self? {
    let ids = Hardware.onlineDisplays().sorted()
    guard !ids.isEmpty, ids.allSatisfy({ CGDisplayIsActive($0) != 0 && CGDisplayIsInMirrorSet($0) == 0 }),
          Set(ids.map(screenKey)).count == ids.count else { return nil }
    let result = Self(panels:ids.map { Panel(id:$0,key:screenKey($0),rect:CGDisplayBounds($0)) })
    return result.primary == CGMainDisplayID() ? result : nil
  }
  func saved(_ id: UInt32) -> SavedPosition? {
    guard panels.count > 1, let r = panels.first(where:{$0.id == id})?.rect else { return nil }
    return SavedPosition(x:Int(r.minX),y:Int(r.minY),members:members)
  }
  func restoring(_ scene: SceneMap) -> Self? {
    var result = self
    for i in panels.indices {
      guard let p = scene[panels[i].key]?.position, p.members == members else { return nil }
      result.panels[i].rect.origin = CGPoint(x:p.x,y:p.y)
    }
    return result.valid ? result : nil
  }
  func selecting(_ id: UInt32) -> Self {
    guard let p = panels.first(where:{$0.id == id})?.rect.origin else { return self }
    var result = self
    for i in panels.indices { result.panels[i].rect = panels[i].rect.offsetBy(dx:-p.x,dy:-p.y) }
    return result
  }
  static func touches(_ a: CGRect,_ b: CGRect) -> Bool {
    let dx = min(a.maxX,b.maxX)-max(a.minX,b.minX)
    let dy = min(a.maxY,b.maxY)-max(a.minY,b.minY)
    return (dx == 0 && dy > 0) || (dy == 0 && dx > 0)
  }
  var valid: Bool {
    guard let primary, Set(members).count == panels.count,
          Set(panels.map(\.id)).count == panels.count else { return false }
    for (i,p) in panels.enumerated() {
      guard !p.rect.isEmpty, abs(p.rect.minX) < 1000000, abs(p.rect.minY) < 1000000,
        !panels.prefix(i).contains(where:{ !$0.rect.intersection(p.rect).isEmpty }) else { return false }
    }
    var reached: Set<UInt32> = [primary]
    while true {
      let count = reached.count
      for p in panels where !reached.contains(p.id) {
        if panels.contains(where:{ reached.contains($0.id) && Self.touches(p.rect,$0.rect) }) { reached.insert(p.id) }
      }
      if reached.count == count { return count == panels.count }
    }
  }
  // Snap to the closest connected edge. A floating or overlapping panel is never submitted.
  func moving(_ id: UInt32, to target: CGPoint) -> Self {
    guard let index = panels.firstIndex(where:{$0.id == id}),let primary else { return self }
    let size = panels[index].rect.size
    var best = self, distance = CGFloat.infinity
    for other in panels where other.id != id {
      let r = other.rect
      func align(_ value: CGFloat,_ lo: CGFloat,_ hi: CGFloat,_ span: CGFloat) -> CGFloat {
        let anchors = [lo,hi-span,(lo+hi-span)/2]
        let nearest = anchors.min { abs($0-value) < abs($1-value) }!
        return (abs(nearest-value) < 70 ? nearest : max(lo-span+1,min(hi-1,value))).rounded()
      }
      let x = align(target.x,r.minX,r.maxX,size.width)
      let y = align(target.y,r.minY,r.maxY,size.height)
      for point in [CGPoint(x:x,y:r.minY-size.height),CGPoint(x:x,y:r.maxY),
                    CGPoint(x:r.minX-size.width,y:y),CGPoint(x:r.maxX,y:y)] {
        let dist = hypot(point.x-target.x,point.y-target.y)
        guard dist < distance else { continue }
        var next = self
        next.panels[index].rect.origin = point
        next = next.selecting(primary)
        if next.valid { best = next; distance = dist }
      }
    }
    return best
  }
  @MainActor func write(_ scope: CGConfigureOption = .forSession) async -> Bool {
    guard valid, let current = Self.read(), current.panels.count == panels.count,
      zip(current.panels,panels).allSatisfy({ $0.id == $1.id && $0.key == $1.key && $0.rect.size == $1.rect.size }) else { return false }
    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
    for p in panels.sorted(by:{ $0.id == primary && $1.id != primary }) {
      guard CGConfigureDisplayOrigin(config,p.id,Int32(p.rect.minX),Int32(p.rect.minY)) == .success else {
        CGCancelDisplayConfiguration(config)
        return false
      }
    }
    guard CGCompleteDisplayConfiguration(config,scope) == .success else { return false }
    for _ in 0..<12 {
      try? await Task.sleep(nanoseconds:100_000_000)
      if Self.read() == self { return true }
    }
    return false
  }
  @MainActor func commit(from prior: Self) async {
    let studio = Studio.shared
    guard !studio.busy, Self.read() == prior, self != prior else { return }
    studio.cancelRecall()
    studio.busy = true
    defer { studio.busy = false }
    let title = L10n.t("显示器排列与主屏","Arrangement and main display")
    if await write(), dial.confirmMode(title), Self.read() == self, await write(.permanently) {
      studio.rememberIfEnabled(self)
      studio.status = L10n.t("已保存显示器排列","Arrangement saved")
    } else if await prior.write() {
      studio.status = L10n.t("已恢复原排列","Arrangement restored")
    } else { dial.warn(L10n.t("请在系统设置中检查显示器排列","Check display arrangement in System Settings")) }
  }
}

extension Dial {
  @objc func arrangeScreens() { Studio.shared.page = 1; Studio.shared.show() }
  @objc func makePrimary(_ sender: NSMenuItem) {
    guard let (id,key) = sender.representedObject as? (UInt32,String),
          let old = DesktopLayout.read(), screenKey(id) == key else { return }
    Task { @MainActor in await old.selecting(id).commit(from:old) }
  }
}
