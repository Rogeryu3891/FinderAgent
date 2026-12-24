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
    @Published var isCurrentBuildAdHocSigned: Bool = false
    @Published var needsAccessibilityRegrantAfterUpdate: Bool = false
    @Published var monitoredVolumes: [String] = []
    @Published var statusMessage: String = ""
    @Published var editingDraft: AgentDraft?
    @Published var updateStatus: UpdateStatus = .idle
    @Published var isMirrorSynced: Bool = true
    @Published var mirrorSyncError: String?
    @Published var extensionDiagnostics: ExtensionDiagnosticsSnapshot?
    @Published var installedTerminalSet: Set<TerminalKind> = []
    @Published var installedEditorSet: Set<EditorKind> = []
    @Published var agentAvailability: [String: Bool] = [:]
    @Published var cliResolution: [String: String] = [:]
    private var diagnosticsGeneration = 0

    let currentAppVersion: String
    let configStore = ConfigStore()
    let dispatcher: AgentDispatcher

    private let configLoadedCleanly: Bool
    private var cachedAdHocSigned: Bool
    private var lastNotifiedTag: String?
    private nonisolated(unsafe) var updateTimer: Timer?
    private nonisolated(unsafe) var diagnosticsTimer: Timer?
    private var updateCheckTask: Task<Void, Never>?
    private var updateCheckGeneration = 0
    private var persistDebounceWork: DispatchWorkItem?
    private var lastPersistedConfig: AppConfig?
    private nonisolated(unsafe) var templateWatcher: DispatchSourceFileSystemObject?
    private var templateRescanWork: DispatchWorkItem?

    init() {
        self.currentAppVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.30"
        // SecStaticCode signing checks hit the disk; computed off-main below.
        self.cachedAdHocSigned = false
        self.dispatcher = AgentDispatcher(configStore: configStore)
        self.configStore.ensureDirectories()

        let loadResult = configStore.loadWithStatus()
        var initial = loadResult.config
        switch loadResult.status {
        case .firstRun:
            self.configLoadedCleanly = true
            initial.defaultTerminal = ExecutableResolver.detectBestTerminal()
            initial.defaultEditor = ExecutableResolver.detectBestEditor()
            if initial.ipcToken.isEmpty {
                initial.ipcToken = ConfigStore.generateIPCToken()
            }
            self.config = initial
            persistConfig()
        case .loaded:
            self.configLoadedCleanly = true
            let needsToken = initial.ipcToken.isEmpty
            if needsToken {
                initial.ipcToken = ConfigStore.generateIPCToken()
            }
            self.config = initial
            if needsToken || !configStore.isMirrorInSync() {
                persistConfig()
            } else {
                self.isMirrorSynced = true
            }
        case .recoveredFromBackup(let corruptedPath, _):
            self.configLoadedCleanly = false
            self.config = initial
            self.isMirrorSynced = configStore.isMirrorInSync()
            self.statusMessage = L10n.t(
                initial.language,
                zh: "主配置文件损坏，已从备份恢复（原文件保留于 \(URL(fileURLWithPath: corruptedPath).lastPathComponent)）",
                en: "Primary config was corrupted and recovered from backup (saved as \(URL(fileURLWithPath: corruptedPath).lastPathComponent))"
            )
        case .corruptedUsingDefault(let corruptedPath, _):
            self.configLoadedCleanly = false
            // Keep IPC authenticated: reuse the extension's token, or mint an
            // in-memory one (requests are rejected until the next save syncs it).
            if initial.ipcToken.isEmpty {
                initial.ipcToken = configStore.mirrorIPCToken() ?? ConfigStore.generateIPCToken()
            }
            self.config = initial
            self.isMirrorSynced = configStore.isMirrorInSync()
            self.statusMessage = L10n.t(
                initial.language,
                zh: "配置文件损坏且无可用备份，暂时使用默认配置（原文件保留于 \(URL(fileURLWithPath: corruptedPath).lastPathComponent)）",
                en: "Config corrupted; using defaults without overwriting (\(URL(fileURLWithPath: corruptedPath).lastPathComponent))"
            )
        }

        refreshDiagnostics()
        startTemplatesWatcher()
        setupAutoUpdateChecks()
        setupPeriodicDiagnosticsRefresh()
        DispatchQueue.global(qos: .utility).async {
            ConfigStore.purgeStaleRequests()
        }
        let stateRef = self
        Task.detached(priority: .utility) {
            let adHoc = AgentDispatcher.isAdHocSigned()
            await MainActor.run {
                stateRef.cachedAdHocSigned = adHoc
                stateRef.isCurrentBuildAdHocSigned = adHoc
                if !stateRef.isAccessibilityGranted {
                    let wasGrantedBefore = UserDefaults.standard.bool(forKey: "FinderAgent.wasAccessibilityGranted")
                    stateRef.needsAccessibilityRegrantAfterUpdate = wasGrantedBefore && adHoc
                }
            }
        }
    }

    deinit {
        templateWatcher?.cancel()
        updateTimer?.invalidate()
        diagnosticsTimer?.invalidate()
    }

    /// Agents with `autoHideIfMissing` depend on `availableAgentIDs`, which used
    /// to refresh only at launch or when the settings window appeared. Re-scan
    /// periodically so a CLI installed later shows up without reopening Settings.
    private func setupPeriodicDiagnosticsRefresh() {
        diagnosticsTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshDiagnostics()
            }
        }
        timer.tolerance = 60
        diagnosticsTimer = timer
    }

    private func setupAutoUpdateChecks() {
        if config.autoCheckUpdates {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                guard let self, self.config.autoCheckUpdates else { return }
                self.checkForUpdates(userInitiated: false)
            }
        }
        updateTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.config.autoCheckUpdates else { return }
                self.checkForUpdates(userInitiated: false)
            }
        }
        // A 6-hour check doesn't need exact firing; let the OS coalesce wakeups.
        timer.tolerance = 300
        updateTimer = timer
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
        updateCheckGeneration &+= 1
        let generation = updateCheckGeneration

        updateCheckTask = Task {
            // Only clear the slot if it still belongs to this task; a cancelled
            // older task must not wipe out the reference to a newer one.
            defer {
                if stateRef.updateCheckGeneration == generation {
                    stateRef.updateCheckTask = nil
                }
            }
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
        SystemNotifier.notify(enabled: config.showNotifications, title: title, body: body)
    }

    func toggleLanguage() {
        config.language = (config.language == .zhHans) ? .en : .zhHans
        persistConfig()
    }

    func schedulePersistConfig() {
        persistDebounceWork?.cancel()
        let stateRef = self
        let work = DispatchWorkItem {
            stateRef.persistConfig()
        }
        persistDebounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    func persistConfig(force: Bool = false) {
        persistDebounceWork?.cancel()
        persistDebounceWork = nil
        // Several views observe the same field (e.g. language in the header and
        // the General tab, plus the menu-bar toggle); skip redundant writes so a
        // single change costs one save and doesn't clobber config.json.bak.
        if !force, isMirrorSynced, let last = lastPersistedConfig, last == config {
            return
        }
        do {
            let saveResult = try configStore.save(config, notifyExtension: true)
            config.customTemplateNames = saveResult.scannedTemplates
            if config.ipcToken.isEmpty {
                config.ipcToken = configStore.load().ipcToken
            }
            lastPersistedConfig = config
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

    /// Everything `refreshDiagnostics` needs from disk / LaunchServices, gathered
    /// off the main thread in one pass.
    private struct DiagnosticsSnapshot: Sendable {
        let terminals: [TerminalKind]
        let editors: [EditorKind]
        let agentAvailability: [String: Bool]
        let cliResolution: [String: String]
        let mirrorSynced: Bool
        let templates: [String]
        let extensionDiagnostics: ExtensionDiagnosticsSnapshot?
        let volumes: [String]
    }

    nonisolated static let cliCandidates: [String] = ["agy", "codex", "claude", "gemini", "rex"]

    /// Availability depends only on mode + command, so key by those (an edited
    /// agent keeps its id but may point at a different command).
    nonisolated static func availabilityKey(_ agent: AgentProfile) -> String {
        "\(agent.mode.rawValue)|\(agent.commandOrApp)"
    }

    func isAgentAvailable(_ agent: AgentProfile) -> Bool {
        agentAvailability[Self.availabilityKey(agent)] ?? ExecutableResolver.isAgentAvailable(agent)
    }

    func refreshDiagnostics() {
        isExtensionEnabled = FIFinderSyncController.isExtensionEnabled
        isAccessibilityGranted = AgentDispatcher.isAccessibilityTrusted()
        let defaults = UserDefaults.standard
        if isAccessibilityGranted {
            defaults.set(true, forKey: "FinderAgent.wasAccessibilityGranted")
            defaults.set(currentAppVersion, forKey: "FinderAgent.lastAccessibilityVersion")
            needsAccessibilityRegrantAfterUpdate = false
        } else {
            let wasGrantedBefore = defaults.bool(forKey: "FinderAgent.wasAccessibilityGranted")
            needsAccessibilityRegrantAfterUpdate = wasGrantedBefore && cachedAdHocSigned
        }

        // LaunchServices lookups, file probes, config/mirror reads and the
        // template scan used to run synchronously here on the main thread every
        // time the settings window or Diagnostics tab appeared.
        diagnosticsGeneration &+= 1
        let generation = diagnosticsGeneration
        let agents = config.agents
        let store = configStore
        let saveIfChanged = configLoadedCleanly
        Task { [weak self] in
            let snapshot = await Task.detached(priority: .userInitiated) {
                AppState.collectDiagnostics(agents: agents, store: store)
            }.value
            guard let self, generation == self.diagnosticsGeneration else { return }
            self.apply(snapshot, saveIfChanged: saveIfChanged)
        }
    }

    private nonisolated static func collectDiagnostics(agents: [AgentProfile], store: ConfigStore) -> DiagnosticsSnapshot {
        ExecutableResolver.invalidateCache()
        let terminals = TerminalKind.allCases.filter(ExecutableResolver.isTerminalInstalled)
        let editors = EditorKind.allCases.filter(ExecutableResolver.isEditorInstalled)
        var availability: [String: Bool] = [:]
        for agent in agents {
            availability[availabilityKey(agent)] = ExecutableResolver.isAgentAvailable(agent)
        }
        var cli: [String: String] = [:]
        for cmd in cliCandidates {
            if let path = ExecutableResolver.resolveExecutable(cmd) {
                cli[cmd] = path
            }
        }

        let diagURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/\(ConfigStore.finderSyncContainerID)/Data/Library/Application Support/FinderAgent/diagnostics.json")
        let diag = (try? Data(contentsOf: diagURL)).flatMap {
            try? JSONDecoder().decode(ExtensionDiagnosticsSnapshot.self, from: $0)
        }

        return DiagnosticsSnapshot(
            terminals: terminals,
            editors: editors,
            agentAvailability: availability,
            cliResolution: cli,
            mirrorSynced: store.isMirrorInSync(),
            templates: store.scanCustomTemplateNames(),
            extensionDiagnostics: diag,
            // Non-blocking mount table lookup (MNT_NOWAIT avoids hanging on sleeping SMB servers)
            volumes: readMountedVolumesNonBlocking()
        )
    }

    private func apply(_ snapshot: DiagnosticsSnapshot, saveIfChanged: Bool) {
        installedTerminalSet = Set(snapshot.terminals)
        installedEditorSet = Set(snapshot.editors)
        agentAvailability = snapshot.agentAvailability
        cliResolution = snapshot.cliResolution
        isMirrorSynced = snapshot.mirrorSynced
        if let diag = snapshot.extensionDiagnostics {
            extensionDiagnostics = diag
        }
        if monitoredVolumes != snapshot.volumes {
            monitoredVolumes = snapshot.volumes
        }
        if config.customTemplateNames != snapshot.templates {
            config.customTemplateNames = snapshot.templates
        }
        syncDetectedToolsIntoConfig(terminals: snapshot.terminals, editors: snapshot.editors, saveIfChanged: saveIfChanged)
    }

    private func syncDetectedToolsIntoConfig(terminals detectedTerminals: [TerminalKind], editors detectedEditors: [EditorKind], saveIfChanged: Bool) {
        let detectedAgents = config.agents.filter(isAgentAvailable).map(\.id)

        var changed = false
        if !detectedTerminals.isEmpty && config.installedTerminals != detectedTerminals {
            config.installedTerminals = detectedTerminals
            changed = true
        }
        if !detectedEditors.isEmpty && config.installedEditors != detectedEditors {
            config.installedEditors = detectedEditors
            changed = true
        }
        if config.availableAgentIDs != detectedAgents {
            config.availableAgentIDs = detectedAgents
            changed = true
        }
        if changed && saveIfChanged {
            schedulePersistConfig()
        }
    }

    private func startTemplatesWatcher() {
        templateWatcher?.cancel()
        templateWatcher = nil

        configStore.ensureDirectories()
        let fd = Darwin.open(configStore.templatesDirectory.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .revoke],
            queue: DispatchQueue.global(qos: .utility)
        )
        let stateRef = self
        source.setEventHandler {
            let flags = source.data
            let needsRebind = flags.contains(.delete) || flags.contains(.rename) || flags.contains(.revoke)
            DispatchQueue.main.async {
                stateRef.templateRescanWork?.cancel()
                let work = DispatchWorkItem {
                    if needsRebind {
                        stateRef.startTemplatesWatcher()
                    }
                    let latest = stateRef.configStore.scanCustomTemplateNames()
                    if latest != stateRef.config.customTemplateNames {
                        stateRef.config.customTemplateNames = latest
                        if stateRef.configLoadedCleanly {
                            stateRef.persistConfig()
                        }
                    }
                }
                stateRef.templateRescanWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
            }
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }
        templateWatcher = source
        source.resume()
    }

    func openUpdateLog() {
        let logURL = UpdateService.updateLogURL()
        if FileManager.default.fileExists(atPath: logURL.path) {
            NSWorkspace.shared.open(logURL)
        } else {
            let dir = logURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            NSWorkspace.shared.open(dir)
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

    func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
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
        fresh.ipcToken = config.ipcToken
        fresh.defaultTerminal = ExecutableResolver.detectBestTerminal()
        fresh.defaultEditor = ExecutableResolver.detectBestEditor()
        config = fresh
        persistConfig()
    }
}
