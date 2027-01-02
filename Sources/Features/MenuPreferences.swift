import SwiftUI

enum MenuFeature: String, CaseIterable, Identifiable {
  case primary, brightness, contrast, monitorAudio, audio, rotation, hdr, color, scale, favorites, modes, rates, info
  case status, presets, arrangement, systemSettings
  var id: String { rawValue }
  var global: Bool { [.status,.presets,.arrangement,.systemSettings].contains(self) }
  var details: (String,String,String) {
    switch self {
    case .primary: return ("设为主屏","Make Main Display","menubar.rectangle")
    case .brightness: return ("亮度","Brightness","sun.max.fill")
    case .contrast: return ("对比度","Contrast","circle.lefthalf.filled")
    case .monitorAudio: return ("屏幕音量","Display Volume","speaker.wave.2")
    case .audio: return ("系统音量","System Volume","speaker.wave.3.fill")
    case .rotation: return ("屏幕旋转","Rotation","rotate.right")
    case .hdr: return ("高动态范围","HDR","sun.max")
    case .color: return ("色彩与色域","Color & Gamut","paintpalette")
    case .scale: return ("缩放","Scaling","textformat.size")
    case .favorites: return ("常用与收藏","Favorites","star")
    case .modes: return ("显示模式","Display Modes","rectangle.on.rectangle")
    case .rates: return ("刷新率","Refresh Rate","waveform.path.ecg")
    case .info: return ("显示器信息","Display Info","info.circle")
    case .status: return ("操作状态","Status","info.circle.fill")
    case .presets: return ("配置预设","Presets","square.grid.2x2")
    case .arrangement: return ("排列显示器","Arrangement","rectangle.3.group")
    case .systemSettings: return ("系统显示设置","System Displays","gearshape")
    }
  }
  var title: String { L10n.t(details.0,details.1) }
}

struct MenuOrder: Equatable {
  var order: [MenuFeature]
  var hidden: Set<MenuFeature>
  init(order: [String] = [], hidden: [String] = []) {
    var seen = Set<MenuFeature>()
    self.order = (order.compactMap(MenuFeature.init(rawValue:)) + MenuFeature.allCases).filter { seen.insert($0).inserted }
    self.hidden = Set(hidden.compactMap(MenuFeature.init(rawValue:)))
  }
  func displayed(revealHidden:Bool) -> Self {
    var copy = self
    if revealHidden { copy.hidden.removeAll() }
    return copy
  }
  func section(_ global: Bool) -> [MenuFeature] { order.filter { $0.global == global } }
  mutating func move(_ item: MenuFeature, by amount: Int) {
    let list = section(item.global)
    guard let i = list.firstIndex(of:item),list.indices.contains(i+amount),
          let a = order.firstIndex(of:item),let b = order.firstIndex(of:list[i+amount]) else { return }
    order.swapAt(a,b)
  }
}

// Mark complete rows after the native builders run, including custom slider views.
// Identity is independent of menu text, language and connected hardware.
final class MenuSection {
  let menu: NSMenu
  private let start: Int
  private var cursor: Int
  private var rows = [MenuFeature:[NSMenuItem]]()
  init(_ menu:NSMenu) { self.menu = menu; start = menu.numberOfItems; cursor = start }
  func mark(_ feature: MenuFeature) {
    let end = menu.numberOfItems
    guard end > cursor else { return }
    rows[feature,default:[]].append(contentsOf:menu.items[cursor..<end])
    cursor = end
  }
  func finish(_ config:MenuOrder) {
    guard cursor > start else { return }
    let desired = config.order.filter { !config.hidden.contains($0) }.flatMap { rows[$0] ?? [] }
    if desired.elementsEqual(menu.items[start..<cursor],by:{ $0 === $1 }) { return }
    for _ in start..<cursor { menu.removeItem(at:start) }
    for (index,item) in desired.enumerated() { menu.insertItem(item,at:start+index) }
  }
}

struct MenuPreferences: View {
  @ObservedObject var model: Studio
  var body: some View {
    VStack(alignment:.leading,spacing:10) {
      HStack {
        Text(L10n.t("按住 ⌥ 打开菜单可临时显示隐藏项。","Hold ⌥ while opening the menu to show hidden items temporarily."))
          .font(.callout).foregroundStyle(.secondary)
        Spacer()
        Button(L10n.t("恢复默认","Reset")) { model.menuOrder = MenuOrder() }
      }
      ScrollView {
        VStack(alignment:.leading,spacing:12) {
          section(false)
          section(true)
          Label(L10n.t("设置与退出始终可用","Settings and Quit always remain available"),systemImage:"lock")
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }
  private func section(_ global: Bool) -> some View {
    let rows = model.menuOrder.section(global)
    return GroupBox {
      VStack(spacing:0) {
        HStack {
          Text(global ? L10n.t("全局工具","Shared tools") : L10n.t("每台显示器","Per display")).font(.headline)
          Spacer()
          Text("\(rows.filter { !model.menuOrder.hidden.contains($0) }.count) / \(rows.count)")
            .monospacedDigit().foregroundStyle(.secondary)
        }.padding(.vertical,8)
        ForEach(rows) { feature in
          Divider()
          HStack(spacing:10) {
            Image(systemName:feature.details.2).frame(width:22).foregroundStyle(Color.accentColor)
            Text(feature.title).opacity(model.menuOrder.hidden.contains(feature) ? 0.45 : 1)
            Spacer()
            Button { model.menuOrder.move(feature,by:-1) } label:{ Image(systemName:"chevron.up") }
              .disabled(feature == rows.first).help(L10n.t("上移","Move up"))
            Button { model.menuOrder.move(feature,by:1) } label:{ Image(systemName:"chevron.down") }
              .disabled(feature == rows.last).help(L10n.t("下移","Move down"))
            Toggle(feature.title,isOn:Binding(get:{ !model.menuOrder.hidden.contains(feature) },set:{ visible in
              if visible { model.menuOrder.hidden.remove(feature) } else { model.menuOrder.hidden.insert(feature) }
            })).labelsHidden().toggleStyle(.switch)
          }.controlSize(.small).padding(.vertical,6)
        }
      }.padding(.horizontal,8)
    }
  }
}
