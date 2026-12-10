<p align="center">
  <img src="design/logo/luckystock-app-icon-1024.png" width="128" alt="LuckyStock">
</p>

<h1 align="center">LuckyStock</h1>

<p align="center">
  macOS 菜单栏股票插件 · A menu-bar stock tracker for macOS
</p>

<p align="center">
  <a href="#中文">中文</a> · <a href="#english">English</a>
</p>

---

## 中文

LuckyStock 是我自己写的一个 macOS 菜单栏插件，主要用来盯美股，包括盘前、盘后和 23 小时交易制度下的夜盘。菜单栏正中间有一个"灵动岛"，平时轮播行情，鼠标移上去就展开持仓；点开主界面可以看行情、K 线、技术指标，以及 AI 多空研判。

### 安装

从 [Releases](https://github.com/KirinAu/LuckyStock/releases) 下载 `LuckyStock-x.y.z.dmg`，打开后把 LuckyStock 拖进「应用程序」。

App 使用本地签名、没有经过 Apple 公证，第一次打开会被系统拦下：在「应用程序」里右键 LuckyStock →「打开」，或在终端执行：

```bash
xattr -dr com.apple.quarantine /Applications/LuckyStock.app
```

### 功能

- **菜单栏灵动岛**
  - 固定在菜单栏正中间，有刘海的屏幕会包住刘海。
  - 收起时轮播行情或显示今日盈亏，鼠标悬停展开明细，带公司 logo 和 24 小时迷你走势。
  - 岛上显示哪些股票可以自己勾选（最多 7 只）；不勾选时自动显示持仓。
- **美股全时段（23/5）**
  - 自动识别美东时段：盘前 04:00–09:30、盘中 09:30–16:00、盘后 16:00–20:00、暂停 20:00–21:00、夜盘 21:00–04:00。
  - 自选、持仓、灵动岛都显示当前时段的最新成交价，同时附上正常收盘价作对照。
  - 24H 分时图按时段分区着色，夜盘使用真实的分钟成交数据。
- **主界面**
  - 交易所式布局：顶栏指数、自选与持仓、报价头部、图表、持仓明细表、关键指标与技术信号。
  - 24H / 日 K / 周 K / 月 K，MA5/10/20/60、BOLL，副图 VOL / MACD / KDJ / RSI；支持滚轮缩放、拖拽平移、十字光标。
  - ⌘K 搜索股票，支持美股、港股、A 股。
- **AI 多空研判**
  - 接入任意 OpenAI 兼容接口（自填 Base URL / API Key / Model ID），流式输出。
  - 图文报告：多空仪表盘、五维因子雷达图、关键价位图、情景概率与目标价、交易计划与盈亏比，最后附完整文字分析。
  - 推理模型思考期间会实时显示思考进度。
  - 每个美股交易日开盘（09:30 ET）自动分析一次，可选"关闭 / 仅持仓 / 全部自选"；其余时间手动触发。
  - 报告保存在本地；API Key 存在 macOS 钥匙串里。
- **其他**
  - 中文 / English 界面，红涨绿跌 / 绿涨红跌可切换。
  - 价格变化时数字背景短暂闪烁涨跌色；界面动画为弹簧曲线，数据更新即时生效。

### 数据来源

| 数据 | 来源 |
| --- | --- |
| 实时报价、K 线、搜索（美 / 港 / A 股） | 腾讯公开行情接口 |
| 美股盘前、盘后、夜盘报价与 24 小时走势 | Robinhood 公开行情接口，Nasdaq 作为补充和备用 |
| 公司 logo | financialmodelingprep 公开图片接口 |

以上都是无需账号的公开接口，可能存在延迟，也可能在未来变更。AI 输出仅供参考，不构成投资建议。

### 构建

只需要 Command Line Tools（Xcode 可选），要求 macOS 14 及以上。

```bash
./build.sh                 # 生成 dist/LuckyStock.app
open dist/LuckyStock.app
```

打包 DMG：`scripts/make_dmg.sh`，生成 `dist/LuckyStock-<版本号>.dmg`。

构建脚本固定使用 macOS 26.5 SDK：macOS 27 SDK 中 SwiftUI 的宏插件只随 Xcode 提供。

调试：`LUCKYSTOCK_ISLAND_OPEN=1 dist/LuckyStock.app/Contents/MacOS/LuckyStock` 可以让灵动岛保持展开。

### 目录结构

```
Sources/LuckyStock/   源代码（SwiftUI + AppKit）
scripts/make_icon.swift   App 图标生成
scripts/make_dmg.sh   DMG 打包
design/logo/          Logo 源文件（SVG / PNG）
build.sh              打包脚本
```

---

## English

LuckyStock is a macOS menu-bar plugin I built for myself to follow US stocks, including pre-market, after-hours and the overnight session under the new 23-hour trading schedule. A "Dynamic Island" sits in the middle of the menu bar, cycling through tickers and expanding into your positions on hover. The main window has live quotes, candlestick charts, indicators and an AI bull/bear report.

### Install

Download `LuckyStock-x.y.z.dmg` from [Releases](https://github.com/KirinAu/LuckyStock/releases), open it and drag LuckyStock into Applications.

The app is ad-hoc signed and not notarized, so macOS blocks the first launch: right-click LuckyStock in Applications → Open, or run:

```bash
xattr -dr com.apple.quarantine /Applications/LuckyStock.app
```

### Features

- **Menu-bar island**
  - Pinned to the center of the menu bar and wraps the notch on notched displays.
  - Collapsed, it cycles tickers or shows today's P&L. Hover to expand, with company logos and 24-hour sparklines.
  - Pick which symbols it shows (up to 7); with none picked it shows your holdings.
- **US trading around the clock (23/5)**
  - Detects the US Eastern session: pre-market 04:00–09:30, regular 09:30–16:00, after-hours 16:00–20:00, pause 20:00–21:00, overnight 21:00–04:00.
  - Watchlist, positions and the island all show the latest trade of the current session, with the regular close alongside.
  - The 24H chart shades each session; overnight uses real minute-level prints.
- **Main window**
  - Exchange-style layout: index strip, watchlist and holdings, quote header, chart, positions table, key metrics and technical signals.
  - 24H / daily / weekly / monthly charts, MA5/10/20/60, Bollinger Bands, plus VOL / MACD / KDJ / RSI panes; scroll to zoom, drag to pan, crosshair.
  - ⌘K search across US, Hong Kong and China A-shares.
- **AI analysis**
  - Works with any OpenAI-compatible API (your own Base URL / API Key / Model ID), streamed.
  - Visual report: verdict gauge, five-factor radar, key-levels chart, scenario probabilities with targets, and a trade plan with risk/reward, followed by the full written analysis.
  - While a reasoning model is thinking, its progress is shown live.
  - Runs automatically once per US trading day at the open (09:30 ET), for holdings or the whole watchlist, or off; otherwise on demand.
  - Reports are saved locally; the API key lives in the macOS Keychain.
- **Also**
  - Chinese / English UI; red-up or green-up color conventions.
  - Prices flash briefly on every tick. UI motion uses spring curves, while data updates apply instantly.

### Data sources

| Data | Source |
| --- | --- |
| Quotes, candles, search (US / HK / CN) | Tencent public quote API |
| US pre-market, after-hours, overnight quotes and 24h history | Robinhood public market data, with Nasdaq as a supplement and fallback |
| Company logos | financialmodelingprep public image endpoint |

These are public endpoints that need no account. They may be delayed and may change without notice. AI output is for reference only and is not investment advice.

### Build

Requires macOS 14+ and the Command Line Tools (Xcode is optional).

```bash
./build.sh                 # builds dist/LuckyStock.app
open dist/LuckyStock.app
```

To package a DMG: `scripts/make_dmg.sh` → `dist/LuckyStock-<version>.dmg`.

The build script pins the macOS 26.5 SDK, because SwiftUI's macro plugin for the macOS 27 SDK ships only with Xcode.

Debug: `LUCKYSTOCK_ISLAND_OPEN=1 dist/LuckyStock.app/Contents/MacOS/LuckyStock` keeps the island expanded.

### Layout

```
Sources/LuckyStock/       source (SwiftUI + AppKit)
scripts/make_icon.swift   app icon renderer
scripts/make_dmg.sh       DMG packaging
design/logo/              logo sources (SVG / PNG)
build.sh                  packaging script
```
