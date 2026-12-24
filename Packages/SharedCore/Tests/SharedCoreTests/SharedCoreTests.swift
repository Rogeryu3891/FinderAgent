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

    @Test("UpdateService version comparison, SHA-256 parsing, asset selection, and legacy config decoding")
    func updateServiceHelpersAndLegacyConfig() throws {
        #expect(UpdateService.isNewerVersion(remote: "v0.2", current: "0.1"))
        #expect(UpdateService.isNewerVersion(remote: "v0.10", current: "0.2"))
        #expect(UpdateService.isNewerVersion(remote: "0.1.1", current: "0.1"))
        #expect(!UpdateService.isNewerVersion(remote: "v0.1", current: "0.1"))
        #expect(!UpdateService.isNewerVersion(remote: "0.1.0", current: "0.1"))
        #expect(!UpdateService.isNewerVersion(remote: "0.0.9", current: "0.1"))

        let shaText = "c710543204edcd2dbb39bf6881b224aa7d457a004e7b3910278db6fae2f5d342  FinderAgent-0.1-arm64.dmg\n"
        #expect(
            UpdateService.parseExpectedSHA256(from: shaText)
                == "c710543204edcd2dbb39bf6881b224aa7d457a004e7b3910278db6fae2f5d342"
        )
        #expect(UpdateService.parseExpectedSHA256(from: "not-a-sha") == nil)

        let assets: [(name: String, downloadURL: URL)] = [
            ("FinderAgent-0.2-universal.dmg", URL(string: "https://example.com/u.dmg")!),
            ("FinderAgent-0.2-arm64.dmg", URL(string: "https://example.com/a.dmg")!),
            ("FinderAgent-0.2-arm64.dmg.sha256", URL(string: "https://example.com/a.dmg.sha256")!)
        ]
        let selected = UpdateService.selectAssets(from: assets)
        #expect(selected.dmg?.name == "FinderAgent-0.2-arm64.dmg")
        #expect(selected.sha256?.absoluteString == "https://example.com/a.dmg.sha256")

        let legacyJSON = #"{"version":1,"menuStyle":"flat"}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AppConfig.self, from: legacyJSON)
        #expect(decoded.autoCheckUpdates == true)
        #expect(decoded.githubRepo == "Rogeryu3891/FinderAgent")
    }

    @Test("ConfigStore preserves corrupted config, recovers from backup, and reports mirror errors")
    func configStoreBackupRecoveryAndMirrorError() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderAgentResilience-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let primaryDir = root.appendingPathComponent("primary", isDirectory: true)
        let mirrorBlocker = root.appendingPathComponent("not-a-directory")
        try "blocker".write(to: mirrorBlocker, atomically: true, encoding: .utf8)
        let unreachableMirror = mirrorBlocker.appendingPathComponent("sub/config.json")

        let store = ConfigStore(primaryDirectory: primaryDir, mirrorConfigURL: unreachableMirror)
        var cfg = AppConfig.default
        cfg.defaultTerminal = .rex
        let save1 = try store.save(cfg, notifyExtension: false)
        #expect(save1.savedPrimary == true)
        #expect(save1.syncedMirror == false)
        #expect(save1.mirrorError != nil)

        // Second save creates config.json.bak from the valid config
        cfg.language = .en
        _ = try store.save(cfg, notifyExtension: false)
        #expect(FileManager.default.fileExists(atPath: store.backupConfigURL.path))

        // Corrupt primary config.json
        try "{corrupted json".write(to: store.primaryConfigURL, atomically: true, encoding: .utf8)
        let loaded = store.loadWithStatus()
        if case .recoveredFromBackup(let corruptedPath, _) = loaded.status {
            #expect(FileManager.default.fileExists(atPath: corruptedPath))
        } else {
            Issue.record("Expected recoveredFromBackup, got \(loaded.status)")
        }
        #expect(loaded.config.defaultTerminal == .rex)
        // Primary corrupted file should NOT have been overwritten on load
        let rawPrimary = try String(contentsOf: store.primaryConfigURL, encoding: .utf8)
        #expect(rawPrimary == "{corrupted json")
    }

    @Test("AppConfig lossy decoding keeps valid agents when one entry is corrupted")
    func configLossyAgentDecoding() throws {
        let json = """
        {
          "version": 1,
          "menuStyle": "future_unknown_style",
          "agents": [
            {"id": "a1", "name": "Valid Agent", "mode": "copyReference"},
            {"id": "bad", "name": "Broken Agent", "mode": "unknown_future_mode"}
          ]
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AppConfig.self, from: json)
        #expect(decoded.menuStyle == .flat)
        #expect(decoded.agents.count == 1)
        #expect(decoded.agents.first?.id == "a1")
    }

    @Test("PathFormatter readLimitedData enforces limit across symlinks and markdownContext bounds fences & totals")
    func symlinkSafeBoundedReadsAndMarkdown() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderAgentSymlink-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let largeFile = root.appendingPathComponent("large.txt")
        try String(repeating: "A", count: 1024).write(to: largeFile, atomically: true, encoding: .utf8)
        let symlink = root.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: largeFile)

        let res = PathFormatter.readLimitedData(atPath: symlink.path, maxBytes: 256)
        #expect(res == .exceededLimit(limit: 256))

        let mdFromLink = PathFormatter.markdownContext(forPaths: [symlink.path], maxBytesPerFile: 256)
        #expect(mdFromLink.contains("exceeds limit"))
        #expect(!mdFromLink.contains(String(repeating: "A", count: 500)))

        let fencedFile = root.appendingPathComponent("doc.md")
        try "Hello\n```\ncode\n```".write(to: fencedFile, atomically: true, encoding: .utf8)
        let mdFence = PathFormatter.markdownContext(forPaths: [fencedFile.path])
        #expect(mdFence.contains("````markdown"))

        let many = (0..<5).map { _ in fencedFile.path }
        let limitedCount = PathFormatter.markdownContext(forPaths: many, maxFileCount: 2)
        #expect(limitedCount.contains("max file limit (2)"))
    }

    @Test("AgentDispatcher computeSHA256Hex throws on missing file and UpdateService requires SHA-256")
    func strictHashingAndMandatoryUpdateSHA() async throws {
        #expect(throws: (any Error).self) {
            _ = try AgentDispatcher.computeSHA256Hex(ofFileAt: "/tmp/definitely-missing-\(UUID().uuidString)")
        }

        let releaseWithoutSHA = ReleaseInfo(
            tagName: "v0.21",
            version: "0.21",
            title: "v0.21",
            notes: "",
            htmlURL: URL(string: "https://github.com/Rogeryu3891/FinderAgent/releases/tag/v0.21")!,
            dmgURL: URL(string: "https://github.com/Rogeryu3891/FinderAgent/releases/download/v0.21/FinderAgent-0.21-arm64.dmg")!,
            dmgFileName: "FinderAgent-0.21-arm64.dmg",
            sha256URL: nil,
            publishedAt: nil
        )
        do {
            try await UpdateService.downloadAndApplyUpdate(release: releaseWithoutSHA) { _ in }
            Issue.record("Expected missingSHA256Asset error")
        } catch let err as UpdateError {
            #expect(err == .missingSHA256Asset)
        }
    }

    @Test("TemplateEngine exclusive creation and clipboard payload writing avoid collisions")
    func exclusiveCreationAndClipboardPayload() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderAgentExclusive-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let first = try TemplateEngine.createBuiltInFile(template: .text, in: dir)
        try "keep-original".write(to: first, atomically: true, encoding: .utf8)
        let second = try TemplateEngine.createBuiltInFile(template: .text, in: dir)
        #expect(first != second)
        #expect((try String(contentsOf: first, encoding: .utf8)) == "keep-original")

        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let clip1 = try TemplateEngine.writeClipboardPayload(.text("{\"ok\":true}"), in: dir, now: fixedDate)
        let clip2 = try TemplateEngine.writeClipboardPayload(.text("{\"ok\":false}"), in: dir, now: fixedDate)
        #expect(clip1.pathExtension == "json")
        #expect(clip2.lastPathComponent.contains(" 2.json"))
    }

    @Test("TerminalLaunchOutcome, dynamic tool defaults, and ExtensionDiagnosticsSnapshot round-trip")
    func terminalOutcomeAndDiagnosticsModel() throws {
        #expect(TerminalLaunchOutcome.openedNeedsManualCommand(.warp, command: "codex").isSuccess)
        #expect(!TerminalLaunchOutcome.failed(.kitty, reason: "missing").isSuccess)

        if !ExecutableResolver.isTerminalInstalled(.kitty) {
            let outcome = TerminalLauncher.launch(terminal: .kitty, inDirectory: "/tmp", command: "ls", allowFallback: false)
            if case .failed(let kind, _) = outcome {
                #expect(kind == .kitty)
            } else {
                Issue.record("Expected failed outcome when kitty is not installed")
            }
        }

        let legacyJSON = #"{"version":1}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AppConfig.self, from: legacyJSON)
        #expect(!decoded.installedTerminals.isEmpty)
        #expect(!decoded.installedEditors.isEmpty)
        #expect(decoded.availableAgentIDs.isEmpty)

        let snap = ExtensionDiagnosticsSnapshot(lastMenuBuildMs: 1.45, lastMenuTimestamp: "2026-12-17T15:00:00Z", monitoredRootsCount: 2)
        let encoded = try JSONEncoder().encode(snap)
        let roundTrip = try JSONDecoder().decode(ExtensionDiagnosticsSnapshot.self, from: encoded)
        #expect(roundTrip == snap)
    }

    @Test("ActionRequest enforces IPC token and spills large selections to file-backed IPC")
    func ipcTokenAndFileBackedLargeSelection() throws {
        let reqDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderAgentReqTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: reqDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: reqDir) }

        let manyPaths = (0..<120).map { "/Volumes/SSD/FN_share/very/long/directory/path/project/file_\($0).swift" }
        let req = ActionRequest(
            kind: .copyMarkdownContext,
            targetDirectory: "/Volumes/SSD/FN_share",
            selectedPaths: manyPaths,
            argument: nil
        )
        let token = ConfigStore.generateIPCToken()
        let url = try #require(req.toURL(ipcToken: token, requestsDirectory: reqDir))
        #expect(url.absoluteString.contains("req="))
        #expect(url.absoluteString.count < 256)

        // Wrong token must be rejected without consuming the request file
        #expect(ActionRequest.from(url: url, expectedToken: "wrong-token", requestsDirectory: reqDir) == nil)

        // Correct token decodes full payload and cleans up the temp file
        let decoded = ActionRequest.from(url: url, expectedToken: token, requestsDirectory: reqDir)
        #expect(decoded == req)
        let remaining = (try? FileManager.default.contentsOfDirectory(atPath: reqDir.path)) ?? []
        #expect(remaining.isEmpty)
    }

    @Test("TemplateEngine blocks path traversal in custom template names")
    func customTemplatePathTraversalBlocked() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderAgentTplSec-\(UUID().uuidString)", isDirectory: true)
        let tplDir = root.appendingPathComponent("Templates", isDirectory: true)
        let targetDir = root.appendingPathComponent("Target", isDirectory: true)
        try FileManager.default.createDirectory(at: tplDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        for bad in ["../secret.txt", "sub/file.txt", "..", ".", ""] {
            #expect(throws: TemplateError.invalidTemplateName(bad)) {
                _ = try TemplateEngine.createFromCustomTemplate(
                    templateName: bad,
                    templatesDirectory: tplDir,
                    in: targetDir
                )
            }
        }
    }

    @Test("UpdateService validates GitHub HTTPS download hosts and ExecutableResolver maps AI desktop bundle IDs")
    func updateHostAllowlistAndDesktopAppBundleIDs() {
        #expect(UpdateService.isAllowedDownloadHost(URL(string: "https://github.com/Rogeryu3891/FinderAgent/releases/download/v0.23/a.dmg")!))
        #expect(UpdateService.isAllowedDownloadHost(URL(string: "https://objects.githubusercontent.com/github-production-release-asset/foo")!))
        #expect(!UpdateService.isAllowedDownloadHost(URL(string: "http://github.com/Rogeryu3891/FinderAgent/a.dmg")!))
        #expect(!UpdateService.isAllowedDownloadHost(URL(string: "https://evil-github.com/a.dmg")!))
        #expect(!UpdateService.isAllowedDownloadHost(URL(string: "https://example.com/a.dmg")!))

        #expect(ExecutableResolver.desktopAppBundleIdentifiers(for: "Claude.app").contains("com.anthropic.claudefordesktop"))
        #expect(ExecutableResolver.desktopAppBundleIdentifiers(for: "ChatGPT.app").contains("com.openai.chat"))
        #expect(!ExecutableResolver.desktopAppBundleIdentifiers(for: "Antigravity.app").isEmpty)
    }

    @Test("TemplateEngine inferTextExtension checks only the shebang line for python")
    func inferTextExtensionShebangOnly() {
        let shCallingPython = "#!/usr/bin/env zsh\npython3 script.py\n"
        #expect(TemplateEngine.inferTextExtension(for: shCallingPython) == "sh")
        let pyShebang = "#!/usr/bin/env python3\nprint('ok')\n"
        #expect(TemplateEngine.inferTextExtension(for: pyShebang) == "py")
    }

    @Test("ConfigStore purges stale request files and preserves backup on no-op saves")
    func purgeStaleRequestsAndBackupPreservation() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderAgentPurgeTests-\(UUID().uuidString)", isDirectory: true)
        let reqDir = root.appendingPathComponent("Requests", isDirectory: true)
        let mirrorURL = root.appendingPathComponent("Mirror/config.json")
        try FileManager.default.createDirectory(at: reqDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let oldReq = reqDir.appendingPathComponent("req-old.json")
        let freshReq = reqDir.appendingPathComponent("req-fresh.json")
        let otherFile = reqDir.appendingPathComponent("notes.json")
        for file in [oldReq, freshReq, otherFile] {
            try Data("{}".utf8).write(to: file)
        }
        let oldDate = Date().addingTimeInterval(-1200)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: oldReq.path)

        let removed = ConfigStore.purgeStaleRequests(in: reqDir, olderThan: 600)
        #expect(removed == 1)
        #expect(!FileManager.default.fileExists(atPath: oldReq.path))
        #expect(FileManager.default.fileExists(atPath: freshReq.path))
        #expect(FileManager.default.fileExists(atPath: otherFile.path))

        // Saving identical config twice must not overwrite config.json.bak with the new config
        let store = ConfigStore(primaryDirectory: root.appendingPathComponent("Primary", isDirectory: true), mirrorConfigURL: mirrorURL)
        var v1 = AppConfig.default
        v1.language = .zhHans
        try store.save(v1, notifyExtension: false)

        var v2 = store.load()
        v2.language = .en
        try store.save(v2, notifyExtension: false)
        try store.save(v2, notifyExtension: false) // no-op save

        let bakData = try Data(contentsOf: store.backupConfigURL)
        let bakConfig = try JSONDecoder().decode(AppConfig.self, from: bakData)
        #expect(bakConfig.language == .zhHans)
        #expect(store.mirrorIPCToken() == v2.ipcToken)
    }

    @Test("AgentDispatcher runShellHook enforces timeout and captures stderr")
    func shellHookTimeoutAndStderr() {
        let tmp = FileManager.default.temporaryDirectory.path
        let ok = AgentDispatcher.runShellHook(command: "echo err >&2; exit 2", workingDir: tmp, paths: [], timeout: 5)
        #expect(ok == .exited(status: 2, stderr: "err"))

        let timedOut = AgentDispatcher.runShellHook(command: "sleep 10", workingDir: tmp, paths: [], timeout: 0.3)
        #expect(timedOut == .timedOut)
    }

    @Test("PathFormatter markdownContext reports total output limit when budget runs out")
    func markdownContextTotalBudgetMessage() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderAgentMDBudget-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let f1 = dir.appendingPathComponent("a.txt")
        let f2 = dir.appendingPathComponent("b.txt")
        try String(repeating: "a", count: 400).write(to: f1, atomically: true, encoding: .utf8)
        try String(repeating: "b", count: 400).write(to: f2, atomically: true, encoding: .utf8)

        let md = PathFormatter.markdownContext(forPaths: [f1.path, f2.path], maxBytesPerFile: 1024, maxTotalBytes: 500)
        #expect(md.contains("Reached total Markdown output limit"))
        #expect(!md.contains("exceeds limit"))
    }

    @Test("PathFormatter aiReference quotes paths and escapes embedded double quotes")
    func aiReferenceQuoteEscaping() {
        #expect(PathFormatter.aiReference("/tmp/plain.txt") == "@/tmp/plain.txt")
        #expect(PathFormatter.aiReference("/tmp/say \"hi\".txt") == "@\"/tmp/say \\\"hi\\\".txt\"")
        #expect(PathFormatter.aiReference("/tmp/my dir/a.txt") == "@\"/tmp/my dir/a.txt\"")
    }

    @Test("ExecutableResolver discovers nvm node bin directories newest-first and includes version-manager paths")
    func nvmBinDiscoveryAndVersionManagerPaths() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderAgentNvm-\(UUID().uuidString)", isDirectory: true)
        let base = home.appendingPathComponent(".nvm/versions/node", isDirectory: true)
        for v in ["v18.20.3", "v20.11.1", "v9.9.9"] {
            try FileManager.default.createDirectory(
                at: base.appendingPathComponent("\(v)/bin", isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        defer { try? FileManager.default.removeItem(at: home) }

        let dirs = ExecutableResolver.nvmNodeBinDirectories(home: home.path)
        #expect(dirs.count == 3)
        // Numeric (not lexicographic) ordering: v20 > v18 > v9
        #expect(dirs.first?.hasSuffix("v20.11.1/bin") == true)
        #expect(dirs.last?.hasSuffix("v9.9.9/bin") == true)

        let searchDirs = ExecutableResolver.defaultSearchDirectories()
        #expect(searchDirs.contains { $0.hasSuffix("/.volta/bin") })
        #expect(searchDirs.contains { $0.hasSuffix("/.asdf/shims") })
        // System fallbacks stay at the end of the search order.
        #expect(searchDirs.last == "/bin")
    }

    @Test("ConfigStore skips rewriting an identical mirror config")
    func mirrorWriteSkippedWhenUnchanged() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderAgentMirrorSkip-\(UUID().uuidString)", isDirectory: true)
        let mirror = root.appendingPathComponent("mirror/config.json")
        defer { try? FileManager.default.removeItem(at: root) }

        let store = ConfigStore(primaryDirectory: root.appendingPathComponent("primary", isDirectory: true), mirrorConfigURL: mirror)
        var cfg = AppConfig.default
        cfg.language = .en
        let first = try store.save(cfg, notifyExtension: false)
        #expect(first.syncedMirror)

        // Stamp the mirror with a sentinel mtime; an identical re-save must not rewrite it.
        let sentinel = Date(timeIntervalSince1970: 1_600_000_000)
        try FileManager.default.setAttributes([.modificationDate: sentinel], ofItemAtPath: mirror.path)

        let reloaded = store.load()
        let second = try store.save(reloaded, notifyExtension: false)
        #expect(second.syncedMirror)
        let attrs = try FileManager.default.attributesOfItem(atPath: mirror.path)
        let mtime = try #require(attrs[.modificationDate] as? Date)
        #expect(abs(mtime.timeIntervalSince(sentinel)) < 1)
    }
}
