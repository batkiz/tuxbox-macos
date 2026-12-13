# TuxBox for macOS

[English](README.md)

用 TourBox 控制 Mac 上的应用。TuxBox 参考 [Linux 版 TuxBox](https://github.com/AndyCappDev/tuxbox)，
把设备驱动、配置编辑器和菜单栏服务放在同一个 AppKit 应用里。关闭窗口后，映射继续生效。
应用以当前用户身份运行，通过 Core Graphics 和 AppKit 发送输入，无需额外的驱动或 root 服务。

## 开始使用

需要 macOS 13 或更高版本。源码构建需要 Xcode 16.3 或更高版本。

1. 退出占用 TourBox 的其他驱动。若安装过旧版，请先使用旧版的卸载脚本停用它的后台服务。
2. 在项目目录运行 `./Scripts/install.sh`。脚本会构建、本地签名并打开 `~/Applications/TuxBox.app`。
   仅构建可运行 `./Scripts/build-apps.sh`，产物在 `dist/TuxBox.app`。
3. 点击「授权辅助功能」，在「系统设置 → 隐私与安全性 → 辅助功能」中允许 TuxBox 发送输入。
   蓝牙连接还需要蓝牙权限。重新构建后，系统可能要求重新授权。
4. 在菜单栏选择「登录时启动」即可开机登录后运行。菜单也提供启动、停止、重新启动、重载配置和退出。
   退出 TuxBox 会停止服务并释放按住的键。

本地构建使用临时签名，未经公证。卸载时先取消登录启动、退出应用，再运行 `./Scripts/uninstall.sh`。
配置和备份会保留。

## 配置控件

- 在「设备设置」中选用 Elite / Elite Plus / Neo 的 20 控件布局或 Lite 的 12 控件布局。
  切换布局会保留其他控件的映射。
- 配置窗口位于前台时，直接按下或转动设备上的控件即可选中它，也可以使用左侧列表。
  录制快捷键、插入鼠标或媒体动作，或直接编辑映射文本。按 ⌘S 保存并立即生效。切到目标应用测试。
- 勾选「用作修饰键」，为单独按下配置基础动作，在「组合动作」中选择第二个控件。
  也可先选择第二个控件，再从「触发方式」选择组合。每次旋转都触发一次动作。
- 双击的第一次按下会立即触发普通动作。启用「松开时触发」后，首次松开触发普通动作并开始计时，
  第二次按下触发双击动作。修饰键参与组合后会取消待触发的基础动作。
- 「方案设置」可调整双击间隔、修饰键延迟和触觉反馈。旋钮、滚轮、转盘及各自的组合可以单独覆盖强度和速度。
  Lite 和识别为 Neo 的 USB 设备默认不发送触觉包，可在设备设置中强制启用。

## 应用方案

`default` 始终启用，用于未匹配到其他方案的情况。新建或复制方案后，点击「3 秒后捕获窗口」并切换到目标应用。
Bundle ID 或应用名按完整文本匹配，窗口标题按子串匹配，均忽略大小写。**任意一项命中即可**。
若仅匹配某个文档，请清空 Bundle ID 和应用名。有多个匹配时按方案名称排序，使用第一个已启用方案。
只有启用了窗口标题规则才会定时读取标题。部分应用不提供标题。

支持导入、导出单个 `.profile` 文件。同名导入时可重命名或替换。
[Examples](Examples/) 提供 VS Code、Firefox、GIMP 和 Krita 示例，可导入后根据本机名称和快捷键调整。
导入的 Control 键仍为 Control，Command 对应 `KEY_LEFTMETA`。

## 文件与连接

首次运行创建 `~/.config/tuxbox/profiles/default.profile`。每个方案单独保存，原子写入，
覆盖或删除前会在 `~/.config/tuxbox/backups/` 保留最近五份备份。
本版使用上游独立方案格式，不迁移旧的合并配置或早期 macOS 版本的私有字段。

`~/.config/tuxbox/config.conf` 可按以下示例设置。

```ini
[device]
controller_model = elite
connection = auto
# usb_port = /dev/cu.usbmodem1234
ctrl_key = left
modifier_delay = 0
window_poll_interval = 0.2
force_haptics = false
```

- `auto` 优先 USB，未连接时回退蓝牙，插入 USB 后自动接管。`usb` 不会扫描蓝牙，`ble` 不探测串口。
  蓝牙每轮扫描 10 秒，重试间隔从 5 秒逐渐增加到 60 秒，连接成功后重置。
- IOKit 自动筛选 USB ID `c251:2005`、`2e3c:5740` 或厂商名称含 TourBox 的设备。
  共享 ID `cafe:4001` 需要厂商名称匹配。自动探测要求至少 20 字节解锁响应。手动指定端口会跳过筛选。
- `ctrl_key` 支持 `left`、`right`、`capslock`。键盘组合可配置修饰键延迟，鼠标组合至少等待 15 毫秒。
- `REL_DIAL` 使用水平滚动。`KEY_STOPCD` 使用 ⌘.，由目标应用决定是否支持停止操作。
  部分系统快捷键、媒体键、需要真实 HID 设备的应用可能不接受合成事件。

也可从终端运行打包后的程序。`--usb` 和 `--ble` 互斥并覆盖文件设置。
`--config` 指向设备配置，方案目录位于该文件旁边。`-v` 会记录触发的映射，按需启用。

```sh
dist/TuxBox.app/Contents/MacOS/TuxBoxApp --background --usb -v
dist/TuxBox.app/Contents/MacOS/TuxBoxApp --ble --config /path/to/config.conf
```

手动编辑文件后，通过菜单栏重载或向运行中的程序发送 `SIGHUP`。如有未保存修改，编辑器会先询问如何处理。

## 开发

```sh
swift test --disable-sandbox
xcrun swift-format lint --recursive Sources Tests Scripts/render-app-icon.swift
./Scripts/build-apps.sh
```

`TuxBoxCore` 包含 USB、CoreBluetooth、窗口监控、映射状态机和输入队列。
`TuxBoxApp` 管理菜单栏、应用生命周期和 AppKit 编辑器。测试使用临时目录、模拟串口和离屏窗口，
仍需通过实际控制器确认不同型号与固件的行为。

本项目独立于 TourBox Tech Inc.，采用 [MIT 许可证](LICENSE)。
协议和控制器图示源于 Scott Bowman 及贡献者维护的 TuxBox，详见[第三方声明](THIRD_PARTY_NOTICES.md)。
