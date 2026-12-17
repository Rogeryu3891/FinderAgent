import Foundation
import Testing
@testable import SharedCore

@Suite("SharedCore Tests")
struct SharedCoreTests {
    @Test("PathFormatter cleans trailing slashes and escapes shells & AI refs")
    func pathFormatterCleanAndEscape() {
        #expect(PathFormatter.cleanPath("/") == "/")
        #expect(PathFormatter.cleanPath("/Volumes/SSD/测试目录///") == "/Volumes/SSD/测试目录")
        #expect(PathFormatter.shellEscaped("/usr/local/bin") == "/usr/local/bin")
        #expect(PathFormatter.shellEscaped("/tmp/my folder/a'b.txt") == "'/tmp/my folder/a'\\''b.txt'")
        #expect(PathFormatter.aiReference("/tmp/foo.swift") == "@/tmp/foo.swift")
        #expect(PathFormatter.aiReference("/tmp/my dir/测试.md") == "@\"/tmp/my dir/测试.md\"")
    }

    @Test("ActionRequest encodes and decodes cleanly through finderagent:// URL")
    func actionRequestURLRoundTrip() {
        let req = ActionRequest(
            kind: .sendToAgent,
            targetDirectory: "/Volumes/SSD/FN_share/测试目录",
            selectedPaths: [
                "/Volumes/SSD/FN_share/测试目录/hello world.swift",
                "/Volumes/SSD/FN_share/测试目录/README.md"
            ],
            argument: "codex-cli"
        )
        let url = req.toURL()
        #expect(url != nil)
        let decoded = url.flatMap { ActionRequest.from(url: $0) }
        #expect(decoded == req)
    }

    @Test("TemplateEngine creates files with collision avoidance and +x permission")
    func templateEngineCreationAndCollision() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderAgentTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let first = try TemplateEngine.createBuiltInFile(template: .shell, in: tmpDir)
        let second = try TemplateEngine.createBuiltInFile(template: .shell, in: tmpDir)

        #expect(first.lastPathComponent == "script.sh")
        #expect(second.lastPathComponent == "script 2.sh")
        #expect(FileManager.default.isExecutableFile(atPath: first.path))
    }

    @Test("TemplateEngine infers clipboard text extensions and renders variables")
    func templateEngineInferenceAndVariables() {
        #expect(TemplateEngine.inferTextExtension(for: "{\"hello\": 1}") == "json")
        #expect(TemplateEngine.inferTextExtension(for: "#!/usr/bin/env zsh\necho hi") == "sh")
        #expect(TemplateEngine.inferTextExtension(for: "#!/usr/bin/env python3\nprint(1)") == "py")
        #expect(TemplateEngine.inferTextExtension(for: "# Heading\nBody") == "md")
        #expect(TemplateEngine.inferTextExtension(for: "plain text line") == "txt")

        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let rendered = TemplateEngine.renderVariables(
            in: "File: {{filename}} on {{date}}",
            fileName: "demo.md",
            now: fixedDate
        )
        #expect(rendered.contains("File: demo.md on 2023-11-1"))
    }

    @Test("ConfigStore saves, loads, and mirrors config for sandboxed FinderSync")
    func configStoreSaveAndMirrorSync() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderAgentConfigTests-\(UUID().uuidString)", isDirectory: true)
        let mirror = root.appendingPathComponent("mirror/config.json")
        defer { try? FileManager.default.removeItem(at: root) }

        let store = ConfigStore(primaryDirectory: root.appendingPathComponent("primary"), mirrorConfigURL: mirror)
        var cfg = AppConfig.default
        cfg.defaultTerminal = .iTerm2
        cfg.menuStyle = .submenu
        try store.save(cfg, notifyExtension: false)

        let loaded = store.load()
        #expect(loaded.defaultTerminal == .iTerm2)
        #expect(loaded.menuStyle == .submenu)
        #expect(FileManager.default.fileExists(atPath: mirror.path))
    }

    @Test("AppLanguage localization and backward-compatible decoding work")
    func localizationAndBackwardCompat() throws {
        #expect(L10n.copyAbsolutePath(.zhHans) == "拷贝绝对路径")
        #expect(L10n.copyAbsolutePath(.en) == "Copy Absolute Path")
        #expect(L10n.sendToAIAgent(.zhHans) == "引用给 AI Agent")
        #expect(L10n.sendToAIAgent(.en) == "Send to AI Agent")

        // Simulate older config.json missing the "language" key
        let legacyJSON = #"{"version":1,"menuStyle":"flat"}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AppConfig.self, from: legacyJSON)
        #expect(decoded.language == .zhHans)
    }

    @Test("TerminalLauncher formats safe shell cd && command strings")
    func terminalCommandBuilder() {
        #expect(
            TerminalLauncher.buildShellCommand(directory: "/Volumes/SSD/my project", command: "codex")
                == "cd '/Volumes/SSD/my project' && codex"
        )
        #expect(
            TerminalLauncher.buildShellCommand(directory: "/tmp/demo", command: nil)
                == "cd /tmp/demo"
        )
    }

    @Test("AgentDispatcher computes streaming SHA-256 accurately")
    func streamingSHA256() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderAgentSHA-\(UUID().uuidString).txt")
        try "hello".write(to: tmp, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tmp) }
        #expect(
            AgentDispatcher.sha256Hex(ofFileAt: tmp.path)
                == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
        )
    }
}
