import Foundation
import Testing
@testable import FlowBlockCore

@Suite("AdaptiveEstimator Tests")
struct AdaptiveEstimatorTests {
    @Test("Zero records produces baseline 1.0x multiplier and non-empty prompt")
    func baselineEmptyRecords() {
        let snapshot = AdaptiveEstimator.analyze(records: [])
        #expect(abs(snapshot.globalMultiplier - 1.0) < 0.001)
        #expect(snapshot.totalCompletedCount == 0)
        #expect(snapshot.bestDeepWorkBucket == .morning)
        #expect(!snapshot.promptSummary.isEmpty)
        #expect(!snapshot.insights.isEmpty)
    }

    @Test("Bayesian shrinkage prevents a single outlier from swinging multiplier excessively")
    func bayesianShrinkageOnSingleOutlier() {
        let record = CompletionRecord(
            taskID: UUID(),
            title: "突发排查",
            category: .coding,
            energyLevel: .deep,
            timeBucket: .afternoon,
            rawEstimatedMinutes: 20,
            calibratedEstimatedMinutes: 20,
            actualMinutes: 60, // 3.0x
            rescheduleCount: 1,
            completedAt: Date()
        )
        let snapshot = AdaptiveEstimator.analyze(records: [record])
        // priorWeight = 2.0, single sample weight = 1.0 -> (2*1 + 3) / 3 = 1.667
        #expect(snapshot.globalMultiplier > 1.5 && snapshot.globalMultiplier < 1.75)
        let codingCal = snapshot.categoryCalibrations[.coding]
        #expect(codingCal?.confidence == .low)
        #expect(codingCal?.sampleCount == 1)
    }

    @Test("EWMA gives higher weight to recent completions")
    func ewmaRecencyWeighting() {
        let now = Date()
        var records: [CompletionRecord] = []
        // 6 older slow coding records (2.0x)
        for i in 0..<6 {
            records.append(CompletionRecord(
                taskID: UUID(),
                title: "Old \(i)",
                category: .coding,
                energyLevel: .deep,
                timeBucket: .morning,
                rawEstimatedMinutes: 30,
                calibratedEstimatedMinutes: 30,
                actualMinutes: 60,
                completedAt: now.addingTimeInterval(TimeInterval(-3600 * (20 - i)))
            ))
        }
        // 6 recent fast/accurate coding records (0.8x)
        for i in 0..<6 {
            records.append(CompletionRecord(
                taskID: UUID(),
                title: "Recent \(i)",
                category: .coding,
                energyLevel: .deep,
                timeBucket: .morning,
                rawEstimatedMinutes: 50,
                calibratedEstimatedMinutes: 50,
                actualMinutes: 40,
                completedAt: now.addingTimeInterval(TimeInterval(-3600 * (6 - i)))
            ))
        }

        let snapshot = AdaptiveEstimator.analyze(records: records)
        // Because recent tasks are 0.8x and older are 2.0x, global multiplier should be < 1.35 (pulled toward recent)
        #expect(snapshot.globalMultiplier < 1.35)
        #expect(snapshot.categoryCalibrations[.coding]?.confidence == .high)
    }

    @Test("Calibrated duration blends category and bucket and rounds to 5 minutes")
    func calibratedDurationRounding() {
        let now = Date()
        let records = (0..<5).map { i in
            CompletionRecord(
                taskID: UUID(),
                title: "Doc \(i)",
                category: .writing,
                energyLevel: .deep,
                timeBucket: .afternoon,
                rawEstimatedMinutes: 30,
                calibratedEstimatedMinutes: 30,
                actualMinutes: 45, // 1.5x
                rescheduleCount: 1,
                completedAt: now.addingTimeInterval(TimeInterval(i * 600))
            )
        }

        let snapshot = AdaptiveEstimator.analyze(records: records)
        let calibratedAfternoon = AdaptiveEstimator.calibratedDuration(
            rawMinutes: 30,
            category: .writing,
            bucket: .afternoon,
            snapshot: snapshot
        )
        #expect(calibratedAfternoon % 5 == 0)
        #expect(calibratedAfternoon > 35)
        #expect(snapshot.procrastinationDangerBucket == .afternoon)
    }

    @Test("Extreme outliers are clamped cleanly")
    func extremeOutliersClamped() {
        let record = CompletionRecord(
            taskID: UUID(),
            title: "Forgot timer overnight",
            category: .admin,
            energyLevel: .light,
            timeBucket: .evening,
            rawEstimatedMinutes: 15,
            calibratedEstimatedMinutes: 15,
            actualMinutes: 1440, // 24 hours
            completedAt: Date()
        )
        let snapshot = AdaptiveEstimator.analyze(records: [record])
        #expect(snapshot.globalMultiplier <= 2.2)
    }
}
