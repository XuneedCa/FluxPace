import Foundation
import Testing
@testable import FlowBlockCore

@Suite("SchedulingEngine Tests")
struct SchedulingEngineTests {
    private var fixedCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func makeDate(year: Int = 2026, month: Int = 12, day: Int = 10, hour: Int, minute: Int) -> Date {
        let comps = DateComponents(
            calendar: fixedCalendar,
            timeZone: fixedCalendar.timeZone,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute
        )
        return fixedCalendar.date(from: comps)!
    }

    @Test("Free slots avoid busy meetings, lunch break, and ignore all-day events")
    func freeSlotExtraction() {
        let prefs = AppPreferences(
            workStartHour: 9,
            workStartMinute: 30,
            workEndHour: 18,
            workEndMinute: 0,
            breakEnabled: true,
            breakStartHour: 12,
            breakStartMinute: 0,
            breakEndHour: 13,
            breakEndMinute: 30,
            bufferMinutes: 10,
            minimumSlotMinutes: 15,
            schedulingHorizonDays: 1,
            useCustomStudyWindows: false
        )

        let now = makeDate(hour: 9, minute: 30)
        let meeting = CalendarBusyBlock(
            id: "m1",
            title: "站会",
            start: makeDate(hour: 10, minute: 30),
            end: makeDate(hour: 11, minute: 0),
            calendarTitle: "Work",
            isAllDay: false,
            isFlowBlockManaged: false
        )
        let allDay = CalendarBusyBlock(
            id: "allday",
            title: "生日提醒",
            start: makeDate(hour: 0, minute: 0),
            end: makeDate(hour: 23, minute: 59),
            calendarTitle: "Personal",
            isAllDay: true,
            isFlowBlockManaged: false
        )

        let slots = SchedulingEngine.computeFreeSlots(
            from: now,
            horizonDays: 1,
            busyBlocks: [meeting, allDay],
            preferences: prefs,
            calendar: fixedCalendar
        )

        // Expected windows:
        // 09:30 - 10:20 (50m due to 10m buffer before 10:30)
        // 11:10 - 12:00 (50m due to 10m buffer after 11:00)
        // 13:30 - 18:00 (270m)
        #expect(slots.count == 3)
        #expect(slots[0].durationMinutes == 50)
        #expect(slots[1].durationMinutes == 50)
        #expect(slots[2].durationMinutes == 270)
    }

    @Test("Urgent and high priority tasks are scheduled earlier, deep work prefers high-efficiency bucket")
    func priorityAndEnergyPlacement() {
        let prefs = AppPreferences(
            workStartHour: 9,
            workStartMinute: 0,
            workEndHour: 21,
            workEndMinute: 0,
            breakEnabled: true,
            breakStartHour: 12,
            breakStartMinute: 0,
            breakEndHour: 13,
            breakEndMinute: 0,
            bufferMinutes: 10,
            minimumSlotMinutes: 15,
            schedulingHorizonDays: 2,
            useCustomStudyWindows: false
        )

        let now = makeDate(hour: 9, minute: 0)
        let lowChore = FlowTask(
            title: "整理邮箱",
            category: .admin,
            priority: .low,
            energyLevel: .light,
            rawEstimatedMinutes: 20,
            createdAt: now
        )
        let urgentDeep = FlowTask(
            title: "修复线上支付 Bug",
            category: .coding,
            priority: .urgent,
            energyLevel: .deep,
            rawEstimatedMinutes: 45,
            createdAt: now.addingTimeInterval(60),
            deadline: makeDate(hour: 15, minute: 0)
        )

        let result = SchedulingEngine.schedule(
            tasks: [lowChore, urgentDeep],
            busyBlocks: [],
            calibration: .empty,
            preferences: prefs,
            now: now,
            calendar: fixedCalendar
        )

        #expect(result.assignments.count == 2)
        #expect(result.unscheduledTaskIDs.isEmpty)

        let urgentAssign = result.assignments.first { $0.taskID == urgentDeep.id }!
        let lowAssign = result.assignments.first { $0.taskID == lowChore.id }!

        // Urgent deep task must be placed before low chore and in morning
        #expect(urgentAssign.start < lowAssign.start)
        #expect(TimeBucket.from(date: urgentAssign.start, calendar: fixedCalendar) == .morning)
        // Buffer of 10m respected
        #expect(lowAssign.start.timeIntervalSince(urgentAssign.end) >= 10 * 60)
    }

    @Test("In-progress task is protected during reschedule and tasks spill to next day when today is full")
    func protectInProgressAndSpillover() {
        let prefs = AppPreferences(
            workStartHour: 9,
            workStartMinute: 0,
            workEndHour: 18,
            workEndMinute: 0,
            breakEnabled: false,
            bufferMinutes: 10,
            minimumSlotMinutes: 15,
            schedulingHorizonDays: 2,
            useCustomStudyWindows: false
        )

        let now = makeDate(hour: 16, minute: 30)
        let running = FlowTask(
            title: "正在写的文档",
            category: .writing,
            priority: .normal,
            rawEstimatedMinutes: 45,
            calibratedMinutes: 45,
            status: .inProgress,
            scheduledStart: makeDate(hour: 16, minute: 15),
            scheduledEnd: makeDate(hour: 17, minute: 0)
        )
        let queued = FlowTask(
            title: "深度架构设计",
            category: .coding,
            priority: .high,
            energyLevel: .deep,
            rawEstimatedMinutes: 90
        )

        let result = SchedulingEngine.schedule(
            tasks: [running, queued],
            busyBlocks: [],
            calibration: .empty,
            preferences: prefs,
            now: now,
            calendar: fixedCalendar
        )

        // Running task is not reassigned; queued task (90m) cannot fit in 17:10-18:00 (50m) so it spills to Day 2 morning!
        #expect(result.assignments.count == 1)
        let assign = result.assignments[0]
        #expect(assign.taskID == queued.id)
        let assignDay = fixedCalendar.component(.day, from: assign.start)
        #expect(assignDay == 11)
    }
}
