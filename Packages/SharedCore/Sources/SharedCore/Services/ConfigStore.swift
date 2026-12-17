import Foundation

public final class ConfigStore {
    public static let configChangedNotification = Notification.Name("com.finderagent.configDidChange")
    public static let finderSyncContainerID = "com.finderagent.app.FinderSync"

    public let primaryDirectory: URL
    public let primaryConfigURL: URL
    public let templatesDirectory: URL
    public let mirrorConfigURL: URL?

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
        self.templatesDirectory = appSupport.appendingPathComponent("Templates", isDirectory: true)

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

    public func load() -> AppConfig {
        guard let data = try? Data(contentsOf: primaryConfigURL),
              let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            return AppConfig.default
        }
        return decoded
    }

    public func save(_ config: AppConfig, notifyExtension: Bool = true) throws {
        ensureDirectories()
        var mutable = config
        mutable.customTemplateNames = scanCustomTemplateNames()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(mutable)

        try data.write(to: primaryConfigURL, options: .atomic)

        if let mirrorURL = mirrorConfigURL {
            let mirrorDir = mirrorURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: mirrorDir, withIntermediateDirectories: true)
            try? data.write(to: mirrorURL, options: .atomic)
        }

        if notifyExtension {
            DistributedNotificationCenter.default().postNotificationName(
                Self.configChangedNotification,
                object: "FinderAgent",
                userInfo: nil,
                deliverImmediately: true
            )
        }
    }
}
