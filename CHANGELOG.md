## ScreenDial 3.8.0

- 按显示器分别检测亮度、对比度和屏幕音量。连续三轮 DDC 读取失败后，亮度与对比度改用软件曲线，隐藏不可用的屏幕音量，保留可调的系统音量。
- 在「色彩与色域」中查看不可用的通道，或选择「重新检测硬件控制」。软件调光会影响 HDR 动态范围，100% 为原始值。
- 预设独立保存软件亮度与对比度。REDMI G Pro 27U 提供独立的实验性局域网音量遥控，默认关闭，需手动输入 Bonjour 主机名。
- 新增只读诊断命令 `ScreenDial --check-controls`。

Apple Silicon · macOS 15+。临时签名，未经 Apple 公证。安装前请退出旧版。许可见 [MITNC-1.1](https://github.com/vlv-squid/ScreenDial/blob/v3.8.0/LICENSE)。
