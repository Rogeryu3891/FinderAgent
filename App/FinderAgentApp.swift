import AppKit
import SharedCore
import SwiftUI

final class FinderAgentAppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    private let fallbackDispatcher = AgentDispatcher()

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let request = ActionRequest.from(url: url) else { continue }
            if request.kind == .openSettings {
                NSApp.activate(ignoringOtherApps: true)
                NotificationCenter.default.post(name: Notification.Name("com.finderagent.openSettingsWindow"), object: nil)
                continue
            }
            Task { @MainActor in
                if let state = appState {
                    state.dispatcher.dispatch(request)
                } else {
                    fallbackDispatcher.dispatch(request)
                }
            }
        }
    }
}

@main
struct FinderAgentApp: App {
    @NSApplicationDelegateAdaptor(FinderAgentAppDelegate.self) private var delegate
    @StateObject private var state = AppState()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("FinderAgent Settings", id: "settings") {
            MainSettingsView(state: state)
                .onAppear {
                    delegate.appState = state
                    state.refreshDiagnostics()
                }
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("com.finderagent.openSettingsWindow"))) { _ in
                    openWindow(id: "settings")
                    NSApp.activate(ignoringOtherApps: true)
                }
        }
        .defaultSize(width: 680, height: 500)

        MenuBarExtra("FinderAgent", systemImage: "sparkles") {
            let lang = state.config.language
            if case .available(let release) = state.updateStatus {
                Button(L10n.t(lang, zh: "发现新版本 \(release.tagName) — 立即更新", en: "Update to \(release.tagName)...")) {
                    delegate.appState = state
                    openWindow(id: "settings")
                    NSApp.activate(ignoringOtherApps: true)
                    state.installAvailableUpdate()
                }
                Divider()
            }
            Button(L10n.t(lang, zh: "打开设置...", en: "Open Settings...")) {
                delegate.appState = state
                openWindow(id: "settings")
                NSApp.activate(ignoringOtherApps: true)
            }
            Button(L10n.t(lang, zh: "检查更新...", en: "Check for Updates...")) {
                delegate.appState = state
                openWindow(id: "settings")
                NSApp.activate(ignoringOtherApps: true)
                state.checkForUpdates(userInitiated: true)
            }
            Button(L10n.t(lang, zh: "切换为 English", en: "切换为 简体中文")) {
                state.toggleLanguage()
            }
            Button(L10n.t(lang, zh: "打开模板目录", en: "Open Templates Folder")) {
                state.openTemplatesFolder()
            }
            Divider()
            Button(L10n.t(lang, zh: "同步配置到 Finder", en: "Sync Config to Finder")) {
                state.persistConfig()
            }
            Button(L10n.t(lang, zh: "重启 Finder", en: "Relaunch Finder")) {
                state.relaunchFinder()
            }
            Divider()
            Button(L10n.t(lang, zh: "退出 FinderAgent", en: "Quit FinderAgent")) {
                NSApp.terminate(nil)
            }
        }
    }
}
