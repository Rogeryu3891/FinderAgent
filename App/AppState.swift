import AppKit
import FinderSync
import Foundation
import SharedCore
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var config: AppConfig
    @Published var isExtensionEnabled: Bool = false
    @Published var isAccessibilityGranted: Bool = false
    @Published var monitoredVolumes: [String] = []
    @Published var statusMessage: String = ""
    @Published var editingDraft: AgentDraft?

    let configStore = ConfigStore()
    let dispatcher: AgentDispatcher

    init() {
        self.dispatcher = AgentDispatcher(configStore: configStore)
        self.configStore.ensureDirectories()
        var initial = configStore.load()
        if !FileManager.default.fileExists(atPath: configStore.primaryConfigURL.path) {
            initial.defaultTerminal = ExecutableResolver.detectBestTerminal()
            initial.defaultEditor = ExecutableResolver.detectBestEditor()
        }
        self.config = initial
        persistConfig()
        refreshDiagnostics()
    }

    func toggleLanguage() {
        config.language = (config.language == .zhHans) ? .en : .zhHans
        persistConfig()
    }

    func persistConfig() {
        do {
            try configStore.save(config, notifyExtension: true)
            config.customTemplateNames = configStore.scanCustomTemplateNames()
            statusMessage = L10n.t(
                config.language,
                zh: "配置已实时同步至 Finder 扩展",
                en: "Settings synced live to Finder extension"
            )
        } catch {
            statusMessage = L10n.t(
                config.language,
                zh: "保存失败: \(error.localizedDescription)",
                en: "Save failed: \(error.localizedDescription)"
            )
        }
    }

    func refreshDiagnostics() {
        isExtensionEnabled = FIFinderSyncController.isExtensionEnabled
        isAccessibilityGranted = AgentDispatcher.isAccessibilityTrusted()
        var vols: [String] = ["/ (Local Root)"]
        if let mounted = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeLocalizedFormatDescriptionKey, .volumeIsLocalKey],
            options: [.skipHiddenVolumes]
        ) {
            for url in mounted {
                let path = url.path
                if path == "/" || path.hasPrefix("/Volumes/Recovery") || path.contains(".timemachine") {
                    continue
                }
                let vals = try? url.resourceValues(forKeys: [.volumeLocalizedFormatDescriptionKey, .volumeIsLocalKey])
                let kind = (vals?.volumeIsLocal == false) ? "Network / SMB" : (vals?.volumeLocalizedFormatDescription ?? "Local")
                vols.append("\(path) (\(kind))")
            }
        }
        monitoredVolumes = vols
        config.customTemplateNames = configStore.scanCustomTemplateNames()
    }

    func openTemplatesFolder() {
        configStore.ensureDirectories()
        NSWorkspace.shared.open(configStore.templatesDirectory)
    }

    func openExtensionsSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    func requestAccessibility() {
        AgentDispatcher.requestAccessibilityPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        refreshDiagnostics()
    }

    func relaunchFinder() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["Finder"]
        try? p.run()
        statusMessage = L10n.t(config.language, zh: "已重启 Finder", en: "Finder relaunched")
    }

    func resetDefaults() {
        var fresh = AppConfig.default
        fresh.defaultTerminal = ExecutableResolver.detectBestTerminal()
        fresh.defaultEditor = ExecutableResolver.detectBestEditor()
        config = fresh
        persistConfig()
    }
}
