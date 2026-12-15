import Foundation

public enum PomodoroEvent: Sendable, Hashable {
    case none
    case restRecommended(focusedMinutes: Int, suggestedBreakMinutes: Int)
    case breakFinished
}

/// Tracks continuous focus duration, rest prompts, and break countdowns without AppKit dependencies.
public struct PomodoroRhythmState: Sendable, Hashable {
    public var continuousFocusSeconds: Int
    public var isOnBreak: Bool
    public var breakRemainingSeconds: Int
    public var pendingBreakPrompt: Bool
    public var completedFocusCycles: Int

    public init(
        continuousFocusSeconds: Int = 0,
        isOnBreak: Bool = false,
        breakRemainingSeconds: Int = 0,
        pendingBreakPrompt: Bool = false,
        completedFocusCycles: Int = 0
    ) {
        self.continuousFocusSeconds = max(0, continuousFocusSeconds)
        self.isOnBreak = isOnBreak
        self.breakRemainingSeconds = max(0, breakRemainingSeconds)
        self.pendingBreakPrompt = pendingBreakPrompt
        self.completedFocusCycles = max(0, completedFocusCycles)
    }

    @discardableResult
    public mutating func advanceFocus(
        by seconds: Int,
        enabled: Bool,
        focusMinutes: Int,
        breakMinutes: Int
    ) -> PomodoroEvent {
        guard enabled, !isOnBreak, seconds > 0 else { return .none }
        let clampedFocus = max(15, min(90, focusMinutes))
        let clampedBreak = max(3, min(30, breakMinutes))
        let thresholdSeconds = clampedFocus * 60

        let previous = continuousFocusSeconds
        continuousFocusSeconds += seconds

        if previous < thresholdSeconds && continuousFocusSeconds >= thresholdSeconds {
            pendingBreakPrompt = true
            return .restRecommended(focusedMinutes: clampedFocus, suggestedBreakMinutes: clampedBreak)
        }
        return .none
    }

    public mutating func startBreak(breakMinutes: Int) {
        let clampedBreak = max(3, min(30, breakMinutes))
        pendingBreakPrompt = false
        isOnBreak = true
        breakRemainingSeconds = clampedBreak * 60
        continuousFocusSeconds = 0
        completedFocusCycles += 1
    }

    public mutating func snoozeBreakPrompt() {
        pendingBreakPrompt = false
        continuousFocusSeconds = 0
    }

    @discardableResult
    public mutating func advanceBreak(by seconds: Int) -> PomodoroEvent {
        guard isOnBreak, seconds > 0 else { return .none }
        breakRemainingSeconds = max(0, breakRemainingSeconds - seconds)
        if breakRemainingSeconds == 0 {
            isOnBreak = false
            return .breakFinished
        }
        return .none
    }

    public mutating func endBreakEarly() {
        isOnBreak = false
        breakRemainingSeconds = 0
        pendingBreakPrompt = false
    }
}
