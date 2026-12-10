import AppKit
import FlowBlockCore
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
            NSApp.windows.first { $0.title.hasPrefix("FlowBlock") }?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        captureController?.close()
    }
}

@main
struct FlowBlockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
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
        }
        .defaultSize(width: 1140, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("快速捕获任务 / 笔记") {
                    captureController.toggle()
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button("重排剩余日程") {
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

        Window("FlowBlock 设置", id: "settings") {
            SettingsView(appState: appState)
        }
        .windowResizability(.contentSize)
    }

    @ViewBuilder
    private var menuBarIconView: some View {
        if appState.activeTask != nil {
            Image(systemName: appState.menuBarSymbol)
        } else if let nsImage = loadMenuBarTemplateImage() {
            Image(nsImage: nsImage)
        } else {
            Image(systemName: appState.menuBarSymbol)
        }
    }

    private func loadMenuBarTemplateImage() -> NSImage? {
        guard let iconURL = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "png"),
              let nsImage = NSImage(contentsOf: iconURL) else {
            return nil
        }
        nsImage.size = NSSize(width: 18, height: 18)
        nsImage.isTemplate = true
        return nsImage
    }
}
