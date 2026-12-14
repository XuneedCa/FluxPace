import AppKit
import FluxPaceCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var captureController: FloatingCapturePanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            NSApp.windows.first { $0.title.hasPrefix("FluxPace") }?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        captureController?.close()
    }
}

@main
struct FluxPaceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var appState: AppState
    @State private var captureController: FloatingCapturePanelController

    init() {
        let state = AppState()
        let controller = FloatingCapturePanelController(appState: state)
        state.onToggleQuickCapture = { [weak controller] in
            controller?.toggle()
        }
        state.registerGlobalHotKey()
        _appState = State(initialValue: state)
        _captureController = State(initialValue: controller)
    }

    var body: some Scene {
        Window(AppFlavor.displayName, id: "dashboard") {
            DashboardView(appState: appState) {
                captureController.toggle()
            }
            .onAppear {
                appDelegate.captureController = captureController
            }
            .task {
                await appState.requestCalendarPermissionOnFirstLaunchIfNeeded()
                await appState.syncRemindersOnLaunchIfEnabled()
                await appState.checkForUpdatesOnLaunchIfNeeded()
            }
        }
        .defaultSize(width: 1140, height: 740)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("偏好设置...") {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "settings")
                }
                .keyboardShortcut(",", modifiers: [.command])

                Button("检查更新...") {
                    Task { await appState.checkForUpdates(manual: true) }
                }

                Button("新手引导...") {
                    appState.reopenOnboarding()
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("快速捕获") {
                    captureController.toggle()
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button("重排剩余任务") {
                    appState.rescheduleAll(fromNow: true, showFeedback: true)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("同步 ManageBac DDL") {
                    Task { await appState.syncManageBacFromICS(silent: false) }
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            }
        }

        MenuBarExtra {
            MenuBarView(appState: appState) {
                captureController.toggle()
            }
            .onAppear {
                appDelegate.captureController = captureController
            }
        } label: {
            HStack(spacing: 4) {
                menuBarIconView
                if !appState.menuBarTitle.isEmpty {
                    Text(appState.menuBarTitle)
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)

        Window("FluxPace 设置", id: "settings") {
            SettingsView(appState: appState)
        }
        .windowResizability(.contentSize)
    }

    private static let cachedMenuBarTemplateImage: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 2.0, y: 3.0, width: 9.5, height: 3.2), xRadius: 1.6, yRadius: 1.6).fill()
            NSBezierPath(ovalIn: NSRect(x: 12.8, y: 3.0, width: 3.2, height: 3.2)).fill()
            NSBezierPath(roundedRect: NSRect(x: 2.0, y: 7.4, width: 9.2, height: 3.2), xRadius: 1.6, yRadius: 1.6).fill()
            NSBezierPath(roundedRect: NSRect(x: 2.0, y: 11.8, width: 5.2, height: 3.2), xRadius: 1.6, yRadius: 1.6).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    @ViewBuilder
    private var menuBarIconView: some View {
        if appState.activeTask != nil {
            Image(systemName: appState.menuBarSymbol)
        } else {
            Image(nsImage: Self.cachedMenuBarTemplateImage)
        }
    }
}
