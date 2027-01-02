import SwiftUI

struct ArrangementView: View {
  @ObservedObject var model: Studio
  private final class Editor: ObservableObject {
    @Published var draft: DesktopLayout?
    @Published var dragging: UInt32?
    @Published var offset = CGSize.zero
  }
  @StateObject private var editor = Editor()

  private func title(_ panel: DesktopLayout.Panel) -> String {
    if builtin(panel.id) { return model.displayName(for:panel.key,fallback:L10n.t("内建显示屏","Built-in Display")) }
    let name = NSScreen.screens.first { $0.deviceDescription[.init("NSScreenNumber")] as? UInt32 == panel.id }?.localizedName
    return model.displayName(for:panel.key,fallback:name ?? "Display \(panel.id)")
  }
  var body: some View {
    let live = DesktopLayout.read()
    if let live, live.panels.count > 1 {
      let layout = editor.draft ?? live
      GroupBox {
        VStack(alignment:.leading,spacing:10) {
          HStack {
            Label(L10n.t("显示器排列","Arrangement"),systemImage:"rectangle.3.group").font(.headline)
            Button(L10n.t("识别","Identify")) { ScreenLabels.show() }.controlSize(.small)
            Spacer()
            Picker(L10n.t("主屏","Main display"),selection:Binding(
              get:{ layout.primary ?? 0 },set:{ editor.draft = layout.selecting($0) })) {
              ForEach(layout.panels) { panel in Text(title(panel)).tag(panel.id) }
            }.frame(maxWidth:260)
          }
          GeometryReader { geo in
            let box = layout.bounds
            let scale = min((geo.size.width-36)/box.width,(geo.size.height-30)/box.height)
            ZStack {
              RoundedRectangle(cornerRadius:10).fill(Color.primary.opacity(0.05))
              ForEach(layout.panels) { panel in
                let r = panel.rect
                let main = layout.primary == panel.id
                let moving = editor.dragging == panel.id
                RoundedRectangle(cornerRadius:6)
                  .fill(LinearGradient(colors:main ? [.blue,.indigo] : [.teal,.blue],startPoint:.topLeading,endPoint:.bottomTrailing))
                  .overlay(alignment:.top) {
                    if main { Capsule().fill(.white).frame(height:4).padding(5) }
                  }
                  .overlay {
                    VStack(spacing:3) {
                      Text("\((layout.panels.firstIndex(of:panel) ?? 0)+1) · \(title(panel))").font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.65)
                      if r.height*scale > 58 {
                        Text(verbatim:"\(Int(r.width)) × \(Int(r.height))").font(.caption2.monospacedDigit())
                      }
                    }.foregroundStyle(.white).padding(6)
                  }
                  .frame(width:max(1,r.width*scale-2),height:max(1,r.height*scale-2))
                  .shadow(color:.black.opacity(0.18),radius:moving ? 6 : 2,y:2)
                  .position(x:geo.size.width/2+(r.midX-box.midX)*scale,y:geo.size.height/2+(r.midY-box.midY)*scale)
                  .offset(moving ? editor.offset : .zero).zIndex(moving ? 1 : 0)
                  .gesture(DragGesture(minimumDistance:3,coordinateSpace:.global)
                    .onChanged { value in editor.dragging = panel.id; editor.offset = value.translation }
                    .onEnded { value in
                      editor.dragging = nil; editor.offset = .zero
                      let target = CGPoint(x:r.minX+value.translation.width/scale,y:r.minY+value.translation.height/scale)
                      editor.draft = layout.moving(panel.id,to:target)
                    })
                  .contextMenu {
                    Button(L10n.t("设为主屏","Make Main Display")) { editor.draft = layout.selecting(panel.id) }.disabled(main)
                  }
              }
            }
          }.frame(height:164)
          HStack {
            Text(L10n.t("拖动屏幕贴边排列，白条标记主屏。","Drag to snap edges. The white bar marks the main display."))
              .font(.caption).foregroundStyle(.secondary)
            Spacer()
            let saved = model.recallEnabled && model.remembered.contains { $0.target(for:live) == live }
            Button { model.remember(live) } label: {
              Label(saved ? L10n.t("已记住","Saved") : L10n.t("记住组合","Remember"),
                    systemImage:saved ? "checkmark.circle.fill" : "bookmark")
            }
              .disabled(layout != live || saved)
              .help(L10n.t("记住已应用的排列和主屏并启用自动恢复","Save the applied layout and enable automatic recall"))
            Button(L10n.t("重置","Reset")) { editor.draft = nil }.disabled(layout == live)
            Button(L10n.t("应用排列","Apply Layout")) {
              Task { @MainActor in await layout.commit(from:live); editor.draft = nil }
            }.buttonStyle(.borderedProminent).disabled(layout == live || !layout.valid)
          }
        }.padding(8).disabled(model.busy)
      }.onChange(of:live) { editor.draft = nil; editor.dragging = nil }
        .onDisappear { editor.draft = nil; editor.dragging = nil }
    } else if Hardware.onlineDisplays().count > 1 {
      Label(L10n.t("镜像、未激活或身份重复时无法排列","Arrangement unavailable for mirrored, inactive or ambiguous displays"),systemImage:"info.circle").foregroundStyle(.secondary)
    }
  }
}

@MainActor enum ScreenLabels {
  private static var windows = [NSPanel]()
  private static var generation = 0
  static func show() {
    guard let layout = DesktopLayout.read() else { return }
    clear()
    generation += 1
    let token = generation
    for screen in NSScreen.screens {
      guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? UInt32,
            let i = layout.panels.firstIndex(where:{$0.id == id}) else { continue }
      let frame = screen.visibleFrame
      let panel = NSPanel(contentRect:NSRect(x:frame.midX-128,y:frame.midY-70,width:256,height:140),
                          styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
      panel.level = .floating
      panel.backgroundColor = .clear
      panel.isOpaque = false
      panel.ignoresMouseEvents = true
      panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
      let label = Studio.shared.displayName(for:screenKey(id),fallback:screen.localizedName)
      panel.contentView = NSHostingView(rootView:VStack(spacing:6) {
        Text("\(i+1)").font(.system(size:54,weight:.bold,design:.rounded))
        Text(label).font(.headline).lineLimit(1)
        if id == layout.primary { Text(L10n.t("主屏","Main display")).font(.caption) }
      }.foregroundStyle(.white).padding(.horizontal,12).frame(width:256,height:140)
        .background(.black.opacity(0.8),in:RoundedRectangle(cornerRadius:20)))
      panel.orderFrontRegardless()
      windows.append(panel)
    }
    DispatchQueue.main.asyncAfter(deadline:.now()+2.5) { if token == generation { clear() } }
  }
  private static func clear() {
    windows.forEach { $0.orderOut(nil) }
    windows.removeAll()
  }
}
