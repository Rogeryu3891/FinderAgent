import Foundation

private struct FailableDecodable<Base: Decodable>: Decodable {
    let value: Base?
    init(from decoder: Decoder) throws {
        self.value = try? Base(from: decoder)
    }
}

private extension KeyedDecodingContainer {
    func decodeLossy<T: Decodable>(_ type: T.Type, forKey key: Key, default defaultValue: T) -> T {
        guard let raw = try? decodeIfPresent(FailableDecodable<T>.self, forKey: key) else {
            return defaultValue
        }
        return raw.value ?? defaultValue
    }

    func decodeLossyArray<T: Decodable>(_ type: T.Type, forKey key: Key) -> [T]? {
        guard contains(key) else { return nil }
        guard let wrapped = try? decode([FailableDecodable<T>].self, forKey: key) else {
            return nil
        }
        return wrapped.compactMap(\.value)
    }
}

public enum AppLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case zhHans = "zh-Hans"
    case en = "en"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .zhHans: return "中文"
        case .en: return "EN"
        }
    }

    public var fullLabel: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

public enum MenuStyle: String, Codable, CaseIterable, Sendable {
    case flat
    case submenu
}

public enum TerminalKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case iTerm2 = "iterm2"
    case rex = "rex"
    case appleTerminal = "terminal"
    case ghostty = "ghostty"
    case warp = "warp"
    case wezterm = "wezterm"
    case kitty = "kitty"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .iTerm2: return "iTerm2"
        case .rex: return "Rex"
        case .appleTerminal: return "Terminal"
        case .ghostty: return "Ghostty"
        case .warp: return "Warp"
        case .wezterm: return "WezTerm"
        case .kitty: return "Kitty"
        }
    }

    public var bundleIdentifiers: [String] {
        switch self {
        case .iTerm2: return ["com.googlecode.iterm2"]
        case .rex: return ["com.rex.app", "dev.rex.app"]
        case .appleTerminal: return ["com.apple.Terminal"]
        case .ghostty: return ["com.mitchellh.ghostty"]
        case .warp: return ["dev.warp.Warp-Stable", "dev.warp.Warp-Preview"]
        case .wezterm: return ["com.github.wez.wezterm"]
        case .kitty: return ["net.kovidgoyal.kitty"]
        }
    }

    public var appNames: [String] {
        switch self {
        case .iTerm2: return ["iTerm.app", "iTerm2.app"]
        case .rex: return ["Rex.app"]
        case .appleTerminal: return ["Terminal.app"]
        case .ghostty: return ["Ghostty.app"]
        case .warp: return ["Warp.app"]
        case .wezterm: return ["WezTerm.app"]
        case .kitty: return ["kitty.app", "Kitty.app"]
        }
    }
}

public enum EditorKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case vscode = "vscode"
    case antigravityIDE = "antigravity_ide"
    case cursor = "cursor"
    case zed = "zed"
    case xcode = "xcode"
    case sublime = "sublime"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .vscode: return "VS Code"
        case .antigravityIDE: return "Antigravity IDE"
        case .cursor: return "Cursor"
        case .zed: return "Zed"
        case .xcode: return "Xcode"
        case .sublime: return "Sublime Text"
        }
    }

    public var bundleIdentifiers: [String] {
        switch self {
        case .vscode: return ["com.microsoft.VSCode"]
        case .antigravityIDE: return ["com.google.antigravity.ide", "com.antigravity.ide"]
        case .cursor: return ["com.todesktop.230313mzl4w4u92"]
        case .zed: return ["dev.zed.Zed"]
        case .xcode: return ["com.apple.dt.Xcode"]
        case .sublime: return ["com.sublimetext.4", "com.sublimetext.3"]
        }
    }

    public var appNames: [String] {
        switch self {
        case .vscode: return ["Visual Studio Code.app"]
        case .antigravityIDE: return ["Antigravity IDE.app"]
        case .cursor: return ["Cursor.app"]
        case .zed: return ["Zed.app"]
        case .xcode: return ["Xcode.app"]
        case .sublime: return ["Sublime Text.app"]
        }
    }
}

public enum BuiltInTemplate: String, Codable, CaseIterable, Identifiable, Sendable {
    case markdown = "md"
    case text = "txt"
    case json = "json"
    case yaml = "yaml"
    case python = "py"
    case shell = "sh"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .markdown: return "Markdown (.md)"
        case .text: return "Plain Text (.txt)"
        case .json: return "JSON (.json)"
        case .yaml: return "YAML (.yaml)"
        case .python: return "Python (.py)"
        case .shell: return "Shell Script (.sh)"
        }
    }

    public var defaultFileName: String {
        switch self {
        case .markdown: return "untitled.md"
        case .text: return "untitled.txt"
        case .json: return "untitled.json"
        case .yaml: return "untitled.yaml"
        case .python: return "untitled.py"
        case .shell: return "script.sh"
        }
    }

    public var initialContent: String {
        switch self {
        case .markdown: return "# Title\n\n"
        case .text: return ""
        case .json: return "{\n  \n}\n"
        case .yaml: return "# configuration\n"
        case .python: return "#!/usr/bin/env python3\n\n\ndef main() -> None:\n    pass\n\n\nif __name__ == \"__main__\":\n    main()\n"
        case .shell: return "#!/usr/bin/env zsh\nset -euo pipefail\n\n"
        }
    }

    public var isExecutable: Bool {
        self == .shell || self == .python
    }
}

public enum AgentVendor: String, Codable, CaseIterable, Identifiable, Sendable {
    case google
    case anthropic
    case openai
    case universal
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .google: return "Google / Gemini"
        case .anthropic: return "Anthropic / Claude"
        case .openai: return "OpenAI / Codex"
        case .universal: return "Universal"
        case .custom: return "Custom"
        }
    }
}

public enum AgentActionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case launchCLI
    case openDesktopApp
    case copyReference
    case copyMarkdownContext
    case shellHook

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .launchCLI: return "Terminal CLI Agent"
        case .openDesktopApp: return "Desktop App"
        case .copyReference: return "Copy @Path Reference"
        case .copyMarkdownContext: return "Copy Markdown Context"
        case .shellHook: return "Custom Shell Hook"
        }
    }
}

public struct AgentProfile: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var vendor: AgentVendor
    public var iconName: String
    public var mode: AgentActionMode
    public var commandOrApp: String
    public var referencePrefix: String
    public var alsoCopyReference: Bool
    public var autoPaste: Bool
    public var enabled: Bool
    public var autoHideIfMissing: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        vendor: AgentVendor,
        iconName: String = "sparkles",
        mode: AgentActionMode,
        commandOrApp: String = "",
        referencePrefix: String = "@",
        alsoCopyReference: Bool = true,
        autoPaste: Bool = true,
        enabled: Bool = true,
        autoHideIfMissing: Bool = false
    ) {
        self.id = id
        self.name = name
        self.vendor = vendor
        self.iconName = iconName
        self.mode = mode
        self.commandOrApp = commandOrApp
        self.referencePrefix = referencePrefix
        self.alsoCopyReference = alsoCopyReference
        self.autoPaste = autoPaste
        self.enabled = enabled
        self.autoHideIfMissing = autoHideIfMissing
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decode(String.self, forKey: .name)
        vendor = c.decodeLossy(AgentVendor.self, forKey: .vendor, default: .custom)
        iconName = try c.decodeIfPresent(String.self, forKey: .iconName) ?? "sparkles"
        mode = try c.decode(AgentActionMode.self, forKey: .mode)
        commandOrApp = try c.decodeIfPresent(String.self, forKey: .commandOrApp) ?? ""
        referencePrefix = try c.decodeIfPresent(String.self, forKey: .referencePrefix) ?? "@"
        alsoCopyReference = try c.decodeIfPresent(Bool.self, forKey: .alsoCopyReference) ?? true
        autoPaste = try c.decodeIfPresent(Bool.self, forKey: .autoPaste) ?? (mode == .openDesktopApp)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        autoHideIfMissing = try c.decodeIfPresent(Bool.self, forKey: .autoHideIfMissing) ?? false
    }
}

public struct ExtensionDiagnosticsSnapshot: Codable, Equatable, Sendable {
    public let lastMenuBuildMs: Double
    public let lastMenuTimestamp: String
    public let monitoredRootsCount: Int

    public init(lastMenuBuildMs: Double, lastMenuTimestamp: String, monitoredRootsCount: Int) {
        self.lastMenuBuildMs = lastMenuBuildMs
        self.lastMenuTimestamp = lastMenuTimestamp
        self.monitoredRootsCount = monitoredRootsCount
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public var version: Int
    public var language: AppLanguage
    public var menuStyle: MenuStyle
    public var showIcons: Bool
    public var showNotifications: Bool
    public var defaultTerminal: TerminalKind
    public var defaultEditor: EditorKind
    public var enabledBuiltInTemplates: [BuiltInTemplate]
    public var enableClipboardNewFile: Bool
    public var enableMoreCopyFormats: Bool
    public var enableUtilities: Bool
    public var agents: [AgentProfile]
    public var customTemplateNames: [String]
    public var autoCheckUpdates: Bool
    public var githubRepo: String
    public var installedTerminals: [TerminalKind]
    public var installedEditors: [EditorKind]
    public var availableAgentIDs: [String]
    public var ipcToken: String

    public init(
        version: Int = 1,
        language: AppLanguage = .zhHans,
        menuStyle: MenuStyle = .flat,
        showIcons: Bool = true,
        showNotifications: Bool = true,
        defaultTerminal: TerminalKind = .iTerm2,
        defaultEditor: EditorKind = .vscode,
        enabledBuiltInTemplates: [BuiltInTemplate] = BuiltInTemplate.allCases,
        enableClipboardNewFile: Bool = true,
        enableMoreCopyFormats: Bool = true,
        enableUtilities: Bool = true,
        agents: [AgentProfile] = AppConfig.defaultAgents,
        customTemplateNames: [String] = [],
        autoCheckUpdates: Bool = true,
        githubRepo: String = "Rogeryu3891/FinderAgent",
        installedTerminals: [TerminalKind] = [.iTerm2, .rex, .appleTerminal],
        installedEditors: [EditorKind] = [.vscode, .antigravityIDE, .cursor, .zed],
        availableAgentIDs: [String] = [],
        ipcToken: String = ""
    ) {
        self.version = version
        self.language = language
        self.menuStyle = menuStyle
        self.showIcons = showIcons
        self.showNotifications = showNotifications
        self.defaultTerminal = defaultTerminal
        self.defaultEditor = defaultEditor
        self.enabledBuiltInTemplates = enabledBuiltInTemplates
        self.enableClipboardNewFile = enableClipboardNewFile
        self.enableMoreCopyFormats = enableMoreCopyFormats
        self.enableUtilities = enableUtilities
        self.agents = agents
        self.customTemplateNames = customTemplateNames
        self.autoCheckUpdates = autoCheckUpdates
        self.githubRepo = githubRepo
        self.installedTerminals = installedTerminals
        self.installedEditors = installedEditors
        self.availableAgentIDs = availableAgentIDs
        self.ipcToken = ipcToken
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
        language = c.decodeLossy(AppLanguage.self, forKey: .language, default: .zhHans)
        menuStyle = c.decodeLossy(MenuStyle.self, forKey: .menuStyle, default: .flat)
        showIcons = (try? c.decodeIfPresent(Bool.self, forKey: .showIcons)) ?? true
        showNotifications = (try? c.decodeIfPresent(Bool.self, forKey: .showNotifications)) ?? true
        defaultTerminal = c.decodeLossy(TerminalKind.self, forKey: .defaultTerminal, default: .iTerm2)
        defaultEditor = c.decodeLossy(EditorKind.self, forKey: .defaultEditor, default: .vscode)
        enabledBuiltInTemplates = c.decodeLossyArray(BuiltInTemplate.self, forKey: .enabledBuiltInTemplates) ?? BuiltInTemplate.allCases
        enableClipboardNewFile = (try? c.decodeIfPresent(Bool.self, forKey: .enableClipboardNewFile)) ?? true
        enableMoreCopyFormats = (try? c.decodeIfPresent(Bool.self, forKey: .enableMoreCopyFormats)) ?? true
        enableUtilities = (try? c.decodeIfPresent(Bool.self, forKey: .enableUtilities)) ?? true
        agents = c.decodeLossyArray(AgentProfile.self, forKey: .agents) ?? AppConfig.defaultAgents
        customTemplateNames = (try? c.decodeIfPresent([String].self, forKey: .customTemplateNames)) ?? []
        autoCheckUpdates = (try? c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates)) ?? true
        githubRepo = (try? c.decodeIfPresent(String.self, forKey: .githubRepo)) ?? "Rogeryu3891/FinderAgent"
        installedTerminals = c.decodeLossyArray(TerminalKind.self, forKey: .installedTerminals) ?? [.iTerm2, .rex, .appleTerminal]
        installedEditors = c.decodeLossyArray(EditorKind.self, forKey: .installedEditors) ?? [.vscode, .antigravityIDE, .cursor, .zed]
        availableAgentIDs = (try? c.decodeIfPresent([String].self, forKey: .availableAgentIDs)) ?? []
        ipcToken = (try? c.decodeIfPresent(String.self, forKey: .ipcToken)) ?? ""
    }

    public static let defaultAgents: [AgentProfile] = [
        AgentProfile(
            id: "copy-at-ref",
            name: "Copy @Path Reference",
            vendor: .universal,
            iconName: "at",
            mode: .copyReference,
            commandOrApp: "",
            referencePrefix: "@",
            alsoCopyReference: true,
            enabled: true,
            autoHideIfMissing: false
        ),
        AgentProfile(
            id: "copy-md-context",
            name: "Copy Markdown Context",
            vendor: .universal,
            iconName: "doc.richtext",
            mode: .copyMarkdownContext,
            commandOrApp: "",
            referencePrefix: "@",
            alsoCopyReference: false,
            enabled: true,
            autoHideIfMissing: false
        ),
        AgentProfile(
            id: "antigravity-app",
            name: "Antigravity (Gemini)",
            vendor: .google,
            iconName: "sparkles",
            mode: .openDesktopApp,
            commandOrApp: "Antigravity.app",
            referencePrefix: "@",
            alsoCopyReference: true,
            enabled: true,
            autoHideIfMissing: false
        ),
        AgentProfile(
            id: "antigravity-cli",
            name: "Antigravity CLI (agy)",
            vendor: .google,
            iconName: "terminal",
            mode: .launchCLI,
            commandOrApp: "agy",
            referencePrefix: "@",
            alsoCopyReference: true,
            enabled: true,
            autoHideIfMissing: false
        ),
        AgentProfile(
            id: "gemini-cli",
            name: "Gemini CLI",
            vendor: .google,
            iconName: "wand.and.stars",
            mode: .launchCLI,
            commandOrApp: "gemini",
            referencePrefix: "@",
            alsoCopyReference: true,
            enabled: true,
            autoHideIfMissing: false
        ),
        AgentProfile(
            id: "claude-code",
            name: "Claude Code (Anthropic)",
            vendor: .anthropic,
            iconName: "bubble.left.and.text.bubble.right",
            mode: .launchCLI,
            commandOrApp: "claude",
            referencePrefix: "@",
            alsoCopyReference: true,
            enabled: true,
            autoHideIfMissing: false
        ),
        AgentProfile(
            id: "claude-desktop",
            name: "Claude Desktop",
            vendor: .anthropic,
            iconName: "app.badge",
            mode: .openDesktopApp,
            commandOrApp: "Claude.app",
            referencePrefix: "@",
            alsoCopyReference: true,
            enabled: true,
            autoHideIfMissing: false
        ),
        AgentProfile(
            id: "codex-cli",
            name: "Codex CLI (OpenAI)",
            vendor: .openai,
            iconName: "chevron.left.forwardslash.chevron.right",
            mode: .launchCLI,
            commandOrApp: "codex",
            referencePrefix: "@",
            alsoCopyReference: true,
            enabled: true,
            autoHideIfMissing: false
        ),
        AgentProfile(
            id: "chatgpt-desktop",
            name: "ChatGPT Desktop",
            vendor: .openai,
            iconName: "message",
            mode: .openDesktopApp,
            commandOrApp: "ChatGPT.app",
            referencePrefix: "@",
            alsoCopyReference: true,
            enabled: true,
            autoHideIfMissing: false
        )
    ]

    public static var `default`: AppConfig { AppConfig() }
}

public enum ActionKind: String, Codable, Sendable {
    case copyPath
    case copyShellPath
    case copyFileURL
    case copyFileName
    case copyFileContent
    case copyMarkdownContext
    case newBuiltInFile
    case newCustomTemplate
    case newFromClipboard
    case sendToAgent
    case openTerminal
    case openEditor
    case toggleHiddenFiles
    case copySHA256
    case openSettings
}

public struct ActionRequest: Codable, Equatable, Sendable {
    public var kind: ActionKind
    public var targetDirectory: String
    public var selectedPaths: [String]
    public var argument: String?

    public init(
        kind: ActionKind,
        targetDirectory: String,
        selectedPaths: [String] = [],
        argument: String? = nil
    ) {
        self.kind = kind
        self.targetDirectory = targetDirectory
        self.selectedPaths = selectedPaths
        self.argument = argument
    }

    public var effectivePaths: [String] {
        selectedPaths.isEmpty ? [targetDirectory] : selectedPaths
    }

    public static let inlineURLLimitBytes = 3072

    public func toURL(ipcToken: String? = nil, requestsDirectory: URL? = nil) -> URL? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        var components = URLComponents()
        components.scheme = "finderagent"
        components.host = "action"

        var items: [URLQueryItem] = []
        if data.count > Self.inlineURLLimitBytes, let dir = requestsDirectory {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let reqID = UUID().uuidString.replacingOccurrences(of: "-", with: "")
            let fileURL = dir.appendingPathComponent("req-\(reqID).json")
            if (try? data.write(to: fileURL, options: .atomic)) != nil {
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
                items.append(URLQueryItem(name: "req", value: reqID))
            } else {
                let encoded = Self.base64URLEncode(data)
                items.append(URLQueryItem(name: "data", value: encoded))
            }
        } else {
            let encoded = Self.base64URLEncode(data)
            items.append(URLQueryItem(name: "data", value: encoded))
        }

        if let token = ipcToken, !token.isEmpty {
            items.append(URLQueryItem(name: "token", value: token))
        }
        components.queryItems = items
        return components.url
    }

    public static func from(
        url: URL,
        expectedToken: String? = nil,
        requestsDirectory: URL? = nil
    ) -> ActionRequest? {
        guard url.scheme == "finderagent",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems else {
            return nil
        }

        if let expected = expectedToken, !expected.isEmpty {
            let provided = queryItems.first(where: { $0.name == "token" })?.value
            guard provided == expected else { return nil }
        }

        if let reqID = queryItems.first(where: { $0.name == "req" })?.value {
            guard !reqID.isEmpty,
                  reqID.range(of: #"^[A-Za-z0-9-]+$"#, options: .regularExpression) != nil,
                  let dir = requestsDirectory else {
                return nil
            }
            let fileURL = dir.appendingPathComponent("req-\(reqID).json")
            guard let data = try? Data(contentsOf: fileURL) else {
                return nil
            }
            try? FileManager.default.removeItem(at: fileURL)
            return try? JSONDecoder().decode(ActionRequest.self, from: data)
        }

        guard let raw = queryItems.first(where: { $0.name == "data" })?.value else {
            return nil
        }
        var b64 = raw
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = b64.count % 4
        if remainder > 0 {
            b64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return try? JSONDecoder().decode(ActionRequest.self, from: data)
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
