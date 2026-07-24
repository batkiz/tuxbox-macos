# TuxBox for macOS

[English](README.md)

使用 Swift 与 SwiftUI 编写的 TourBox macOS 原生驱动和配置应用。

TuxBox for macOS 支持 USB 串口和 Bluetooth LE 连接，可根据前台应用切换
配置方案，并通过 Karabiner VirtualHIDDevice 输出键盘、媒体键、鼠标按键和滚动事件。

> [!IMPORTANT]
> 这是独立的社区项目，与 TourBox Tech Inc. 和 Karabiner 项目没有隶属、
> 赞助或官方支持关系。

## 功能

- 自动连接 USB Serial 和 Bluetooth LE
- 键盘快捷键、按住修饰键、鼠标按键、滚动和媒体键
- 普通、双击、松开触发和修饰键组合动作
- 根据 Bundle ID 或应用名称自动切换配置方案
- 可配置 knob、scroll wheel 和 dial 触觉反馈
- 支持英文和简体中文的原生 SwiftUI 配置应用
- 通过当前用户的 LaunchAgent 登录自启
- 兼容上游 TuxBox 的 `~/.config/tuxbox` 配置目录

## 架构与权限

| 组件 | 职责 | 权限 |
| --- | --- | --- |
| `TuxBoxApp` | SwiftUI 配置编辑和驱动控制 | 当前用户 |
| `TuxBoxDriver` | 设备连接、配置方案、触觉反馈和按键状态 | 当前用户 |
| `TuxBoxVirtualHIDHelper` | 校验固定格式的 report 并转发给 Karabiner | root |
| Karabiner VirtualHIDDevice | 向 macOS 提供虚拟键盘和指针设备 | 外部依赖 |

helper 只接受安装时指定用户的本机连接，也不提供任意命令执行能力；协议仅支持
键盘、consumer、pointing 和就绪状态 report。

## 运行要求

- macOS 13 Ventura 或更高版本
- Xcode 16.3 或更高版本，包含 Command Line Tools
- 已安装并激活的
  [Karabiner VirtualHIDDevice](https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice)
- 兼容的 TourBox 控制器

安装 Karabiner-Elements 是获得并激活 VirtualHIDDevice 最简单的方式。
TuxBox **不会**下载、安装、激活或更新 Karabiner。

目前还没有预编译或公证发行版；下面的脚本会在本机完成构建并使用 ad-hoc 签名。

## 安装

克隆仓库后，先安装用户态应用和 LaunchAgent：

```sh
./Scripts/install.sh
```

再安装权限受限的 VirtualHID bridge：

```sh
./Scripts/install-virtualhid-helper.sh
```

第二个脚本会先解释 root 组件的用途并请求确认，之后才调用 `sudo`。安装位置：

- `TuxBox.app` 和 `TuxBox Driver.app`：`~/Applications`
- `com.tuxbox.driver.plist`：`~/Library/LaunchAgents`
- `TuxBoxVirtualHIDHelper`：`/Library/Application Support/TuxBox`
- `com.tuxbox.virtualhid.plist`：`/Library/LaunchDaemons`

macOS 首次询问时，请允许 TuxBox Driver 使用蓝牙。设置中显示
**Karabiner VirtualHIDDevice：已就绪** 后，映射才会产生输入事件。

## 日志和排查

驱动和 helper 使用独立日志：

```sh
tail -f "$HOME/Library/Application Support/TuxBox/driver.log"
sudo tail -f "/Library/Logs/TuxBox/virtualhid.log"
```

如果映射没有生效：

1. 确认 Karabiner VirtualHIDDevice 已激活。
2. 确认 helper 日志中的 keyboard 和 pointing 都已就绪。
3. 确认 GUI 和驱动使用了预期的配置方案。
4. 如果拉取的更新修改了 helper 协议，重新构建并安装 TuxBox helper。

bridge 当前对应 Karabiner client protocol version 7。未来 Karabiner 更改协议时，
可能需要同步更新 TuxBox。

## 配置

TuxBox 读写与上游兼容的文件：

```text
~/.config/tuxbox/config.conf
~/.config/tuxbox/profiles/*.profile
```

在 GUI 中保存后会向驱动发送 `SIGHUP`，无需重启即可加载配置。

## 开发

```sh
# 检查格式
xcrun swift-format lint --recursive Sources Tests Scripts/render-app-icon.swift

# 运行测试
swift test --disable-sandbox

# 在 dist/ 下构建应用包和 helper
./Scripts/build-apps.sh
```

提交 Pull Request 前请阅读 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 卸载

```sh
./Scripts/uninstall.sh
```

卸载脚本会删除 TuxBox 应用、LaunchAgent、LaunchDaemon、helper 和 socket，
但会保留用户配置方案以及 Karabiner VirtualHIDDevice。

## 当前限制

- 本仓库只支持 macOS；Linux 的 uinput、systemd、X11 和 Wayland 请使用上游项目。
- USB 自动发现目前匹配 `/dev/cu.usbmodem*`；也可通过 `[device] usb_port` 固定路径。
- 前台配置匹配使用 Bundle ID 和应用名称。macOS 会限制其他进程读取窗口标题。
- 尚未保证所有 TourBox 型号与固件组合均可兼容。

## 致谢

这个项目建立在以下开源工作的基础上：

- [TuxBox](https://github.com/AndyCappDev/tuxbox)，由
  [Scott Bowman（AndyCappDev）](https://github.com/AndyCappDev) 创建。感谢其
  TourBox 协议研究、配置模型、Linux 驱动和社区工作。
- [Karabiner-DriverKit-VirtualHIDDevice](https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice)
  和 [Karabiner-Elements](https://github.com/pqrs-org/Karabiner-Elements)，由
  [Fumihiko Takayama](https://github.com/tekezo) 及贡献者维护。感谢其在 macOS
  上提供可靠的虚拟 HID 基础。

感谢这两个项目让原生 macOS 实现成为可能。详细说明见
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

## 许可证

TuxBox for macOS 使用 [MIT License](LICENSE)。根据上游许可要求，项目保留了
原 TuxBox 的版权声明。

TourBox 是 TourBox Tech Inc. 的商标。Karabiner 是 pqrs.org 的项目。
本文使用这些名称仅用于说明兼容性，不代表任何形式的官方认可。
