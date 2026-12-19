import AppKit
import SharedCore
import SwiftUI

final class FinderAgentAppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    var openSettingsHandler: (() -> Void)?
    private let fallbackConfigStore = ConfigStore()
    private let fallbackDispatcher = AgentDispatcher()

    func application(_ application: NSApplication, open urls: [URL]) {
        DispatchQueue.global(qos: .utility).async {
            ConfigStore.purgeStaleRequests()
        }
        for url in urls {
            Task { @MainActor in
                var expectedToken: String
                if let state = self.appState {
                    expectedToken = state.config.ipcToken
                } else {
                    expectedToken = self.fallbackConfigStore.load().ipcToken
                }
                if expectedToken.isEmpty {
                    expectedToken = self.fallbackConfigStore.mirrorIPCToken() ?? ""
                }

                // Fail closed: never accept finderagent:// requests without a token,
                // otherwise any process or web page could trigger configured actions.
                guard !expectedToken.isEmpty,
                      let request = ActionRequest.from(
                          url: url,
                          expectedToken: expectedToken,
                          requestsDirectory: ConfigStore.finderSyncRequestsDirectory()
                      ) else {
                    return
                }

                if request.kind == .openSettings {
                    self.bringSettingsWindowToFront()
                    return
                }

                if let state = self.appState {
                    state.dispatcher.dispatch(request, configOverride: state.config)
                } else {
                    self.fallbackDispatcher.dispatch(request)
                }
            }
        }
    }

    @MainActor
    func bringSettingsWindowToFront() {
        NSApp.activate(ignoringOtherApps: true)
        if let existing = NSApp.windows.first(where: {
            $0.identifier?.rawValue == "settings" || $0.title == "FinderAgent Settings"
        }) {
            existing.makeKeyAndOrderFront(nil)
        } else if let handler = openSettingsHandler {
            handler()
        } else {
            NotificationCenter.default.post(name: Notification.Name("com.finderagent.openSettingsWindow"), object: nil)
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
                    delegate.openSettingsHandler = { openWindow(id: "settings") }
                    state.refreshDiagnostics()
                }
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("com.finderagent.openSettingsWindow"))) { _ in
                    openWindow(id: "settings")
                    NSApp.activate(ignoringOtherApps: true)
                }
        }
        .defaultSize(width: 680, height: 500)

        MenuBarExtra {
            let lang = state.config.language
            if case .available(let release) = state.updateStatus {
                Button(L10n.t(lang, zh: "发现新版本 \(release.tagName) — 立即更新", en: "Update to \(release.tagName)...")) {
                    delegate.appState = state
                    delegate.openSettingsHandler = { openWindow(id: "settings") }
                    openWindow(id: "settings")
                    NSApp.activate(ignoringOtherApps: true)
                    state.installAvailableUpdate()
                }
                Divider()
            }
            Button(L10n.t(lang, zh: "打开设置...", en: "Open Settings...")) {
                delegate.appState = state
                delegate.openSettingsHandler = { openWindow(id: "settings") }
                openWindow(id: "settings")
                NSApp.activate(ignoringOtherApps: true)
            }
            Button(L10n.t(lang, zh: "检查更新...", en: "Check for Updates...")) {
                delegate.appState = state
                delegate.openSettingsHandler = { openWindow(id: "settings") }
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
                state.persistConfig(force: true)
            }
            Button(L10n.t(lang, zh: "重启 Finder", en: "Relaunch Finder")) {
                state.relaunchFinder()
            }
            Divider()
            Button(L10n.t(lang, zh: "退出 FinderAgent", en: "Quit FinderAgent")) {
                NSApp.terminate(nil)
            }
        } label: {
            Label("FinderAgent", systemImage: "sparkles")
                .onAppear {
                    delegate.appState = state
                    delegate.openSettingsHandler = { openWindow(id: "settings") }
                }
        }
    }
}
