# EasyTier Menu Bar

一个轻量的 macOS 菜单栏应用，用于监测 EasyTier 系统服务和网络节点，采用晶透液态玻璃风格并支持多套视觉样式、配色方案与独立设置窗口。

应用图标母版位于 `Resources/AppIcon-1024.png`，完整 macOS iconset 和打包用的 `AppIcon.icns` 位于 `Resources/`。

## 功能亮点

### 视觉与多风格系统
- **4 种可切换视觉风格**：`晶透液态玻璃`（macOS 26+ 原生 `NSGlassEffectView` + 多点渐变洗色与高光切边）、`活力渐变`、`浮光流璃`、`平衡中性`
- **5 套莫奈灵感配色方案（冷暖鲜明区分）**：`睡莲池畔`（冷调水蓝紫）、`干草垛`（暖金琥珀与陶土）、`罂粟花田`（暖珊瑚玫瑰与落霞橘）、`卢昂日光`（温润香槟暖金）、`吉维尼春园`（森系嫩绿与紫藤），支持调节色彩浓度（极淡 / 适中 / 鲜明）以及独立浅色 / 深色 / 跟随系统外观
- **菜单栏 4 种显示样式**：`状态圆环`（弧长反映直连健康度，核心色指示状态）、`单行指标`、`紧凑双行`（实时速率定宽排布）、`纯图标`
- **钉住悬浮窗（Pin）**：点击顶栏图钉即可将面板固定为可自由拖动的桌面悬浮窗

### 网络监测与交互增强
- **双档智能轮询**：面板展开时按设定频率（默认 3 秒）完整刷新节点、速率与拓扑；收起后低频后台探活（默认 20 秒，可关闭），确保菜单栏图标状态实时准确
- **兼容多种托管方式**：自动识别 `LaunchDaemon (system)`、`LaunchAgent (gui)` 以及手动/外部运行的 RPC 实例；`LaunchAgent` 启停无需管理员密码，`LaunchDaemon` 通过系统管理员授权弹窗操作
- **实时速率与 24 槽微图表**：自动解析 `rx_bytes` / `tx_bytes` 增量计算实时上传/下载速率，并在节点卡片右侧展示延迟历史柱状图/折线图
- **一站式排障与快捷操作**：
  - 点击本机或任意节点 IP 即刻复制并展示原位 `✓ 已复制` 反馈
  - 节点支持按延迟 / 速率 / 名称排序与关键词筛选，点击节点行可展开丢包率、NAT 类型、版本、累计流量与中继路径详情
  - 拓扑图支持点击锁定节点高亮关联路径、一键复制节点 IP，多节点自动支持竖向滚动
- **原生多页签偏好设置**：支持实时效果预览、自定义服务标签、RPC 地址、`easytier-cli` 路径、`SMAppService` 登录自启与运行时诊断复制
- 不读取配置文件，不展示或保存 EasyTier 网络密钥

## 系统要求

- macOS 13 或更高版本（macOS 26+ 启用原生 Liquid Glass 渲染，旧系统自动回退经典磨砂材质）
- Swift 5.9 或更高版本（Command Line Tools 即可）
- 默认 EasyTier 服务名为 `easytier`、RPC 地址为 `127.0.0.1:15888`（可在「偏好设置 → 服务与网络」中修改）
- 自动在 `~/.local/bin`、`~/.cargo/bin`、`/opt/homebrew/bin`、`/usr/local/bin`、`/usr/bin` 及 `PATH` 中探测 `easytier-cli`，也支持手动指定路径

## 构建与运行

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open dist/EasyTierMenuBar.app
```

开发时也可以直接运行：

```bash
swift run EasyTierMenuBar
```

运行后不会在 Dock 显示图标；左键点击菜单栏图标展开面板，右键可快速切换视觉风格、配色或打开偏好设置。

## 测试

```bash
chmod +x scripts/test.sh
./scripts/test.sh
```

测试脚本兼容仅安装 Command Line Tools、未安装完整 Xcode 的环境。

## 安全说明

应用平时以当前用户权限运行。仅当控制系统级 `LaunchDaemon` 服务（启动、停止、重启）时，macOS 才会弹出标准管理员授权窗口；应用本身不会接触或保存管理员密码。当前构建使用本地 ad-hoc 签名，适合本机使用。如需分发给其他 Mac，应使用 Apple Developer ID 签名并完成 notarization。
