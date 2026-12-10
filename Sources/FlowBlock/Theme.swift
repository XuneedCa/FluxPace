import FlowBlockCore
import SwiftUI

extension TaskCategory {
    var tintColor: Color {
        switch self {
        case .coding: return .indigo
        case .writing: return .teal
        case .communication: return .orange
        case .design: return .pink
        case .learning: return .blue
        case .admin: return .secondary
        case .life: return .green
        }
    }
}

extension TaskPriority {
    var tintColor: Color {
        switch self {
        case .urgent: return .red
        case .high: return .orange
        case .normal: return .blue
        case .low: return .secondary
        }
    }
}

extension NoteCategory {
    var tintColor: Color {
        switch self {
        case .idea: return .yellow
        case .expense: return .green
        case .media: return .purple
        case .excerpt: return .cyan
        case .memo: return .blue
        }
    }
}

extension AcademicWorkType {
    var tintColor: Color {
        switch self {
        case .examOrQuiz: return .orange
        case .majorDeliverable: return .purple
        case .homework: return .blue
        case .generalEvent: return .secondary
        case .nonTaskScore: return .secondary
        }
    }
}

enum FlowFormatters {
    static let timeOnly: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df
    }()

    static let shortDateTime: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MM/dd HH:mm"
        return df
    }()

    static let monthDay: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "M月d日 EEEE"
        df.locale = Locale(identifier: "zh_CN")
        return df
    }()

    static let shortMonthDay: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "M/d EEE"
        df.locale = Locale(identifier: "zh_CN")
        return df
    }()

    static func countdownString(remainingSeconds: Int) -> String {
        let isOvertime = remainingSeconds < 0
        let absSec = abs(remainingSeconds)
        let mins = absSec / 60
        let secs = absSec % 60
        let prefix = isOvertime ? "+" : ""
        return String(format: "%@%02d:%02d", prefix, mins, secs)
    }

    static func durationBadge(minutes: Int) -> String {
        if minutes >= 60 {
            let h = minutes / 60
            let m = minutes % 60
            return m == 0 ? "\(h)h" : "\(h)h\(m)m"
        }
        return "\(minutes)m"
    }
}
