import Foundation

public struct TimeIntervalSlot: Hashable, Sendable {
    public let start: Date
    public let end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    public var durationMinutes: Int {
        max(0, Int(end.timeIntervalSince(start) / 60.0))
    }
}

public struct ScheduleAssignment: Hashable, Sendable {
    public let taskID: UUID
    public let start: Date
    public let end: Date
    public let calibratedMinutes: Int
    public let reason: String

    public init(
        taskID: UUID,
        start: Date,
        end: Date,
        calibratedMinutes: Int,
        reason: String
    ) {
        self.taskID = taskID
        self.start = start
        self.end = end
        self.calibratedMinutes = calibratedMinutes
        self.reason = reason
    }
}

public struct SchedulePlanResult: Sendable, Hashable {
    public let assignments: [ScheduleAssignment]
    public let unscheduledTaskIDs: [UUID]
    public let summary: String

    public init(
        assignments: [ScheduleAssignment],
        unscheduledTaskIDs: [UUID],
        summary: String
    ) {
        self.assignments = assignments
        self.unscheduledTaskIDs = unscheduledTaskIDs
        self.summary = summary
    }
}

public struct EarlyFinishEvaluation: Sendable, Hashable {
    public let savedMinutes: Int
    public let suggestedAnchor: Date
    public let eligibleTaskCount: Int
    public let nextTaskTitle: String?

    public init(
        savedMinutes: Int,
        suggestedAnchor: Date,
        eligibleTaskCount: Int,
        nextTaskTitle: String?
    ) {
        self.savedMinutes = savedMinutes
        self.suggestedAnchor = suggestedAnchor
        self.eligibleTaskCount = eligibleTaskCount
        self.nextTaskTitle = nextTaskTitle
    }
}

/// Pure, deterministic time-block scheduling engine.
public enum SchedulingEngine {

    public static let minimumSchedulableStudyPeriodMinutes: Int = 20

    public static func evaluateEarlyFinish(
        completedTask: FlowTask,
        now: Date,
        remainingTasks: [FlowTask],
        restBufferMinutes: Int = 5
    ) -> EarlyFinishEvaluation? {
        let savedMinutes: Int
        if let scheduledEnd = completedTask.scheduledEnd, scheduledEnd > now {
            savedMinutes = Int(scheduledEnd.timeIntervalSince(now) / 60.0)
        } else if completedTask.actualFocusedSeconds >= 60 {
            let focusedMin = Int((Double(completedTask.actualFocusedSeconds) / 60.0).rounded())
            savedMinutes = max(0, completedTask.calibratedMinutes - focusedMin)
        } else {
            savedMinutes = 0
        }

        guard savedMinutes >= 10 else { return nil }

        let safeBuffer = max(0, min(30, restBufferMinutes))
        let suggestedAnchor = now.addingTimeInterval(TimeInterval(safeBuffer * 60))

        let eligible = remainingTasks
            .filter { task in
                guard task.id != completedTask.id else { return false }
                guard task.status == .inbox || task.status == .scheduled else { return false }
                if let scheduledStart = task.scheduledStart {
                    return scheduledStart > suggestedAnchor.addingTimeInterval(300)
                }
                return true
            }
            .sorted { lhs, rhs in
                (lhs.scheduledStart ?? .distantFuture) < (rhs.scheduledStart ?? .distantFuture)
            }

        guard !eligible.isEmpty else { return nil }

        return EarlyFinishEvaluation(
            savedMinutes: savedMinutes,
            suggestedAnchor: suggestedAnchor,
            eligibleTaskCount: eligible.count,
            nextTaskTitle: eligible.first?.title
        )
    }

    public static func computeFreeSlots(
        from startDate: Date,
        horizonDays: Int,
        busyBlocks: [CalendarBusyBlock],
        timetable: [CourseSlot] = [],
        preferences: AppPreferences,
        calendar: Calendar = .current
    ) -> [TimeIntervalSlot] {
        let roundedNow = roundUpToNextFiveMinutes(date: startDate, calendar: calendar)
        let days = max(1, horizonDays)
        let bufferSeconds = TimeInterval(preferences.bufferMinutes * 60)
        let classBufferSeconds = TimeInterval(preferences.classBufferMinutes * 60)

        // Exclude all-day events and FluxPace's own managed blocks when finding free capacity.
        let externalBusyIntervals: [(Date, Date)] = busyBlocks
            .filter { !$0.isAllDay && !$0.isFluxPaceManaged && $0.end > $0.start }
            .map { block in
                (block.start.addingTimeInterval(-bufferSeconds), block.end.addingTimeInterval(bufferSeconds))
            }

        var allSlots: [TimeIntervalSlot] = []
        let startDay = calendar.startOfDay(for: roundedNow)

        for dayOffset in 0..<days {
            guard let dayDate = calendar.date(byAdding: .day, value: dayOffset, to: startDay) else {
                continue
            }
            let isoWeekday = CourseSlot.isoWeekday(for: dayDate, calendar: calendar)
            let dayCourses = timetable.filter { $0.weekday == isoWeekday }

            var rawAvailable: [(Date, Date)] = []
            var dayBusy: [(Date, Date)] = []

            if preferences.useCustomStudyWindows {
                for window in preferences.studyWindows where window.isEnabled && window.weekdays.contains(isoWeekday) {
                    if let wStart = makeDate(on: dayDate, hour: window.startHour, minute: window.startMinute, calendar: calendar),
                       let wEnd = makeDate(on: dayDate, hour: window.endHour, minute: window.endMinute, calendar: calendar),
                       wEnd > wStart {
                        rawAvailable.append((wStart, wEnd))
                    }
                }
            } else {
                if let workStart = makeDate(on: dayDate, hour: preferences.workStartHour, minute: preferences.workStartMinute, calendar: calendar),
                   let workEnd = makeDate(on: dayDate, hour: preferences.workEndHour, minute: preferences.workEndMinute, calendar: calendar),
                   workEnd > workStart {
                    rawAvailable.append((workStart, workEnd))
                }
                if preferences.breakEnabled,
                   let breakStart = makeDate(on: dayDate, hour: preferences.breakStartHour, minute: preferences.breakStartMinute, calendar: calendar),
                   let breakEnd = makeDate(on: dayDate, hour: preferences.breakEndHour, minute: preferences.breakEndMinute, calendar: calendar),
                   breakEnd > breakStart {
                    dayBusy.append((breakStart, breakEnd))
                }
            }

            // Include 晚自习 / 自习课 / Study Hall slots as available homework windows when enabled,
            // filtering out fragmented study periods <= 20 minutes.
            if preferences.includeStudyPeriodClasses {
                for course in dayCourses where course.isStudyPeriod {
                    if let cStart = makeDate(on: dayDate, hour: course.startHour, minute: course.startMinute, calendar: calendar),
                       let cEnd = makeDate(on: dayDate, hour: course.endHour, minute: course.endMinute, calendar: calendar),
                       cEnd > cStart {
                        let durationMins = Int(cEnd.timeIntervalSince(cStart) / 60.0)
                        if durationMins > Self.minimumSchedulableStudyPeriodMinutes {
                            rawAvailable.append((cStart, cEnd))
                        }
                    }
                }
            }

            let clippedAvailable = rawAvailable.compactMap { (start, end) -> (Date, Date)? in
                let effectiveStart = max(start, roundedNow)
                return end > effectiveStart ? (effectiveStart, end) : nil
            }
            let mergedAvailable = mergeIntervals(clippedAvailable)
            guard !mergedAvailable.isEmpty else { continue }

            // Avoid regular timetable classes when enabled.
            if preferences.avoidTimetableClasses {
                for course in dayCourses where !course.isStudyPeriod {
                    if let cStart = makeDate(on: dayDate, hour: course.startHour, minute: course.startMinute, calendar: calendar),
                       let cEnd = makeDate(on: dayDate, hour: course.endHour, minute: course.endMinute, calendar: calendar),
                       cEnd > cStart {
                        dayBusy.append((cStart.addingTimeInterval(-classBufferSeconds), cEnd.addingTimeInterval(classBufferSeconds)))
                    }
                }
            }

            for (bStart, bEnd) in externalBusyIntervals {
                dayBusy.append((bStart, bEnd))
            }

            let mergedBusy = mergeIntervals(dayBusy)

            for (availStart, availEnd) in mergedAvailable {
                var cursor = availStart
                for (busyStart, busyEnd) in mergedBusy {
                    if busyEnd <= cursor { continue }
                    if busyStart >= availEnd { break }
                    if busyStart > cursor {
                        let slot = TimeIntervalSlot(start: cursor, end: min(busyStart, availEnd))
                        if slot.durationMinutes >= preferences.minimumSlotMinutes {
                            allSlots.append(slot)
                        }
                    }
                    cursor = max(cursor, min(busyEnd, availEnd))
                }
                if availEnd > cursor {
                    let slot = TimeIntervalSlot(start: cursor, end: availEnd)
                    if slot.durationMinutes >= preferences.minimumSlotMinutes {
                        allSlots.append(slot)
                    }
                }
            }
        }

        return allSlots
    }

    public static func schedule(
        tasks: [FlowTask],
        busyBlocks: [CalendarBusyBlock],
        timetable: [CourseSlot] = [],
        calibration: CalibrationSnapshot,
        preferences: AppPreferences,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> SchedulePlanResult {
        var effectiveBusy = busyBlocks

        var usedDaysByGroup: [UUID: Set<Date>] = [:]
        var lastEndByGroup: [UUID: Date] = [:]

        // Protect any currently running task's window and record its group's occupied day & end time.
        var scheduledEndByTaskID: [UUID: Date] = [:]
        for task in tasks where task.status == .inProgress {
            let start = task.scheduledStart ?? now
            let fallbackEnd = now.addingTimeInterval(TimeInterval(max(15, task.calibratedMinutes) * 60))
            let end = max(task.scheduledEnd ?? fallbackEnd, now.addingTimeInterval(15 * 60))
            scheduledEndByTaskID[task.id] = end
            if let groupID = task.parentGroupID {
                usedDaysByGroup[groupID, default: []].insert(calendar.startOfDay(for: start))
                if let existingEnd = lastEndByGroup[groupID] {
                    lastEndByGroup[groupID] = max(existingEnd, end)
                } else {
                    lastEndByGroup[groupID] = end
                }
            }
            effectiveBusy.append(
                CalendarBusyBlock(
                    id: "in-progress-\(task.id.uuidString)",
                    title: task.title,
                    start: start,
                    end: end,
                    calendarTitle: preferences.fluxPaceCalendarName,
                    isAllDay: false,
                    isFluxPaceManaged: false
                )
            )
        }

        let dynamicHorizon = computeDynamicHorizon(tasks: tasks, baseHorizon: preferences.schedulingHorizonDays, now: now, calendar: calendar)
        var freeSlots = computeFreeSlots(
            from: now,
            horizonDays: dynamicHorizon,
            busyBlocks: effectiveBusy,
            timetable: timetable,
            preferences: preferences,
            calendar: calendar
        )

        let taskByID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        let rawCandidates = tasks.filter { $0.status == .inbox || $0.status == .scheduled }
        let (orderedCandidates, cyclicTaskIDs) = sortCandidatesRespectingDependencies(rawCandidates, now: now, calendar: calendar)

        var assignments: [ScheduleAssignment] = []
        var unscheduledIDs: [UUID] = []
        var unscheduledSet: Set<UUID> = []
        let bufferSeconds = TimeInterval(preferences.bufferMinutes * 60)

        for task in orderedCandidates {
            let groupUsedDays = task.parentGroupID.flatMap { usedDaysByGroup[$0] } ?? []
            let groupEarliestStart = task.parentGroupID.flatMap { lastEndByGroup[$0] }

            let activePrereqs = task.dependsOnTaskIDs.compactMap { prereqID -> FlowTask? in
                guard !cyclicTaskIDs.contains(prereqID),
                      let prereq = taskByID[prereqID],
                      prereq.status != .completed,
                      prereq.status != .archived else {
                    return nil
                }
                return prereq
            }

            // If any active prerequisite failed to schedule, defer its dependents as well so order never inverts.
            if activePrereqs.contains(where: { unscheduledSet.contains($0.id) || scheduledEndByTaskID[$0.id] == nil }) {
                unscheduledIDs.append(task.id)
                unscheduledSet.insert(task.id)
                continue
            }

            let prereqEarliestStart = activePrereqs
                .compactMap { scheduledEndByTaskID[$0.id]?.addingTimeInterval(bufferSeconds) }
                .max()

            let earliestStart = [groupEarliestStart, prereqEarliestStart].compactMap { $0 }.max()

            if let selection = selectBestSlot(
                for: task,
                in: freeSlots,
                usedDaysForGroup: groupUsedDays,
                earliestStart: earliestStart,
                hasActivePrerequisite: !activePrereqs.isEmpty,
                calibration: calibration,
                preferences: preferences,
                now: now,
                calendar: calendar
            ) {
                let slotIndex = selection.slotIndex
                let chosenSlot = freeSlots[slotIndex]
                let blockStart = selection.start
                let blockEnd = blockStart.addingTimeInterval(TimeInterval(selection.allocatedMinutes * 60))

                assignments.append(
                    ScheduleAssignment(
                        taskID: task.id,
                        start: blockStart,
                        end: blockEnd,
                        calibratedMinutes: selection.calibratedMinutes,
                        reason: selection.reason
                    )
                )

                scheduledEndByTaskID[task.id] = blockEnd
                if let groupID = task.parentGroupID {
                    usedDaysByGroup[groupID, default: []].insert(calendar.startOfDay(for: blockStart))
                    lastEndByGroup[groupID] = blockEnd
                }

                let consumedEnd = min(chosenSlot.end, blockEnd.addingTimeInterval(bufferSeconds))
                freeSlots.remove(at: slotIndex)

                var insertOffset = slotIndex
                if blockStart > chosenSlot.start {
                    let leading = TimeIntervalSlot(start: chosenSlot.start, end: blockStart)
                    if leading.durationMinutes >= preferences.minimumSlotMinutes {
                        freeSlots.insert(leading, at: insertOffset)
                        insertOffset += 1
                    }
                }
                let trailing = TimeIntervalSlot(start: consumedEnd, end: chosenSlot.end)
                if trailing.durationMinutes >= preferences.minimumSlotMinutes {
                    freeSlots.insert(trailing, at: insertOffset)
                }
            } else {
                unscheduledIDs.append(task.id)
                unscheduledSet.insert(task.id)
            }
        }

        let summary: String
        if assignments.isEmpty && unscheduledIDs.isEmpty {
            summary = "暂无待排期任务"
        } else if unscheduledIDs.isEmpty {
            summary = "已自动排入 \(assignments.count) 个时间块"
        } else {
            summary = "已排入 \(assignments.count) 个时间块，\(unscheduledIDs.count) 个任务因时段已满暂留待办池"
        }

        return SchedulePlanResult(
            assignments: assignments,
            unscheduledTaskIDs: unscheduledIDs,
            summary: summary
        )
    }

    // MARK: - Task Prerequisite Dependency Helpers

    public static func wouldCreateDependencyCycle(
        taskID: UUID,
        proposedPrerequisiteID: UUID,
        in tasks: [FlowTask]
    ) -> Bool {
        if taskID == proposedPrerequisiteID { return true }
        let byID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        var visited: Set<UUID> = []
        var stack: [UUID] = [proposedPrerequisiteID]

        while let currentID = stack.popLast() {
            if currentID == taskID { return true }
            guard visited.insert(currentID).inserted,
                  let current = byID[currentID] else { continue }
            for depID in current.dependsOnTaskIDs {
                stack.append(depID)
            }
        }
        return false
    }

    public static func unfinishedPrerequisites(for task: FlowTask, in tasks: [FlowTask]) -> [FlowTask] {
        let byID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        return task.dependsOnTaskIDs.compactMap { id in
            guard let prereq = byID[id],
                  prereq.status != .completed,
                  prereq.status != .archived else {
                return nil
            }
            return prereq
        }
    }

    private static func sortCandidatesRespectingDependencies(
        _ candidates: [FlowTask],
        now: Date,
        calendar: Calendar
    ) -> (ordered: [FlowTask], cyclicIDs: Set<UUID>) {
        guard !candidates.isEmpty else { return ([], []) }

        let byID = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0) })
        let candidateIDs = Set(byID.keys)

        var dependentsByPrereq: [UUID: [UUID]] = [:]
        var inDegree: [UUID: Int] = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, 0) })

        for task in candidates {
            for prereqID in task.dependsOnTaskIDs where candidateIDs.contains(prereqID) && prereqID != task.id {
                dependentsByPrereq[prereqID, default: []].append(task.id)
                inDegree[task.id, default: 0] += 1
            }
        }

        // Propagate downstream urgency up to prerequisites so urgent deliverables lift their blockers.
        var memoUrgency: [UUID: Int] = [:]
        var activeStack: Set<UUID> = []
        func effectiveUrgency(_ id: UUID) -> Int {
            if let cached = memoUrgency[id] { return cached }
            guard let task = byID[id], activeStack.insert(id).inserted else { return 0 }
            var best = urgencyScore(for: task, now: now)
            for depID in dependentsByPrereq[id] ?? [] {
                best = max(best, effectiveUrgency(depID))
            }
            activeStack.remove(id)
            memoUrgency[id] = best
            return best
        }
        for id in candidateIDs {
            _ = effectiveUrgency(id)
        }

        var ready = candidates.filter { (inDegree[$0.id] ?? 0) == 0 }
        var ordered: [FlowTask] = []
        ordered.reserveCapacity(candidates.count)

        let compareCandidates: (FlowTask, FlowTask) -> Bool = { lhs, rhs in
            let lEff = memoUrgency[lhs.id] ?? urgencyScore(for: lhs, now: now)
            let rEff = memoUrgency[rhs.id] ?? urgencyScore(for: rhs, now: now)
            if lEff != rEff { return lEff > rEff }
            return compareUrgency(lhs, rhs, now: now, calendar: calendar)
        }

        while !ready.isEmpty {
            ready.sort(by: compareCandidates)
            let next = ready.removeFirst()
            ordered.append(next)

            for depID in dependentsByPrereq[next.id] ?? [] {
                inDegree[depID, default: 0] -= 1
                if inDegree[depID] == 0, let depTask = byID[depID] {
                    ready.append(depTask)
                }
            }
        }

        var cyclicIDs: Set<UUID> = []
        if ordered.count < candidates.count {
            let placedIDs = Set(ordered.map(\.id))
            let remaining = candidates
                .filter { !placedIDs.contains($0.id) }
                .sorted(by: compareCandidates)
            cyclicIDs = Set(remaining.map(\.id))
            ordered.append(contentsOf: remaining)
        }

        return (ordered, cyclicIDs)
    }

    // MARK: - Slot Scoring & Selection

    private struct SlotSelection {
        let slotIndex: Int
        let start: Date
        let allocatedMinutes: Int
        let calibratedMinutes: Int
        let reason: String
        let score: Double
    }

    private static func selectBestSlot(
        for task: FlowTask,
        in slots: [TimeIntervalSlot],
        usedDaysForGroup: Set<Date>,
        earliestStart: Date?,
        hasActivePrerequisite: Bool,
        calibration: CalibrationSnapshot,
        preferences: AppPreferences,
        now: Date,
        calendar: Calendar
    ) -> SlotSelection? {
        guard !slots.isEmpty else { return nil }

        // Pass 1: strictly avoid reusing any calendar day already used by the same multi-day group.
        if let strictMatch = evaluateCandidateSlots(
            for: task,
            in: slots,
            usedDaysForGroup: usedDaysForGroup,
            earliestStart: earliestStart,
            hasActivePrerequisite: hasActivePrerequisite,
            enforceDistinctDay: task.mustSpreadAcrossDistinctDays,
            calibration: calibration,
            preferences: preferences,
            now: now,
            calendar: calendar
        ) {
            return strictMatch
        }

        // Pass 2: if distinct-day placement is impossible before deadline/horizon, gracefully allow same-day fallback.
        if task.mustSpreadAcrossDistinctDays && !usedDaysForGroup.isEmpty {
            return evaluateCandidateSlots(
                for: task,
                in: slots,
                usedDaysForGroup: usedDaysForGroup,
                earliestStart: earliestStart,
                hasActivePrerequisite: hasActivePrerequisite,
                enforceDistinctDay: false,
                calibration: calibration,
                preferences: preferences,
                now: now,
                calendar: calendar
            )
        }

        return nil
    }

    private static func evaluateCandidateSlots(
        for task: FlowTask,
        in slots: [TimeIntervalSlot],
        usedDaysForGroup: Set<Date>,
        earliestStart: Date?,
        hasActivePrerequisite: Bool,
        enforceDistinctDay: Bool,
        calibration: CalibrationSnapshot,
        preferences: AppPreferences,
        now: Date,
        calendar: Calendar
    ) -> SlotSelection? {
        let startOfToday = calendar.startOfDay(for: now)
        let targetDayStart = task.targetDay.map { calendar.startOfDay(for: $0) }
        var best: SlotSelection?

        for (index, slot) in slots.enumerated() {
            let effectiveStart = earliestStart.map { max(slot.start, $0) } ?? slot.start
            guard slot.end > effectiveStart else { continue }
            let availableMinutes = Int(slot.end.timeIntervalSince(effectiveStart) / 60.0)
            guard availableMinutes >= preferences.minimumSlotMinutes else { continue }

            let slotDay = calendar.startOfDay(for: effectiveStart)

            if enforceDistinctDay && usedDaysForGroup.contains(slotDay) {
                continue
            }

            let bucket = TimeBucket.from(date: effectiveStart, calendar: calendar)
            let calibrated = AdaptiveEstimator.calibratedDuration(
                rawMinutes: task.rawEstimatedMinutes,
                category: task.category,
                bucket: bucket,
                snapshot: calibration
            )

            let allocated: Int
            if availableMinutes >= calibrated {
                allocated = calibrated
            } else if calibrated > 90 && availableMinutes >= max(30, preferences.minimumSlotMinutes) {
                // Allow large tasks (>90m) to fit partially into substantial gaps if no full slot exists.
                allocated = availableMinutes
            } else {
                continue
            }

            let dayOffset = max(0, calendar.dateComponents([.day], from: startOfToday, to: slotDay).day ?? 0)
            var score = 100.0

            if let targetDayStart {
                // Multi-day planned sessions strongly gravitate to their assigned target day.
                let dist = abs(calendar.dateComponents([.day], from: targetDayStart, to: slotDay).day ?? 0)
                score -= Double(dist) * 22.0
            } else {
                // Earlier day preference; urgent tasks strongly prefer today.
                let urgencyDayWeight: Double = task.priority >= .high ? 24.0 : 12.0
                score -= Double(dayOffset) * urgencyDayWeight
            }

            // Deadline awareness.
            if let deadline = task.deadline {
                let blockEnd = effectiveStart.addingTimeInterval(TimeInterval(allocated * 60))
                if blockEnd <= deadline {
                    score += 24.0
                } else {
                    score -= 65.0
                }
            }

            // Energy-to-TimeBucket fit.
            let bucketEff = calibration.bucketEfficiencies[bucket]?.efficiencyScore ?? 65.0
            switch task.energyLevel {
            case .deep:
                score += (bucketEff - 60.0) * 0.9
            case .medium:
                score += (bucketEff - 60.0) * 0.25
            case .light:
                // Slightly favor non-peak hours for light chores so deep slots stay open.
                score += (75.0 - bucketEff) * 0.2
            }

            // Prefer full-fit over split-fit for large tasks.
            if allocated < calibrated {
                score -= 35.0
            }

            // Slight anti-fragmentation preference for tight/clean leading fit.
            let leftover = availableMinutes - allocated
            if leftover == 0 || leftover >= preferences.minimumSlotMinutes + preferences.bufferMinutes {
                score += 6.0
            } else {
                score -= 3.0
            }

            // Slight chronological preference among equal-score slots on the same day.
            score -= Double(index) * 0.05

            let catMultiplier = calibration.categoryCalibrations[task.category]?.multiplier ?? calibration.globalMultiplier
            let reason = buildReason(
                task: task,
                bucket: bucket,
                category: task.category,
                multiplier: catMultiplier,
                splitFit: allocated < calibrated,
                hasActivePrerequisite: hasActivePrerequisite
            )

            if let currentBest = best {
                if score > currentBest.score {
                    best = SlotSelection(slotIndex: index, start: effectiveStart, allocatedMinutes: allocated, calibratedMinutes: calibrated, reason: reason, score: score)
                }
            } else {
                best = SlotSelection(slotIndex: index, start: effectiveStart, allocatedMinutes: allocated, calibratedMinutes: calibrated, reason: reason, score: score)
            }
        }

        return best
    }

    private static func buildReason(
        task: FlowTask,
        bucket: TimeBucket,
        category: TaskCategory,
        multiplier: Double,
        splitFit: Bool,
        hasActivePrerequisite: Bool
    ) -> String {
        var prefix = "\(bucket.shortName)时段"
        if let idx = task.sessionIndex, let total = task.totalSessions, total > 1 {
            let label = task.academicWorkType == .examOrQuiz ? "复习" : "阶段"
            prefix = "\(label) \(idx)/\(total) · \(bucket.shortName)"
        }
        let multText = abs(multiplier - 1.0) >= 0.05
            ? String(format: " · %@系数 %.2f×", category.displayName, multiplier)
            : ""
        let prereqText = hasActivePrerequisite ? " · 按前置顺序" : ""
        let splitText = splitFit ? " · 先开个头" : ""
        return "\(prefix)\(multText)\(prereqText)\(splitText)"
    }

    private static func computeDynamicHorizon(
        tasks: [FlowTask],
        baseHorizon: Int,
        now: Date,
        calendar: Calendar
    ) -> Int {
        let startOfToday = calendar.startOfDay(for: now)
        var maxOffset = baseHorizon
        for task in tasks where task.status == .inbox || task.status == .scheduled {
            if let target = task.targetDay {
                let days = (calendar.dateComponents([.day], from: startOfToday, to: calendar.startOfDay(for: target)).day ?? 0) + 2
                maxOffset = max(maxOffset, days)
            }
            if let deadline = task.deadline {
                let days = (calendar.dateComponents([.day], from: startOfToday, to: calendar.startOfDay(for: deadline)).day ?? 0) + 1
                maxOffset = max(maxOffset, days)
            }
        }
        return min(30, max(baseHorizon, maxOffset))
    }

    private static func compareUrgency(_ lhs: FlowTask, _ rhs: FlowTask, now: Date, calendar: Calendar) -> Bool {
        // Always keep sessions within the same multi-day group in ascending sessionIndex order.
        if let lGroup = lhs.parentGroupID, let rGroup = rhs.parentGroupID, lGroup == rGroup {
            let lIdx = lhs.sessionIndex ?? 0
            let rIdx = rhs.sessionIndex ?? 0
            if lIdx != rIdx { return lIdx < rIdx }
        }

        // Tasks with explicit targetDay schedule in chronological day order so earlier sessions claim earlier days.
        if let lTarget = lhs.targetDay, let rTarget = rhs.targetDay {
            let lDay = calendar.startOfDay(for: lTarget)
            let rDay = calendar.startOfDay(for: rTarget)
            if lDay != rDay { return lDay < rDay }
        }

        let lhsScore = urgencyScore(for: lhs, now: now)
        let rhsScore = urgencyScore(for: rhs, now: now)
        if lhsScore != rhsScore {
            return lhsScore > rhsScore
        }
        if lhs.priority != rhs.priority {
            return lhs.priority > rhs.priority
        }
        if lhs.energyLevel.sortRank != rhs.energyLevel.sortRank {
            return lhs.energyLevel.sortRank > rhs.energyLevel.sortRank
        }
        return lhs.createdAt < rhs.createdAt
    }

    private static func urgencyScore(for task: FlowTask, now: Date) -> Int {
        var score = task.priority.rawValue * 100
        if let deadline = task.deadline {
            let hoursLeft = deadline.timeIntervalSince(now) / 3600.0
            if hoursLeft <= 0 {
                score += 500
            } else if hoursLeft <= 24 {
                score += 320
            } else if hoursLeft <= 48 {
                score += 180
            }
        }
        // Give deep-work tasks slight priority to claim peak hours when urgency ties.
        score += task.energyLevel.sortRank * 10
        return score
    }

    // MARK: - Date & Interval Helpers

    public static func roundUpToNextFiveMinutes(date: Date, calendar: Calendar = .current) -> Date {
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard let base = calendar.date(from: comps) else { return date }
        let minute = comps.minute ?? 0
        let remainder = minute % 5
        let addMinutes = remainder == 0 && base >= date ? 0 : (5 - remainder)
        return calendar.date(byAdding: .minute, value: addMinutes, to: base) ?? date
    }

    private static func makeDate(on day: Date, hour: Int, minute: Int, calendar: Calendar) -> Date? {
        var comps = calendar.dateComponents([.year, .month, .day], from: day)
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return calendar.date(from: comps)
    }

    private static func mergeIntervals(_ intervals: [(Date, Date)]) -> [(Date, Date)] {
        let sorted = intervals
            .filter { $0.1 > $0.0 }
            .sorted { $0.0 < $1.0 }
        guard var current = sorted.first else { return [] }
        var result: [(Date, Date)] = []

        for next in sorted.dropFirst() {
            if next.0 <= current.1 {
                current.1 = max(current.1, next.1)
            } else {
                result.append(current)
                current = next
            }
        }
        result.append(current)
        return result
    }
}
