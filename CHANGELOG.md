## ScreenDial 3.7.2

### 实时同步修复（系统按键与菜单栏滑块）
- **菜单展开期间实时同步系统按键**：展开菜单时自动挂载 CoreAudio 监听（默认输出设备切换、音量与静音状态）与轻量亮度同步定时器（`0.12s`，仅在菜单打开时运行，关闭立即销毁，保持空闲 `0.0%` CPU 与零定时器）。无论由 macOS 原生 `F1/F2/F10–F12` 还是 ScreenDial 接管调整，菜单栏滑块、百分比与静音图标都会实时同步变化。
- **默认输出设备与静音状态同步**：主音量滑块由仅读取内置扬声器改为跟踪系统默认输出设备（兼容 AirPods / 蓝牙 / USB DAC / HDMI 音频），支持点击喇叭图标切换静音并在静音时显示「静音」与 `speaker.slash.fill`。Mac mini（无内建屏）也会在主屏菜单显示系统音量滑块。
- **快捷键与外屏乐观预览**：使用 `ScreenDial` 原生功能键或自定义快捷键调整时，同步刷新打开菜单中的内建亮度、系统音量及外屏 DDC 乐观进度；按音量增键时自动解除静音（与 macOS 一致）。

### 低负载性能优化
- **显示器元数据缓存**：`ColorEngine.cachedMeta(display:)` 缓存当前 ICC 色域、HDR/EDR 状态与显示模式文本，消除拖动色彩滑块时每帧重复调用 `ColorSyncDeviceCopyDeviceInfo` 与 `CGDisplayCopyDisplayMode`。
- **硬件 RGB 步进 DDC 合并**：`ColorEngine.setDDCGain` 接入 `DDCCoordinator.enqueueSetRaw`，连点硬件 `R/G/B` 步进时合并为最多 2 次 I2C 写入并乐观推进显示。
- **模式缓存复用**：`Profile(_:modes:)` 复用 `Dial.catalogs[d]`，避免未验证型号重复枚举全部显示模式。
- **诊断预计算、符号缓存与防抖**：`aboutPage` 诊断报告改为切页 / 刷新 / 切换语言时预计算；`Dial.level` 与 `LevelHUD` 统一复用有界 `SymbolCache`（上限 64）；自定义别名保存防抖 `0.35s`（关窗与退出前强制落盘）。
- **关窗内存释放与多语言刷新**：关闭设置窗口时释放 `contentViewController` 与临时列表/诊断缓存；切换 `EN` / `中` 时同步刷新更新状态文案、`准备就绪` 与诊断报告。

### 校验与说明
Apple Silicon · macOS 15+ 构建目标。使用临时签名，未做 Apple 公证；下载后可通过 `shasum -a 256 -c SHA256SUMS --ignore-missing` 校验。

[MITNC-1.1](https://github.com/vlv-squid/ScreenDial/blob/v3.7.2/LICENSE)（`LicenseRef-MITNC-1.1`）· 源码可见许可（非 OSI 开源），具体排除条款见 LICENSE。
