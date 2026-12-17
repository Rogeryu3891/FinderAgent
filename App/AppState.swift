import AppKit
import Darwin
import FinderSync
import Foundation
import SharedCore
import SwiftUI

enum UpdateStatus: Equatable {
    case idle
    case checking
    case upToDate(version: String)
    case available(ReleaseInfo)
    case updating(stage: String)
    case failed(String)
}

@MainActor
final class AppState: ObservableObject {
    @Published var config: AppConfig
    @Published var isExtensionEnabled: Bool = false
    @Published var isAccessibilityGranted: Bool = false
    @Published var monitoredVolumes: [String] = []
    @Published var statusMessage: String = ""
    @Published var editingDraft: AgentDraft?
    @Published var updateStatus: UpdateStatus = .idle
    @Published var isMirrorSynced: Bool = true
    @Published var mirrorSyncError: String?

    let currentAppVersion: String
    let configStore = ConfigStore()
    let dispatcher: AgentDispatcher

    private var lastNotifiedTag: String?
    private var updateTimer: Timer?
    private var updateCheckTask: Task<Void, Never>?

    init() {
        self.currentAppVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.21"
        self.dispatcher = AgentDispatcher(configStore: configStore)
        self.configStore.ensureDirectories()

        let loadResult = configStore.loadWithStatus()
        var initial = loadResult.config
        switch loadResult.status {
        case .firstRun:
            initial.defaultTerminal = ExecutableResolver.detectBestTerminal()
            initial.defaultEditor = ExecutableResolver.detectBestEditor()
            self.config = initial
            persistConfig()
        case .loaded:
            self.config = initial
            if !configStore.isMirrorInSync() {
                persistConfig()
            } else {
                self.isMirrorSynced = true
            }
        case .recoveredFromBackup(let corruptedPath, _):
            self.config = initial
            self.isMirrorSynced = configStore.isMirrorInSync()
            self.statusMessage = L10n.t(
                initial.language,
                zh: "主配置文件损坏，已从备份恢复（原文件保留于 \(URL(fileURLWithPath: corruptedPath).lastPathComponent)）",
                en: "Primary config was corrupted and recovered from backup (saved as \(URL(fileURLWithPath: corruptedPath).lastPathComponent))"
            )
        case .corruptedUsingDefault(let corruptedPath, _):
            self.config = initial
            self.isMirrorSynced = configStore.isMirrorInSync()
            self.statusMessage = L10n.t(
                initial.language,
                zh: "配置文件损坏且无可用备份，暂时使用默认配置（原文件保留于 \(URL(fileURLWithPath: corruptedPath).lastPathComponent)）",
                en: "Config corrupted; using defaults without overwriting (\(URL(fileURLWithPath: corruptedPath).lastPathComponent))"
            )
        }

        refreshDiagnostics()
        setupAutoUpdateChecks()
    }

    private func setupAutoUpdateChecks() {
        if config.autoCheckUpdates {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                guard let self, self.config.autoCheckUpdates else { return }
                self.checkForUpdates(userInitiated: false)
            }
        }
        updateTimer?.invalidate()
        updateTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.config.autoCheckUpdates else { return }
                self.checkForUpdates(userInitiated: false)
            }
        }
    }

    func checkForUpdates(userInitiated: Bool) {
        if case .updating = updateStatus {
            return
        }
        if updateCheckTask != nil {
            if !userInitiated {
                return
            }
            updateCheckTask?.cancel()
            updateCheckTask = nil
        }

        if userInitiated {
            updateStatus = .checking
        }
        let repo = config.githubRepo
        let current = currentAppVersion
        let lang = config.language
        let stateRef = self

        updateCheckTask = Task {
            defer { stateRef.updateCheckTask = nil }
            do {
                let result = try await UpdateService.checkLatestRelease(repo: repo, currentVersion: current)
                if Task.isCancelled { return }
                if case .updating = stateRef.updateStatus { return }

                if result.isUpdateAvailable {
                    stateRef.updateStatus = .available(result.release)
                    if stateRef.lastNotifiedTag != result.release.tagName {
                        stateRef.lastNotifiedTag = result.release.tagName
                        stateRef.sendSystemNotification(
                            title: L10n.t(lang, zh: "发现 FinderAgent 新版本 \(result.release.tagName)", en: "FinderAgent \(result.release.tagName) Available"),
                            body: L10n.t(lang, zh: "当前 v\(current)，可在设置中一键下载更新", en: "Current v\(current). Open Settings to install update.")
                        )
                    }
                } else if userInitiated {
                    stateRef.updateStatus = .upToDate(version: result.release.tagName)
                } else if case .checking = stateRef.updateStatus {
                    stateRef.updateStatus = .idle
                }
            } catch {
                if Task.isCancelled { return }
                if case .updating = stateRef.updateStatus { return }
                if userInitiated {
                    stateRef.updateStatus = .failed(error.localizedDescription)
                } else if case .checking = stateRef.updateStatus {
                    stateRef.updateStatus = .idle
                }
            }
        }
    }

    func installAvailableUpdate() {
        guard case .available(let release) = updateStatus else { return }
        let bundleURL = Bundle.main.bundleURL
        updateStatus = .updating(stage: "downloading")

        let stateRef = self
        Task.detached(priority: .userInitiated) {
            do {
                try await UpdateService.downloadAndApplyUpdate(
                    release: release,
                    currentBundleURL: bundleURL,
                    onStage: { stage in
                        Task { @MainActor in
                            stateRef.updateStatus = .updating(stage: stage)
                        }
                    }
                )
            } catch {
                await MainActor.run {
                    stateRef.updateStatus = .failed(error.localizedDescription)
                    if case UpdateError.notWritable = error {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                }
            }
        }
    }

    func openReleasePage(_ release: ReleaseInfo) {
        NSWorkspace.shared.open(release.htmlURL)
    }

    func openLatestReleasesPage() {
        let trimmed = config.githubRepo.trimmingCharacters(in: .whitespacesAndNewlines)
        if UpdateService.isValidRepoSlug(trimmed),
           let url = URL(string: "https://github.com/\(trimmed)/releases") {
            NSWorkspace.shared.open(url)
        }
    }

    private func sendSystemNotification(title: String, body: String) {
        guard config.showNotifications else { return }
        let safeTitle = title
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let safeBody = body
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", "display notification \"\(safeBody)\" with title \"\(safeTitle)\""]
        try? process.run()
    }

    func toggleLanguage() {
        config.language = (config.language == .zhHans) ? .en : .zhHans
        persistConfig()
    }

    func persistConfig() {
        do {
            let saveResult = try configStore.save(config, notifyExtension: true)
            config.customTemplateNames = saveResult.scannedTemplates
            isMirrorSynced = saveResult.syncedMirror
            mirrorSyncError = saveResult.mirrorError

            if saveResult.syncedMirror {
                statusMessage = L10n.t(
                    config.language,
                    zh: "配置已实时同步至 Finder 扩展",
                    en: "Settings synced live to Finder extension"
                )
            } else {
                let reason = saveResult.mirrorError ?? "Unknown"
                statusMessage = L10n.t(
                    config.language,
                    zh: "主配置已保存，但扩展镜像同步失败：\(reason)",
                    en: "Saved primary config, but extension mirror sync failed: \(reason)"
                )
            }
        } catch {
            isMirrorSynced = false
            mirrorSyncError = error.localizedDescription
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
        isMirrorSynced = configStore.isMirrorInSync()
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
