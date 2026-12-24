import AppKit
import Foundation

public enum ExecutableResolver {
    // Lookups hit the filesystem and LaunchServices; SwiftUI re-renders call them
    // many times per second, so results are memoized with a short TTL.
    /// Thread-safe TTL cache. The dictionary is only ever touched while holding
    /// the lock (the previous `inout static var` design kept an unprotected
    /// access open for the whole lookup, racing main vs. background callers).
    private final class TTLCache<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var store: [String: (value: Value, at: Date)] = [:]
        private var generation = 0
        private let ttl: TimeInterval

        init(ttl: TimeInterval) { self.ttl = ttl }

        func value(forKey key: String, compute: () -> Value) -> Value {
            lock.lock()
            if let hit = store[key], Date().timeIntervalSince(hit.at) < ttl {
                lock.unlock()
                return hit.value
            }
            let startGeneration = generation
            lock.unlock()

            let computed = compute()

            lock.lock()
            // Drop results computed across an invalidate() so stale data is not re-cached.
            if generation == startGeneration {
                store[key] = (computed, Date())
            }
            lock.unlock()
            return computed
        }

        func removeAll() {
            lock.lock()
            store.removeAll()
            generation &+= 1
            lock.unlock()
        }
    }

    private static let cacheTTL: TimeInterval = 30
    private static let executableCache = TTLCache<String?>(ttl: cacheTTL)
    private static let appCache = TTLCache<URL?>(ttl: cacheTTL)

    public static func invalidateCache() {
        executableCache.removeAll()
        appCache.removeAll()
    }

    public static func defaultSearchDirectories() -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var dirs = [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "\(home)/.npm-global/bin",
            "\(home)/.bun/bin",
            "\(home)/.cargo/bin",
            // Node version managers: npm-global CLIs like `claude`, `gemini`,
            // and `codex` commonly live here instead of a static bin directory.
            "\(home)/.volta/bin",
            "\(home)/.asdf/shims",
            "\(home)/.local/share/mise/shims",
            "\(home)/Library/pnpm",
            "\(home)/.local/share/fnm/aliases/default/bin",
            "\(home)/Library/Application Support/fnm/aliases/default/bin"
        ]
        dirs.append(contentsOf: nvmNodeBinDirectories(home: home))
        dirs.append("/usr/bin")
        dirs.append("/bin")
        return dirs
    }

    /// nvm installs each Node toolchain (and its npm-global CLIs) under
    /// `~/.nvm/versions/node/vX.Y.Z/bin`. Newest versions are searched first,
    /// matching what a fresh login shell would most likely have active.
    static func nvmNodeBinDirectories(home: String) -> [String] {
        let base = "\(home)/.nvm/versions/node"
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: base) else {
            return []
        }
        return entries
            .filter { $0.hasPrefix("v") }
            .sorted { lhs, rhs in
                nodeVersionComponents(rhs).lexicographicallyPrecedes(nodeVersionComponents(lhs))
            }
            .map { "\(base)/\($0)/bin" }
    }

    static func nodeVersionComponents(_ raw: String) -> [Int] {
        raw.dropFirst().split(separator: ".").map { Int($0) ?? 0 }
    }

    public static func resolveExecutable(_ command: String) -> String? {
        executableCache.value(forKey: command) { uncachedResolveExecutable(command) }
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
        return appCache.value(forKey: key) { uncachedResolveAppBundle(appNames, bundleIdentifiers: bundleIdentifiers) }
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
