import Foundation

public enum MarkdownNoteExporter {
    @discardableResult
    public static func export(note: MemoNote, toDirectory directoryPath: String) throws -> URL {
        let directoryURL = URL(fileURLWithPath: NSString(string: directoryPath).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd_HHmm"
        let prefix = dateFormatter.string(from: note.createdAt)

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.timeZone = .current

        let sanitizedTitle = sanitizeFilename(note.title)
        let filename = "\(prefix)_\(sanitizedTitle).md"
        let fileURL = directoryURL.appendingPathComponent(filename)

        var lines: [String] = []
        lines.append("---")
        lines.append("title: \"\(escapeYAML(note.title))\"")
        lines.append("date: \(isoFormatter.string(from: note.createdAt))")
        lines.append("category: \(note.category.displayName)")
        if !note.tags.isEmpty {
            let tagList = note.tags.map { "\"\(escapeYAML($0))\"" }.joined(separator: ", ")
            lines.append("tags: [\(tagList)]")
        }
        if let amount = note.amount, !amount.isEmpty {
            lines.append("amount: \"\(escapeYAML(amount))\"")
        }
        if let imagePath = note.sourceImagePath, !imagePath.isEmpty {
            lines.append("attachment: \"\(escapeYAML(imagePath))\"")
        }
        lines.append("---")
        lines.append("")
        lines.append("# \(note.title)")
        lines.append("")
        if !note.content.isEmpty {
            lines.append(note.content)
            lines.append("")
        }
        if let imagePath = note.sourceImagePath, !imagePath.isEmpty {
            lines.append("![Attachment](\(URL(fileURLWithPath: imagePath).absoluteString))")
            lines.append("")
        }

        let markdown = lines.joined(separator: "\n")
        try markdown.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    public static func sanitizeFilename(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let parts = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: invalid)
        let joined = parts.joined(separator: "-")
            .replacingOccurrences(of: " ", with: "-")
        let trimmed = joined.trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return trimmed.isEmpty ? "note" : String(trimmed.prefix(48))
    }

    private static func escapeYAML(_ text: String) -> String {
        text.replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
    }
}
