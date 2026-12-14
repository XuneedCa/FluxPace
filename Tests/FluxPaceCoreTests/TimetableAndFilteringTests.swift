import Foundation
import Testing
@testable import FluxPaceCore

@Suite("Timetable, Study Windows & Filtering Tests")
struct TimetableAndFilteringTests {
    private var fixedCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func makeDate(year: Int = 2026, month: Int = 12, day: Int, hour: Int, minute: Int) -> Date {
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

    @Test("Class Performance and non-task score entries are filtered out in classifier, planner, and AI decoding")
    func classPerformanceFilteredOut() throws {
        #expect(ManageBacClassifier.classify(title: "Class Performance") == .nonTaskScore)
        #expect(ManageBacClassifier.classify(title: "Semester 1 Participation & Effort") == .nonTaskScore)
        #expect(ManageBacClassifier.classify(title: "平时课堂表现分") == .nonTaskScore)
        #expect(ManageBacClassifier.classify(title: "Monthly Attendance") == .nonTaskScore)

        let item = ManageBacItem(
            externalUID: "score-1",
            title: "Class Performance",
            subject: "IB English A",
            dueDate: makeDate(day: 18, hour: 23, minute: 59),
            workType: .nonTaskScore
        )
        let generated = AcademicPlanner.generateTasks(for: item, calibration: .empty)
        #expect(generated.isEmpty)

        // AI decoder also guards against misclassifying Class Performance as homework
        let aiJSON = """
        {
          "items": [
            {
              "title": "Term 2 Class Performance",
              "subject": "IB Math AA HL",
              "dueDateISO": "2026-12-20",
              "workType": "homework",
              "details": ""
            },
            {
              "title": "Problem Set 6",
              "subject": "IB Math AA HL",
              "dueDateISO": "2026-12-16",
              "workType": "homework",
              "details": ""
            }
          ]
        }
        """
        let decoded = try AIService().decodeManageBacExtractionJSON(aiJSON)
        #expect(decoded.count == 2)
        #expect(decoded.first { $0.title.contains("Class Performance") }?.workType == .nonTaskScore)
        #expect(decoded.first { $0.title.contains("Problem Set 6") }?.workType == .homework)
    }

    @Test("SchedulingEngine respects custom study windows, avoids regular classes, and includes 晚自习/自习课")
    func studyWindowsAndTimetableAvoidanceWithEveningSelfStudy() {
        // 2026-12-10 is Thursday (ISO weekday = 4)
        let thursdayMorning = makeDate(day: 10, hour: 8, minute: 0)
        #expect(CourseSlot.isoWeekday(for: thursdayMorning, calendar: fixedCalendar) == 4)

        let prefs = AppPreferences(
            bufferMinutes: 5,
            minimumSlotMinutes: 15,
            schedulingHorizonDays: 1,
            useCustomStudyWindows: true,
            studyWindows: [
                StudyWindow(
                    label: "周四放学后",
                    weekdays: [4],
                    startHour: 17,
                    startMinute: 0,
                    endHour: 18,
                    endMinute: 30,
                    isEnabled: true
                )
            ],
            avoidTimetableClasses: true,
            includeStudyPeriodClasses: true,
            classBufferMinutes: 5
        )

        let timetable: [CourseSlot] = [
            // Regular class inside study window edge (17:00-17:45) -> MUST BE AVOIDED!
            CourseSlot(name: "IB Physics HL", weekday: 4, startHour: 17, startMinute: 0, endHour: 17, endMinute: 45, isStudyPeriod: false),
            // Daytime self-study hall (10:00-11:00) -> MUST BE INCLUDED even outside custom window!
            CourseSlot(name: "自习课 Study Hall", weekday: 4, startHour: 10, startMinute: 0, endHour: 11, endMinute: 0),
            // Evening self-study 晚自习 (19:00-21:30) -> MUST BE INCLUDED as homework time!
            CourseSlot(name: "晚自习", weekday: 4, startHour: 19, startMinute: 0, endHour: 21, endMinute: 30)
        ]

        let slots = SchedulingEngine.computeFreeSlots(
            from: thursdayMorning,
            horizonDays: 1,
            busyBlocks: [],
            timetable: timetable,
            preferences: prefs,
            calendar: fixedCalendar
        )

        // Expected free slots on Thursday:
        // 1) 10:00 - 11:00 (60m from daytime 自习课)
        // 2) 17:50 - 18:30 (40m after Physics 17:45 + 5m class buffer)
        // 3) 19:00 - 21:30 (150m from 晚自习)
        #expect(slots.count == 3)
        #expect(slots[0].durationMinutes == 60)
        #expect(slots[1].durationMinutes == 40)
        #expect(slots[2].durationMinutes == 150)
    }

    @Test("AIService decodes timetable JSON and auto-flags 晚自习 and Study Hall as study periods")
    func aiTimetableExtractionJSONDecoding() throws {
        let raw = """
        ```json
        {
          "courses": [
            {
              "name": "IB Math AA HL",
              "weekday": 1,
              "startTime": "08:00",
              "endTime": "08:45",
              "location": "A302",
              "teacher": "Mr. Lin",
              "isStudyPeriod": false,
              "weekParity": "all"
            },
            {
              "name": "晚自习",
              "weekday": 1,
              "startTime": "19:00",
              "endTime": "21:30",
              "location": "高二3班",
              "teacher": "",
              "isStudyPeriod": false,
              "weekParity": "all"
            }
          ]
        }
        ```
        """
        let courses = try AIService().decodeTimetableExtractionJSON(raw)
        #expect(courses.count == 2)
        #expect(courses[0].isStudyPeriod == false)
        #expect(courses[0].location == "A302")
        // Even if AI returned false, CourseSlot.isLikelyStudyPeriod catches 晚自习!
        #expect(courses[1].isStudyPeriod == true)
        #expect(courses[1].timeRangeString == "19:00–21:30")
    }

    @Test("OpenAIEndpointPreset matches known base URLs and falls back to custom")
    func openAIEndpointPresetMatching() {
        #expect(OpenAIEndpointPreset.matching(baseURL: "https://api.deepseek.com/v1") == .deepseek)
        #expect(OpenAIEndpointPreset.matching(baseURL: "https://api.siliconflow.cn/v1/") == .siliconflow)
        #expect(OpenAIEndpointPreset.matching(baseURL: "https://my-proxy.example.com/v1") == .custom)
    }

    @Test("PersistenceStore round-trips timetable slots")
    func persistenceTimetableRoundTrip() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FluxPaceTimetableTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = PersistenceStore(baseDirectory: tempDir)
        let slot = CourseSlot(name: "晚自习", weekday: 2, startHour: 19, startMinute: 0, endHour: 21, endMinute: 30)
        store.saveTimetable([slot])

        let loaded = store.loadWorkspace()
        #expect(loaded.timetable.count == 1)
        #expect(loaded.timetable.first?.name == "晚自习")
        #expect(loaded.timetable.first?.isStudyPeriod == true)
    }

    @Test("AppPreferences defaults and round-trips timetable calendar sync and launch permission flags")
    func preferencesCalendarSyncAndLaunchPermissionFlags() throws {
        let legacyJSON = """
        {
          "workStartHour": 8,
          "workEndHour": 22
        }
        """
        let decoder = JSONDecoder()
        let legacyPrefs = try decoder.decode(AppPreferences.self, from: Data(legacyJSON.utf8))
        #expect(legacyPrefs.syncTimetableToCalendar == false)
        #expect(legacyPrefs.hasRequestedCalendarPermissionOnLaunch == false)

        let updated = AppPreferences(
            syncTimetableToCalendar: true,
            hasRequestedCalendarPermissionOnLaunch: true
        )
        let data = try JSONEncoder().encode(updated)
        let decoded = try decoder.decode(AppPreferences.self, from: data)
        #expect(decoded.syncTimetableToCalendar == true)
        #expect(decoded.hasRequestedCalendarPermissionOnLaunch == true)
    }

    @Test("SchedulingEngine ignores study periods <= 20 minutes while keeping study periods > 20 minutes")
    func shortStudyPeriodsAreExcludedFromHomeworkWindows() {
        let thursdayMorning = makeDate(day: 10, hour: 8, minute: 0)
        let prefs = AppPreferences(
            bufferMinutes: 5,
            minimumSlotMinutes: 10,
            schedulingHorizonDays: 1,
            useCustomStudyWindows: true,
            studyWindows: [],
            avoidTimetableClasses: true,
            includeStudyPeriodClasses: true,
            classBufferMinutes: 5
        )

        let timetable: [CourseSlot] = [
            // 15m study period -> excluded (<= 20m)
            CourseSlot(name: "早自习碎片", weekday: 4, startHour: 8, startMinute: 0, endHour: 8, endMinute: 15, isStudyPeriod: true),
            // Exact 20m boundary -> excluded (<= 20m)
            CourseSlot(name: "课间自习", weekday: 4, startHour: 10, startMinute: 0, endHour: 10, endMinute: 20, isStudyPeriod: true),
            // 21m study period -> included (> 20m)
            CourseSlot(name: "午间小自习", weekday: 4, startHour: 12, startMinute: 30, endHour: 12, endMinute: 51, isStudyPeriod: true),
            // 150m evening self-study -> included
            CourseSlot(name: "晚自习", weekday: 4, startHour: 19, startMinute: 0, endHour: 21, endMinute: 30, isStudyPeriod: true)
        ]

        let slots = SchedulingEngine.computeFreeSlots(
            from: thursdayMorning,
            horizonDays: 1,
            busyBlocks: [],
            timetable: timetable,
            preferences: prefs,
            calendar: fixedCalendar
        )

        #expect(slots.count == 2)
        #expect(slots[0].durationMinutes == 21)
        #expect(slots[1].durationMinutes == 150)
    }
}
