<div align="center">

<img src="docs/icon.png" width="96" height="96" alt="BrimDeck macOS 图标" />

# BrimDeck macOS 轻量版

**纯原生 Swift 打造的 macOS 菜单栏灵动岛 —— 完整复刻 Windows 原版 9 大功能，极低占用，支持应用内「重启以更新」。**

[简体中文](README.md) | [English](README.en.md)

![macOS 13+](https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple)
![Apple Silicon & Intel](https://img.shields.io/badge/Arch-Universal%20(arm64%20%2B%20x86__64)-4A4A4A)
![Pure Swift](https://img.shields.io/badge/Swift-Pure%20Native-F05138?logo=swift&logoColor=white)
![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-blue.svg)

</div>

---

## 为什么做轻量版？

- **纯原生、极轻巧**：基于 SwiftUI + AppKit 原生构建，无 Electron / WebView 负担，通用二进制安装包仅约几 MB。
- **超低资源占用**：按需调度后台定时器 + `Equatable` 变更门控 + `mtime` 通知库校验 + `NSTrackingArea` 事件驱动，静默待机 CPU 接近 `0%`、内存约 `30 MB`、空闲子进程为 `0`。
- **完整 9 大功能**：将 AI 额度与费用、音乐控制、8 核系统监控、剪贴板与文件中转、设备电量、天气曲线、macOS 通知中心、月历日程/待办/暗色便签以及 11 套官方主题整合在屏幕顶部灵动岛中。
- **像素锁定零闪烁动画**：展开与收起采用单容器形变引擎，位置严格对齐、无拉伸闪烁。
- **应用内一键「重启以更新」**：自动检测 GitHub Releases 新版本，支持 SHA-256 校验、静默预解压及原子替换重启，无需反复手动下载覆盖。

---

## 功能总览（9 / 9）

| # | 功能 | 说明 |
|---|---|---|
| 1 | **AI 用量（Antigravity 专属）** | 实时显示 Gemini 5 小时 / 每周额度与 Claude 配额、今日/七日 `$USD` 估算费用、7 列模型明细表与费用/Token 趋势图 |
| 2 | **音乐控制** | 支持 Apple Music 与网易云音乐曲目同步、播放/暂停/切歌及收起态律动 |
| 3 | **系统监控** | 8 核实时柱状图 + 峰值保持、CPU/网络折线、内存/SSD/电池及高占用进程（含真实应用图标） |
| 4 | **剪贴板与文件中转** | 支持文本/链接/代码/色值/图片分类筛选与一键复制；拖入文件仅保存路径不占额外空间 |
| 5 | **设备电量** | 读取本机电池（健康度/循环/温度/充电状态）、HID 无线外设与蓝牙设备（含 AirPods 左/右/盒电量环） |
| 6 | **天气** | Open-Meteo 实时天气、逐小时温度曲线（含渐变与引导线）、降水概率柱、多日预报与气压/紫外线/日出日落详情 |
| 7 | **通知中心** | 只读读取 macOS 通知中心记录与真实应用图标，支持未读角标、分类筛选、验证码一键复制与时间识别一键加入日程 |
| 8 | **日历 / 日程 / 待办 / 便签** | 6×7 周一始月历（三态圆点指示）、分日日程时间轴、分日待办、以及原生透明暗色 `NSTextView` 每日便签（无白框） |
| 9 | **设置与主题** | 11 套官方 BrimDeck 配色主题、刘海/胶囊/指示条三种收起形态、配额环样式、开机自启与自动更新开关 |

---

## 界面预览

<p align="center">
  <img src="docs/images/01-collapsed-notch.png" width="320" alt="收起态刘海" />
</p>

| AI 用量（深色） | 模型费用明细 |
| :---: | :---: |
| <img src="docs/images/03-usage-gemini.png" width="420" /> | <img src="docs/images/05-details-table.png" width="420" /> |

| 系统监控 | 设备电量 |
| :---: | :---: |
| <img src="docs/images/08-monitor.png" width="420" /> | <img src="docs/images/10-devices.png" width="420" /> |

| 天气曲线 | 通知中心 |
| :---: | :---: |
| <img src="docs/images/11-weather.png" width="420" /> | <img src="docs/images/12-notices.png" width="420" /> |

| 月历与日程 | 暗色透明便签 |
| :---: | :---: |
| <img src="docs/images/13-planner-events.png" width="420" /> | <img src="docs/images/14-planner-note.png" width="420" /> |

| 重启以更新（顶栏按钮） | 设置与软件更新 |
| :---: | :---: |
| <img src="docs/images/17-update-ready-pill.png" width="420" /> | <img src="docs/images/18-settings-update-ready.png" width="420" /> |

---

## 安装与首次打开

1. 前往 [Releases](https://github.com/carrydonald091-bot/BrimDeck-macOS/releases/latest) 下载最新的 **`BrimDeck-macOS-vX.Y.Z-Universal.dmg`**（兼容 Apple Silicon 与 Intel Mac，macOS 13+）。
2. 双击打开 DMG，将 **`BrimDeck.app`** 拖入 **`应用程序`**。
3. **首次打开说明**：本开源版本采用 ad-hoc 本地签名，暂未经过 Apple 公证。若 macOS 提示「无法验证开发者」或「已损坏」，在终端执行：
   ```bash
   xattr -cr /Applications/BrimDeck.app
   ```
   （也可在「系统设置 → 隐私与安全性」底部点击「仍要打开」。）
4. 启动后，常驻屏幕顶部中央。悬停或点击即可展开灵动岛，点击菜单栏图标可切换形态、主题或检查更新。

---

## 应用内「重启以更新」

### 用户端
- 应用默认在启动 12 秒后及每 6 小时静默检查一次 `https://api.github.com/repos/carrydonald091-bot/BrimDeck-macOS/releases/latest`（无 Cookie，可在「设置 → 软件更新」关闭）。
- 发现新版本后，顶栏出现 **`更新 vX.Y.Z`** 胶囊按钮；点击即可后台下载、校验 **`SHA256SUMS.txt`** 并预解压验证签名。
- 准备就绪后，顶栏与设置页同步显示 **`重启以更新`** 绿色按钮；点击后自动退出旧版、原子替换 `.app`（失败自动回滚）并重新启动新版，所有本地配置与日程数据完整保留。

### 维护者发版流程
1. 更新 `VERSION` 文件（例如改为 `1.5.1`）。
2. 运行打包脚本生成通用安装包与校验文件：
   ```bash
   ./scripts/build_release.sh 1.5.1
   ```
3. 在 GitHub Releases 创建 tag `v1.5.1`，上传 `dist/` 下的三个文件（`.dmg`、`.zip`、`SHA256SUMS.txt`）并发布（或直接推送 `v*` tag 由 GitHub Actions 自动构建发布）。
4. 所有已安装用户在检查更新时将自动看见 **「更新 v1.5.1」→「重启以更新」**。

---

## 目录结构

```text
BrimDeck-macOS/
├── Sources/              # 纯原生 Swift 源码（UI、形变窗口、系统监控、自动更新器）
├── Resources/            # 自包含资源（11 套官方主题、Agent 图标、AppIcon.icns、collector.py）
├── Tests/                # 自动化检查脚本（主题、采集器、SemVer/SHA-256、替换更新干跑）
├── scripts/              # build_app.sh（Universal/native + strip）、build_release.sh（ZIP/DMG/SHA256）
├── docs/                 # 应用图标与 README 界面截图
├── .github/workflows/    # GitHub Actions 自动构建与发布工作流
├── VERSION               # 当前版本号（单一数据源）
├── LICENSE               # Apache-2.0
├── README.md             # 中文文档
└── README.en.md          # English README
```

---

## 从源码构建与测试

仅需安装 **Apple Command Line Tools**（无需完整 `Xcode.app`），系统要求 macOS 13.0+：

```bash
# 运行自动化测试
./Tests/run_tests.sh

# 构建轻量通用版（arm64 + x86_64）并安装到 /Applications
./scripts/build_app.sh --universal --install

# 仅构建本机架构（开发调试更快）
./scripts/build_app.sh --native --install

# 打包发布产物（ZIP + DMG + SHA256SUMS.txt）
./scripts/build_release.sh
```

---

## 致谢与隐私

- 本项目是对优秀的 Windows 开源项目 [MoFeng2223/BrimDeck](https://github.com/MoFeng2223/BrimDeck) 的 macOS 原生轻量化复刻，沿用 Apache-2.0 协议，配色主题与图标资产源自原项目。
- 所有配置、剪贴板历史、文件中转列表、日程待办与便签均仅保存在本机 `~/Library/Application Support/BrimDeck/`，绝不上传。
- 联网仅用于：获取 Open-Meteo 天气、更新公开模型价格表、以及检查 GitHub Releases 更新（均可离线运行或关闭自动检查）。

## 开源协议

基于 [Apache License 2.0](LICENSE) 开源。
