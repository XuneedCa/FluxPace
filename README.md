<p align="center">
  <img src="assets/fluxpace-icon.svg" width="128" height="128" alt="FluxPace Icon" />
</p>

<h1 align="center">FluxPace</h1>

<p align="center">
  macOS 原生任务规划、ManageBac DDL 拆解与自适应日程排期应用
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0%2B-0A84FF?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.0" />
  <img src="https://img.shields.io/badge/Arch-arm64%20%7C%20x86__64-555555?style=flat-square" alt="Apple Silicon and Intel" />
  <a href="https://github.com/XuneedCa/FluxPace/releases">
    <img src="https://img.shields.io/badge/Release-v1.5.0-2EA043?style=flat-square" alt="Release v1.5.0" />
  </a>
</p>

<p align="center">
  <a href="#核心特性">核心特性</a> ·
  <a href="#版本说明">版本说明</a> ·
  <a href="#构建与运行">构建与运行</a> ·
  <a href="#环境与权限">环境与权限</a> ·
  <a href="CHANGELOG.md">更新日志</a>
</p>

FluxPace 基于 Swift、SwiftUI、AppKit、EventKit 与 WebKit 构建，提供完整主窗口看板与顶部菜单栏常驻倒计时两种形态，针对 macOS 26 (Tahoe) 适配 Liquid Glass 界面并向下兼容 macOS 14.0+。

## 核心特性

### 主窗口与菜单栏双形态
- **主看板**：集成今日时间轴、未来 14 天多日排期总览、ManageBac DDL、课表与时段、任务池、笔记及自适应洞察。
- **菜单栏常驻**：顶部菜单栏实时显示当前专注任务与等宽倒计时，支持快速开始、暂停、完成、延长或推迟重排。
- **无重叠时间轴**：今日时间轴自动将同时段或视觉相撞的日程卡片拆分到并排多列；晚自习与自习课以背景带及提示条呈现，避免遮挡。

### ManageBac DDL 与跨天规划
- **多渠道解析**：支持 ManageBac iCal（`.ics` / `webcal://`）订阅、内置网页登录后的多模态 AI 解析（文本 + 页面截图），以及粘贴网页内容、截图或导入本地 `.ics` 文件。
- **自动滤除评分项**：自动忽略 `Class Performance`、`Participation`、`Attendance`、`课堂表现` 等非任务打分项。
- **考试间隔复习**：针对 Exam / Quiz，在考前多天自动生成复习时间块（框架梳理、专题突破、限时模拟、错题速览）。
- **大作业跨天拆分**：针对 Project / Essay / Presentation / Lab Report / IA / EE 等长周期任务，自动估算总工时并拆分为 3～5 个阶段里程碑，强制分散到不同日期执行。

### 教务课表与作业时段
- **课表识别与避让**：支持登录教务系统由 AI 识别周课表，排期时严格避开正式上课时间，并将晚自习与自习课纳入可安排作业的时段。
- **系统日历联动**：可将排好期的任务块写回 `FluxPace` 专属日历，也支持按需开启课表同步或一键清空由 FluxPace 写入的日历事件。

### 全局快捷捕获（`⌥ Space` / `⌘ N`）
- **多模态速记窗**：通过全局快捷键随时呼出悬浮捕获窗，支持文本输入、粘贴剪贴板文字或截图以及拖入图片。
- **本地与云端引擎**：内置本地 Vision OCR 与多模态解析，默认推荐直连 **DeepSeek 开放平台**（`deepseek-chat`，截图时自动结合本地 OCR 文字识别），同时支持 Gemini API、其他 OpenAI 兼容接口（含常用服务商预设与模型拉取）、本地 Ollama 与纯离线规则解析。
- **笔记归档**：支持将笔记自动分类为灵感、消费、书影音、摘录或随记，提取标签与金额，并导出为带 YAML Frontmatter 的本地 Markdown 文件（可指向 Obsidian Vault 收件箱）。

### 推荐 AI 配置（DeepSeek 开放平台）
1. 前往 [DeepSeek 开放平台 API Keys](https://platform.deepseek.com/api_keys) 注册/登录并创建一个 API Key。
2. 首次启动 FluxPace 会在新手引导第 3 步直接提示填入，或在「设置 > AI 引擎」保留默认的 `OpenAI 兼容 -> DeepSeek (api.deepseek.com)` 预设，粘贴 Key 后点击「测试连接」即可。

### 自适应排期与生态同步
- **顺势前移重排**：专注任务提前 `≥ 10m` 完成时，根据设定的休息缓冲自动或提示前移后续时间块，同时保持大作业跨天分散约束。
- **耗时校准与洞察**：每次完成任务后记录原始预估与实际耗时、分类、时段及重排次数，通过 Bayesian 收缩与 EWMA 指数加权计算分类耗时倍率与各时段专注效率分，并以 Swift Charts 展示。
- **外部双向同步**：支持与 Apple 提醒事项、Obsidian / Markdown 任务清单（`FluxPaceTasks.md`）双向同步完成状态，支持基于 `NSFileCoordinator` 的 iCloud Drive 多端冲突合并同步，并可生成每日节奏简报。

## 版本说明

项目同时维护对外通用版与校内专供版，两者共用同一份本地数据与 iCloud 同步目录：

| 版本 | 产物名称 | Bundle ID | 说明 |
| --- | --- | --- | --- |
| 对外通用版 | `FluxPace.app` | `com.fluxpace.app` | 面向通用日程排期、ManageBac 与外部生态同步 |
| 校内专供版 | `FluxPace-Campus.app` | `com.fluxpace.campus` | 包含教务课表识别与校内晚自习时段联动 |

## 构建与运行

```bash
# 1. 克隆仓库
git clone https://github.com/XuneedCa/FluxPace.git
cd FluxPace

# 2. 运行单元测试（41 项核心测试）
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
  swift test --disable-sandbox \
  -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing \
  --filter FluxPaceCoreTests

# 3. 打包原生应用（支持 --edition all|public|campus 与 --arch arm64|x86_64|universal）
bash scripts/build_app.sh --edition all

# 4. 启动应用
open build/FluxPace.app          # 对外通用版
open build/FluxPace-Campus.app   # 校内专供版
```

## 环境与权限

- **系统要求**：macOS 14.0 及以上（支持 Apple Silicon 与 Intel Mac）。
- **构建环境**：Swift 6.0 及以上。若本机仅安装 Command Line Tools 而未安装完整 Xcode，`scripts/build_app.sh` 会自动选用同机附带的 `MacOSX26.5.sdk` 完成编译与图标打包。
- **系统权限**：首次使用日历或提醒事项同步时，系统会按需请求 `EventKit` 日历与提醒事项访问权限，仅用于读写 `FluxPace` 自管日程与同步列表，不会改动个人其他日历数据。

## 相关文档

- [CHANGELOG.md](CHANGELOG.md) — 版本发布记录
- [SPEC.md](SPEC.md) — 产品规格与能力规划
