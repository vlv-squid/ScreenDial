## ScreenDial 3.5.0

### 新增功能
- **统一色彩引擎（`ColorEngine`）**：将软件对比度、超低亮度（20%–100%）、暖色温（0%–100%）、Gamma（70%–130%）与 RGB 三通道增益（50%–100%）合并为单条查表管线，避免互相覆写；全部恢复或退出应用时调用 `CGDisplayRestoreColorSyncSettings()`，避免覆盖系统夜览 / 原彩变化。
- **独立「显示器」设置页**：每台屏幕独立展示分辨率、刷新率、HDR/EDR 状态与色彩滑块，支持 **ICC 色彩配置文件切换**（`ColorSync`）、外屏 **DDC 色彩能力只读探测**（`0x14 / 0x16 / 0x18 / 0x1A`）及一键跳转系统显示设置（HDR 开关）。
- **菜单栏「色彩与 HDR」子菜单**：按需懒加载每屏 HDR/EDR 只读状态、超低亮度、暖色温、Gamma 与单屏色彩恢复入口。
- **诊断增强**：`--diagnose` 与「诊断与关于」页新增每屏 HDR/EDR 摘要与私有 HDR 符号只读探测（仍严格脱敏，不含序列号）。

### 工程与许可
- **仓库目录结构重组**：规范划分为 `Sources/App`、`Sources/Hardware`、`Sources/Features`、`Tests` 与 `Scripts`，并由文件拼接改为真正的 **多文件 `swiftc` 编译**（零第三方依赖，保留真实文件名与行号报错）。
- **正式内置 `MITNC-1.1` 协议**：本次发布的 DMG 与 ZIP 安装包及应用内「关于」页已全部切换至 `MIT + No Capture License (MITNC-1.1)`（`LicenseRef-MITNC-1.1`）。

### 校验与说明
Apple Silicon · macOS 15+ 构建目标。使用临时签名，未做 Apple 公证；下载后可通过 `shasum -a 256 -c SHA256SUMS --ignore-missing` 校验。升级前请先退出旧版，原有偏好设置与预设将保留。HDR 切换因 macOS 无公开 API 暂保留只读检测与系统设置跳转；XDR 增强尚未在对应硬件上验证。

[MITNC-1.1](https://github.com/vlv-squid/ScreenDial/blob/v3.5.0/LICENSE)（`LicenseRef-MITNC-1.1`）· 源码可见许可（非 OSI 开源），具体排除条款见 LICENSE。
