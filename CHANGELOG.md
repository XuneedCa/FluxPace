# Changelog

All notable changes to **FluxPace** (formerly FlowBlock) are documented in this file.

## [v1.6.1] - 2026-12-15

### Fixed
- **修复授权并开启提醒事项后启动闪退的问题 (`EventKitRemindersService`)**：
  - 将 `EventKitRemindersService.fetchReminders(in:)` 内部对 `EKEventStore.fetchReminders(matching:)` 的调用隔离至 `nonisolated static` 辅助方法（`startFetchReminders` / `snapshotReminders`），避免 EventKit 在后台队列 `com.apple.eventkit.reminders.search` 触发回调时因继承 Swift 6 `@MainActor` 隔离断言（`_swift_task_checkIsolatedSwift` / `_dispatch_assert_queue_fail`）导致 `SIGTRAP` 崩溃。
  - 在 `V16FeaturesTests` 新增后台队列回调安全切回 `@MainActor` 的回归测试，全套 `FluxPaceCoreTests` 扩展至 **9 个 Suite · 47 项测试**。

## [v1.6.0] - 2026-12-15

### Added
- **任务前置依赖与拓扑调度 (`SchedulingEngine` & `TasksView`)**：
  - `FlowTask` 新增向后兼容字段 `dependsOnTaskIDs`，支持在「任务池」展开卡片查看前置状态（`等 N 项前置 / 前置已完成`）及添加/移除前置任务。
  - 调度引擎自动识别依赖图并传递下游紧急度，采用拓扑排序确保前置任务永远先于后置任务排期（且起始时间不早于前置结束时间 + 缓冲），内置循环依赖检测与前置未排入时的级联顺延保护，并保留被跳过时段的前段空闲窗口。
- **番茄钟连续专注与休息节律 (`PomodoroRhythm` & `SettingsView` / `MenuBarView` / `DashboardView`)**：
  - 支持在「偏好设置 > 日程与校园同步」开启休息节律并自定义单轮专注时长（`15–90m`，默认 `25m`）与休息时长（`3–30m`，默认 `5m`）。
  - 连续专注到达阈值后发送系统通知并在菜单栏与主看板弹出柔和休息提示条（支持「开始休息 / 继续当前任务」），休息期间菜单栏实时显示休息倒计时并在结束时温和提醒回归。
- **系统日历筛选列表与一键清除示例数据 (`SettingsView` / `OnboardingSheet` / `SampleDataCatalog`)**：
  - 在「设置 > 日程与校园同步」新增系统日历勾选列表（绑定 `ignoredCalendarIDs`，展示日历来源与只读状态）及「刷新日历」按钮。
  - 新增 `SampleDataCatalog` 与「清除示例数据」操作，精准移除内置示例（同时兼容旧版示例记录），安全保留个人任务、笔记、课表、DDL 与耗时校准记录。

### Fixed & Improved
- **系统日历 EventKit 会话韧性 (`EventKitCalendarService`)**：参照提醒事项同步的修复策略，补充 `hasConfirmedSessionAccess` 状态与空日历自动 `EKEventStore.reset()` / 重建及 `refreshSourcesIfNecessary()` 刷新，避免刚授权时读不到日历列表。
- **DeepSeek 课表与 ManageBac 网页提取提速 (`AIService`)**：`extractTimetableFromWebpage` 与 `extractManageBacDDLs` 针对 `api.deepseek.com` 直接跳过无效 `image_url` 请求，并将稀疏网页中由本地 Vision OCR 提取的文本主动拼入提示词。
- **构建防 Launchpad / Apps 重复注册**：`build_app.sh`、`create_dmg.sh` 与 `publish_release.sh` 在清理 `/tmp` 暂存 `.app` 与生成本地 `build/` 产物时自动调用 `lsregister -u` 注销临时路径，并为 `build/` 写入 `.metadata_never_index`。
- **单元测试扩充**：新增 `V16FeaturesTests`（涵盖示例清理、DeepSeek 直走纯文本、依赖调度与循环校验、番茄钟节律与向后兼容解码），全套 `FluxPaceCoreTests` 扩展至 **9 个 Suite · 46 项测试**。

## [v1.5.0] - 2026-12-14

### Fixed
- **Apple 提醒事项全列表读取与授权修复 (`EventKitRemindersService`)**：
  - 修复部分 macOS 环境下授权弹窗确认后 `authorizationStatus(for: .reminder)` 未同步更新导致的重复请求权限死循环，在授权成功后记录会话确认状态并执行 `EKEventStore.reset()` 重建与 `refreshSourcesIfNecessary()`。
  - 修复创建 FluxPace 写入列表时错用 `defaultCalendarForNewEvents`（日历默认账户）导致的写入失败，改为优先使用 `defaultCalendarForNewReminders()?.source` 及有效提醒账户，并在受限时自动回退到默认可写列表。
  - 改为默认扫描全部 Apple 提醒事项列表并支持在「设置 > 日程与校园同步」逐个勾选排除（`AppPreferences.ignoredReminderListIDs`）；为只读列表引入 `reminderID` 防重复导入保护，并剥离内部 `[FluxPace:...]` 标签以免污染任务备注。
  - 设置窗口新增底部状态浮层、打开及回到前台自动刷新日历/提醒事项权限，并在授权成功或开启同步开关时立即执行一次双向同步。

### Added
- **轻量新手引导与 DeepSeek 开放平台接入 (`OnboardingSheet`)**：
  - 全新启动时自动弹出 3 步轻量引导（连接系统日历/提醒事项 → 设定时段或加载示例数据 → 配置 AI 并按 `⌥ Space` 试记首条任务），支持随时跳过及在菜单/设置重新打开；今日时间轴为空时提供可关闭的 4 项「起步清单」卡片。
  - 新装默认推荐 **DeepSeek（`deepseek-chat`）**，并在新手引导、设置页 API Key 下方、快速捕获离线提示及 README 提供直达 DeepSeek 开放平台获取 API Key 的入口。
  - `AIService.analyzeCapture` 面向纯文本模型（如 DeepSeek 与仅支持文本的 OpenAI 兼容端点）补齐携带 Vision OCR 文字的纯文本自动重试，截图捕获不再直接回退离线规则。
- **GitHub Releases 直连更新检查与自动下载安装 (`GitHubUpdaterService` & `AppUpdateInstaller`)**：
  - 支持启动静默检查（24 小时冷却）及设置页/菜单手动「检查更新」，基于 SemVer 对比版本号（自动忽略 `-public` / `-campus` 后缀），并按当前版本精准匹配同 Release 下的 Universal 更新包（排除源码压缩包）。
  - 发现新版本后弹窗展示更新日志，支持 **「跳过此版本」**、**「稍后提醒」** 与 **「立即更新」**（带实时下载进度条、可取消、校验新包 `CFBundleIdentifier` 后自动退出替换 `.app` 并重启；无写权限目录自动降级在访达打开安装包）。
- **短自习碎片过滤**：
  - 课表中时长 `≤ 20 分钟` 的自习课不再纳入 `SchedulingEngine` 可排作业时段，今日时间轴同步只把 `> 20 分钟` 的自习课标为可写作业区域。
- **规格演进与双格式源码分发**：
  - 在 [SPEC.md](SPEC.md) 与 [spec/capability-map.md](spec/capability-map.md) 中新增 `localization-i18n`（多语言国际化）、`onboarding-ai-guide` 与 `github-auto-updater` 规划，移除不实用的单双周课表轮换。
  - `scripts/publish_release.sh` 新增导出清理校内默认域名的对外通用版源码 `.tar.gz` 与 `.zip` 双格式包并随 Release 一同上传。
- **单元测试扩充**：新增 `V15FeaturesTests` 与短自习边界测试，全套 `FluxPaceCoreTests` 扩展至 **8 个 Suite · 41 项测试**。

## [v1.4.0] - 2026-12-14

### Added
- **提前完成顺势前移重排（Early-Finish Pull-Forward）**：
  - 在 `SchedulingEngine` 新增 `evaluateEarlyFinish`，当专注任务提前 `≥ 10m` 完成时，根据用户配置的最小休息缓冲（默认 `5m`，可在设置调整 `0–30m`）计算前移锚点。
  - 修复 `completeTask` 提前完成时实际耗时被 `calibratedMinutes` 夹高的负偏差问题，确保提前完成也能正确校准历史效率系数。
  - 支持「自动顺势前移」开关，或在菜单栏弹窗与主看板底部弹出 Liquid Glass 轻量确认条（「顺势前移 / 先休息」），前移时严格遵守大作业 `mustSpreadAcrossDistinctDays` 跨天分散约束。
- **Intel Mac Universal Binary (`arm64 + x86_64`) 与 GitHub Actions CI**：
  - `scripts/build_app.sh` 新增 `--arch arm64 | x86_64 | universal` 支持：通过 `--triple x86_64-apple-macosx14.0` 交叉编译并分别对双切片注入 `vtool` `sdk 26.5`，使用 `lipo -create` 合并为通用二进制；`scripts/publish_release.sh` 默认打出单 Release 双版本 Universal 包。
  - 新增 `.github/workflows/ci.yml`，在 `macos-15` 自动执行 `swift test`、对外版/校内版编译及 `x86_64` 交叉编译检查。
- **DMG 视觉安装引导与双版本镜像分发**：
  - 新增 `scripts/generate_dmg_bg.swift` 与 `scripts/create_dmg.sh`：采用浅色冰透 Liquid Glass 引导背景（`680×440` 1:1 像素对齐 Finder 窗口，保证黑色图标标签清晰可读），配置左右对称拖放槽位与流动箭头引导，并隐藏 Finder 工具栏、状态栏与路径栏。
  - `scripts/publish_release.sh` 同步生成并上传对外通用版与校内专供版 `.dmg` 安装镜像。
- **`FluxPaceCore` 跨平台解耦与 iCloud 冲突协调同步**：
  - 移除 `Package.swift` 中 `FluxPaceCore` 对 `AppKit` 的多余链接并声明 `.iOS(.v17)` 目标；在 `PersistenceStore` 中将 macOS `CloudDocs` 路径包裹于 `#if os(macOS)` 条件编译。
  - 新增纯函数冲突合并引擎 `SyncMerger`（任务/笔记/课表/偏好 LWW + 合并与 ManageBac `isPlanned` 保留），并在 `PersistenceStore` 接入 `NSFileCoordinator` 协调读写与切换目录自动合并，防止双版本并发写入互相覆盖。
- **外部生态双向联动与每日简报**：
  - **Apple 提醒事项双向同步 (`EventKitRemindersService`)**：支持读写专属提醒事项列表（自动导入新建提醒、双向同步完成状态，并在 `Info.plist` 注入提醒权限说明）。
  - **Obsidian / Markdown 任务双向同步 (`MarkdownTaskSyncService`)**：在笔记目录生成 `FluxPaceTasks.md`，支持在外部编辑器勾选 `- [x]` 后一键回读同步完成状态。
  - **每日节奏简报 (`DailyBriefingGenerator` & `DailyBriefingSheet`)**：一键聚合今日正式课与自习课、未来 72 小时高优 DDL、今日已排时间块、昨日校准反馈与最佳专注时段，支持复制或归档为 Markdown。
- **单元测试扩充**：新增 `V14FeaturesTests`（6 项测试），全套 `FluxPaceCoreTests` 扩展至 **7 个 Suite · 35 项测试**。

### Changed
- **全界面文案精简与术语统一**：
  - 统一核心名词与动作词表：全产品统一使用 **「笔记」**（移除 `MemoDrop`）、**「快速捕获」**、**「稍后再做」**（区分单条推迟与全局「重排剩余任务」）、**「子步骤」** 与 **「耗时倍率」**。
  - 清除按钮里的实现细节、加载状态文字与公文腔：将网页抓取/复制按钮恢复纯动作标签、统一 3 处「清空日历日程」与「重置时间校准记录」危险操作的恢复边界说明、删除洞察/捕获/空态中的说明书式旁白与多余感叹号。

## [v1.3.2] - 2026-12-11

### Changed & Fixed
- **修复侧边栏「ManageBac DDL」与「课表与时段」点不进去的问题**：
  - 调整 `DashboardView` 侧边栏行的修饰器顺序，将 `.badge(...)` 移入 `Label` 内层、`.tag(tab)` 保持在最外层，恢复 `List(selection:)` 正常点击切换。
- **macOS 26 (Tahoe) 原生 Liquid Glass 界面升级**：
  - `build_app.sh` 通过 `vtool` 写入 Mach-O `sdk 26.5` 链接标记并注入 `DTSDKName = macosx26.5`（移除兼容性降级模式，同时向下兼容 macOS 14+），全面解锁 Tahoe 悬浮侧边栏与融合工具栏（`.windowToolbarStyle(.unified)`）。
  - 在 `Theme.swift` 新增 `FluxGlassGroup`、`fluxGlassSurface`、`fluxGlassButton`、`fluxScrollEdgeSoft` 与 `fluxContentCard`：严格遵守「功能层用 Liquid Glass、内容层用标准材质」分层规范，所有自定义玻璃表面均适配 `accessibilityReduceTransparency` 无障碍兜底，纯图标按钮补齐 `.accessibilityLabel`。
  - 统一重构 `DashboardView`（分组侧边栏 + 原生 `.badge`）、`MenuBarView`（控制中心风格弹窗 + 26pt 等宽倒计时）、`FloatingCapturePanel`（Spotlight 风格 24pt 圆角 Liquid Glass HUD）、`ManageBacView` / `TimetableView` / `TasksView` / `NotesView`（收拢操作进 `.toolbar`）、`InsightsView` 及 `SettingsView`（`.formStyle(.grouped)`）。
- **今日排期时间轴无重叠并列布局**：
  - 在 `FluxPaceCore` 新增 `TimelineLayoutEngine`（含 4 项 `TimelineLayoutEngineTests` 单元测试，全套测试 29/29 通过），自动将同时段或视觉相撞的日程卡片拆分到互不重叠的并排多列。
  - 将课表中的 **「晚自习 / 自习课」** 转为顶部胶囊提示条与底层柔和虚线背景带，彻底消除卡片堆叠遮挡。
- **菜单栏图标、App 图标与弹窗列表修复**：
  - `FluxPaceApp.swift` 改用透明画布矢量绘制 18×18 模板图标（`isTemplate = true`），彻底解决深色菜单栏渲染为实心白块的问题；`generate_icon.swift` 新增 `AppIcon.icns` 圆角矩形透明裁切与 `--menubar-png` 透明生成器。
  - 修复菜单栏弹窗「今日时间轴」列表在 `MenuBarExtra(.window)` 中高度塌陷的显示缺陷。

### Added
- **系统日历权限引导、课表同步开关与一键清空**：
  - **首次启动默认请求日历权限**：在 `AppPreferences` 新增 `hasRequestedCalendarPermissionOnLaunch`，首次打开 `.app` 主窗口时自动弹出 macOS 日历权限授权请求。
  - **课表写入日历独立开关**：在 `AppPreferences` 新增 `syncTimetableToCalendar`（默认关闭），在「课表与时段 > 周课表」与「偏好设置 > 日程与校园同步」均可一键开启/关闭将周课表（含 `[课表]` / `[自习]` 标记）写入系统日历；开启后自动识别自管日程避免冲突，关闭即撤回已写入的课表事件。
  - **一键清空 FluxPace 日历写入**：在「今日排期」工具栏、「课表与时段」更多操作菜单及「偏好设置」新增确认弹窗，一键删除所有由 FluxPace（含旧版 FlowBlock）写入系统日历的任务块与课表事件，不影响个人其他日历日程。
- **单 Release 双包分发与 iCloud 防冲突构建**：
  - `publish_release.sh` 合并为单个 GitHub Release（`v1.3.2`），同一 Release 下通过文件名区分对外通用版（`FluxPace-v1.3.2-public-macOS-arm64.zip`）与校内专供版（`FluxPace-v1.3.2-campus-macOS-arm64.zip`）；`build_app.sh` 与发布脚本均改在 `/tmp` 暂存目录内完成组装、签名与压缩，彻底规避 iCloud Drive 扩展属性导致 `codesign` 失败。
- **Spec-Driven Development 远期规划 PRD**：
  - 在仓库新增 [SPEC.md](SPEC.md) 与 [spec/capability-map.md](spec/capability-map.md)，完整沉淀 V1.x 基线规格及 V2/V3 远期规划（含 `intel-mac-compat` 共 11 个模块）。

## [v1.3.1-public / v1.3.1-campus] - 2026-12-10

### Changed
- **品牌更名 `FlowBlock` → `FluxPace`**：
  - 全面重命名 SwiftPM 模块（`FluxPaceCore` / `FluxPace` / `FluxPaceCoreTests`）、App 名称（`FluxPace.app` / `FluxPace-Campus.app`）、Bundle ID（`com.fluxpace.app` / `com.fluxpace.campus`）、SVG 图标资源及 GitHub 仓库（`XuneedCa/FluxPace`）。
- **无痛自动迁移旧版数据与钥匙串凭据**：
  - 首次启动自动检测并迁入旧 `~/Library/Application Support/FlowBlock/`（及 iCloud 云盘 `FlowBlock/`）任务、笔记、课表、校准记录与配置；`KeychainStore` 与 `EventKitCalendarService` 同步兼容读取旧版 API Key 与 `[FlowBlock:` 日历事件标记，确保平滑过渡零丢失。

## [v1.3.0-public / v1.3.0-campus] - 2026-12-10

### Added
- **AI 接口与模型选择全面升级**：
  - OpenAI 兼容接口新增常用域名下拉框（OpenAI 官方、DeepSeek、硅基流动 SiliconFlow、阿里云百炼 DashScope、OpenRouter、智谱 BigModel、Moonshot Kimi、Groq），最后一栏支持「自定义...」。
  - 模型名称改为下拉选择框（各服务商预设模型 + 最后一栏「自定义...」），并新增 **「拉取模型」** 按钮直接查询 `/models` 接口动态加载可用模型。
- **ManageBac 过滤非任务评分项**：
  - 新增 `AcademicWorkType.nonTaskScore`，在本地分类器、AI 网页解析与 `AcademicPlanner` 中自动滤除 `Class Performance`、`Participation`、`Attendance`、`Behavior`、`Term/Overall Grade`、`课堂表现`、`平时分`、`出勤` 等非交付评分项；支持在 ManageBac 页面查看已滤除条目并一键恢复。
- **教务系统课表抓取 + 自定义作业时段 + 晚自习自动纳入**：
  - 主窗口新增 **「课表与时段」** Tab，包含周一～周日可视化周课表网格与「作业可用时段」自定义编辑器（默认包含工作日放学后与晚自习 `18:30–22:00` 及周末时段）。
  - 新增内置教务浏览器（`TimetableWebSheet`）与「粘贴/截图 AI 识别课表」，支持从教务系统表格与同源 `iframe` 中自动提取课程表，并自动将「晚自习 / 自习课 / Study Hall」标为**可写作业时段**。
  - 升级 `SchedulingEngine`：精确按「自定义作业时段 ∪ 自习/晚自习」扣除「正式上课时间（含课间缓冲）+ EventKit 日历日程」排期；并在「今日时间轴」与「多日排期总览」中同步显示当天课程。
- **双版本独立打包（校内专供版 & 对外通用版）+ 共享数据 & iCloud Drive 同步**：
  - `build_app.sh` 支持 `--edition campus | public | all`：
    - 校内专供版（`FlowBlock-Campus.app`，`com.flowblock.campus`）默认预填 `https://sdgj.managebac.cn` 与 `https://student.hyqzedu.com/`（可自由修改，也可一键恢复校内默认）。
    - 对外通用版（`FlowBlock.app`，`com.flowblock.app`）两个域名默认留空。
  - 两版本默认共用 `~/Library/Application Support/FlowBlock/` 同一份数据；并在设置中新增 **「开启 iCloud Drive 同步」**，将数据实时保存至 iCloud 云盘 `FlowBlock` 目录并导出可读快照 `ScheduleOverview.md` 供手机随时查看与后续移动端衔接。

## [v1.2.0] - 2026-12-10

### Added
- **AI 驱动的 ManageBac 网页内容理解**：
  - 升级内置网页浏览器（`ManageBacWebSheet`），在自动探测 `.ics` 订阅链接的同时，支持直接抽取渲染后的完整页面文本（含同源 `iframe`）与视口截图，调用 **Gemini 多模态 / OpenAI 兼容接口 / 本地 Ollama** 精准识别页面上的作业、考试与截止日期。
  - 若配置的 OpenAI 兼容或 Ollama 模型不支持图像输入，自动降级为纯文本重试；未配置 API Key 或离线时回退至本地 `ManageBacTextFallbackParser` 规则提取并给出明确引导。
  - 新增抓取结果确认侧边栏（支持逐项勾选、修改学术任务类型并一键导入排期）及「Tasks 页 / Calendar 页」快捷跳转。
  - 新增 **「粘贴网页/截图 AI 提取」** 独立入口，方便直接复制 Safari/Chrome 已登录页面内容或截图进行提取。
- **使用设计稿 SVG 生成应用图标与菜单栏图标**：
  - `build_app.sh` 现直接渲染 `assets/flowblock-icon.svg` 生成多分辨率 `AppIcon.icns`，并渲染 `assets/flowblock-menubar.svg` 为菜单栏 Template 图标（`MenuBarIcon.png`）。
- **新增 `CHANGELOG.md`** 记录版本演进历史。

## [v1.1.0] - 2026-12-10

### Added
- **主窗口 + 菜单栏双形态桌面应用**：
  - 切换为标准 macOS 桌面应用（`LSUIElement = false`，Dock 图标常驻），启动即打开 `1140×740` 主看板，并支持 `⌘N` / `⌘⇧R` / `⌘⇧M` 菜单栏快捷键。
  - 「日程排期」新增 **「今日时间轴 | 多日排期总览」** 切换，直观查看未来 14 天排期分布。
- **ManageBac 自动拉取 DDL 与智能跨天拆解**：
  - 实现 RFC 5545 `ICSParser` 与 `ManageBacService`，支持 `.ics` / `webcal://` 自动订阅同步、本地 `.ics` 导入与内置 `WKWebView` 登录入口。
  - 实现 `AcademicPlanner` 与 `SchedulingEngine` 跨天分散约束：Exam / Quiz 自动规划考前多天间隔复习；Project / Essay / Presentation / Lab Report / IA / EE 自动规划较长总工时并强制分散到不同日期执行，绝不挤在同一天。

## [v1.0.0] - 2026-12-10

### Added
- **零摩擦全局捕获（`⌥ Space`）**：悬浮速记面板支持文字、剪贴板图文一键粘贴、图片拖入、Vision 本地 OCR 与 AI 多模态解析；任务自动拆解微步骤，笔记自动导出为 YAML Frontmatter Markdown（支持 Obsidian 目录）。
- **EventKit 原生系统日历联动**：自动读取已有日程避让空闲缝隙，并将时间块写回 `FlowBlock` 专用日历。
- **菜单栏防拖延驾驶舱**：等宽倒计时、微步骤勾选、开始/暂停/完成/`+15m`/拖延重排。
- **自适应耗时学习引擎与 Swift Charts 洞察**：基于 Bayesian 收缩 + EWMA 指数加权动态学习各分类偏差系数与时段专注效率分。
