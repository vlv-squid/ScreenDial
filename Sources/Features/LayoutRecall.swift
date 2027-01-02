import SwiftUI

struct RememberedDesktop: Codable, Identifiable, Equatable {
  let frames: [String:CGRect]
  let labels: [String:String]
  var id: String { frames.keys.sorted().joined(separator:"|") }
  var title: String {
    frames.keys.sorted().map { key in
      let name = labels[key] ?? key
      return frames[key]?.origin == .zero ? "★ " + name : name
    }.joined(separator:"  +  ")
  }
  init?(_ layout:DesktopLayout, labels:[String:String]) {
    guard layout.valid, layout.panels.count > 1 else { return nil }
    self.labels = labels
    frames = Dictionary(uniqueKeysWithValues:layout.panels.map { ($0.key,$0.rect) })
  }
  func target(for current:DesktopLayout) -> DesktopLayout? {
    guard current.members == frames.keys.sorted() else { return nil }
    var result = current
    for i in current.panels.indices {
      let panel = current.panels[i]
      guard let frame = frames[panel.key],frame.size == panel.rect.size else { return nil }
      result.panels[i].rect = frame
    }
    return result.valid ? result : nil
  }
}

extension Studio {
  func loadPersonalization() {
    menuOrder = MenuOrder(order:prefs.stringArray(forKey:"menuOrder313") ?? [],
                          hidden:prefs.stringArray(forKey:"hiddenMenu313") ?? [])
    remembered = prefs.data(forKey:"layouts313").flatMap { try? JSONDecoder().decode([RememberedDesktop].self,from:$0) } ?? []
    recallEnabled = prefs.bool(forKey:"layoutRecall313")
  }

  func remember(_ layout:DesktopLayout) {
    var labels = [String:String]()
    for panel in layout.panels {
      let screen = NSScreen.screens.first { $0.deviceDescription[.init("NSScreenNumber")] as? UInt32 == panel.id }
      labels[panel.key] = displayName(for:panel.key,fallback:screen?.localizedName ?? panel.key)
    }
    guard let item = RememberedDesktop(layout,labels:labels) else { return }
    remembered = [item] + remembered.filter { $0.id != item.id }
    recallEnabled = true
    status = L10n.t("已记住这组屏幕的排列和主屏","Saved arrangement and main display")
  }

  func rememberIfEnabled(_ layout:DesktopLayout) {
    if recallEnabled && remembered.contains(where:{ $0.id == layout.members.joined(separator:"|") }) {
      remember(layout)
    }
  }

  func cancelRecall() {
    recallTask?.cancel()
    recallTask = nil
  }

  func queueRecall(_ keys:Set<String>) {
    cancelRecall()
    guard recallEnabled,keys.count > 1,
          let saved = remembered.first(where:{ Set($0.frames.keys) == keys }) else { return }
    recallTask = Task { @MainActor [weak self] in
      // Let mode recovery finish first. Re-read identities after the link settles.
      try? await Task.sleep(nanoseconds:3_300_000_000)
      for _ in 0..<24 {
        guard let self, !Task.isCancelled, self.recallEnabled,
              self.remembered.contains(saved), self.known == keys else { return }
        if !self.busy, let current = DesktopLayout.read(), let target = saved.target(for:current) {
          guard target != current else { return }
          self.busy = true
          defer { self.busy = false }
          if await target.write() {
            self.status = L10n.t("已自动恢复排列与主屏","Arrangement and main display restored")
          } else {
            if let live = DesktopLayout.read(), live.members == current.members, live != current {
              _ = await current.write()
            }
            self.status = L10n.t("排列恢复失败，请检查显示器","Could not restore the display arrangement")
          }
          return
        }
        try? await Task.sleep(nanoseconds:500_000_000)
      }
      if !Task.isCancelled { self?.status = L10n.t("布局未恢复，请检查分辨率、方向或镜像","Check resolution, rotation or mirroring before restoring") }
    }
  }
}

struct RecallSettings: View {
  @ObservedObject var model: Studio
  var body: some View {
    GroupBox {
      VStack(alignment:.leading,spacing:10) {
        Toggle(L10n.t("按屏幕组合恢复排列与主屏","Recall layout by display combination"),isOn:$model.recallEnabled)
          .toggleStyle(.switch)
        Text(L10n.t("在「显示器」里记住当前排列。接入、唤醒或启动时仅匹配相同组合与逻辑尺寸，不改变旋转或分辨率。","Remember a layout in Displays. At launch, wake or reconnect, only matching displays and logical sizes are restored. Rotation and resolution stay unchanged."))
          .font(.caption).foregroundStyle(.secondary)
        ForEach(model.remembered) { item in
          Divider()
          HStack {
            Text(item.title).lineLimit(2)
            Spacer()
            Button(L10n.t("忘记","Forget")) { model.remembered.removeAll { $0.id == item.id } }
          }
        }
      }.padding(8)
    }
  }
}
