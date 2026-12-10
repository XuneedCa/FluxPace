<p align="center">
  <img src="assets/flowblock-icon.svg" width="128" height="128" alt="FlowBlock Icon" />
</p>

<h1 align="center">FlowBlock</h1>

<p align="center">
  原生 macOS 主窗口 + 菜单栏双形态 AI 任务、ManageBac DDL 规划与自适应防拖延排期 App（Swift / SwiftUI / AppKit / EventKit / WebKit）
</p>

## 核心功能

1. **主窗口 + 菜单栏双驾驶舱**
   - 启动即打开完整主看板（日程排期、ManageBac DDL、任务池、碎片笔记、自适应洞察），同时常驻顶部菜单栏实时倒计时。
   - **「今日时间轴」+「多日排期总览」** 双视图，未来 14 天的任务块与日历日程一目了然。

2. **ManageBac 自动拉取 DDL & 跨天分散规划**
   - 支持 **ManageBac iCal (`.ics` / `webcal://`) 订阅自动拉取**、**内置网页登录 + AI 网页内容理解（文本 + 页面截图多模态）**，以及 **粘贴网页/截图提取** 和本地 `.ics` 导入。
   - **自动滤除评分项**：自动过滤 `Class Performance`、`Participation`、`Attendance`、`课堂表现` 等非任务打分项。
   - **Exam / Quiz 考试测验**：自动在考试日之前生成多天间隔复习时间块（梳理解题框架 → 专题突破 → 限时模拟 → 错题速览）。
   - **Project / Essay / Presentation / Lab Report / IA / EE**：自动估算较长总工时，拆分为 3～5 个阶段里程碑，并由排期引擎强制分散到不同日期执行，**绝不把大作业挤到同一天**。

3. **教务系统课表 + 自定义作业时段 + 晚自习**
   - 支持登录教务系统由 AI 自动识别周课表，自动将 **晚自习 / 自习课** 纳入可写作业时间，同时在排期时严格避开正式上课时间。

4. **多设备数据共享与 iCloud Drive 同步**
   - 校内版与对外通用版共用同一份本地数据，并支持在「设置 > 数据与 iCloud」一键开启 iCloud 云盘同步（附带 `ScheduleOverview.md` 手机可读快照）。

> 版本更新记录详见 [CHANGELOG.md](CHANGELOG.md)。

3. **零摩擦全局捕获 (`⌥ Space` / `⌘ N`)**
   - 随时按全局快捷键呼出悬浮速记窗，支持输入文字、**一键粘贴剪贴板（文字/截图）**、拖入图片。
   - 内置本地 Vision OCR + 多模态 AI 理解（支持 **Gemini API**、**OpenAI 兼容接口**、**本地 Ollama**，也支持零配置纯离线规则解析）。
   - **行动任务**：自动拆解成 2～4 个降低启动阻力的微步骤、评估优先级与精力类型，并结合历史校准系数估算耗时。
   - **碎片笔记 (MemoDrop)**：自动分类为灵感 / 消费 / 书影音 / 摘录 / 随记，提取标签与金额，并自动导出为带 YAML Frontmatter 的本地 Markdown 文件（可直接指向 Obsidian Vault 收件箱）。

2. **自动时间块排期 + macOS 系统日历联动 (`EventKit`)**
   - 自动读取你系统日历中的已有日程与工作时段空闲缝隙（自动避开午休与全天事件）。
   - 深度专注任务优先匹配你的高效率黄金时段；轻松杂务自动填补碎片缝隙。
   - 排好的时间块自动写回系统日历专用日历 `FlowBlock`，Mac / iPhone 日历同步可见。

3. **菜单栏防拖延驾驶舱 & 一键重排**
   - 顶部菜单栏实时显示当前正在专注的任务与等宽倒计时（`.monospacedDigit()`）。
   - 支持 **开始 / 暂停 / 完成 / +15m 延长 / 拖延重排**。
   - 遇到突发打断或不想现在做，点一下「拖延重排」或「重排今日剩余任务」，引擎即刻以当前时间为起点重排后续空白时段。

4. **自适应耗时校准与洞察 (Swift Charts)**
   - 每次完成任务后记录「原始预估 vs 实际耗时」、任务分类、执行时段与重排次数。
   - 采用 **Bayesian 收缩 + EWMA 指数加权** 计算你的分类时间系数与各时段专注效率分。
   - 主看板提供 3 组 Swift Charts 可视化图表与个性化防拖延建议，并支持剔除“忘记关计时”的异常样本。

## 快速构建与运行

```bash
# 运行单元测试
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test --disable-sandbox -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing --filter FlowBlockCoreTests

# 构建两个版本（校内专供版 FlowBlock-Campus.app + 对外通用版 FlowBlock.app）
bash scripts/build_app.sh --edition all

# 或单独构建校内专供版 / 对外通用版
bash scripts/build_app.sh --edition campus
bash scripts/build_app.sh --edition public

# 启动应用
open build/FlowBlock-Campus.app   # 校内专供版
open build/FlowBlock.app          # 对外通用版
```

> **注**：当前 macOS 27.2 Command Line Tools 下若未安装完整 Xcode.app，构建脚本会自动选用同机附带的 `MacOSX26.5.sdk` 以确保 SwiftUI 正常编译。
