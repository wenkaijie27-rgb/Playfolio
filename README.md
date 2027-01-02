<p align="center">
  <img src="docs/assets/Playfolio-Icon-Preview.png" width="760" alt="Playfolio Liquid Glass Icons" />
</p>

<h1 align="center">Playfolio</h1>

<p align="center">
  <strong>macOS 原生多引擎 PC / 同人游戏与视觉小说启动器</strong><br />
  Swift 6 · SwiftUI · AppKit · Metal / MetalFX · macOS 27 Liquid Glass · 零捆绑模型翻译
</p>

<p align="center">
  <a href="https://github.com/wenkaijie27-rgb/Playfolio/releases/latest"><img src="https://img.shields.io/github/v/release/wenkaijie27-rgb/Playfolio?label=Release" alt="Release" /></a>
  <img src="https://img.shields.io/badge/macOS-27%20Apple%20Silicon%20%7C%2026%20Intel-black?logo=apple" alt="macOS" />
  <img src="https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift" alt="Swift 6.2+" />
  <img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" />
</p>

---

## 下载与版本对比

前往 [**Releases 页面**](https://github.com/wenkaijie27-rgb/Playfolio/releases/latest) 获取最新安装包及 `SHA256SUMS.txt`：

| 对比维度 | **Playfolio（完整版）** | **Playfolio Lite（Intel 版）** |
| :--- | :---: | :---: |
| **处理器架构** | Apple Silicon (`arm64`) | Intel (`x86_64`) |
| **最低系统版本** | macOS 27+ | macOS 26+ |
| **安装包** | `Playfolio-*-arm64-macOS27.dmg/.zip` | `Playfolio-Lite-*-x86_64-macOS26.dmg/.zip` |
| **原生单窗画面增强** | **MetalFX 空间缩放**（回退 FSR 1.0） | **FSR 1.0 EASU**（纯 Metal） |
| **Tier 1 / Tier 2 原生引擎** | ✅ 全部支持（WebRuntime / mkxp-z / EasyRPG / KirikiriSDL2 / ONScripter / Ruffle / Ren'Py / NW.js） | ✅ 100% 对等 |
| **Tier 3 Micro-Wine** | CrossOver 23.7.1 `wine32on64` + Rosetta 2 + DXMT | CrossOver 23.7.1 原生 `x86_64` |
| **实时翻译（`⇧⌘T`）** | ✅ Apple 原生 / Google 多端点 / Microsoft / 自定义 API | ✅ 100% 对等 |
| **无损汉化工坊** | ✅ Wave-1 + Wave-2（APFS CoW 副本，原游戏只读） | ✅ 100% 对等 |
| **3 步 AI 排障助手** | ✅ 去重日志 + 症状标签 + 安全白名单 Diff / `⌘Z` | ✅ 100% 对等 |
| **6 态 Liquid Glass 图标** | ✅ 原生 `Assets.car` + 设置内 7 档自定义 | ✅ 100% 对等 |
| **独立音量/静音/变速/遥测** | ✅ `libHakuCompanion.dylib` 通用动态库 | ✅ 100% 对等 |

> **旧版无损升级**：原仓库 `HakuPlay` 已更名为 **`Playfolio`**，Bundle ID、数据目录 `~/Library/Application Support/HakuPlay/`、隔离存档与持久签名身份（`HakuPlay Local Dev`）均保持兼容，无需迁移。

---

## 整体架构

```mermaid
flowchart TB
    subgraph UI["Playfolio 原生界面 (macOS 26/27 Liquid Glass)"]
        Main["主窗口\n游戏库 · 发现 · 运行时管理 · AI 工作台"]
        Settings["独立设置窗口 (⌘,)\n基础 · 体验 · 高级 · 实时搜索"]
        MenuBar["常驻菜单栏 & 实时遥测\nFPS / RAM / CPU / GPU"]
        Overlay["侧边玻璃实时译窗 (⇧⌘T)\nApple / Google / Microsoft"]
    end

    subgraph Core["HakuCore · 核心调度与治理"]
        FP["引擎指纹识别"]
        Cfg["四层配置解析器\n默认 → 全局 → 游戏 → 会话"]
        Diag["按游戏日志 & 三重清理\n10 条 / 14 天 / 5 MB"]
        Loc["无损汉化工坊\nMarkdown · 术语表 · APFS CoW"]
    end

    subgraph Engines["隔离运行层（独立子进程 / 实例）"]
        T1["内置 WebRuntime\nWKWebView · Node 垫片 · WebGL2"]
        T2["原生引擎\nmkxp-z · EasyRPG · KirikiriSDL2 · ONS · Ruffle · Ren'Py · NW.js"]
        T3["Micro-Wine (Tier 3)\nCrossOver 23.7.1 · DXMT · 容器防污染"]
    end

    subgraph Bridge["libHakuCompanion.dylib (x86_64 + arm64)"]
        SHM["SHM v2 遥测与控制\nCoreAudio 无锁静音 · 0.5x–5x 变速 · MetalFX/FSR"]
    end

    UI --> Core
    Core --> T1 & T2 & T3
    T3 -.-> Bridge
    T1 & T2 -.-> MenuBar
    Overlay -.-> T1 & T2 & T3
```

---

## 实时翻译 & 离线无损汉化双轨流程

```mermaid
flowchart LR
    Game["🎮 原游戏目录\n(全程只读)"]
    subgraph Live["轨道 A：实时侧边翻译 (⇧⌘T)"]
        SC["ScreenCaptureKit\n窗口直采 · 自动去顶栏"] --> OCR["Apple Vision\n多语种 OCR"] --> MT["MTool 词典 → Apple 原生\n/ Google 多端点 / Microsoft"]
    end
    subgraph Native["轨道 B：原生无损汉化工坊"]
        Scan["扫描脚本/语言包\nMV/MZ · RGSS · EasyRPG · KiriKiri · Ren'Py · Tyrano · ONS"] --> MD[".playfolio-tl.md\n保留章节上下文 & 术语表"] --> LLM["任意大模型翻译"] --> Check["控制符校验"] --> Clone["APFS CoW 独立副本\nTranslatedGames/"]
    end
    Game --> Live
    Game --> Native
```

---

## 核心亮点

- **发现商店与多盘外置 SSD**：内置图文商店（`itch.io` / GitHub Releases / 日文站应用内浏览），支持 HTTP 206 断点续传、`WKDownloadDelegate` 免登录下载拦截与可选 `itch.io` API Key（钥匙串）；自动发现外置 SSD、支持**跨盘迁移游戏**与 **`rootBookmarkData` 路径移动自动自愈**，并支持保留存档的原地更新与封面离线回填。
- **macOS 27.3 Liquid Glass**：独立 `NavigationSplitView` 设置窗口（`⌘,`）、原生开关、`ⓘ` 说明气泡、分页面可撤回重置，以及 **7 档应用图标风格**（默认跟随系统 6 态液态玻璃 `Assets.car`，可手动切换浅/深/透明/着色变体）。
- **零模型在线翻译**：复用 macOS 系统语言包（Apple 原生），内置 **Google 多端点容灾**（`googleapis-gtx` ↔ `clients5-chrome-ex`）与 **Microsoft 免费在线翻译**，0 MB 本地模型占用。
- **Wave-1 & Wave-2 无损汉化**：支持 RPG Maker MV/MZ、XP/VX/Ace（纯 Swift 无损 Ruby Marshal 4.8）、2000/2003（EasyRPG `.po`）、KiriKiri（`.ks` 与未加密 `patch.xp3`）、Ren'Py、TyranoScript、ONScripter 与 HTML5/JSON；加密/编译型引擎诚实指引 `⇧⌘T` 实时翻译。
- **3 步 AI 排障助手**：按游戏严格去重、带时间戳运行日志（10 条 / 14 天 / 5 MB 自动清理）、8 个现象标签 + 自由描述置顶入 Prompt、`playfolio-fix.json` 白名单拦截与一键 `撤回` Toast。
- **全引擎多开隔离**：`mkxp-z` APFS CoW 独立代理、`NW.js` 独立 `--user-data-dir`、`Micro-Wine` `game-<UUID>` 容器防污染锁与增量注册表同步。
- **RPG Maker 三层融合修改器**：原生调试开关（全 5 后端 `F9` / `test` / `debugMode` / `--test-play` / `TestPlay`）、数据库感知 MV/MZ 5 标签实时修改器、`mkxp-z` 隔离 `F8` 游戏内菜单、MV/MZ/RGSS 离线存档编辑器（写前强制自动备份与校验）及第三方 `.js`/`.rb` 脚本安全挂载。
- **单窗等比增强与遥测**：零副窗录屏，提供 **`原画` / `自动增强` / `像素画`** 与 DXMT MetalFX 交换链互斥；独立音量/静音、变速与实时 FPS/RAM/CPU/GPU 菜单栏钉选。

---

## 开源协议与从源码构建

宿主代码（`HakuCore`、`HakuWebRuntime`、`HakuOCR`、`Playfolio`）采用 **MIT License** 开源；外部 GPL / LGPL / MPL 引擎按需安装于 `~/Library/Application Support/HakuPlay/Runtimes/`，严格作为独立子进程运行。

```bash
git clone https://github.com/wenkaijie27-rgb/Playfolio.git
cd Playfolio

# 1. 运行全量测试
./scripts/test.sh --skip testLiveWineCrossoverInjectionProof

# 2. 构建双架构本地持久签名包（dist/Playfolio.app 与 dist/Playfolio Lite.app）
./scripts/build-app.sh
./scripts/build-app.sh --lite-intel

# 3. 打包公开 ad-hoc 发布包（DMG / ZIP / SHA256SUMS.txt）
./scripts/package-release.sh --version 0.9.9
```
