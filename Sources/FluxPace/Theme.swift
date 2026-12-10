import FluxPaceCore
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

// MARK: - macOS 26 Liquid Glass & Surface Helpers

struct FluxGlassGroup<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat = 6, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
    }
}

struct FluxGlassSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let interactive: Bool
    let tint: Color?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency {
            content
                .background(Color(nsColor: .windowBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
        } else if #available(macOS 26.0, *) {
            content
                .glassEffect(configuredGlass, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        }
    }

    @available(macOS 26.0, *)
    private var configuredGlass: Glass {
        var glass = Glass.regular
        if let tint {
            glass = glass.tint(tint)
        }
        if interactive {
            glass = glass.interactive(true)
        }
        return glass
    }
}

private struct FluxGlassButtonModifier: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                content
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
            } else {
                content
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
            }
        } else {
            if prominent {
                content
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
            } else {
                content
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
        }
    }
}

private struct FluxScrollEdgeSoftModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
    }
}

extension View {
    /// Floating Liquid Glass surface for functional HUD / toast layers (never for content cards).
    func fluxGlassSurface(cornerRadius: CGFloat = 20, interactive: Bool = false, tint: Color? = nil) -> some View {
        modifier(FluxGlassSurfaceModifier(cornerRadius: cornerRadius, interactive: interactive, tint: tint))
    }

    /// System glass capsule button on macOS 26+ with clean capsule fallback on earlier releases.
    func fluxGlassButton(prominent: Bool = false) -> some View {
        modifier(FluxGlassButtonModifier(prominent: prominent))
    }

    /// Soft top scroll edge transition under macOS 26 floating glass toolbars.
    func fluxScrollEdgeSoft() -> some View {
        modifier(FluxScrollEdgeSoftModifier())
    }

    /// Elevated content-layer card surface (uses standard subtle fill/stroke, never Liquid Glass).
    func fluxContentCard(cornerRadius: CGFloat = 16, highlightColor: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(Color.primary.opacity(0.04), in: shape)
            .overlay(
                shape.strokeBorder(
                    highlightColor?.opacity(0.45) ?? Color.primary.opacity(0.08),
                    lineWidth: 1
                )
            )
    }
}
