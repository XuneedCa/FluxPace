import AppKit
import FlowBlockCore
import SwiftUI

struct NotesView: View {
    @Bindable var appState: AppState
    @State private var selectedCategory: NoteCategory?
    @State private var searchText: String = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button("全部") { selectedCategory = nil }
                    .buttonStyle(.bordered)
                    .tint(selectedCategory == nil ? .accentColor : .secondary)
                    .controlSize(.small)

                ForEach(NoteCategory.allCases) { cat in
                    Button {
                        selectedCategory = cat
                    } label: {
                        Label(cat.displayName, systemImage: cat.symbolName)
                    }
                    .buttonStyle(.bordered)
                    .tint(selectedCategory == cat ? cat.tintColor : .secondary)
                    .controlSize(.small)
                }

                Spacer()

                Button {
                    let path = NSString(string: appState.preferences.notesDirectoryPath).expandingTildeInPath
                    try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                } label: {
                    Label("打开笔记文件夹", systemImage: "folder")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            if filteredNotes.isEmpty {
                ContentUnavailableView(
                    "暂无 MemoDrop 笔记",
                    systemImage: "tray",
                    description: Text("按 \(appState.preferences.hotKeyPreset.displayName) 记录灵感、书影音或消费账单，会自动转为本地 Markdown 归档。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredNotes) { note in
                            noteCard(note)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .searchable(text: $searchText, prompt: "搜索标题、内容或标签")
        .navigationTitle("碎片笔记")
    }

    private var filteredNotes: [MemoNote] {
        appState.notes.filter { note in
            if let selectedCategory, note.category != selectedCategory {
                return false
            }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return note.title.lowercased().contains(q)
                || note.content.lowercased().contains(q)
                || note.tags.contains { $0.lowercased().contains(q) }
        }
    }

    private func noteCard(_ note: MemoNote) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(note.category.displayName, systemImage: note.category.symbolName)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(note.category.tintColor.opacity(0.16), in: Capsule())
                    .foregroundStyle(note.category.tintColor)

                if let amount = note.amount, !amount.isEmpty {
                    Text(amount)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.green)
                }

                Spacer()

                Text(FlowFormatters.shortDateTime.string(from: note.createdAt))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Text(note.title)
                .font(.headline)

            if !note.content.isEmpty {
                Text(note.content)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }

            if let imagePath = note.sourceImagePath, let nsImage = NSImage(contentsOfFile: imagePath) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack {
                ForEach(note.tags, id: \.self) { tag in
                    Text("#\(tag)")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }

                Spacer()

                if let mdPath = note.markdownFilePath, FileManager.default.fileExists(atPath: mdPath) {
                    Button("打开 Markdown") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: mdPath))
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)

                    Button("在 Finder 中显示") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: mdPath)])
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                }

                Button(role: .destructive) {
                    appState.deleteNote(id: note.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
