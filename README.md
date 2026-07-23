# TuxBox for macOS

TuxBox 的 macOS 原生实现：Swift 驱动核心、SwiftUI 配置应用，不依赖 Python、Qt 或虚拟环境。

## 当前能力

- USB Serial 与 Bluetooth LE 自动连接
- Quartz 键盘、鼠标、滚轮事件注入
- 普通按键、组合键、修饰键、双击、松开触发
- 前台应用 Bundle ID 自动切换 Profile
- TourBox knob / scroll / dial haptic 配置
- LaunchAgent 登录自启及 GUI 内启停/重载
- 与原 Python 版共享 `~/.config/tuxbox` 配置

项目由三个 target 组成：

- `TuxBoxCore`：配置、协议、状态机、USB/BLE、haptic 和 Quartz 输入
- `TuxBoxDriver`：后台原生驱动
- `TuxBoxApp`：SwiftUI 配置应用

## 安装

需要 macOS 13 或更高版本，以及完整 Xcode：

```bash
./Scripts/install.sh
```

安装位置为 `~/Applications/TuxBox.app` 和 `~/Applications/TuxBox Driver.app`。首次启动后，在“系统设置 → 隐私与安全性”中允许：

1. TuxBox Driver 使用辅助功能
2. TuxBox Driver 使用蓝牙

原有配置会直接复用：

- `~/.config/tuxbox/config.conf`
- `~/.config/tuxbox/profiles/*.profile`

## 开发与验证

```bash
swift test --disable-sandbox
swift run TuxBoxApp
swift run TuxBoxDriver
./Scripts/build-apps.sh
```

GUI 保存 Profile 后会向后台驱动发送 `SIGHUP`，无需重启即可加载新配置。

## 已知边界

- 只维护 macOS，不包含 Linux 的 uinput、systemd 或 Wayland 逻辑。
- 前台应用匹配以 Bundle ID/应用名为主；macOS 对其他进程窗口标题的访问限制较多。
- USB 自动发现目前匹配 `/dev/cu.usbmodem*`，也可在 `config.conf` 的 `[device] usb_port` 中固定端口。
