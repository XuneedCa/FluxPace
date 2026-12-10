import Foundation

public enum CalibrationConfidence: String, Sendable, Codable {
    case low
    case medium
    case high

    public var displayName: String {
        switch self {
        case .low: return "样本较少"
        case .medium: return "中等可信"
        case .high: return "高可信"
        }
    }
}

public struct CategoryCalibration: Identifiable, Sendable, Hashable {
    public var id: TaskCategory { category }
    public let category: TaskCategory
    public let multiplier: Double
    public let sampleCount: Int
    public let averageActualMinutes: Double
    public let averageRawMinutes: Double
    public let averageReschedules: Double
    public let confidence: CalibrationConfidence

    public init(
        category: TaskCategory,
        multiplier: Double,
        sampleCount: Int,
        averageActualMinutes: Double,
        averageRawMinutes: Double,
        averageReschedules: Double,
        confidence: CalibrationConfidence
    ) {
        self.category = category
        self.multiplier = multiplier
        self.sampleCount = sampleCount
        self.averageActualMinutes = averageActualMinutes
        self.averageRawMinutes = averageRawMinutes
        self.averageReschedules = averageReschedules
        self.confidence = confidence
    }
}

public struct TimeBucketEfficiency: Identifiable, Sendable, Hashable {
    public var id: TimeBucket { bucket }
    public let bucket: TimeBucket
    public let durationMultiplier: Double
    public let onTimeRate: Double
    public let procrastinationRate: Double
    public let efficiencyScore: Double
    public let sampleCount: Int

    public init(
        bucket: TimeBucket,
        durationMultiplier: Double,
        onTimeRate: Double,
        procrastinationRate: Double,
        efficiencyScore: Double,
        sampleCount: Int
    ) {
        self.bucket = bucket
        self.durationMultiplier = durationMultiplier
        self.onTimeRate = onTimeRate
        self.procrastinationRate = procrastinationRate
        self.efficiencyScore = efficiencyScore
        self.sampleCount = sampleCount
    }
}

public struct CalibrationSnapshot: Sendable, Hashable {
    public let globalMultiplier: Double
    public let categoryCalibrations: [TaskCategory: CategoryCalibration]
    public let bucketEfficiencies: [TimeBucket: TimeBucketEfficiency]
    public let bestDeepWorkBucket: TimeBucket?
    public let procrastinationDangerBucket: TimeBucket?
    public let totalCompletedCount: Int
    public let averageAccuracyPercent: Double
    public let promptSummary: String
    public let insights: [String]

    public init(
        globalMultiplier: Double,
        categoryCalibrations: [TaskCategory: CategoryCalibration],
        bucketEfficiencies: [TimeBucket: TimeBucketEfficiency],
        bestDeepWorkBucket: TimeBucket?,
        procrastinationDangerBucket: TimeBucket?,
        totalCompletedCount: Int,
        averageAccuracyPercent: Double,
        promptSummary: String,
        insights: [String]
    ) {
        self.globalMultiplier = globalMultiplier
        self.categoryCalibrations = categoryCalibrations
        self.bucketEfficiencies = bucketEfficiencies
        self.bestDeepWorkBucket = bestDeepWorkBucket
        self.procrastinationDangerBucket = procrastinationDangerBucket
        self.totalCompletedCount = totalCompletedCount
        self.averageAccuracyPercent = averageAccuracyPercent
        self.promptSummary = promptSummary
        self.insights = insights
    }

    public static let empty = AdaptiveEstimator.analyze(records: [])
}

/// Pure, deterministic Bayesian-shrunk EWMA calibration engine.
public enum AdaptiveEstimator {
    private static let ewmaDecay: Double = 0.88
    private static let priorWeight: Double = 2.0
    private static let minRatioClamp: Double = 0.35
    private static let maxRatioClamp: Double = 3.0
    private static let minMultiplier: Double = 0.6
    private static let maxMultiplier: Double = 2.2

    public static func analyze(records: [CompletionRecord]) -> CalibrationSnapshot {
        let sorted = records.sorted { $0.completedAt < $1.completedAt }
        let globalMultiplier = computeShrunkMultiplier(records: sorted)

        var categoryCalibrations: [TaskCategory: CategoryCalibration] = [:]
        for category in TaskCategory.allCases {
            let catRecords = sorted.filter { $0.category == category }
            let mult = computeShrunkMultiplier(records: catRecords, priorMean: globalMultiplier)
            let count = catRecords.count
            let avgActual = count > 0 ? catRecords.map { Double($0.actualMinutes) }.reduce(0, +) / Double(count) : 0
            let avgRaw = count > 0 ? catRecords.map { Double($0.rawEstimatedMinutes) }.reduce(0, +) / Double(count) : 0
            let avgResched = count > 0 ? catRecords.map { Double($0.rescheduleCount) }.reduce(0, +) / Double(count) : 0

            categoryCalibrations[category] = CategoryCalibration(
                category: category,
                multiplier: mult,
                sampleCount: count,
                averageActualMinutes: avgActual,
                averageRawMinutes: avgRaw,
                averageReschedules: avgResched,
                confidence: confidence(for: count)
            )
        }

        var bucketEfficiencies: [TimeBucket: TimeBucketEfficiency] = [:]
        for bucket in TimeBucket.allCases {
            let bucketRecords = sorted.filter { $0.timeBucket == bucket }
            let count = bucketRecords.count
            if count == 0 {
                let defaultScore = defaultBaselineScore(for: bucket)
                bucketEfficiencies[bucket] = TimeBucketEfficiency(
                    bucket: bucket,
                    durationMultiplier: 1.0,
                    onTimeRate: 1.0,
                    procrastinationRate: 0.0,
                    efficiencyScore: defaultScore,
                    sampleCount: 0
                )
            } else {
                let mult = computeShrunkMultiplier(records: bucketRecords, priorMean: 1.0)
                let onTimeCount = bucketRecords.filter { $0.actualMinutes <= Int(Double($0.calibratedEstimatedMinutes) * 1.15) }.count
                let onTimeRate = Double(onTimeCount) / Double(count)
                let procrastinatedCount = bucketRecords.filter { $0.rescheduleCount > 0 }.count
                let procrastinationRate = Double(procrastinatedCount) / Double(count)

                let speedComponent = clamp(1.0 / mult, min: 0.45, max: 1.35) / 1.35 * 50.0
                let onTimeComponent = onTimeRate * 30.0
                let antiProcrastinationComponent = (1.0 - procrastinationRate) * 20.0
                let score = clamp(speedComponent + onTimeComponent + antiProcrastinationComponent, min: 15.0, max: 100.0)

                bucketEfficiencies[bucket] = TimeBucketEfficiency(
                    bucket: bucket,
                    durationMultiplier: mult,
                    onTimeRate: onTimeRate,
                    procrastinationRate: procrastinationRate,
                    efficiencyScore: score,
                    sampleCount: count
                )
            }
        }

        let workBuckets: [TimeBucket] = [.morning, .midday, .afternoon, .evening, .lateNight]
        let observedBuckets = workBuckets.compactMap { bucket -> TimeBucketEfficiency? in
            guard let eff = bucketEfficiencies[bucket], eff.sampleCount > 0 else { return nil }
            return eff
        }

        let bestDeepWorkBucket: TimeBucket?
        if !observedBuckets.isEmpty {
            bestDeepWorkBucket = observedBuckets.max { $0.efficiencyScore < $1.efficiencyScore }?.bucket
        } else {
            bestDeepWorkBucket = .morning
        }

        let procrastinationDangerBucket = observedBuckets
            .filter { $0.procrastinationRate >= 0.25 || $0.durationMultiplier >= 1.2 }
            .min { $0.efficiencyScore < $1.efficiencyScore }?
            .bucket

        let averageAccuracyPercent: Double
        if sorted.isEmpty {
            averageAccuracyPercent = 100.0
        } else {
            let accuracies = sorted.map { record -> Double in
                let est = Double(max(5, record.calibratedEstimatedMinutes))
                let act = Double(max(1, record.actualMinutes))
                let err = abs(act - est) / max(est, act)
                return clamp((1.0 - err) * 100.0, min: 0.0, max: 100.0)
            }
            averageAccuracyPercent = accuracies.reduce(0, +) / Double(accuracies.count)
        }

        let insights = buildInsights(
            sorted: sorted,
            globalMultiplier: globalMultiplier,
            categoryCalibrations: categoryCalibrations,
            bucketEfficiencies: bucketEfficiencies,
            bestDeepWorkBucket: bestDeepWorkBucket,
            procrastinationDangerBucket: procrastinationDangerBucket
        )

        let promptSummary = buildPromptSummary(
            totalCount: sorted.count,
            globalMultiplier: globalMultiplier,
            categoryCalibrations: categoryCalibrations,
            bestDeepWorkBucket: bestDeepWorkBucket,
            procrastinationDangerBucket: procrastinationDangerBucket
        )

        return CalibrationSnapshot(
            globalMultiplier: globalMultiplier,
            categoryCalibrations: categoryCalibrations,
            bucketEfficiencies: bucketEfficiencies,
            bestDeepWorkBucket: bestDeepWorkBucket,
            procrastinationDangerBucket: procrastinationDangerBucket,
            totalCompletedCount: sorted.count,
            averageAccuracyPercent: averageAccuracyPercent,
            promptSummary: promptSummary,
            insights: insights
        )
    }

    public static func calibratedDuration(
        rawMinutes: Int,
        category: TaskCategory,
        bucket: TimeBucket?,
        snapshot: CalibrationSnapshot
    ) -> Int {
        let baseRaw = Double(max(10, rawMinutes))
        let catMultiplier = snapshot.categoryCalibrations[category]?.multiplier ?? snapshot.globalMultiplier

        let bucketFactor: Double
        if let bucket, let eff = snapshot.bucketEfficiencies[bucket], eff.sampleCount > 0 {
            bucketFactor = 0.5 + 0.5 * eff.durationMultiplier
        } else {
            bucketFactor = 1.0
        }

        let scaled = baseRaw * catMultiplier * bucketFactor
        let rounded = Int((scaled / 5.0).rounded() * 5.0)
        return max(10, rounded)
    }

    // MARK: - Private Helpers

    private static func computeShrunkMultiplier(
        records: [CompletionRecord],
        priorMean: Double = 1.0
    ) -> Double {
        guard !records.isEmpty else { return priorMean }
        let n = records.count
        var weightedSum = 0.0
        var totalWeight = 0.0

        for (index, record) in records.enumerated() {
            let age = n - 1 - index
            let weight = pow(ewmaDecay, Double(age))
            let ratio = clamp(record.overrunRatio, min: minRatioClamp, max: maxRatioClamp)
            weightedSum += weight * ratio
            totalWeight += weight
        }

        let shrunk = (priorWeight * priorMean + weightedSum) / (priorWeight + totalWeight)
        return clamp(shrunk, min: minMultiplier, max: maxMultiplier)
    }

    private static func confidence(for sampleCount: Int) -> CalibrationConfidence {
        switch sampleCount {
        case 0..<3: return .low
        case 3..<8: return .medium
        default: return .high
        }
    }

    private static func defaultBaselineScore(for bucket: TimeBucket) -> Double {
        switch bucket {
        case .morning: return 84.0
        case .evening: return 74.0
        case .afternoon: return 68.0
        case .midday: return 60.0
        case .lateNight: return 50.0
        }
    }

    private static func buildInsights(
        sorted: [CompletionRecord],
        globalMultiplier: Double,
        categoryCalibrations: [TaskCategory: CategoryCalibration],
        bucketEfficiencies: [TimeBucket: TimeBucketEfficiency],
        bestDeepWorkBucket: TimeBucket?,
        procrastinationDangerBucket: TimeBucket?
    ) -> [String] {
        guard !sorted.isEmpty else {
            return [
                "尚未积累完成记录。每次完成任务后，FlowBlock 会自动学习你的实际耗时偏差与高效时段。"
            ]
        }

        var lines: [String] = []
        if globalMultiplier >= 1.12 {
            lines.append(String(format: "整体倾向乐观估算：实际耗时平均约为预估的 %.2f×，系统已自动为你预留缓冲。", globalMultiplier))
        } else if globalMultiplier <= 0.9 {
            lines.append(String(format: "整体推进比预期更快（%.2f×），排期引擎已适度收紧后续预留时长。", globalMultiplier))
        } else {
            lines.append(String(format: "时间感知较稳定（全局系数 %.2f×），估算与实际基本贴合。", globalMultiplier))
        }

        let activeCategories = categoryCalibrations.values
            .filter { $0.sampleCount >= 2 }
            .sorted { abs($0.multiplier - 1.0) > abs($1.multiplier - 1.0) }
        if let topCat = activeCategories.first, abs(topCat.multiplier - 1.0) >= 0.08 {
            lines.append(String(format: "「%@」类任务校准系数为 %.2f×（平均实际 %.0f 分钟，样本 %d 次）。", topCat.category.displayName, topCat.multiplier, topCat.averageActualMinutes, topCat.sampleCount))
        }

        if let best = bestDeepWorkBucket, let eff = bucketEfficiencies[best], eff.sampleCount > 0 {
            lines.append(String(format: "你的黄金专注时段在%@（效率分 %.0f，准时率 %.0f%%），深度任务将优先排入此时段。", best.displayName, eff.efficiencyScore, eff.onTimeRate * 100))
        }

        if let danger = procrastinationDangerBucket, let eff = bucketEfficiencies[danger] {
            lines.append(String(format: "%@ 易出现拖延重排（重排率 %.0f%%），建议此时段只安排轻松杂务或拆小步骤。", danger.displayName, eff.procrastinationRate * 100))
        }

        return lines
    }

    private static func buildPromptSummary(
        totalCount: Int,
        globalMultiplier: Double,
        categoryCalibrations: [TaskCategory: CategoryCalibration],
        bestDeepWorkBucket: TimeBucket?,
        procrastinationDangerBucket: TimeBucket?
    ) -> String {
        guard totalCount > 0 else {
            return "暂无历史完成数据，请按常规合理时长估算，并把任务拆解为容易起步的小步骤。"
        }

        let catNotes = categoryCalibrations.values
            .filter { $0.sampleCount > 0 }
            .sorted { $0.sampleCount > $1.sampleCount }
            .prefix(4)
            .map { String(format: "%@:%.2fx(%d次)", $0.category.displayName, $0.multiplier, $0.sampleCount) }
            .joined(separator: ", ")

        var parts = [
            String(format: "已完成%d个任务，全局耗时系数%.2fx", totalCount, globalMultiplier)
        ]
        if !catNotes.isEmpty {
            parts.append("分类系数[\(catNotes)]")
        }
        if let best = bestDeepWorkBucket {
            parts.append("最佳专注时段:\(best.displayName)")
        }
        if let danger = procrastinationDangerBucket {
            parts.append("高拖延风险时段:\(danger.displayName)")
        }
        return parts.joined(separator: "；")
    }

    private static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.max(lower, Swift.min(upper, value))
    }
}
