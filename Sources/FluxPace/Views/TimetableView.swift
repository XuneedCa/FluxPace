import AppKit
import FluxPaceCore
import SwiftUI
import UniformTypeIdentifiers

struct TimetableView: View {
    enum SubTab: String, CaseIterable {
        case weeklyGrid = "周课表"
        case studyWindows = "作业可用时段"
    }

    @Bindable var appState: AppState
    @State private var subTab: SubTab = .weeklyGrid
    @State private var showWebSheet = false
    @State private var showPasteSheet = false
    @State private var editingCourse: CourseSlot?
    @State private var showAddCourse = false
    @State private var showClearCalendarAlert = false

    var body: some View {
        Group {
            switch subTab {
            case .weeklyGrid:
                weeklyGridView
            case .studyWindows:
                StudyWindowsEditorView(appState: appState)
            }
        }
        .navigationTitle("课表与作业时段")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("", selection: $subTab) {
                    ForEach(SubTab.allCases, id: \.self) { t in
                        Text(t.rawValue).tag(t)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showWebSheet = true
                } label: {
                    Label("教务系统抓取", systemImage: "globe")
                }

                Button {
                    showAddCourse = true
                } label: {
                    Label("添加课程", systemImage: "plus")
                }

                Menu {
                    Button {
                        showPasteSheet = true
                    } label: {
                        Label("粘贴 / 截图 AI 识别", systemImage: "sparkles.rectangle.stack")
                    }

                    Divider()

                    Button {
                        appState.loadSampleTimetableData()
                    } label: {
                        Label("加载示例课表（含晚自习）", systemImage: "wand.and.stars")
                    }

                    if appState.calendarAuthState.canReadAndWrite {
                        Divider()

                        Button(role: .destructive) {
                            showClearCalendarAlert = true
                        } label: {
                            Label("清空 FluxPace 日历写入...", systemImage: "calendar.badge.minus")
                        }
                    }
                } label: {
                    Label("更多课程操作", systemImage: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showWebSheet) {
            TimetableWebSheet(appState: appState)
        }
        .sheet(isPresented: $showPasteSheet) {
            TimetablePasteExtractSheet(appState: appState)
        }
        .sheet(isPresented: $showAddCourse) {
            CourseEditorSheet(course: nil) { newCourse in
                appState.upsertCourseSlot(newCourse)
            }
        }
        .sheet(item: $editingCourse) { course in
            CourseEditorSheet(course: course) { updated in
                appState.upsertCourseSlot(updated)
            }
        }
        .alert("确认清空 FluxPace 写入的系统日历日程？", isPresented: $showClearCalendarAlert) {
            Button("取消", role: .cancel) {}
            Button("确认清空", role: .destructive) {
                appState.clearAllCalendarWrites()
            }
        } message: {
            Text("将仅删除由 FluxPace 写入系统日历的任务块与课表事件，其他个人日程不受影响。")
        }
    }

    private var weeklyGridView: some View {
        Group {
            if appState.timetable.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("尚未导入每周课表")
                        .font(.title3.weight(.semibold))
                    Text("点击右上角「教务系统抓取」登录你的教务平台自动识别课表，或粘贴课表截图由 AI 提取。晚自习与自习课会自动标为可写作业时段。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                    FluxGlassGroup(spacing: 10) {
                        HStack(spacing: 10) {
                            Button("登录教务系统抓取") { showWebSheet = true }
                                .fluxGlassButton(prominent: true)
                            Button("粘贴/截图 AI 识别") { showPasteSheet = true }
                                .fluxGlassButton(prominent: false)
                            Button("加载示例课表（含晚自习）") { appState.loadSampleTimetableData() }
                                .fluxGlassButton(prominent: false)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(32)
            } else {
                let regularCount = appState.timetable.filter { !$0.isStudyPeriod }.count
                let studyCount = appState.timetable.filter(\.isStudyPeriod).count
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Text("已导入 \(regularCount) 节正式课 · \(studyCount) 节自习/晚自习（自动纳入可写作业时段）")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Toggle(
                                "课表写入系统日历",
                                isOn: Binding(
                                    get: { appState.preferences.syncTimetableToCalendar },
                                    set: { appState.setSyncTimetableToCalendar($0) }
                                )
                            )
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .font(.caption)
                        }

                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 7), spacing: 10) {
                            ForEach(1...7, id: \.self) { day in
                                dayColumn(weekday: day)
                            }
                        }
                    }
                    .padding(18)
                }
                .fluxScrollEdgeSoft()
            }
        }
    }

    private func dayColumn(weekday: Int) -> some View {
        let dayCourses = appState.timetable
            .filter { $0.weekday == weekday }
            .sorted { $0.startMinutesFromMidnight < $1.startMinutesFromMidnight }
        let isToday = CourseSlot.isoWeekday(for: Date()) == weekday

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(CourseSlot.weekdayShortName(weekday))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isToday ? Color.accentColor : .primary)
                Spacer()
                if isToday {
                    Text("今天")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.bottom, 2)

            if dayCourses.isEmpty {
                Text("无课")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, minHeight: 70)
                    .background(Color.primary.opacity(0.02), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                ForEach(dayCourses) { course in
                    courseCard(course)
                }
            }
        }
        .padding(10)
        .fluxContentCard(cornerRadius: 16)
    }

    private func courseCard(_ course: CourseSlot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(course.timeRangeString)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                if course.isStudyPeriod {
                    Text("自习·可写作业")
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.green.opacity(0.18), in: Capsule())
                        .foregroundStyle(.green)
                }
            }

            Text(course.name)
                .font(.caption.weight(.semibold))
                .lineLimit(2)

            if !course.location.isEmpty || !course.teacher.isEmpty {
                Text([course.location, course.teacher].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            (course.isStudyPeriod ? Color.green : Color.indigo).opacity(0.11),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder((course.isStudyPeriod ? Color.green : Color.indigo).opacity(0.28), lineWidth: 1)
        )
        .contextMenu {
            Button(course.isStudyPeriod ? "标记为正式课（排期避开）" : "标记为自习课（可用于写作业）") {
                appState.toggleCourseStudyPeriod(id: course.id)
            }
            Button("编辑") { editingCourse = course }
            Divider()
            Button("删除", role: .destructive) { appState.deleteCourseSlot(id: course.id) }
        }
        .onTapGesture {
            editingCourse = course
        }
    }
}

// MARK: - Study Windows Editor

private struct StudyWindowsEditorView: View {
    @Bindable var appState: AppState
    @State private var windows: [StudyWindow] = []
    @State private var useCustomWindows: Bool = true
    @State private var avoidClasses: Bool = true
    @State private var includeStudyPeriods: Bool = true
    @State private var classBuffer: Int = 5

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox("排期时段策略") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("启用自定义「可用于写作业的时段」（关闭则回退为全局早晚工作时段）", isOn: $useCustomWindows)
                        Toggle("自动避开周课表中的正式课程", isOn: $avoidClasses)
                        Toggle("自动将周课表中的「晚自习 / 自习课」纳入可写作业时段", isOn: $includeStudyPeriods)
                        Stepper("课间缓冲：\(classBuffer) 分钟", value: $classBuffer, in: 0...20, step: 5)
                            .frame(width: 240)
                    }
                    .padding(6)
                }

                HStack {
                    Text("自定义每周作业可用时间段")
                        .font(.headline)
                    Spacer()
                    FluxGlassGroup(spacing: 8) {
                        HStack(spacing: 8) {
                            Button("添加晚自习 (19:00–21:30)") {
                                windows.append(StudyWindow(
                                    label: "晚自习专注",
                                    weekdays: [1, 2, 3, 4, 5],
                                    startHour: 19,
                                    startMinute: 0,
                                    endHour: 21,
                                    endMinute: 30,
                                    isEnabled: true
                                ))
                            }
                            .fluxGlassButton(prominent: false)
                            .controlSize(.small)

                            Button {
                                windows.append(StudyWindow(
                                    label: "新作业时段",
                                    weekdays: [1, 2, 3, 4, 5],
                                    startHour: 18,
                                    startMinute: 30,
                                    endHour: 21,
                                    endMinute: 0,
                                    isEnabled: true
                                ))
                            } label: {
                                Label("新增时段", systemImage: "plus")
                            }
                            .fluxGlassButton(prominent: false)
                            .controlSize(.small)

                            Button("应用并立即重排") {
                                applyChanges()
                            }
                            .fluxGlassButton(prominent: true)
                            .controlSize(.small)
                        }
                    }
                }

                ForEach($windows) { $window in
                    StudyWindowCard(window: $window) {
                        windows.removeAll { $0.id == window.id }
                    }
                }
            }
            .padding(18)
        }
        .fluxScrollEdgeSoft()
        .onAppear {
            windows = appState.preferences.studyWindows
            useCustomWindows = appState.preferences.useCustomStudyWindows
            avoidClasses = appState.preferences.avoidTimetableClasses
            includeStudyPeriods = appState.preferences.includeStudyPeriodClasses
            classBuffer = appState.preferences.classBufferMinutes
        }
    }

    private func applyChanges() {
        var prefs = appState.preferences
        prefs.useCustomStudyWindows = useCustomWindows
        prefs.studyWindows = windows
        prefs.avoidTimetableClasses = avoidClasses
        prefs.includeStudyPeriodClasses = includeStudyPeriods
        prefs.classBufferMinutes = classBuffer
        appState.updatePreferences(prefs)
        appState.rescheduleAll(fromNow: true, showFeedback: true)
    }
}

private struct StudyWindowCard: View {
    @Binding var window: StudyWindow
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Toggle("", isOn: $window.isEnabled).labelsHidden()
                TextField("时段名称", text: $window.label)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)

                Spacer()

                Text(window.timeRangeString)
                    .font(.subheadline.weight(.semibold).monospacedDigit())

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }

            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    ForEach(1...7, id: \.self) { day in
                        let selected = window.weekdays.contains(day)
                        Button(CourseSlot.weekdayShortName(day)) {
                            if selected {
                                window.weekdays.removeAll { $0 == day }
                            } else {
                                window.weekdays.append(day)
                                window.weekdays.sort()
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(selected ? .accentColor : .secondary)
                        .controlSize(.mini)
                    }
                }

                Spacer()

                HStack(spacing: 6) {
                    Text("开始")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("", selection: $window.startHour) {
                        ForEach(6...23, id: \.self) { h in Text(String(format: "%02d", h)).tag(h) }
                    }
                    .labelsHidden()
                    .frame(width: 58)
                    Picker("", selection: $window.startMinute) {
                        ForEach([0, 15, 30, 45], id: \.self) { m in Text(String(format: "%02d", m)).tag(m) }
                    }
                    .labelsHidden()
                    .frame(width: 58)

                    Text("结束")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("", selection: $window.endHour) {
                        ForEach(6...23, id: \.self) { h in Text(String(format: "%02d", h)).tag(h) }
                    }
                    .labelsHidden()
                    .frame(width: 58)
                    Picker("", selection: $window.endMinute) {
                        ForEach([0, 15, 30, 45], id: \.self) { m in Text(String(format: "%02d", m)).tag(m) }
                    }
                    .labelsHidden()
                    .frame(width: 58)
                }
            }
        }
        .padding(14)
        .fluxContentCard(cornerRadius: 16)
    }
}

// MARK: - Paste / Screenshot Timetable Sheet & Course Editor

private struct TimetablePasteExtractSheet: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var textInput: String = ""
    @State private var imageData: Data?
    @State private var result: TimetableAIExtractionResult?
    @State private var drafts: [DraftCourseSlot] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("粘贴课表文本或截图，AI 自动识别课程与晚自习", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                Button("粘贴剪贴板") { pasteClipboard() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("选图") { pickImage() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            TextEditor(text: $textInput)
                .font(.body)
                .frame(height: 110)
                .padding(6)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            if let imageData, let img = NSImage(data: imageData) {
                HStack {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 72, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Text("已附带课表截图")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("移除") { self.imageData = nil }
                        .font(.caption)
                        .buttonStyle(.borderless)
                }
            }

            if let result {
                Text(result.summaryNote)
                    .font(.caption)
                    .foregroundStyle(result.usedAI ? .green : .orange)

                List {
                    ForEach($drafts) { $draft in
                        HStack {
                            Toggle("", isOn: $draft.isSelected).labelsHidden()
                            Text(CourseSlot.weekdayShortName(draft.slot.weekday))
                                .font(.caption2.weight(.semibold))
                                .frame(width: 34, alignment: .leading)
                            Text(draft.slot.timeRangeString)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Text(draft.slot.name)
                                .font(.caption.weight(.medium))
                            Spacer()
                            Toggle("自习", isOn: $draft.slot.isStudyPeriod)
                                .toggleStyle(.checkbox)
                                .font(.caption2)
                        }
                    }
                }
                .frame(height: 170)
                .listStyle(.bordered)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                if drafts.isEmpty {
                    Button {
                        Task { await runExtract() }
                    } label: {
                        if appState.isSyncingTimetable { ProgressView().controlSize(.small) } else { Text("AI 识别课表") }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled((textInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && imageData == nil) || appState.isSyncingTimetable)
                } else {
                    Button("导入选中课程并重排") {
                        appState.replaceTimetable(drafts.filter(\.isSelected).map(\.slot))
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(drafts.filter(\.isSelected).isEmpty)
                }
            }
        }
        .padding(18)
        .frame(width: 620)
    }

    private func runExtract() async {
        let res = await appState.extractTimetableWithAI(
            pageText: textInput,
            pageURL: appState.preferences.academicPortalURL,
            screenshotPNG: imageData
        )
        result = res
        drafts = res.slots.map { DraftCourseSlot(slot: $0, isSelected: true) }
    }

    private func pasteClipboard() {
        let pb = NSPasteboard.general
        if let img = NSImage(pasteboard: pb),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            self.imageData = png
        }
        if let str = pb.string(forType: .string), !str.isEmpty {
            textInput = str
        }
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            self.imageData = data
        }
    }
}

private struct CourseEditorSheet: View {
    let course: CourseSlot?
    let onSave: (CourseSlot) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var weekday: Int = 1
    @State private var startHour: Int = 8
    @State private var startMinute: Int = 0
    @State private var endHour: Int = 8
    @State private var endMinute: Int = 45
    @State private var location: String = ""
    @State private var teacher: String = ""
    @State private var isStudyPeriod: Bool = false

    var body: some View {
        Form {
            TextField("课程名称", text: $name)
            Picker("星期", selection: $weekday) {
                ForEach(1...7, id: \.self) { d in Text(CourseSlot.weekdayShortName(d)).tag(d) }
            }
            HStack {
                Text("开始")
                Picker("", selection: $startHour) { ForEach(6...23, id: \.self) { Text("\($0)时").tag($0) } }.labelsHidden()
                Picker("", selection: $startMinute) { ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { Text("\($0)分").tag($0) } }.labelsHidden()
            }
            HStack {
                Text("结束")
                Picker("", selection: $endHour) { ForEach(6...23, id: \.self) { Text("\($0)时").tag($0) } }.labelsHidden()
                Picker("", selection: $endMinute) { ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { Text("\($0)分").tag($0) } }.labelsHidden()
            }
            TextField("教室/地点", text: $location)
            TextField("教师", text: $teacher)
            Toggle("自习课 / 晚自习（可用于写作业）", isOn: $isStudyPeriod)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    let slot = CourseSlot(
                        id: course?.id ?? UUID(),
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        weekday: weekday,
                        startHour: startHour,
                        startMinute: startMinute,
                        endHour: endHour,
                        endMinute: endMinute,
                        location: location,
                        teacher: teacher,
                        isStudyPeriod: isStudyPeriod
                    )
                    onSave(slot)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (endHour * 60 + endMinute) <= (startHour * 60 + startMinute))
            }
        }
        .padding(18)
        .frame(width: 400)
        .onAppear {
            if let course {
                name = course.name
                weekday = course.weekday
                startHour = course.startHour
                startMinute = course.startMinute
                endHour = course.endHour
                endMinute = course.endMinute
                location = course.location
                teacher = course.teacher
                isStudyPeriod = course.isStudyPeriod
            }
        }
    }
}
