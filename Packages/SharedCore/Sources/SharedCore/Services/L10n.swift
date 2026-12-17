import Foundation

public enum L10n {
    public static func t(_ lang: AppLanguage, zh: String, en: String) -> String {
        switch lang {
        case .zhHans: return zh
        case .en: return en
        }
    }

    // MARK: - Finder Right-Click Menu
    public static func copyAbsolutePath(_ l: AppLanguage) -> String {
        t(l, zh: "拷贝绝对路径", en: "Copy Absolute Path")
    }

    public static func sendToAIAgent(_ l: AppLanguage) -> String {
        t(l, zh: "引用给 AI Agent", en: "Send to AI Agent")
    }

    public static func newFile(_ l: AppLanguage) -> String {
        t(l, zh: "新建文件", en: "New File")
    }

    public static func newFromClipboard(_ l: AppLanguage) -> String {
        t(l, zh: "从剪贴板新建文件", en: "New File from Clipboard")
    }

    public static func openHere(_ l: AppLanguage) -> String {
        t(l, zh: "在此处打开", en: "Open Here")
    }

    public static func terminalItem(_ l: AppLanguage, name: String) -> String {
        t(l, zh: "终端 (\(name))", en: "Terminal (\(name))")
    }

    public static func editorItem(_ l: AppLanguage, name: String) -> String {
        t(l, zh: "编辑器 (\(name))", en: "Editor (\(name))")
    }

    public static func moreActions(_ l: AppLanguage) -> String {
        t(l, zh: "更多操作", en: "More Actions")
    }

    public static func copyShellPath(_ l: AppLanguage) -> String {
        t(l, zh: "拷贝 Shell 转义路径", en: "Copy Shell-Escaped Path")
    }

    public static func copyFileURL(_ l: AppLanguage) -> String {
        t(l, zh: "拷贝 file:// URL", en: "Copy file:// URL")
    }

    public static func copyNameOnly(_ l: AppLanguage) -> String {
        t(l, zh: "仅拷贝名称", en: "Copy Name Only")
    }

    public static func copyFileContent(_ l: AppLanguage) -> String {
        t(l, zh: "拷贝文件内容 (UTF-8)", en: "Copy File Content (UTF-8)")
    }

    public static func copySHA256(_ l: AppLanguage) -> String {
        t(l, zh: "计算并拷贝 SHA-256", en: "Compute & Copy SHA-256")
    }

    public static func toggleHiddenFiles(_ l: AppLanguage) -> String {
        t(l, zh: "切换显示隐藏文件", en: "Toggle Hidden Files")
    }

    public static func openSettings(_ l: AppLanguage) -> String {
        t(l, zh: "FinderAgent 设置...", en: "FinderAgent Settings...")
    }

    public static func toolbarTooltip(_ l: AppLanguage) -> String {
        t(l, zh: "FinderAgent：拷贝路径 / 新建文件 / 引用给 AI Agent", en: "FinderAgent: Copy Path / New File / Send to AI Agent")
    }

    public static func templateDisplayName(_ tpl: BuiltInTemplate, language l: AppLanguage) -> String {
        switch tpl {
        case .markdown: return t(l, zh: "Markdown 文档 (.md)", en: "Markdown (.md)")
        case .text: return t(l, zh: "纯文本 (.txt)", en: "Plain Text (.txt)")
        case .json: return t(l, zh: "JSON 文件 (.json)", en: "JSON (.json)")
        case .yaml: return t(l, zh: "YAML 配置 (.yaml)", en: "YAML (.yaml)")
        case .python: return t(l, zh: "Python 脚本 (.py)", en: "Python (.py)")
        case .shell: return t(l, zh: "Shell 脚本 (.sh)", en: "Shell Script (.sh)")
        }
    }

    public static func terminalDisplayName(_ term: TerminalKind, language l: AppLanguage) -> String {
        switch term {
        case .appleTerminal: return t(l, zh: "系统终端 (Terminal)", en: "Terminal")
        default: return term.displayName
        }
    }

    public static func actionModeDisplayName(_ mode: AgentActionMode, language l: AppLanguage) -> String {
        switch mode {
        case .launchCLI: return t(l, zh: "终端启动 CLI Agent", en: "Terminal CLI Agent")
        case .openDesktopApp: return t(l, zh: "桌面端 App", en: "Desktop App")
        case .copyReference: return t(l, zh: "拷贝 @路径 引用", en: "Copy @Path Reference")
        case .copyMarkdownContext: return t(l, zh: "拷贝 Markdown 上下文", en: "Copy Markdown Context")
        case .shellHook: return t(l, zh: "自定义 Shell 脚本", en: "Custom Shell Hook")
        }
    }

    public static func vendorDisplayName(_ vendor: AgentVendor, language l: AppLanguage) -> String {
        switch vendor {
        case .google: return "Google / Gemini"
        case .anthropic: return "Anthropic / Claude"
        case .openai: return "OpenAI / Codex"
        case .universal: return t(l, zh: "通用", en: "Universal")
        case .custom: return t(l, zh: "自定义", en: "Custom")
        }
    }

    public static func defaultAgentDisplayName(_ agent: AgentProfile, language l: AppLanguage) -> String {
        // Respect user-renamed default agents
        if let builtIn = AppConfig.defaultAgents.first(where: { $0.id == agent.id }),
           agent.name != builtIn.name {
            return agent.name
        }
        switch agent.id {
        case "copy-at-ref":
            return t(l, zh: "拷贝 @路径 引用", en: "Copy @Path Reference")
        case "copy-md-context":
            return t(l, zh: "拷贝 Markdown 上下文", en: "Copy Markdown Context")
        case "antigravity-app":
            return t(l, zh: "发送到 Antigravity (Gemini)", en: "Send to Antigravity (Gemini)")
        case "antigravity-cli":
            return t(l, zh: "终端启动 Antigravity CLI (agy)", en: "Open in Antigravity CLI (agy)")
        case "gemini-cli":
            return t(l, zh: "终端启动 Gemini CLI", en: "Open in Gemini CLI")
        case "claude-code":
            return t(l, zh: "终端启动 Claude Code (Anthropic)", en: "Open in Claude Code (Anthropic)")
        case "claude-desktop":
            return t(l, zh: "发送到 Claude 桌面端", en: "Send to Claude Desktop")
        case "codex-cli":
            return t(l, zh: "终端启动 Codex CLI (OpenAI)", en: "Open in Codex CLI (OpenAI)")
        case "chatgpt-desktop":
            return t(l, zh: "发送到 ChatGPT 桌面端", en: "Send to ChatGPT Desktop")
        default:
            return agent.name
        }
    }
}
