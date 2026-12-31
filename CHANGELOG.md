## ScreenDial 3.7.0

### 新增与优化
- **应用内中英文实时切换（`I18n.swift`）**：支持 **跟随系统 / 简体中文 / English** 三种模式，侧边栏底部提供 **`中 / EN`** 一键切换按钮，「诊断与关于」页提供完整分段选择器，菜单栏、设置窗口与 HUD 立即同步生效（无需重启）。
- **设置窗口全面对齐与白边修复**：修复 `.fullSizeContentView` 导致的侧边栏底部白边问题，`.regularMaterial` 侧边栏改为顶底全高无缝贴边；侧边栏与预设列表图标改为等宽居中对齐，页眉与页脚基线严格水平对齐；窗口调整至 `820 × 620`，快捷键、预设、恢复、更新与关于页无需滚动即可完整呈现。
- **ICC 色域选择器完善**（同步打包进安装包）：剥离 ColorSync 自定义配置名称末尾的 UUID 后缀，并在 ICC 下拉框中完整展示当前自定义配置。

### 校验与说明
Apple Silicon · macOS 15+ 构建目标。使用临时签名，未做 Apple 公证；下载后可通过 `shasum -a 256 -c SHA256SUMS --ignore-missing` 校验。升级前请先退出旧版，原有偏好设置与预设将保留。

[MITNC-1.1](https://github.com/vlv-squid/ScreenDial/blob/v3.7.0/LICENSE)（`LicenseRef-MITNC-1.1`）· 源码可见许可（非 OSI 开源），具体排除条款见 LICENSE。
