import AppKit

extension MonitorChannel {
  var usesSoftware: Bool { fallback && (id == 16 || id == 18) }

  func showFallback(_ bar: Level) {
    if id == 98 {
      bar.isEnabled = false
      bar.isHidden = true
      bar.valueLabel.stringValue = L10n.t("不可用", "N/A")
      bar.superview?.enclosingMenuItem?.isHidden = true
      return
    }
    let light = id == 16
    bar.caption?.stringValue = light ? L10n.t("软件亮度", "Dimming") : L10n.t("软件对比度", "SW contrast")
    bar.toolTip = L10n.t("DDC 未响应，使用软件曲线。100% 为原始值，可能影响 HDR。", "DDC unavailable. Software adjustment may affect HDR. 100% is neutral.")
    bar.minValue = light ? 20 : 70
    bar.maxValue = light ? 100 : 130
    bar.percent = true
    bar.isHidden = false
    bar.isEnabled = CGDisplayGammaTableCapacity(d) > 1
    if !bar.isEnabled {
      bar.valueLabel.stringValue = L10n.t("不可用", "N/A")
      return
    }
    syncSoftware()
    bar.commit = { [weak self, weak bar] value in
      guard let self, self.usesSoftware, self.identity == screenKey(self.d),
        CGDisplayIsOnline(self.d) != 0 else { return }
      let engine = ColorEngine.shared
      let ok = light ? engine.setDimming(self.d, value) : engine.setContrast(self.d, value)
      if !ok {
        self.syncSoftware()
        bar?.valueLabel.stringValue = L10n.t("失败", "Fail")
      } else if light && Studio.shared.hud {
        LevelHUD.shared.display(self.d, light: true, value: value)
      }
    }
  }

  func syncSoftware() {
    if id == 16, let dimmer = extraDimmer, dimmer.cell?.isHighlighted != true {
      let current = ColorEngine.shared.state(for: d).brightnessDim
      if dimmer.integerValue != current {
        dimmer.integerValue = current
        dimmer.render()
      }
    }
    guard usesSoftware, let bar = slider, bar.isEnabled, bar.cell?.isHighlighted != true else { return }
    let state = ColorEngine.shared.state(for: d)
    let value = Double(id == 16 ? state.brightnessDim : state.contrast)
    guard bar.doubleValue != value || bar.valueLabel.stringValue != String(Int(value)) + "%" else { return }
    bar.doubleValue = value
    bar.render()
  }

  func adjustDimming(_ delta: Int) {
    guard identity == screenKey(d), CGDisplayIsOnline(d) != 0, !builtin(d),
      !Hardware.onlineDuplicateKeys().contains(identity) else { return }
    let engine = ColorEngine.shared
    guard engine.setDimming(d, engine.state(for: d).brightnessDim + delta) else {
      Studio.shared.status = L10n.t("软件调光失败", "Dimming failed")
      return
    }
    let value = engine.state(for: d).brightnessDim
    syncSoftware()
    if Studio.shared.hud { LevelHUD.shared.display(d, light: true, value: value) }
    Studio.shared.status = L10n.t("软件亮度", "Dimming") + " · \(value)%"
  }
}

extension Dial {
  @objc func retryHardware(_ sender: NSMenuItem) {
    guard let d = sender.representedObject as? UInt32 else { return }
    for id: UInt8 in [16,18,98] {
      let ch = channel(d, id)
      if !ch.active {
        channels.removeValue(forKey: DDCCoordinator.key(d, ch.identity, id))
      }
    }
    DDCCoordinator.shared.prune(keeping: Set(channels.keys))
    DispatchQueue.main.async { self.item.button?.performClick(nil) }
  }
}

extension Dial {
  func probeExternalControls() {
    let duplicates = Hardware.onlineDuplicateKeys()
    for d in screens() where !builtin(d) && !duplicates.contains(screenKey(d)) {
      for id: UInt8 in [16, 18, 98] {
        let ch = channel(d, id)
        if ch.last == nil && !ch.fallback && !ch.active { ch.refresh() }
      }
    }
  }
}
