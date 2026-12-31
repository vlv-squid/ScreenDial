## ScreenDial 3.6.0

### 新增功能
- **色域 / 色彩空间切换（ICC）**：通过 `ColorSync` 头文件签名过滤出真正的显示器 RGB 描述文件（本机 21 份中筛选出 9 份，自动剔除 CMYK、灰度与滤镜配置），在 **菜单栏「色彩与色域 → 切换色域（ICC）」** 与 **「设置 → 显示器」** 均提供快捷色域按钮（Display P3、sRGB、Adobe RGB、DCI-P3、Rec.709 等）、当前色域展示与一键恢复系统默认。
- **外屏硬件色彩预设与 RGB 增益（DDC `0x14` / `0x16` / `0x18` / `0x1A`）**：探测支持后，菜单栏与「显示器」页直接提供硬件色温/色彩预设（如 sRGB、原生、5000K–10000K、自定义 1）及硬件 R/G/B 增益步进调节（写入后读回校验）。
- **显示器自定义名称（别名）**：可在「显示器」页为每块屏幕设置易记别名，菜单栏标题与设置页同步生效，清空即恢复系统名称。

### 校验与说明
Apple Silicon · macOS 15+ 构建目标。使用临时签名，未做 Apple 公证；下载后可通过 `shasum -a 256 -c SHA256SUMS --ignore-missing` 校验。升级前请先退出旧版，原有偏好设置与预设将保留。ICC 色域切换由 macOS `ColorSync` 管理，DDC `0x14` 具体档位含义随显示器固件而异。

[MITNC-1.1](https://github.com/vlv-squid/ScreenDial/blob/v3.6.0/LICENSE)（`LicenseRef-MITNC-1.1`）· 源码可见许可（非 OSI 开源），具体排除条款见 LICENSE。
