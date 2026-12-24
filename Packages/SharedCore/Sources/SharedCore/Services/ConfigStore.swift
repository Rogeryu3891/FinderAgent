import Foundation

public enum ConfigLoadStatus: Equatable, Sendable {
    case firstRun
    case loaded
    case recoveredFromBackup(corruptedPath: String, error: String)
    case corruptedUsingDefault(corruptedPath: String, error: String)
}

public struct ConfigLoadResult: Equatable, Sendable {
    public let config: AppConfig
    public let status: ConfigLoadStatus

    public init(config: AppConfig, status: ConfigLoadStatus) {
        self.config = config
        self.status = status
    }
}

public struct ConfigSaveResult: Equatable, Sendable {
    public let savedPrimary: Bool
    public let syncedMirror: Bool
    public let mirrorError: String?
    public let scannedTemplates: [String]

    public init(
        savedPrimary: Bool,
        syncedMirror: Bool,
        mirrorError: String?,
        scannedTemplates: [String]
    ) {
        self.savedPrimary = savedPrimary
        self.syncedMirror = syncedMirror
        self.mirrorError = mirrorError
        self.scannedTemplates = scannedTemplates
    }
}

public final class ConfigStore: Sendable {
    public static let configChangedNotification = Notification.Name("com.finderagent.configDidChange")
    public static let finderSyncContainerID = "com.finderagent.app.FinderSync"

    public let primaryDirectory: URL
    public let primaryConfigURL: URL
    public let backupConfigURL: URL
    public let templatesDirectory: URL
    public let requestsDirectory: URL
    public let mirrorConfigURL: URL?

    public static func finderSyncRequestsDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/\(Self.finderSyncContainerID)/Data/Library/Application Support/FinderAgent/Requests", isDirectory: true)
    }

    /// Deletes file-backed IPC requests older than `maxAge`. Requests that were
    /// rejected (bad token) or never consumed (host crashed) would otherwise
    /// accumulate forever in the extension container and leak user paths.
    @discardableResult
    public static func purgeStaleRequests(in directory: URL = finderSyncRequestsDirectory(), olderThan maxAge: TimeInterval = 600, now: Date = Date()) -> Int {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return 0
        }
        var removed = 0
        for url in items where url.lastPathComponent.hasPrefix("req-") && url.pathExtension == "json" {
            let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if now.timeIntervalSince(mtime) > maxAge, (try? fm.removeItem(at: url)) != nil {
                removed += 1
            }
        }
        return removed
    }

    /// IPC token currently used by the FinderSync extension (read from its mirror config).
    public func mirrorIPCToken() -> String? {
        guard let mirrorURL = mirrorConfigURL,
              let data = try? Data(contentsOf: mirrorURL),
              let mirror = try? JSONDecoder().decode(AppConfig.self, from: data),
              !mirror.ipcToken.isEmpty else {
            return nil
        }
        return mirror.ipcToken
    }

    public static func generateIPCToken() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "")
            + UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }

    public init(
        primaryDirectory: URL? = nil,
        mirrorConfigURL: URL? = nil
    ) {
        let fm = FileManager.default
        let appSupport = primaryDirectory
            ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                .appendingPathComponent("FinderAgent", isDirectory: true)
        self.primaryDirectory = appSupport
        self.primaryConfigURL = appSupport.appendingPathComponent("config.json")
        self.backupConfigURL = appSupport.appendingPathComponent("config.json.bak")
        self.templatesDirectory = appSupport.appendingPathComponent("Templates", isDirectory: true)
        self.requestsDirectory = appSupport.appendingPathComponent("Requests", isDirectory: true)

        if let explicitMirror = mirrorConfigURL {
            self.mirrorConfigURL = explicitMirror
        } else {
            let home = fm.homeDirectoryForCurrentUser
            let mirror = home
                .appendingPathComponent("Library/Containers/\(Self.finderSyncContainerID)/Data/Library/Application Support/FinderAgent/config.json")
            if mirror.standardizedFileURL == self.primaryConfigURL.standardizedFileURL {
                self.mirrorConfigURL = nil
            } else {
                self.mirrorConfigURL = mirror
            }
        }
    }

    public func ensureDirectories() {
        let fm = FileManager.default
        try? fm.createDirectory(at: primaryDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: templatesDirectory, withIntermediateDirectories: true)
    }

    public func scanCustomTemplateNames() -> [String] {
        ensureDirectories()
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: templatesDirectory.path) else {
            return []
        }
        return items
            .filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func loadWithStatus() -> ConfigLoadResult {
        let fm = FileManager.default
        guard fm.fileExists(atPath: primaryConfigURL.path) else {
            return ConfigLoadResult(config: AppConfig.default, status: .firstRun)
        }

        let loadFailureReason: String
        do {
            let data = try Data(contentsOf: primaryConfigURL)
            let decoded = try JSONDecoder().decode(AppConfig.self, from: data)
            return ConfigLoadResult(config: decoded, status: .loaded)
        } catch {
            loadFailureReason = error.localizedDescription
        }

        // Preserve original corrupted config without overwriting primaryConfigURL
        let preservedPath = preserveCorruptedConfig()
        if let bakData = try? Data(contentsOf: backupConfigURL),
           let bakConfig = try? JSONDecoder().decode(AppConfig.self, from: bakData) {
            return ConfigLoadResult(
                config: bakConfig,
                status: .recoveredFromBackup(corruptedPath: preservedPath, error: loadFailureReason)
            )
        }

        return ConfigLoadResult(
            config: AppConfig.default,
            status: .corruptedUsingDefault(corruptedPath: preservedPath, error: loadFailureReason)
        )
    }

    public func load() -> AppConfig {
        loadWithStatus().config
    }

    private func preserveCorruptedConfig() -> String {
        let fm = FileManager.default
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let snapshotURL = primaryDirectory.appendingPathComponent("config.corrupted-\(stamp).json")
        if !fm.fileExists(atPath: snapshotURL.path) {
            try? fm.copyItem(at: primaryConfigURL, to: snapshotURL)
        }
        return snapshotURL.path
    }

    @discardableResult
    public func save(_ config: AppConfig, notifyExtension: Bool = true) throws -> ConfigSaveResult {
        ensureDirectories()
        let fm = FileManager.default
        let scanned = scanCustomTemplateNames()
        var mutable = config
        mutable.customTemplateNames = scanned
        if mutable.ipcToken.isEmpty {
            mutable.ipcToken = Self.generateIPCToken()
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(mutable)

        // Maintain a verified backup of the previous config before overwriting.
        // Skip entirely when content is unchanged so repeated saves never clobber
        // the backup with an identical copy (and avoid a redundant JSON decode).
        let existingData = try? Data(contentsOf: primaryConfigURL)
        let primaryChanged = existingData != data
        if primaryChanged {
            if let existingData,
               (try? JSONDecoder().decode(AppConfig.self, from: existingData)) != nil {
                try? existingData.write(to: backupConfigURL, options: .atomic)
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backupConfigURL.path)
            }
            try data.write(to: primaryConfigURL, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: primaryConfigURL.path)
        }

        var syncedMirror = true
        var mirrorError: String? = nil
        var mirrorChanged = false
        if let mirrorURL = mirrorConfigURL {
            // Skip the mirror write (and the reload notification below) when the
            // extension already has identical bytes, so redundant saves don't
            // force the FinderSync extension to reload its config.
            let existingMirror = try? Data(contentsOf: mirrorURL)
            if existingMirror != data {
                mirrorChanged = true
                do {
                    let mirrorDir = mirrorURL.deletingLastPathComponent()
                    try fm.createDirectory(at: mirrorDir, withIntermediateDirectories: true)
                    try data.write(to: mirrorURL, options: .atomic)
                    try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: mirrorURL.path)
                } catch {
                    syncedMirror = false
                    mirrorError = error.localizedDescription
                }
            }
        }

        if notifyExtension && (primaryChanged || mirrorChanged) {
            DistributedNotificationCenter.default().postNotificationName(
                Self.configChangedNotification,
                object: "FinderAgent",
                userInfo: nil,
                deliverImmediately: true
            )
        }

        return ConfigSaveResult(
            savedPrimary: true,
            syncedMirror: syncedMirror,
            mirrorError: mirrorError,
            scannedTemplates: scanned
        )
    }

    public func isMirrorInSync() -> Bool {
        guard let mirrorURL = mirrorConfigURL else { return true }
        guard let primaryData = try? Data(contentsOf: primaryConfigURL),
              let mirrorData = try? Data(contentsOf: mirrorURL) else {
            return false
        }
        return primaryData == mirrorData
    }
}
