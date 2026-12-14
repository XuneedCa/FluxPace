# Spec: FluxPace — V1.x 现状基线与 V2/V3 远期规划 PRD

> Status: Draft (awaiting review)
> Project Root: `/Users/xujunyuan/Documents/dev/FluxPace`
> Last Updated: 2026-12-13

---

## Assumptions（当前假设）

在推进任何 V2/V3 模块细化规格（`spec/SPEC-<module-id>.md`）之前，本 PRD 基于以下 5 项核心假设；如有偏差请在审阅阶段直接指出：

1. **核心业务逻辑单一真相源**：`FluxPaceCore`（Swift 6）继续作为所有排期、自适应校准、学业分类与同步逻辑的唯一真相源；未来 iOS/iPadOS 伴侣端将直接复用 `FluxPaceCore`（剥离仅 macOS 的 `AppKit` / `Carbon` 依赖）。
2. **数据同步渐进路线**：在暂无付费 Apple Developer Account（CloudKit Entitlement）的情况下，短期跨设备同步沿用 `iCloud Drive` 文件目录 + 冲突合并；待具备开发者账号与签名条件后，再升级为 CloudKit / SwiftData 实时增量同步与签名公证。
3. **双版本并行维护**：持续以同一套代码库 + 编译宏 `CAMPUS_EDITION` 产出 **对外通用版（`FluxPace.app` / `com.fluxpace.app`）** 与 **校内专供版（`FluxPace-Campus.app` / `com.fluxpace.campus`）**，仅在默认校园域名上区分，底层数据格式与同步目录完全通用。
4. **Apple 现代视觉规范**：桌面与移动端 UI 统一锚定 **macOS 26 (Tahoe) / iOS 26 Liquid Glass** 设计规范——功能层（悬浮面板、侧边栏、工具栏、胶囊按钮、状态气泡）使用 Liquid Glass，内容层（任务卡片、列表行、时间轴块）保持标准半透明材质，同时向下兼容 macOS 14+ 与无障碍（减少透明度/动态效果）模式。
5. **AI 隐私与接入三层策略**：坚持「BYOK（用户自带 Gemini / OpenAI 兼容 API Key）+ 本地 Ollama / Apple 端侧模型 + 纯离线规则兜底」架构，不强依赖自建云端服务器。
6. **Intel Mac 兼容与系统降级原则**：V1.x 目前默认产出 Apple Silicon (`arm64`) 构建；规划中的 Intel Mac（`x86_64` / Universal `arm64 + x86_64`）兼容版会持续守住 `minos 14.0` 最低部署目标，确保老款 Intel Mac（常见停留在 macOS 14 Sonoma / 15 Sequoia）上 `#available(macOS 26.0, *)` 降级界面可用且端侧 AI 自动回退至 BYOK / Ollama / 离线规则。

---

## Objective（产品目标与定位）

### 我们在解决什么痛点？
学生与个人知识工作者日常同时面对三类高摩擦场景：
1. **多源截止日期散落 & 大作业拖延**：ManageBac（IB/国际课程）或学校平台里的 Exam / Quiz / Essay / Project / Lab Report 往往只在截止日当天显示，临阵抱佛脚导致严重熬夜或遗漏；同时 `Class Performance` 等非交付评分项会污染真实待办清单。
2. **课表冲突与时间估算乐观偏差**：排日程时容易把作业塞进正式上课时间、忽略晚自习可用窗口，或凭感觉把实际需要 90 分钟的任务写成 30 分钟，计划一旦被打断就整天崩盘。
3. **跨工具捕获阻力大**：灵感、消费、书影音摘录或临时截图待办分散在不同软件中，打开重型笔记软件链路太长，缺少一个按快捷键即可完成理解、拆解、归档与自动排期的系统级入口。

### 目标用户
- **校内版本（`FluxPace-Campus`）**：校内国际部/中学与高校同学（默认预填可修改的 ManageBac 与教务系统域名，开箱即用抓课表与 DDL，自动将晚自习纳入可写作业时段）。
- **对外通用版（`FluxPace`）**：面对高频 DDL、有轻中度拖延困扰、追求原生 Apple 生态体验的学生、开发者与知识工作者。

### 成功定义
- 让用户做到「**3 秒内无脑丢进任务或截图 → 自动避开上课/日程并跨天分散排好 → 在菜单栏无压推进倒计时 → 越用越准地摸清自己的真实配速**」，并逐步从单机 macOS 扩展为 **Mac + iPhone/iPad 无缝协同的个人学业与防拖延时间系统**。

---

## Current Shipped Baseline（V1.x 已交付基线）

截至 **v1.4.0（单 Release 双包 Universal Binary `arm64 + x86_64` 分发：对外通用版 `public` + 校内专供版 `campus`）**，系统已具备以下完整能力：

1. **主窗口 + 菜单栏双驾驶舱（macOS 26 Tahoe Liquid Glass）**
   - 原生 `NavigationSplitView` 悬浮侧边栏（修复带 `.badge` 的「ManageBac DDL / 课表与时段」行 `.tag(tab)` 外层绑定）、统一融合工具栏（`.windowToolbarStyle(.unified)`）、`FluxGlassGroup` / `fluxGlassSurface` / `fluxGlassButton`（兼容 macOS 14+ 降级及 `accessibilityReduceTransparency`）。
   - 矢量绘制透明模板菜单栏图标（`18×18`）+ 实时倒计时 + 控制中心风格防拖延弹窗（聚焦当前任务微步骤勾选、`+15m`、拖延重排、今日时间轴）。
   - 主窗口「今日时间轴 + 多日排期总览（14 天）」：内置 `TimelineLayoutEngine` 自动并列拆分重叠卡片、`晚自习/自习课` 转为底层背景带与顶部胶囊提示，彻底消除卡片遮挡。
2. **ManageBac DDL 拉取与跨天分散规划 (`AcademicPlanner`)**
   - 支持 iCal（`.ics` / `webcal://`）后台定时同步、内置 `WKWebView` 登录抓取（文本 + 视口截图多模态 AI 理解）、粘贴网页/截图提取与本地 `.ics` 导入。
   - 本地规则 + AI 联合过滤 `Class Performance` / `Participation` / `Attendance` / `平时表现` 等非任务评分（`AcademicWorkType.nonTaskScore`，支持折叠查看并恢复）。
   - **Exam / Quiz**：在考前多天安排间隔复习阶段块；**Project / Essay / Presentation / Lab Report / IA / EE**：估算较长总工时并强制拆分为 3～5 个阶段，约束 `mustSpreadAcrossDistinctDays` 绝不挤在同一天。
3. **教务系统课表、作业可用时段与系统日历联动 (`TimetableView` + `SchedulingEngine` + `EventKitCalendarService`)**
   - 支持内置教务网页 AI 抓取、粘贴/截图识别周课表，自动将 `晚自习 / 自习课 / Study Hall` 标为可写作业时段。
   - `SchedulingEngine` 精确求「自定义作业时段 ∪ 晚自习/自习课」与「正式上课时间（含课间缓冲）+ EventKit 日历忙碌块」的差集并完成智能排期。
   - 首次启动 `.app` 时默认请求系统日历读写权限（`hasRequestedCalendarPermissionOnLaunch`）；提供 **「课表写入系统日历」独立开关**（`syncTimetableToCalendar`，默认关闭，支持 `[课表]` / `[自习]` 标记并自动避让自管事件），并在今日排期/课表/设置提供 **「一键清空 FluxPace 写入的日历日程」**。
4. **零摩擦全局捕获 (`⌥Space` / `⌘N`) & Markdown 归档**
   - 悬浮 HUD 支持文本、一键粘贴剪贴板图文、图片拖拽、本地 Vision OCR 与多模态 AI 解析；笔记自动归档为带 YAML Frontmatter 的本地 Markdown（可直接指向 Obsidian Vault）。
5. **AI 引擎多提供方支持 & 自适应耗时学习 (`AdaptiveEstimator`)**
   - 支持 Gemini、OpenAI 兼容接口（内置 OpenAI / DeepSeek / 硅基流动 / 百炼 / OpenRouter / 智谱 / Moonshot / Groq 下拉预设与 `/models` 实时拉取）、本地 Ollama 与纯离线规则解析；Key 安全存放在 macOS Keychain（含沙盒降级兼容）。
   - 基于 **Bayesian 收缩 + EWMA 指数加权** 持续学习按任务分类与全天 5 个时段的真实耗时偏差系数与拖延重排率，并通过 Swift Charts 展示洞察。
6. **双版本打包、跨平台核心解耦与外部生态联动 (`PersistenceStore` + `SyncMerger` + `RemindersService`)**
   - `FluxPace.app`（通用版）与 `FluxPace-Campus.app`（校内版）支持 `arm64` / `x86_64` / `universal` 通用二进制打包，共用本地目录并无缝迁入旧 `FlowBlock` 数据，通过 `NSFileCoordinator` + `SyncMerger`（LWW + 并集）防止 iCloud Drive 并发写入覆盖。
   - 支持 **提前完成顺势前移重排**（含最小休息缓冲与负偏差耗时学习）、**Apple 提醒事项双向同步**、**Obsidian `FluxPaceTasks.md` `- [x]` 回读同步**、**每日节奏简报** 以及 `.github/workflows/ci.yml` 自动构建测试。

---

## Long-Term Roadmap（V2 / V3 远期规划）

以下能力均已在前期需求讨论与系统探索中确立方向，按依赖关系拆分为 11 个独立可演进模块（详见 [spec/capability-map.md](spec/capability-map.md)）：

### Phase 2A — 跨平台底座、Intel 兼容与移动协同（V2.0）
- **`core-crossplatform`（Core 跨平台解耦）**：剥离 `FluxPaceCore` 对 `AppKit`（如 `NSImage`）的直接耦合，改用标准 `Data` / `CGImage` 抽象与条件编译，让 `Package.swift` 同时声明 `.macOS(.v14)` 与 `.iOS(.v17)` / `.iOS(.v26)` 平台目标。
- **`intel-mac-compat`（Intel Mac `x86_64` / Universal Binary 兼容版）**：
  - 扩展 `build_app.sh` 与 `publish_release.sh` 支持 `--arch arm64 | x86_64 | universal`（基于 `--triple x86_64-apple-macosx14.0` 交叉编译，并可通过 `lipo -create` 合并为 `arm64 + x86_64` Universal Binary，同时覆盖对外通用版与校内专供版）。
  - 回归验证 `#available(macOS 26.0, *)` 的 Sonoma/Sequoia (`macOS 14/15`) UI 降级分支零缺失符号与零布局错乱，在无 Apple Intelligence 的 Intel 机型上自动回退至 BYOK / Ollama / 本地规则解析。
  - 引入 `lipo -info`、`vtool -show-build` 与 Rosetta 2 (`arch -x86_64`) / Intel 实机冒烟校验。
- **`sync-engine`（多端增量同步引擎）**：
  - 短期增强：改进 iCloud Drive 文件协调（`NSFileCoordinator`）与字段级时间戳合并（LWW / 任务状态合并），解决 Mac 双版本及后续移动端并发写入冲突。
  - 中远期升级：可选切换至 **CloudKit 私有库实时增量同步**（支持跨平台 `FocusSession` 实时计时状态同步，不再依赖大 JSON 全量覆盖）。
- **`ios-companion`（iOS / iPadOS 原生伴侣端）**：
  - 完整复用 `FluxPaceCore` 与 Liquid Glass UI 语言：今日时间轴、周课表查看（随时看下节课/教室/晚自习）、手机端零摩擦速记捕获与拍照识作业/账单。
  - 接入 **iOS Live Activities（灵动岛倒计时）** 与 **锁屏/桌面 Widget 小组件**，以及课前/作业开始前本地推送提醒。

### Phase 2B — 零摩擦输入扩展（V2.1）
- **`voice-capture`（全局语音捕获）**：
  - 在 `FloatingCapturePanel`（Mac）与 iOS 快捷入口增加「按住说话 / 一键语音速记」（支持端侧 `Speech` 框架或本地 Whisper / Gemini Audio 转写），说出即自动判别任务/消费/灵感、拆解微步骤并直接排期。
- **`clipboard-file-hub`（智能剪贴板与文件/截图语义归档）**：
  - 带全文检索的剪贴板历史抽屉（文本/截图/代码片段去重记录、一键转化待办或 Markdown）。
  - 可选桌面 / Downloads 文件夹拖拽与监听助手：对杂乱的 `截屏xxx.png`、课程 PDF 讲义、发票凭据进行本地 OCR + AI 语义重命名、自动打标签并归档到指定知识目录。

### Phase 2C — 学业生态与防拖延排期深度进化（V2.2）
- **`lms-connectors`（通用学业与教务平台适配器）**：
  - 将抓取与解析抽象为统一 `AcademicConnector` 协议，在 ManageBac 之外扩展 **Canvas、Google Classroom、Blackboard、Moodle**，并完善教务课表的 **单双周自动轮换、调休/假期日历覆盖** 与网页端提交状态自动核销（网页已提交则自动标记本地完成）。
- **`adaptive-scheduler-v2`（排期与交互引擎 V2）**：
  - **提前完成顺势前移重排（Early-Finish Pull-Forward）**：当任务提前结束并腾出当前时间块剩余窗口时，支持温和提示一键前移（或按偏好自动前移）后续待办，以当前时刻 + 可选喘息缓冲（如 5～10 分钟休息）为起点把后续兼容任务拉入空闲窗口并同步更新 EventKit；同时严格遵守大作业 `mustSpreadAcrossDistinctDays` 约束（不把同一大作业的多个阶段强行挤进同一天），并将负偏差真实耗时纳入自适应校准以逐步收紧高估系数。
  - 支持在「今日时间轴」画布上直接 **拖拽调整时间块起止与跨天改期**（拖动即锁定人工偏好时段）。
  - 引入 **任务前置依赖**（如 `完成实验数据处理 → 撰写 Lab Report 结论`）、按 **星期×科目** 细化的自适应估算模型、**macOS Focus Mode（专注模式）自动联动开启免打扰**，以及可配置的 **番茄钟休息/起身提醒节律**。

### Phase 3 — 端侧隐私智能、双向生态与分发基建（V3.0）
- **`on-device-ai`（Apple 端侧模型与隐私上下文记忆）**：
  - 在 macOS 26+ / Apple Intelligence 设备上集成系统 `_FoundationModels`（或 MLX 本地小模型），实现 **免配置 API Key 的离线高精度 AI 拆解与分类**。
  - 提供严格**用户手动触发/低频隐私可控**的「屏幕记忆回溯（ScreenScribe 模式）」：手动热键索引当前窗口文本与标题，支持语义搜索「下午看的那份论文/报错解法在哪」而不上传任何隐私截图。
- **`knowledge-integrations`（外部系统双向联动与信息简报）**：
  - **Apple Reminders（提醒事项）双向同步**，以及 **Obsidian / Notion 双向 Task 勾连**（在 Markdown 打勾 `- [x]` 自动同步回 FluxPace 完成状态并计入校准样本）。
  - **静默信息与学习简报**：每日早晨/晚自习前自动汇总「今日课表 + 未来 72 小时高优 DDL + 昨日校准反馈」一页式简报。
- **`distribution-pipeline`（工程化签名公证与自动更新）**：
  - 接入 Apple Developer ID 签名与公证（`notarytool`）、自动制作带背景的 DMG 安装镜像、集成 **Sparkle** 应用内检查更新，并配置 **GitHub Actions CI/CD** 自动跑单测与双版本构建发布。

---

## Tech Stack

| Layer | Choice | Version / Constraint |
|---|---|---|
| Language & Concurrency | Swift 6.0 Language Mode (`@MainActor`, `Sendable`) | Apple Swift 6.4.2 Command Line Tools |
| UI Framework | SwiftUI + AppKit (`MenuBarExtra`, `NSPanel`) + Swift Charts | macOS 26.5 SDK（`MacOSX26.5.sdk`），`minos 14.0` 向下兼容降级 |
| Native Frameworks | `EventKit`, `Vision`, `WebKit`, `Security`, `Carbon`, `UserNotifications`, `UniformTypeIdentifiers` | CLT 系统框架直接链接 |
| AI Integration | Gemini `generateContent` / OpenAI Chat Completions & `/models` / Ollama `/api/chat` | 纯 `URLSession` JSON/多模态请求，零第三方 SDK |
| Persistence | JSON atomic files + macOS Keychain + File-based iCloud Drive sync | 向后兼容旧 `FlowBlock` 目录与 `Codable` 默认值解码 |
| Packaging & Signing | SwiftPM + `scripts/build_app.sh` + `vtool` (`sdk 26.5`) + `codesign` | V1.x 纯 CLI 产出双版本 `arm64` `.app`；V2+ 扩展 `x86_64` / `lipo` Universal 构建 |
| Testing | Swift Testing (`Testing.framework`: `import Testing`, `@Test`, `#expect`) | 严禁 `XCTest`（CLT 未附带 `XCTest`） |

---

## Commands

所有命令均在项目根目录 `/Users/xujunyuan/Documents/dev/FluxPace` 下执行：

```bash
# 运行全部核心单元测试（必须显式指定 MacOSX26.5.sdk、ModuleCache 与 Swift Testing 插件路径）
TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=/tmp/cmc SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
  swift test --disable-sandbox \
  -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing \
  --filter FluxPaceCoreTests

# 调试编译（检查 Swift 6 并发与 UI API 语法）
TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=/tmp/cmc SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
  swift build --disable-sandbox --product FluxPace

# 构建 Release 双版本（对外通用版 + 校内专供版，并重绘图标、写入 sdk 26.5 标记与 ad-hoc 签名）
bash scripts/build_app.sh --edition all

# 单独构建指定版本
bash scripts/build_app.sh --edition public
bash scripts/build_app.sh --edition campus

# 打包产物与签名 / SDK 校验
plutil -lint build/FluxPace.app/Contents/Info.plist
plutil -lint build/FluxPace-Campus.app/Contents/Info.plist
vtool -show-build build/FluxPace.app/Contents/MacOS/FluxPace
vtool -show-build build/FluxPace-Campus.app/Contents/MacOS/FluxPace
codesign --verify --deep --strict build/FluxPace.app
codesign --verify --deep --strict build/FluxPace-Campus.app

# 启动桌面应用
open build/FluxPace.app
open build/FluxPace-Campus.app
```

---

## Project Structure

```text
/Users/xujunyuan/Documents/dev/FluxPace/
├── Package.swift                             # SwiftPM 清单（FluxPaceCore, FluxPace, FluxPaceCoreTests）
├── SPEC.md                                   # 本文档：产品现状基线与 V2/V3 远期规划 PRD
├── README.md                                 # 项目介绍与快速构建运行指南
├── CHANGELOG.md                              # 版本变更记录（v1.0.0 ~ v1.3.1+）
├── spec/
│   ├── capability-map.md                     # V2/V3 远期规划模块能力地图（Phase 0 门控产出）
│   └── SPEC-<module-id>.md                   # （后续按模块批准后拆分写入的增量规格）
├── assets/
│   ├── fluxpace-icon.svg                     # 1024×1024 Liquid Glass App 图标源稿
│   └── fluxpace-menubar.svg                  # 18×18 菜单栏模板轮廓 SVG
├── scripts/
│   ├── build_app.sh                          # 双版本构建、SVG 图标打包、vtool sdk 26.5 注入与签名脚本
│   └── generate_icon.swift                   # CoreGraphics .icns（带 squircle 透明裁切）与 36×36 菜单栏 PNG 生成器
├── Sources/
│   ├── FluxPaceCore/                         # 纯核心业务库（模型、排期、校准、解析、持久化）
│   │   ├── Models/
│   │   │   ├── Models.swift                  # FlowTask, MemoNote, ManageBacItem, CourseSlot, StudyWindow, AppPreferences
│   │   │   └── AppFlavor.swift               # 编译宏 CAMPUS_EDITION 双版本默认配置开关
│   │   ├── Engine/
│   │   │   ├── SchedulingEngine.swift        # 确定性时间块排期（自定义作业时段 ∪ 晚自习 − 正式课 − 日历）
│   │   │   ├── AcademicPlanner.swift         # Exam 考前间隔复习 & 大作业跨天强分散拆解
│   │   │   ├── AdaptiveEstimator.swift       # Bayesian 收缩 + EWMA 耗时校准与效率分计算
│   │   │   └── TimelineLayoutEngine.swift    # 时间轴垂直矩形无重叠并列多列布局引擎
│   │   └── Services/
│   │       ├── AIService.swift               # 多提供方文本/视觉多模态提取、模型拉取 & 本地规则回退
│   │       ├── ManageBacService.swift        # ManageBac iCal 同步与本地网页文本回退提取
│   │       ├── ICSParser.swift               # RFC 5545 解析与 ManageBacClassifier 学术过滤分类
│   │       ├── CalendarService.swift         # EventKit 系统日历读写（含旧 [FlowBlock:] 标签兼容）
│   │       ├── PersistenceStore.swift        # 本地共享目录 & iCloud Drive 同步 + ScheduleOverview.md 导出
│   │       ├── MarkdownNoteExporter.swift    # MemoDrop YAML Frontmatter Markdown 导出
│   │       ├── KeychainStore.swift           # 系统钥匙串（含沙盒降级文件及旧 service 自动迁入）
│   │       └── OCRService.swift              # macOS Vision 本地图文识别
│   └── FluxPace/                             # macOS SwiftUI + AppKit 界面层
│       ├── FluxPaceApp.swift                 # 入口、主窗口 (.unified)、矢量模板 MenuBarIcon、命令菜单
│       ├── Theme.swift                       # 语义配色、macOS 26 Liquid Glass 修饰器与无障碍降级封装
│       ├── State/AppState.swift              # @Observable @MainActor 全局状态与调度协调器
│       ├── Services/                         # GlobalHotKeyManager (Carbon)、NotificationService
│       └── Views/                            # DashboardView, TodayTimelineView, ManageBacView, TimetableView,
│                                             # TasksView, NotesView, InsightsView, SettingsView,
│                                             # MenuBarView, FloatingCapturePanel, ManageBacWebSheet, TimetableWebSheet
└── Tests/
    └── FluxPaceCoreTests/                    # Swift Testing 单元测试（6 个 Suite，28 项测试）
```

---

## Code Style

FluxPace 采用严格 Swift 6 并发安全（核心算法保持纯函数与 `Sendable` 值类型，UI 与协调器隔离在 `@MainActor`），并通过 `Theme.swift` 统一收敛 macOS 26 Liquid Glass 调用，绝不在业务视图中散落自定义毛玻璃或暗色硬编码：

```swift
// 核心引擎：纯静态无副作用算法 + Hashable/Sendable 值类型
public struct TimelineLayoutInput: Hashable, Sendable {
    public let id: String
    public let startY: Double
    public let endY: Double
}

public enum TimelineLayoutEngine {
    public static func assignColumns(_ items: [TimelineLayoutInput]) -> [TimelineLayoutPlacement] {
        // 确定性贪心区间分簇，严格保证重叠区间并列无交叉
        ...
    }
}

// UI 层（macOS 26 Liquid Glass）：功能层用 FluxGlassGroup / fluxGlassButton，内容卡用 fluxContentCard
FluxGlassGroup(spacing: 6) {
    HStack(spacing: 6) {
        Button("开始专注") { appState.startFocus(taskID: task.id) }
            .fluxGlassButton(prominent: true)
        Button("完成") { appState.completeTask(taskID: task.id) }
            .fluxGlassButton(prominent: false)
    }
}
.padding(14)
.fluxContentCard(cornerRadius: 16, highlightColor: isActive ? Color.accentColor : nil)
```

关键编码约定：
- **向后兼容 `Codable`**：所有持久化结构（`FlowTask`、`AppPreferences`、`CourseSlot` 等）新增字段必须提供默认初值并在 `init(from decoder:)` 使用 `decodeIfPresent`，确保旧版用户 JSON 升级永不崩溃。
- **两层视觉纪律**：`.glassEffect(...)` 仅允许出现在 `Theme.swift` 的 `FluxGlassSurfaceModifier` 中用于浮动功能层；列表、卡片、图表、时间轴块等**内容层严禁使用 Liquid Glass**。
- **可访问性与交互底线**：所有纯图标按钮必须提供 `.accessibilityLabel(...)` 与 `.help(...)`；自定义玻璃容器必须分支判断 `@Environment(\.accessibilityReduceTransparency)`；计时与时间信息一律使用 `.monospacedDigit()` 防止数字跳动。

---

## Testing Strategy

- **测试框架**：仅使用 Apple `Testing.framework`（`import Testing`, `@Suite`, `@Test`, `#expect`）；**禁止导入 `XCTest`**，因为本机仅安装了 Swift Command Line Tools。
- **现有基线（7 个 Suite · 35 项测试）**：
  - `SchedulingEngineTests`：空闲时段计算、正式课与日历避让、晚自习纳入、进行中任务保护、满负荷顺延次日。
  - `AcademicPlannerAndManageBacTests`：Exam 考前间隔复习、大作业跨天强分散、AI JSON 提取（含 markdown fenced block）与本地回退提取、旧版 JSON 兼容解码。
  - `AdaptiveEstimatorTests`：EWMA 时间权重、Bayesian 收缩防单次离群点抖动、极端值截断、零样本基线。
  - `CaptureAndPersistenceTests`：离线规则分类、消费/任务识别、Markdown Frontmatter 导出、JSON 持久化往返。
  - `TimetableAndFilteringTests`：`Class Performance` / 平时分三层过滤、OpenAI 域名预设匹配、课表 JSON 解析与晚自习自动标绿。
  - `TimelineLayoutEngineTests`：连续不重叠、两路/三路部分及完全重叠、独立簇列数计算。
  - `V14FeaturesTests`：提前完成顺势前移与休息缓冲、LWW 同步冲突合并、`NSFileCoordinator` 合并读写、Markdown `- [x]` 回读、每日简报聚合及旧版 JSON 兼容解码。
- **V2+ 新增要求**：
  - 所有新建 Engine、Parser、Sync 冲突合并逻辑、LMS 适配器必须配套 100% 离线确定性单测（注入固定 `Date` / `Calendar` 和临时 `URL` 目录，**绝不读写用户真实 HOME 或 iCloud Drive 目录**）。
  - UI 与平台交互修改后，必须额外验证 Release 构建通过 `vtool` (`sdk 26.5`)、`plutil -lint` 与 `codesign --verify --deep --strict`。

---

## Boundaries（三层开发边界）

- **Always（必须始终做到）**：
  - 修改跨模块功能前先确认对应 `SPEC` / `spec/SPEC-<module-id>.md`，Spec 未经确认不提前写实现。
  - 每次提交或打包前运行全部 `FluxPaceCoreTests` 且确保 100% 通过。
  - 对双版本（`public` & `campus`）执行 `bash scripts/build_app.sh --edition all` 验证两者均可独立编译、签名并保持 `sdk 26.5` 链接标记。
  - 新增持久化字段或目录结构变化必须附带向后兼容迁移与单元测试。
- **Ask First（改动前需先确认）**：
  - 破坏性修改已有 JSON 持久化文件结构或改变 iCloud 同步目录命名约定。
  - 在 `Package.swift` 中引入第三方 SwiftPM 依赖库（当前保持零第三方依赖）。
  - 调整 `FluxPaceCore` 的最低支持系统版本（如把 `.macOS(.v14)` 提升到 `.macOS(.v26)`）或重构为跨 iOS/macOS Target。
  - 修改版本号、创建/覆盖 GitHub Releases 标签或向远程仓库推送变更。
  - 引入外部云端中继或任何自建服务器后端。
- **Never（严禁触碰）**：
  - 严禁将任何 API Key、GitHub Token、学校内网测试凭证或真实个人课表隐私写入代码、测试夹具、`git` 提交历史或日志输出。
  - 严禁在测试代码中导入 `XCTest` 或依赖真实联网 API / 真实 iCloud Drive 运行单测。
  - 严禁在内容层卡片、列表行或窗口背景中滥用 `.glassEffect`，严禁在 `Info.plist` 中写入 `UIDesignRequiresCompatibility = YES`。
  - 严禁为绕过失败而删除、跳过或放宽已有测试用例断言。

---

## Success Criteria（可测试验收标准）

### V1.x 基线验收（当前已达标基线，后续版本不得回退）
- [x] `FluxPaceCoreTests` 全部单元测试通过率 **100%**（当前 35/35），执行耗时 `< 1s`。
- [x] 双版本打包（`FluxPace.app` & `FluxPace-Campus.app`）支持 Universal (`x86_64 + arm64`)，`plutil -lint` 为 `OK`，`vtool -show-build` 输出 `minos 14.0` 与 `sdk 26.5`，`codesign --verify --deep --strict` 零错误。
- [x] 菜单栏模板图标（`MenuBarIcon.png`）边角透明像素 `alpha == 0.0`、图形核心区 `alpha == 1.0`，主图标四角完全透明。
- [x] `TodayTimelineView` 中任何两个同日、同时段或相邻短时卡片 **矩形相交面积为 0**，`晚自习` 不遮挡已排作业块。
- [x] 所有长周期大作业（Project / Essay / Presentation / Lab Report）在可用日期充足时，各阶段时间块分布于 **互不相同的自然日**。

### V2 / V3 远期里程碑验收目标（待对应模块 Spec 展开后细化）
- [ ] **V2.0 Intel Mac 兼容**：`build_app.sh` 可无报错编译 `x86_64` 或 `universal`（`arm64 + x86_64`）双版本 `.app`，`lipo -info` 校验包含 `x86_64`、`codesign --verify --deep --strict` 全通过，且在 `arch -x86_64`（Rosetta 2）与 Intel Mac（macOS 14–15）冒烟启动及核心界面交互零缺失符号崩溃。
- [ ] **V2.0 跨端与同步**：`FluxPaceCore` 在无 `AppKit` 的 iOS Simulator 目标下编译与全部核心单测 **100% 通过**；Mac 与 iOS 两端修改任务状态在 iCloud 联网条件下同步收敛延迟 `< 10s`（iCloud Drive）或 `< 3s`（CloudKit），且并发编辑同一任务不丢记录、不产生重复日程。
- [ ] **V2.1 零摩擦语音与剪贴板/文件整理**：语音捕获端到端「停止录音 → AI 解析入库」耗时 `< 4s`（离线本地规则/端侧模型 `< 1.5s`）；剪贴板历史关键词检索响应 `< 100ms`；拖拽截图/PDF 归档重命名 100% 在用户确认后落盘并保留撤销/还原能力。
- [ ] **V2.2 通用学业与排期 V2**：至少新增 2 种主流 LMS（如 Canvas + Google Classroom / 通用网页/ICS 适配器）端到端解析测试通过；提前完成当前任务后可正确释放剩余窗口并前移后续任务（不违反大作业跨天分散约束且同步更新 EventKit）；在时间轴直接拖拽卡片调块后，100% 自动同步写入 EventKit 且不触发与相邻任务的自我重叠；单双周课表切换测试 100% 匹配 ISO 周奇偶。
- [ ] **V3.0 端侧 AI 与工程化分发**：支持 Apple Silicon macOS 26+ 零 API Key 运行端侧文本/OCR 任务拆解；DMG + 公证检查通过 `spctl --assess`；CI workflow 在 PR 时自动执行 `swift test` 与双版本编译校验。

---

## Out of Scope (Deferred)（当前暂缓 / 远期演进条目）

以下特性已明确记录于本 PRD 并拆入 [spec/capability-map.md](spec/capability-map.md)，在当前 V1.3.x 稳定阶段明确**不进入当前变更范围**：

- **Intel Mac 兼容版 (`x86_64` / Universal Binary，`intel-mac-compat`)**：当前 V1.3.x 仅面向 Apple Silicon 打包 `arm64` 单架构；`x86_64` 交叉编译、`lipo` 通用二进制打包以及 macOS 14/15 界面降级回归验证纳入 V2.0，不在本次 V1.3.x 基线改动范围内。
- **iOS / iPadOS 原生端与 Live Activities（`ios-companion`）**：当前 CLI 开发环境未安装完整 `Xcode.app`，且 `FluxPaceCore` 尚未解耦 `AppKit`、`PersistenceStore` 与 `Keychain` 的多端共享边界，暂缓至 V2.0。
- **CloudKit 私有库实时同步（`sync-engine` 高级阶段）**：需要正式 Apple Developer 账号与受签名的 CloudKit Container Entitlement，当前由零配置 `iCloud Drive` 目录同步 + `ScheduleOverview.md` 承担过渡方案，暂缓至 V2.0。
- **语音按住速记与实时转写（`voice-capture`）**：当前文字 + 剪贴板图文 + 截图 OCR 已覆盖主要桌面高频场景，语音录音权限与端侧 ASR 管道推迟至 V2.1。
- **剪贴板历史监听器 & 桌面文件自动整理助手（`clipboard-file-hub`）**：涉及后台常驻监听剪贴板/文件系统权限与防误移动撤销栈，为避免当前 V1 范围膨胀，推迟至 V2.1。
- **Canvas / Google Classroom 适配器 & 单双周高级课表（`lms-connectors`）**：当前优先聚焦 ManageBac（校内 & IB 主场景）稳定度与非任务评分过滤，其余 LMS 接入推迟至 V2.2。
- **时间轴直接拖拽编辑 & Focus Mode 联动（`adaptive-scheduler-v2`）**：当前以确定性自动排期与「拖延重排 / +15m」为主，直接交互拖拽调块与系统 Focus Filter 推迟至 V2.2。
- **Apple FoundationModels 端侧推理 & ScreenScribe 屏幕记忆检索（`on-device-ai`）**：依赖端侧模型可用性评测与隐私索引存储预算评估，推迟至 V3.0。
- **Reminders / Notion 双向集成（`knowledge-integrations`）与 DMG/Sparkle 公证流水线（`distribution-pipeline`）**：依赖多端同步模型稳定及开发者签名证书，推迟至 V3.0。

---

## Open Questions（待你确认的规划决策）

请你审阅本 PRD 与 [spec/capability-map.md](spec/capability-map.md)，并确认以下 4 个问题后，我们再针对你选中的首个 V2 模块进入详细的 `SPEC-<module-id>.md` 与技术方案拆解（`Phase 2 Plan`）：

1. **V2 首个落地模块优先级**：在你最关心的远期方向里，V2.0 第一步你最希望先做哪一个？
   - 选项 A（推荐）：`core-crossplatform` + `sync-engine` 增强 + `ios-companion`（先把手机协同与锁屏/灵动岛查看打通）
   - 选项 B：`adaptive-scheduler-v2`（先打磨桌面端时间轴拖拽调块、Focus Mode 联动、单双周与防拖延体验）
   - 选项 C：`voice-capture` / `clipboard-file-hub`（强化日常全局快捷键语音速记、剪贴板历史与文件/截图自动整理）
2. **Xcode 与开发者账号条件**：后续开发 `ios-companion` 或升级 CloudKit / 签名公证（`distribution-pipeline`）时，你的 Mac 上是否会安装完整 `Xcode.app` 及付费 Apple Developer 账号？（如果暂无付费账号，iOS 端同步将继续沿用 `iCloud Drive` 文件协同与本地签名测试）。
3. **对外版优先兼容的平台**：除 ManageBac 外，向外投放的通用版在 `lms-connectors` 中是否需要优先适配 **Canvas** 或 **Google Classroom**，还是先以 **通用高校教务网页 + 标准 iCal** 为主？
4. **Intel Mac 分发形态偏好**：在 `intel-mac-compat` 阶段，你倾向为公开发行版和校内版各打一个开箱即用的 **Universal Binary 通用包（`arm64 + x86_64` 单 zip）**，还是继续拆成 `-arm64.zip` 与 `-x86_64.zip` 两个独立下载包（体积更小）？
