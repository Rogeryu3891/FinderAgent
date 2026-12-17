import AppKit
import Darwin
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
        ExecutableResolver.invalidateCache()
        isExtensionEnabled = FIFinderSyncController.isExtensionEnabled
        isAccessibilityGranted = AgentDispatcher.isAccessibilityTrusted()
        config.customTemplateNames = configStore.scanCustomTemplateNames()

        // Non-blocking mount table lookup (MNT_NOWAIT avoids hanging on sleeping SMB servers)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let vols = AppState.readMountedVolumesNonBlocking()
            DispatchQueue.main.async {
                self?.monitoredVolumes = vols
            }
        }
    }

    private nonisolated static func readMountedVolumesNonBlocking() -> [String] {
        var vols: [String] = ["/ (Local Root)"]
        var buffer: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&buffer, MNT_NOWAIT)
        guard count > 0, let buffer else { return vols }

        let dontBrowse = UInt32(MNT_DONTBROWSE)
        let localFlag = UInt32(MNT_LOCAL)
        for index in 0..<Int(count) {
            let entry = buffer[index]
            if entry.f_flags & dontBrowse != 0 { continue }
            let mountPoint = withUnsafeBytes(of: entry.f_mntonname) { raw -> String in
                guard let base = raw.bindMemory(to: CChar.self).baseAddress else { return "" }
                return String(cString: base)
            }
            if mountPoint.isEmpty || mountPoint == "/"
                || mountPoint.hasPrefix("/System/Volumes")
                || mountPoint.hasPrefix("/Volumes/Recovery")
                || mountPoint.contains(".timemachine")
                || mountPoint.hasPrefix("/dev") {
                continue
            }
            let fsType = withUnsafeBytes(of: entry.f_fstypename) { raw -> String in
                guard let base = raw.bindMemory(to: CChar.self).baseAddress else { return "" }
                return String(cString: base)
            }
            let kind = (entry.f_flags & localFlag == 0) ? "Network / \(fsType)" : fsType.uppercased()
            vols.append("\(mountPoint) (\(kind))")
        }
        return vols.sorted()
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
