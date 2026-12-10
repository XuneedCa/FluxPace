import Foundation
import Testing
@testable import FlowBlockCore

@Suite("ManageBac & AcademicPlanner Tests")
struct AcademicPlannerAndManageBacTests {
    private var fixedCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func makeDate(year: Int = 2026, month: Int = 12, day: Int, hour: Int = 9, minute: Int = 0) -> Date {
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

    @Test("ICSParser parses RFC 5545 folded lines, escaped text, all-day dates, and subjects")
    func icsParsingFoldedLinesAndSubjects() {
        let rawICS = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        UID:mb-task-101
        DTSTART;VALUE=DATE:20261218
        SUMMARY:[IB Physics HL] Pendulum Damping Lab Report
        DESCRIPTION:Criteria B & C\\, please include\\nuncertainty bars\\; submit PDF.
        CATEGORIES:IB Physics HL
        URL:https://demo.managebac.com/student/tasks/101
        END:VEVENT
        BEGIN:VEVENT
        UID:mb-task-102
        DTSTART:20261215T010000Z
        SUMMARY:IB Math AA HL: Calculus Unit Exam
        DESCRIPTION:Paper 1 and
         Paper 2 coverage
        END:VEVENT
        END:VCALENDAR
        """

        let events = ICSParser.parse(rawICS, defaultTimeZone: fixedCalendar.timeZone)
        #expect(events.count == 2)

        let first = events[0]
        #expect(first.uid == "mb-task-101")
        #expect(first.isAllDay == true)
        #expect(first.description.contains("uncertainty bars;"))
        let firstExtracted = ManageBacClassifier.extractSubjectAndCleanTitle(
            summary: first.summary,
            description: first.description,
            categories: first.categories
        )
        #expect(firstExtracted.subject == "IB Physics HL")
        #expect(firstExtracted.cleanTitle == "Pendulum Damping Lab Report")

        let second = events[1]
        #expect(second.description == "Paper 1 andPaper 2 coverage")
        let secondExtracted = ManageBacClassifier.extractSubjectAndCleanTitle(
            summary: second.summary,
            description: second.description,
            categories: second.categories
        )
        #expect(secondExtracted.subject == "IB Math AA HL")
        #expect(secondExtracted.cleanTitle == "Calculus Unit Exam")
    }

    @Test("ManageBacClassifier accurately distinguishes exams/quizzes from major deliverables")
    func academicClassificationAccuracy() {
        #expect(ManageBacClassifier.classify(title: "Unit 4 Calculus Exam") == .examOrQuiz)
        #expect(ManageBacClassifier.classify(title: "Stoichiometry Quiz") == .examOrQuiz)
        #expect(ManageBacClassifier.classify(title: "期中数学模拟考试") == .examOrQuiz)

        // Crucial: Internal Assessment and Lab Report Assessment must be major deliverables, NOT exams!
        #expect(ManageBacClassifier.classify(title: "Internal Assessment Criterion C Prototype") == .majorDeliverable)
        #expect(ManageBacClassifier.classify(title: "Simple Pendulum Lab Report Assessment") == .majorDeliverable)
        #expect(ManageBacClassifier.classify(title: "HL Essay: Unreliable Narration") == .majorDeliverable)
        #expect(ManageBacClassifier.classify(title: "Cold War Oral Presentation") == .majorDeliverable)
        #expect(ManageBacClassifier.classify(title: "TOK Exhibition Final Project") == .majorDeliverable)

        #expect(ManageBacClassifier.classify(title: "Worksheet 3.2 Practice Problems") == .homework)
        #expect(ManageBacClassifier.classify(title: "Winter Break Holiday") == .generalEvent)
    }

    @Test("Exam schedules spaced review sessions strictly on distinct days before exam day")
    func examGeneratesDistinctPreExamReviewDays() {
        let now = makeDate(day: 10, hour: 9, minute: 0)
        let examDue = makeDate(day: 16, hour: 9, minute: 0) // 6 days away
        let examItem = ManageBacItem(
            externalUID: "exam-1",
            title: "Calculus & Differential Equations Exam",
            subject: "IB Math AA HL",
            dueDate: examDue,
            workType: .examOrQuiz
        )

        let tasks = AcademicPlanner.generateTasks(
            for: examItem,
            calibration: .empty,
            now: now,
            calendar: fixedCalendar
        )

        #expect(tasks.count == 4)
        #expect(tasks.allSatisfy { $0.mustSpreadAcrossDistinctDays })

        let plan = SchedulingEngine.schedule(
            tasks: tasks,
            busyBlocks: [],
            calibration: .empty,
            preferences: AppPreferences(),
            now: now,
            calendar: fixedCalendar
        )

        #expect(plan.assignments.count == 4)
        let assignedDays = plan.assignments.map { fixedCalendar.startOfDay(for: $0.start) }
        #expect(Set(assignedDays).count == 4)

        let examDay = fixedCalendar.startOfDay(for: examDue)
        for day in assignedDays {
            #expect(day < examDay)
        }
        // Chronological order preserved
        for i in 1..<plan.assignments.count {
            #expect(plan.assignments[i - 1].start < plan.assignments[i].start)
        }
    }

    @Test("Projects, essays, presentations, and lab reports get substantial hours and are NEVER crammed into one day")
    func majorDeliverableNeverCrammedIntoOneDay() {
        let now = makeDate(day: 10, hour: 9, minute: 0)
        let due = makeDate(day: 18, hour: 23, minute: 59) // 8 days away
        let labItem = ManageBacItem(
            externalUID: "lab-1",
            title: "Simple Pendulum Damping Lab Report",
            subject: "IB Physics HL",
            dueDate: due,
            workType: .majorDeliverable
        )

        let tasks = AcademicPlanner.generateTasks(
            for: labItem,
            calibration: .empty,
            now: now,
            calendar: fixedCalendar
        )

        #expect(tasks.count >= 4)
        let totalRawMinutes = tasks.map(\.rawEstimatedMinutes).reduce(0, +)
        #expect(totalRawMinutes >= 180)
        #expect(tasks.allSatisfy { $0.mustSpreadAcrossDistinctDays })

        let plan = SchedulingEngine.schedule(
            tasks: tasks,
            busyBlocks: [],
            calibration: .empty,
            preferences: AppPreferences(),
            now: now,
            calendar: fixedCalendar
        )

        #expect(plan.assignments.count == tasks.count)
        let uniqueDays = Set(plan.assignments.map { fixedCalendar.startOfDay(for: $0.start) })
        #expect(uniqueDays.count == tasks.count)
    }

    @Test("Backwards-compatible decoding loads legacy FlowTask and AppPreferences JSON")
    func backwardsCompatibleDecoding() throws {
        let legacyTaskJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "title": "旧版任务",
          "notes": "",
          "category": "coding",
          "priority": 1,
          "energyLevel": "deep",
          "rawEstimatedMinutes": 30,
          "calibratedMinutes": 30,
          "microSteps": [],
          "status": "inbox",
          "createdAt": "2026-12-10T08:00:00Z",
          "actualFocusedSeconds": 0,
          "rescheduleCount": 0
        }
        """
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let decoded = try dec.decode(FlowTask.self, from: Data(legacyTaskJSON.utf8))
        #expect(decoded.title == "旧版任务")
        #expect(decoded.mustSpreadAcrossDistinctDays == false)
        #expect(decoded.parentGroupID == nil)

        let legacyPrefsJSON = """
        {
          "workStartHour": 9,
          "workStartMinute": 0,
          "workEndHour": 18,
          "workEndMinute": 0
        }
        """
        let prefs = try dec.decode(AppPreferences.self, from: Data(legacyPrefsJSON.utf8))
        #expect(prefs.workStartHour == 9)
        #expect(prefs.manageBacAutoSyncEnabled == true)
        #expect(prefs.manageBacICSURL == "")
    }

    @Test("AIService decodes ManageBac extraction JSON with fenced blocks and guards deliverable classification")
    func aiManageBacExtractionJSONDecoding() throws {
        let raw = """
        ```json
        {
          "items": [
            {
              "title": "Unit 5 Integration Quiz",
              "subject": "IB Math AA HL",
              "dueDateISO": "2026-12-14T09:00:00+08:00",
              "workType": "examOrQuiz",
              "details": "Non-calculator quiz",
              "url": "https://demo.managebac.com/student/tasks/1"
            },
            {
              "title": "Internal Assessment Criterion B Lab Report",
              "subject": "IB Physics HL",
              "dueDateISO": "2026-12-20",
              "workType": "examOrQuiz",
              "details": "Submit full PDF",
              "url": null
            }
          ],
          "note": "Extracted 2 tasks"
        }
        ```
        """
        let service = AIService()
        let items = try service.decodeManageBacExtractionJSON(raw, fallbackURL: "https://demo.managebac.com")
        #expect(items.count == 2)
        #expect(items[0].workType == .examOrQuiz)
        #expect(items[0].subject == "IB Math AA HL")
        // Lab Report / Internal Assessment must be guarded as .majorDeliverable even if AI tagged examOrQuiz
        #expect(items[1].workType == .majorDeliverable)
        #expect(items[1].url == "https://demo.managebac.com")
    }

    @Test("ManageBacTextFallbackParser extracts DDLs from rendered ManageBac webpage text")
    func localTextFallbackExtractsDDLsFromManageBacText() {
        let sampleInnerText = """
        Dashboard
        Calendar
        IB Chemistry HL
        Reaction Kinetics Lab Report
        Due Dec 18, 2026
        IB Math AA HL
        Vector Calculus Unit Exam - 2026-12-16
        Show More
        """
        let items = ManageBacTextFallbackParser.parse(pageText: sampleInnerText, pageURL: "https://demo.managebac.cn")
        #expect(items.count == 2)
        #expect(items.contains { $0.title.contains("Vector Calculus Unit Exam") && $0.workType == .examOrQuiz })
        #expect(items.contains { $0.title.contains("Reaction Kinetics Lab Report") && $0.workType == .majorDeliverable })
    }
}
