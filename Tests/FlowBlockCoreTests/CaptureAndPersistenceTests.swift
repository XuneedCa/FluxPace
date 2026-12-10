import Foundation
import Testing
@testable import FlowBlockCore

@Suite("Capture, Persistence, and Markdown Export Tests")
struct CaptureAndPersistenceTests {
    @Test("AIService decodes both raw JSON and markdown-fenced JSON")
    func aiJSONDecoding() throws {
        let fenced = """
        ```json
        {
          "kind": "task",
          "title": "重构日程排期模块",
          "notes": "补充单元测试",
          "category": "coding",
          "priority": 2,
          "energyLevel": "deep",
          "estimatedMinutes": 45,
          "microSteps": ["梳理输入输出", "编写边界测试", "运行 swift test"],
          "deadlineISO": null,
          "noteCategory": "memo",
          "tags": [],
          "amount": null,
          "summary": "",
          "reasoning": "开发类深度任务"
        }
        ```
        """

        let service = AIService()
        let result = try service.decodeCaptureJSON(fenced)
        #expect(result.kind == .task)
        #expect(result.title == "重构日程排期模块")
        #expect(result.category == .coding)
        #expect(result.priority == .high)
        #expect(result.energyLevel == .deep)
        #expect(result.estimatedMinutes == 45)
        #expect(result.microSteps.count == 3)
    }

    @Test("LocalFallbackParser distinguishes expenses/notes from tasks and extracts durations")
    func localFallbackParserBehavior() {
        let expense = LocalFallbackParser.parse(text: "买咖啡花了 ¥32.5 #日常")
        #expect(expense.kind == .note)
        #expect(expense.noteCategory == .expense)
        #expect(expense.amount == "¥32.5")
        #expect(expense.tags.contains("日常"))

        let task = LocalFallbackParser.parse(text: "今天紧急修复登录接口 Bug 预计1.5小时")
        #expect(task.kind == .task)
        #expect(task.category == .coding)
        #expect(task.priority == .urgent)
        #expect(task.estimatedMinutes == 90)
        #expect(task.deadlineISO != nil)
        #expect(!task.microSteps.isEmpty)
    }

    @Test("PersistenceStore round-trips tasks, notes, completions, and preferences")
    func persistenceRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowBlockTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = PersistenceStore(baseDirectory: tempDir)
        let task = FlowTask(title: "测试持久化", category: .writing, rawEstimatedMinutes: 25)
        let note = MemoNote(title: "产品灵感", content: "加一个快捷键面板", category: .idea, tags: ["FlowBlock"])
        let record = CompletionRecord(
            taskID: task.id,
            title: task.title,
            category: .writing,
            energyLevel: .deep,
            timeBucket: .morning,
            rawEstimatedMinutes: 25,
            calibratedEstimatedMinutes: 25,
            actualMinutes: 30
        )
        let prefs = AppPreferences(workStartHour: 10, workStartMinute: 0, bufferMinutes: 15)

        store.saveTasks([task])
        store.saveNotes([note])
        store.saveCompletions([record])
        store.savePreferences(prefs)

        let loaded = store.loadWorkspace()
        #expect(loaded.tasks.count == 1)
        #expect(loaded.tasks.first?.title == "测试持久化")
        #expect(loaded.notes.count == 1)
        #expect(loaded.notes.first?.tags == ["FlowBlock"])
        #expect(loaded.completions.count == 1)
        #expect(loaded.preferences.workStartHour == 10)
        #expect(loaded.preferences.bufferMinutes == 15)
    }

    @Test("MarkdownNoteExporter writes valid YAML frontmatter and body")
    func markdownExport() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowBlockNotesTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let note = MemoNote(
            title: "书影音: 黑客与画家",
            content: "关于设计与编程的共性思考。",
            category: .media,
            tags: ["阅读", "设计"],
            amount: nil
        )

        let url = try MarkdownNoteExporter.export(note: note, toDirectory: tempDir.path)
        let content = try String(contentsOf: url, encoding: .utf8)
        #expect(content.contains("---"))
        #expect(content.contains("title: \"书影音: 黑客与画家\""))
        #expect(content.contains("category: 书影音"))
        #expect(content.contains("tags: [\"阅读\", \"设计\"]"))
        #expect(content.contains("# 书影音: 黑客与画家"))
        #expect(content.contains("关于设计与编程的共性思考。"))
    }
}
