import AppKit
import Foundation

public enum ExecutableResolver {
    // Lookups hit the filesystem and LaunchServices; SwiftUI re-renders call them
    // many times per second, so results are memoized with a short TTL.
    private static let cacheLock = NSLock()
    private static var executableCache: [String: (value: String?, at: Date)] = [:]
    private static var appCache: [String: (value: URL?, at: Date)] = [:]
    private static let cacheTTL: TimeInterval = 30

    public static func invalidateCache() {
        cacheLock.lock()
        executableCache.removeAll()
        appCache.removeAll()
        cacheLock.unlock()
    }

    private static func cached<T>(_ store: inout [String: (value: T, at: Date)], key: String, compute: () -> T) -> T {
        cacheLock.lock()
        if let hit = store[key], Date().timeIntervalSince(hit.at) < cacheTTL {
            cacheLock.unlock()
            return hit.value
        }
        cacheLock.unlock()
        let value = compute()
        cacheLock.lock()
        store[key] = (value, Date())
        cacheLock.unlock()
        return value
    }

    public static func defaultSearchDirectories() -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "\(home)/.npm-global/bin",
            "\(home)/.bun/bin",
            "\(home)/.cargo/bin",
            "/usr/bin",
            "/bin"
        ]
    }

    public static func resolveExecutable(_ command: String) -> String? {
        cached(&executableCache, key: command) { uncachedResolveExecutable(command) }
    }

    private static func uncachedResolveExecutable(_ command: String) -> String? {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fm = FileManager.default

        if trimmed.hasPrefix("/") {
            return fm.isExecutableFile(atPath: trimmed) ? trimmed : nil
        }

        if trimmed.hasPrefix("~/") {
            let expanded = NSString(string: trimmed).expandingTildeInPath
            return fm.isExecutableFile(atPath: expanded) ? expanded : nil
        }

        let token = String(trimmed.split(separator: " ").first ?? Substring(trimmed))
        for dir in defaultSearchDirectories() {
            let candidate = "\(dir)/\(token)"
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    public static func resolveAppBundle(_ appNames: [String], bundleIdentifiers: [String] = []) -> URL? {
        let key = (bundleIdentifiers + ["|"] + appNames).joined(separator: ",")
        return cached(&appCache, key: key) { uncachedResolveAppBundle(appNames, bundleIdentifiers: bundleIdentifiers) }
    }

    private static func uncachedResolveAppBundle(_ appNames: [String], bundleIdentifiers: [String]) -> URL? {
        for bundleID in bundleIdentifiers {
            if let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                return found
            }
        }

        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let appDirs = [
            "/Applications",
            "\(home)/Applications",
            "\(home)/Downloads",
            "/System/Applications",
            "/System/Applications/Utilities"
        ]

        for name in appNames {
            if name.hasPrefix("/") {
                if fm.fileExists(atPath: name) {
                    return URL(fileURLWithPath: name)
                }
                continue
            }
            let normalized = name.hasSuffix(".app") ? name : "\(name).app"
            for dir in appDirs {
                let candidate = "\(dir)/\(normalized)"
                if fm.fileExists(atPath: candidate) {
                    return URL(fileURLWithPath: candidate)
                }
            }
        }
        return nil
    }

    public static func isTerminalInstalled(_ terminal: TerminalKind) -> Bool {
        resolveAppBundle(terminal.appNames, bundleIdentifiers: terminal.bundleIdentifiers) != nil
    }

    public static func isEditorInstalled(_ editor: EditorKind) -> Bool {
        resolveAppBundle(editor.appNames, bundleIdentifiers: editor.bundleIdentifiers) != nil
    }

    public static func desktopAppBundleIdentifiers(for appName: String) -> [String] {
        let normalized = appName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "antigravity", "antigravity.app":
            return ["com.google.antigravity", "com.google.antigravity.app", "com.antigravity.app"]
        case "claude", "claude.app":
            return ["com.anthropic.claudefordesktop"]
        case "chatgpt", "chatgpt.app":
            return ["com.openai.chat"]
        case "cursor", "cursor.app":
            return ["com.todesktop.230313mzl4w4u92"]
        case "visual studio code", "visual studio code.app", "vscode":
            return ["com.microsoft.VSCode"]
        case "zed", "zed.app":
            return ["dev.zed.Zed"]
        default:
            return []
        }
    }

    public static func resolveDesktopAppBundle(for appName: String) -> URL? {
        let trimmed = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return resolveAppBundle([trimmed], bundleIdentifiers: desktopAppBundleIdentifiers(for: trimmed))
    }

    public static func isAgentAvailable(_ agent: AgentProfile) -> Bool {
        switch agent.mode {
        case .copyReference, .copyMarkdownContext, .shellHook:
            return true
        case .launchCLI:
            return resolveExecutable(agent.commandOrApp) != nil
        case .openDesktopApp:
            return resolveDesktopAppBundle(for: agent.commandOrApp) != nil
        }
    }

    public static func detectBestTerminal() -> TerminalKind {
        for candidate in [TerminalKind.iTerm2, .rex, .ghostty, .warp, .wezterm, .kitty, .appleTerminal] {
            if isTerminalInstalled(candidate) {
                return candidate
            }
        }
        return .appleTerminal
    }

    public static func detectBestEditor() -> EditorKind {
        for candidate in [EditorKind.vscode, .antigravityIDE, .cursor, .zed, .xcode, .sublime] {
            if isEditorInstalled(candidate) {
                return candidate
            }
        }
        return .vscode
    }
}
