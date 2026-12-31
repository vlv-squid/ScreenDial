## ScreenDial 3.7.1

### Bug 修复（Mac mini 与按键同步）
- **Mac mini 外屏 DDC/CI 匹配修复**：`DCPAVServiceProxy` 不再强制要求 `Location == "External"`（Mac mini 部分 HDMI / USB-C 节点缺失该属性），改为仅排除 `"Embedded"` 并双向检索 `DisplayAttributes`；单外屏拓扑下补充 `IOAVServiceCreate` 兜底，且 I2C 传输失败自动重试一次。
- **系统按键与音量同步修复**：
  - `MediaKeyMonitor.hasPermission()` 修正为严格检测 `AXIsProcessTrusted()`（主动拦截 `CGEventTap` 必须授予「辅助功能」权限）；授权按钮触发系统弹窗并每 2 秒自动检测挂载监听（授权后无需重启开关）；睡眠唤醒后自动重开事件监听。
  - 「多屏同步」模式下按 `F10/F11/F12` 同步调节 **系统默认输出音量/静音** 与外屏 DDC 音量。
  - 外屏 DDC `0x62` 音量不支持或失败时（如 Mac mini 外接无扬声器屏幕），自动回退调节 macOS 默认音频输出（兼容无主控通道的 USB/DAC 设备）。
- **诊断与低负载优化**：`--diagnose` 细化输出 `DCPAVServiceProxy` 分类计数、`IOAVServiceCreate` 可用性与默认音频输出可调性（仍严格脱敏）；按目录 `mtime` 缓存 ICC 色域列表、单次缓存 `hdrSymbolProbe()`、消除菜单开合时无意义的 `Curve(d)` Gamma 数组拷贝；切换 `EN` / `中` 时同步刷新快捷键与功能键状态文案。

### 校验与说明
Apple Silicon · macOS 15+ 构建目标。使用临时签名，未做 Apple 公证；下载后可通过 `shasum -a 256 -c SHA256SUMS --ignore-missing` 校验。**换机部署到 Mac mini 后，请先在「系统设置 → 隐私与安全性 → 辅助功能」勾选 `ScreenDial`，并在「键盘快捷键」打开「接管原生亮度/音量/静音键」。**

[MITNC-1.1](https://github.com/vlv-squid/ScreenDial/blob/v3.7.1/LICENSE)（`LicenseRef-MITNC-1.1`）· 源码可见许可（非 OSI 开源），具体排除条款见 LICENSE。
