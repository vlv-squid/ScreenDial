import AppKit

func presetGlyph(_ i:Int) -> String { glyphs.indices.contains(i) ? glyphs[i] : "square.on.square" }

extension Studio {
  func loadLibrary() -> Bool {
    guard let data = prefs.data(forKey:"profiles3"),
          let base = try? JSONDecoder().decode([SceneMap].self,from:data), base.count == 3 else { return false }
    let copies = prefs.data(forKey:"presetCopies313").flatMap { try? JSONDecoder().decode([SceneMap].self,from:$0) } ?? []
    scenes = base + copies
    presetLabels = Array((prefs.stringArray(forKey:"presetLabels313") ?? []).prefix(scenes.count))
    selected = min(scenes.count-1,max(0,prefs.integer(forKey:"selected")))
    return true
  }

  var presetNames: [String] {
    let defaults = names
    return scenes.indices.map { i in
      if presetLabels.indices.contains(i), !presetLabels[i].isEmpty { return presetLabels[i] }
      return defaults.indices.contains(i) ? defaults[i] : L10n.t("预设 ","Preset ") + String(i+1)
    }
  }

  static func cleanName(_ value:String) -> String {
    String(value.components(separatedBy:.controlCharacters).joined(separator:" ")
      .trimmingCharacters(in:.whitespacesAndNewlines).prefix(32))
  }

  func renamePreset(_ i:Int,to raw:String) -> Bool {
    guard !busy, scenes.indices.contains(i) else { return false }
    let value = Self.cleanName(raw)
    guard !value.isEmpty, !presetNames.enumerated().contains(where:{
      $0.offset != i && $0.element.localizedCaseInsensitiveCompare(value) == .orderedSame
    }) else { return false }
    while presetLabels.count < scenes.count { presetLabels.append("") }
    presetLabels[i] = value
    save()
    return true
  }

  func renameDialog(_ i:Int) {
    guard scenes.indices.contains(i), !busy else { return }
    let alert = NSAlert()
    alert.messageText = L10n.t("重命名预设","Rename preset")
    alert.informativeText = L10n.t("最多 32 个字符。原有快捷键不变。","Up to 32 characters. Existing shortcuts are preserved.")
    let text = NSTextField(string:presetNames[i])
    text.frame = NSRect(x:0,y:0,width:280,height:24)
    alert.accessoryView = text
    alert.window.initialFirstResponder = text
    alert.addButton(withTitle:L10n.t("保存","Save"))
    alert.addButton(withTitle:L10n.t("取消","Cancel"))
    if alert.runModal() == .alertFirstButtonReturn {
      status = renamePreset(i,to:text.stringValue) ? L10n.t("名称已保存","Name saved") : L10n.t("请输入非空且不重复的名称","Choose a unique, nonempty name")
    }
  }

  func duplicatePreset(_ i:Int) {
    guard !busy, scenes.indices.contains(i) else { return }
    let existing = presetNames
    var index = 1
    var label: String
    repeat {
      let suffix = L10n.t(" 副本"," Copy") + (index == 1 ? "" : " \(index)")
      label = String(existing[i].prefix(32-suffix.count)) + suffix
      index += 1
    } while existing.contains(where:{ $0.localizedCaseInsensitiveCompare(label) == .orderedSame })
    while presetLabels.count < scenes.count { presetLabels.append("") }
    presetLabels.append(label)
    scenes.append(scenes[i])
    save()
    status = L10n.t("已复制至「","Copied to “") + label + L10n.t("」","”")
  }

  func deleteCopy(_ i:Int) {
    guard i >= 3, scenes.indices.contains(i), !busy else { return }
    let alert = NSAlert()
    alert.messageText = L10n.t("删除预设","Delete preset") + " “" + presetNames[i] + "”?"
    alert.addButton(withTitle:L10n.t("取消","Cancel"))
    alert.addButton(withTitle:L10n.t("删除","Delete"))
    guard alert.runModal() == .alertSecondButtonReturn else { return }
    if selected == i { selected = 0 } else if selected > i { selected -= 1 }
    if presetLabels.indices.contains(i) { presetLabels.remove(at:i) }
    scenes.remove(at:i)
    save()
  }
}
