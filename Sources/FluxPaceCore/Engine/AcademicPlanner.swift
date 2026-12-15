import Foundation

public enum AcademicPlanner {
    private enum DeliverableSubtype {
        case labReport
        case essay
        case presentation
        case project
    }

    /// Generates single or multi-day distributed `FlowTask` sessions for a ManageBac item.
    public static func generateTasks(
        for item: ManageBacItem,
        calibration: CalibrationSnapshot,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [FlowTask] {
        switch item.workType {
        case .generalEvent, .nonTaskScore:
            return []
        case .homework:
            return [buildHomeworkTask(for: item, calibration: calibration)]
        case .examOrQuiz:
            return buildExamReviewTasks(for: item, calibration: calibration, now: now, calendar: calendar)
        case .majorDeliverable:
            return buildMajorDeliverableTasks(for: item, calibration: calibration, now: now, calendar: calendar)
        }
    }

    // MARK: - Exam / Quiz Spaced Review

    private static func buildExamReviewTasks(
        for item: ManageBacItem,
        calibration: CalibrationSnapshot,
        now: Date,
        calendar: Calendar
    ) -> [FlowTask] {
        let today = calendar.startOfDay(for: now)
        let dueDay = calendar.startOfDay(for: item.dueDate)
        let daysUntilDue = max(0, calendar.dateComponents([.day], from: today, to: dueDay).day ?? 0)

        let lower = (item.title + " " + item.details).lowercased()
        let isQuiz = (lower.contains("quiz") || lower.contains("小测") || lower.contains("测验") || lower.contains("听写") || lower.contains("vocab"))
            && !(lower.contains("exam") || lower.contains("midterm") || lower.contains("final") || lower.contains("mock") || lower.contains("期中") || lower.contains("期末") || lower.contains("模考"))

        let templates: [(phaseTitle: String, minutes: Int, steps: [String])]
        if isQuiz {
            templates = [
                ("梳理核心知识点与公式例题", 35, ["通读课堂笔记与重点概念", "整理高频公式/词汇清单", "完成 5 道基础巩固题"]),
                ("易错题排查与快速自测", 35, ["闭卷做一套限时小测", "标记错题并重做一遍", "提炼 3 条考前易混点"]),
                ("考前轻量巩固与速览", 25, ["过一遍错题本", "默写关键概念确保熟练"])
            ]
        } else {
            templates = [
                ("梳理考纲与知识框架", 45, ["对照考纲列出章节清单", "标出薄弱章节与核心定理", "整理一页纸复习提纲"]),
                ("专题刷题与薄弱点突破", 50, ["集中攻克最弱的 2 个专题", "对照评分标准修正答题步骤", "记录典型解题套路"]),
                ("限时真题模拟自测", 50, ["按真实考试节奏计时做套题", "批改打分并统计失分模块", "总结时间分配策略"]),
                ("错题复盘与考前速览", 35, ["重做近 3 天错题", "速览核心公式与答题模板", "提前准备考试用具"])
            ]
        }

        // Exams/quizzes should finish reviewing BEFORE the exam day whenever possible.
        let lastReviewDayOffset = daysUntilDue >= 2 ? (daysUntilDue - 1) : 0
        let availableReviewDays = lastReviewDayOffset + 1
        let sessionCount = max(1, min(templates.count, availableReviewDays))
        let chosenTemplates = selectTemplates(from: templates, count: sessionCount)
        let dayOffsets = distributeDayOffsets(count: sessionCount, maxDayOffset: lastReviewDayOffset)

        let groupID = UUID()
        let priority: TaskPriority = daysUntilDue <= 3 ? .urgent : .high
        let prefix = isQuiz ? "小测复习" : "考试复习"

        return chosenTemplates.enumerated().map { idx, tpl in
            let targetDay = calendar.date(byAdding: .day, value: dayOffsets[idx], to: today) ?? today
            let calibrated = AdaptiveEstimator.calibratedDuration(
                rawMinutes: tpl.minutes,
                category: .learning,
                bucket: nil,
                snapshot: calibration
            )
            let steps = tpl.steps.map { MicroStep(title: $0, estimatedMinutes: max(5, calibrated / max(1, tpl.steps.count))) }

            return FlowTask(
                title: "[\(item.subject)] \(prefix) \(idx + 1)/\(sessionCount) · \(tpl.phaseTitle) — \(item.title)",
                notes: item.details,
                category: .learning,
                priority: priority,
                energyLevel: idx == sessionCount - 1 && sessionCount >= 3 ? .medium : .deep,
                rawEstimatedMinutes: tpl.minutes,
                calibratedMinutes: calibrated,
                microSteps: steps,
                status: .inbox,
                deadline: item.dueDate,
                externalSourceID: item.externalUID,
                subject: item.subject,
                academicWorkType: .examOrQuiz,
                parentGroupID: groupID,
                sessionIndex: idx + 1,
                totalSessions: sessionCount,
                targetDay: targetDay,
                mustSpreadAcrossDistinctDays: true,
                isSampleData: item.source == .sample
            )
        }
    }

    // MARK: - Projects / Essays / Presentations / Lab Reports (Never Crammed Into One Day)

    private static func buildMajorDeliverableTasks(
        for item: ManageBacItem,
        calibration: CalibrationSnapshot,
        now: Date,
        calendar: Calendar
    ) -> [FlowTask] {
        let today = calendar.startOfDay(for: now)
        let dueDay = calendar.startOfDay(for: item.dueDate)
        let daysUntilDue = max(0, calendar.dateComponents([.day], from: today, to: dueDay).day ?? 0)

        let lower = (item.title + " " + item.details).lowercased()
        let subtype = detectDeliverableSubtype(lower)
        let isHeavy = lower.contains("project") || lower.contains("internal assessment") || lower.contains("extended essay")
            || lower.contains("research paper") || lower.contains("项目") || lower.contains("课题")
            || containsWord("ia", in: lower) || containsWord("ee", in: lower) || containsWord("tok", in: lower)

        let rawTemplates = templatesForDeliverable(subtype, isHeavy: isHeavy)
        let lastWorkDayOffset = daysUntilDue >= rawTemplates.count + 1 ? (daysUntilDue - 1) : daysUntilDue
        let availableDays = lastWorkDayOffset + 1
        let sessionCount = max(1, min(rawTemplates.count, availableDays))
        let chosenTemplates = selectTemplates(from: rawTemplates, count: sessionCount)
        let dayOffsets = distributeDayOffsets(count: sessionCount, maxDayOffset: lastWorkDayOffset)

        let groupID = UUID()
        let priority: TaskPriority = daysUntilDue <= 4 ? .high : .normal
        let taskCategory = categoryForDeliverable(subtype, lower: lower)

        return chosenTemplates.enumerated().map { idx, tpl in
            let targetDay = calendar.date(byAdding: .day, value: dayOffsets[idx], to: today) ?? today
            let calibrated = AdaptiveEstimator.calibratedDuration(
                rawMinutes: tpl.minutes,
                category: taskCategory,
                bucket: nil,
                snapshot: calibration
            )
            let steps = tpl.steps.map { MicroStep(title: $0, estimatedMinutes: max(5, calibrated / max(1, tpl.steps.count))) }

            return FlowTask(
                title: "[\(item.subject)] 阶段 \(idx + 1)/\(sessionCount) · \(tpl.phaseTitle) — \(item.title)",
                notes: item.details,
                category: taskCategory,
                priority: priority,
                energyLevel: idx == sessionCount - 1 ? .medium : .deep,
                rawEstimatedMinutes: tpl.minutes,
                calibratedMinutes: calibrated,
                microSteps: steps,
                status: .inbox,
                deadline: item.dueDate,
                externalSourceID: item.externalUID,
                subject: item.subject,
                academicWorkType: .majorDeliverable,
                parentGroupID: groupID,
                sessionIndex: idx + 1,
                totalSessions: sessionCount,
                targetDay: targetDay,
                mustSpreadAcrossDistinctDays: true,
                isSampleData: item.source == .sample
            )
        }
    }

    private static func buildHomeworkTask(
        for item: ManageBacItem,
        calibration: CalibrationSnapshot
    ) -> FlowTask {
        let calibrated = AdaptiveEstimator.calibratedDuration(
            rawMinutes: 35,
            category: .learning,
            bucket: nil,
            snapshot: calibration
        )
        return FlowTask(
            title: "[\(item.subject)] \(item.title)",
            notes: item.details,
            category: .learning,
            priority: .normal,
            energyLevel: .medium,
            rawEstimatedMinutes: 35,
            calibratedMinutes: calibrated,
            microSteps: [
                MicroStep(title: "阅读题目与评分要求", estimatedMinutes: 5),
                MicroStep(title: "完成主体解答", estimatedMinutes: max(15, calibrated - 10)),
                MicroStep(title: "检查格式并提交 ManageBac", estimatedMinutes: 5)
            ],
            status: .inbox,
            deadline: item.dueDate,
            externalSourceID: item.externalUID,
            subject: item.subject,
            academicWorkType: .homework,
            mustSpreadAcrossDistinctDays: false,
            isSampleData: item.source == .sample
        )
    }

    // MARK: - Helpers

    private static func detectDeliverableSubtype(_ lower: String) -> DeliverableSubtype {
        if lower.contains("lab") || lower.contains("experiment") || lower.contains("实验") {
            return .labReport
        }
        if lower.contains("presentation") || lower.contains("speech") || lower.contains("oral") || lower.contains("slide") || lower.contains("展示") || lower.contains("演讲") {
            return .presentation
        }
        if lower.contains("essay") || lower.contains("paper") || lower.contains("thesis") || lower.contains("论文") || containsWord("ee", in: lower) || containsWord("tok", in: lower) {
            return .essay
        }
        return .project
    }

    private static func categoryForDeliverable(_ subtype: DeliverableSubtype, lower: String) -> TaskCategory {
        switch subtype {
        case .labReport, .essay:
            return .writing
        case .presentation:
            return .design
        case .project:
            if lower.contains("code") || lower.contains("prototype") || lower.contains("software") || lower.contains("computer") || lower.contains("开发") {
                return .coding
            }
            return .writing
        }
    }

    private static func templatesForDeliverable(_ subtype: DeliverableSubtype, isHeavy: Bool) -> [(phaseTitle: String, minutes: Int, steps: [String])] {
        switch subtype {
        case .labReport:
            return [
                ("整理实验数据与误差分析", 45, ["汇总原始数据表", "计算均值/不确定度并作图", "写出变量控制说明"]),
                ("撰写理论背景与方法论", 60, ["明确研究问题与假设", "补全实验器材与步骤细节", "说明安全与伦理考量"]),
                ("分析结论与误差评估", 50, ["结合图像解释物理/化学趋势", "分析系统误差与改进方案", "完成参考文献标注"]),
                ("图表排版与 Rubric 终检", 35, ["检查有效数字与单位格式", "核对 Rubric 每一条得分点", "导出 PDF 提交"])
            ]
        case .essay:
            let base: [(String, Int, [String])] = [
                ("文献精读与核心论点(Thesis)构建", 45, ["拆解题目关键词与评分要求", "筛选 3-5 条关键论据/引文", "写出完整段落提纲"]),
                ("主体段落初稿推进", 60, ["先写主体论证段不抠词句", "确保每段紧扣论点与证据", "标注待补充的引用位置"]),
                ("深化反驳与逻辑衔接", 50, ["补充反方视角或局限性讨论", "优化段落过渡句与学术用词", "撰写引言与结论段"]),
                ("引用格式校对与润色提交", 35, ["检查字数与 MLA/APA 引用格式", "通读纠错并降重润色", "上传 ManageBac"])
            ]
            if isHeavy {
                return [base[0], base[1], ("拓展案例与结构重构", 55, ["检查论据深度是否达标", "补强薄弱章节的分析"]), base[2], base[3]]
            }
            return base
        case .presentation:
            return [
                ("确定叙事结构与核心信息", 40, ["明确受众与时长分配", "写出 3-5 页核心叙事提纲", "搜集关键论据与案例"]),
                ("制作幻灯片与视觉图表", 60, ["搭建干净高对比度页面", "将大段文字拆成核心要点与图表", "准备引用标注"]),
                ("撰写讲稿与 Q&A 预案", 45, ["为每页写口语化提示词", "准备 3 个老师最可能追问的问题", "核对总时长"]),
                ("计时演练与节奏微调", 35, ["完整掐表试讲 2 遍", "精简超时页面的冗余内容", "导出备用 PDF"])
            ]
        case .project:
            if isHeavy {
                return [
                    ("拆解需求与里程碑规划", 45, ["通读评分标准(Criteria)拆解目标", "确定技术/研究方案", "搭好项目骨架与素材目录"]),
                    ("核心模块推进（前半程）", 60, ["完成第 1 个核心交付物", "记录关键过程截图/日志", "验证基础功能或方法可行"]),
                    ("核心模块推进（后半程）", 60, ["完成剩余核心模块实现", "解决边界情况与难点", "整理中期成果"]),
                    ("测试验证与文档撰写", 50, ["运行全面验证与测试", "撰写说明/反思报告主体", "补齐过程证据"]),
                    ("整体打磨与最终打包提交", 35, ["对照 Rubric 逐项打勾", "整理附件格式与命名", "提交 ManageBac"])
                ]
            }
            return [
                ("拆解任务要求与方案设计", 45, ["确认交付形式与截止要求", "列出结构/模块清单", "准备基础素材"]),
                ("主体制作与核心推进", 60, ["专注完成 60% 主体工作", "保留过程记录"]),
                ("完善细节与补充说明", 50, ["完成剩余 40% 内容", "检查逻辑完整性与视觉规范"]),
                ("终稿自检与提交", 35, ["对照评分标准检查遗漏", "导出并提交"])
            ]
        }
    }

    private static func selectTemplates(
        from templates: [(phaseTitle: String, minutes: Int, steps: [String])],
        count: Int
    ) -> [(phaseTitle: String, minutes: Int, steps: [String])] {
        guard count < templates.count else { return templates }
        if count == 1 {
            let totalMinutes = min(90, templates.map(\.minutes).reduce(0, +))
            return [(
                "集中推进并完成交付",
                totalMinutes,
                templates.flatMap { $0.steps.prefix(1) }
            )]
        }
        return Array(templates.prefix(count - 1)) + [templates.last!]
    }

    /// Distributes `count` sessions as evenly as possible across `[0 ... maxDayOffset]` on strictly distinct days.
    public static func distributeDayOffsets(count: Int, maxDayOffset: Int) -> [Int] {
        guard count > 1 else { return [0] }
        let safeMax = max(count - 1, maxDayOffset)
        return (0..<count).map { idx in
            let ratio = Double(idx) / Double(count - 1)
            return Int((ratio * Double(safeMax)).rounded())
        }
    }

    private static func containsWord(_ word: String, in text: String) -> Bool {
        let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}\\p{N}])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return false
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, range: range) != nil
    }
}
