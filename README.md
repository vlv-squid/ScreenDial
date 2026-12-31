# ScreenDial

A native macOS menu bar utility for HiDPI display modes, monitor controls and saved presets. Swift, AppKit and SwiftUI. Chinese interface.

**Source available under [MIT-No-Claude 2.0 (draft)](LICENSE). Use with Claude, including Claude Code, is prohibited without written authorization.** This is a restricted license, not standard MIT.

## 本地构建

在 Apple Silicon Mac 上安装 Xcode Command Line Tools。开发环境为 macOS 27、Swift 6.4，旧版 SDK 未验证。无第三方依赖。

```sh
zsh test.sh
zsh build.sh
open ScreenDial.app
```

测试检查预设合并、零值保留、序列化，并执行一次只读屏幕参数采集。构建使用本机临时签名，未公证。需要登录启动时，将应用拷贝到「应用程序」，在「系统设置 → 通用 → 登录项」添加它。

## 使用

点击菜单栏显示器图标，点击屏幕名称展开控制。HiDPI 滑块只在当前刷新率下选择已有模式。选择「ScreenDial 设置」保存办公、阅读、影音三套预设，或调整恢复目标和快捷键步长。默认唤醒后恢复办公预设，重连时仅恢复重新接入的屏幕。自动恢复涉及分辨率变化时须在 15 秒内确认，否则尝试回滚。

| 快捷键 | 操作 |
| --- | --- |
| ⌃⌥⌘ ↑ ↓ | 调整亮度 |
| ⌃⌥⌘ ← → | 调整音量 |
| ⌃⌥⌘ 1 2 3 | 应用办公、阅读、影音预设 |
| ⌃⌥⌘ , | 打开设置 |

## 兼容性与恢复

- 系统模式由 CoreGraphics 枚举。额外生成系统级 HiDPI 档位仅开放给代码中已验证的两组型号，不能据此保证同型号的所有设备均兼容。
- 自定义配置需要管理员授权，会替换对应型号的显示覆盖文件，并影响同型号屏幕。首次写入会备份到 `/Library/Application Support/ScreenDial`。如需还原，请在卸载前从「显示模式 → 缩放与自定义 HiDPI → 恢复原配置」操作并重启。常规切换无需管理员权限。
- DDC/CI 仅在单外屏和单个可识别的外接服务上启用。扩展坞、转接器和显示器固件会影响兼容性。预设及快捷键仅支持满量程 100 的 DDC 参数。
- 硬件亮度和 DDC 使用未公开接口，macOS 更新后可能失效。内屏对比度使用软件曲线，可能受其他色彩工具影响。内屏音量对应内置扬声器。
- 预设和偏好保存在本机。反馈问题时请提供 macOS 版本、显示器型号、连接方式及复现步骤，避免上传系统备份、序列号或完整偏好文件。
- 实际睡眠、热插拔、多型号兼容仍需更多验证。自动恢复不符合预期时可在独立设置窗口关闭。

## 3.2

外屏滑块合并重复请求，保留最后一次有效读数。首次读取时显示加载状态，读取失败后最多重试三次。显示模式列表按需生成，在显示配置变化后清除缓存。

## 3.1

将预设和快捷键的 DDC 操作移出主线程。保留读取失败的旧参数。预设切换分辨率时先确认再应用其他参数。新增通用宽高比筛选和单外屏检测。

## License

Copyright (c) 2026 vlv-squid. [MNC-2.0 draft text source](https://github.com/Lucas8888-admin/MIT-No-Claude/blob/HEAD/LICENSE). See [LICENSE](LICENSE) for the complete terms.
