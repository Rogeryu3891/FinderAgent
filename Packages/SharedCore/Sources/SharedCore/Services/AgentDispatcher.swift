import AppKit
import ApplicationServices
import CryptoKit
import Foundation
import Security

public final class AgentDispatcher {
    private let configStore: ConfigStore
    private let configLock = NSLock()
    private var cachedConfig: AppConfig?
    private var cachedConfigMTime: Date?

    public init(configStore: ConfigStore = ConfigStore()) {
        self.configStore = configStore
    }

    private func loadConfigCached() -> AppConfig {
        let url = configStore.primaryConfigURL
        let mtime = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        configLock.lock()
        defer { configLock.unlock() }
        if let cached = cachedConfig, mtime == cachedConfigMTime {
            return cached
        }
        let loaded = configStore.load()
        cachedConfig = loaded
        cachedConfigMTime = mtime
        return loaded
    }

    public func dispatch(_ request: ActionRequest, configOverride: AppConfig? = nil) {
        let config = configOverride ?? loadConfigCached()
        let paths = request.effectivePaths.map(PathFormatter.cleanPath)
        let lang = config.language

        switch request.kind {
        case .copyPath:
            copyToClipboard(paths.joined(separator: "\n"))
            notify(
                config,
                title: L10n.t(lang, zh: "已拷贝绝对路径", en: "Copied Absolute Path"),
                body: paths.count == 1 ? paths[0] : L10n.t(lang, zh: "已拷贝 \(paths.count) 个路径", en: "Copied \(paths.count) paths")
            )

        case .copyShellPath:
            let escaped = paths.map(PathFormatter.shellEscaped).joined(separator: " ")
            copyToClipboard(escaped)
            notify(config, title: L10n.t(lang, zh: "已拷贝 Shell 转义路径", en: "Copied Shell Path"), body: escaped)

        case .copyFileURL:
            let urls = paths.map(PathFormatter.fileURLString).joined(separator: "\n")
            copyToClipboard(urls)
            notify(config, title: L10n.t(lang, zh: "已拷贝 file:// URL", en: "Copied file:// URL"), body: urls)

        case .copyFileName:
            let names = paths.map(PathFormatter.fileName).joined(separator: "\n")
            copyToClipboard(names)
            notify(config, title: L10n.t(lang, zh: "已拷贝名称", en: "Copied Name"), body: names)

        case .copyFileContent:
            guard let first = paths.first else { return }
            runInBackground(queue: Self.heavyQueue) {
                switch PathFormatter.readLimitedData(atPath: first, maxBytes: Self.maxCopyContentBytes) {
                case .ok(let data):
                    guard let text = String(data: data, encoding: .utf8) else {
                        return { self.notify(config, title: L10n.t(lang, zh: "无法拷贝内容", en: "Cannot Copy Content"), body: L10n.t(lang, zh: "目标不是可读 UTF-8 文本文件", en: "Target is not a readable UTF-8 text file")) }
                    }
                    return {
                        self.copyToClipboard(text)
                        self.notify(config, title: L10n.t(lang, zh: "已拷贝文件内容", en: "Copied File Content"), body: PathFormatter.fileName(first))
                    }
                case .exceededLimit:
                    return { self.notify(config, title: L10n.t(lang, zh: "无法拷贝内容", en: "Cannot Copy Content"), body: L10n.t(lang, zh: "文件大小超过 5 MB 上限", en: "File exceeds 5 MB limit")) }
                case .failed(let reason):
                    return { self.notify(config, title: L10n.t(lang, zh: "无法拷贝内容", en: "Cannot Copy Content"), body: reason) }
                }
            }

        case .copyMarkdownContext:
            runInBackground(queue: Self.heavyQueue) {
                let md = PathFormatter.markdownContext(forPaths: paths)
                return {
                    self.copyToClipboard(md)
                    self.notify(config, title: L10n.t(lang, zh: "已拷贝 Markdown 上下文", en: "Copied Markdown Context"), body: L10n.t(lang, zh: "已打包 \(paths.count) 项，可直接粘贴给 AI", en: "Bundled \(paths.count) item(s) for AI chat"))
                }
            }

        case .newBuiltInFile:
            guard let id = request.argument,
                  let template = BuiltInTemplate(rawValue: id) else { return }
            runInBackground(queue: Self.fileOpsQueue) {
                let dirURL = self.resolveWorkingDirectory(for: request)
                do {
                    let created = try TemplateEngine.createBuiltInFile(template: template, in: dirURL)
                    return {
                        NSWorkspace.shared.activateFileViewerSelecting([created])
                        self.notify(config, title: L10n.t(lang, zh: "已新建文件", en: "Created File"), body: created.lastPathComponent)
                    }
                } catch {
                    return {
                        self.notify(config, title: L10n.t(lang, zh: "新建文件失败", en: "Failed to Create File"), body: error.localizedDescription)
                    }
                }
            }

        case .newCustomTemplate:
            guard let name = request.argument else { return }
            let templatesDir = configStore.templatesDirectory
            runInBackground(queue: Self.fileOpsQueue) {
                let dirURL = self.resolveWorkingDirectory(for: request)
                do {
                    let created = try TemplateEngine.createFromCustomTemplate(
                        templateName: name,
                        templatesDirectory: templatesDir,
                        in: dirURL
                    )
                    return {
                        NSWorkspace.shared.activateFileViewerSelecting([created])
                        self.notify(config, title: L10n.t(lang, zh: "已从模板新建", en: "Created from Template"), body: created.lastPathComponent)
                    }
                } catch {
                    return {
                        self.notify(config, title: L10n.t(lang, zh: "新建模板文件失败", en: "Template Creation Failed"), body: error.localizedDescription)
                    }
                }
            }

        case .newFromClipboard:
            guard let payload = TemplateEngine.readClipboardPayload() else {
                notify(config, title: L10n.t(lang, zh: "剪贴板新建失败", en: "Clipboard Creation Failed"), body: TemplateError.emptyClipboard.localizedDescription)
                return
            }
            runInBackground(queue: Self.fileOpsQueue) {
                let dirURL = self.resolveWorkingDirectory(for: request)
                do {
                    let created = try TemplateEngine.writeClipboardPayload(payload, in: dirURL)
                    return {
                        NSWorkspace.shared.activateFileViewerSelecting([created])
                        self.notify(config, title: L10n.t(lang, zh: "已从剪贴板新建", en: "Created from Clipboard"), body: created.lastPathComponent)
                    }
                } catch {
                    return {
                        self.notify(config, title: L10n.t(lang, zh: "剪贴板新建失败", en: "Clipboard Creation Failed"), body: error.localizedDescription)
                    }
                }
            }

        case .sendToAgent:
            guard let agentID = request.argument,
                  let agent = config.agents.first(where: { $0.id == agentID }) else { return }
            let agentName = L10n.defaultAgentDisplayName(agent, language: lang)
            switch agent.mode {
            case .copyReference:
                let referenceText = PathFormatter.aiReferences(paths, prefix: agent.referencePrefix)
                copyToClipboard(referenceText)
                notify(config, title: L10n.t(lang, zh: "已拷贝给 \(agentName)", en: "Copied for \(agentName)"), body: referenceText)

            case .copyMarkdownContext:
                runInBackground(queue: Self.heavyQueue) {
                    let md = PathFormatter.markdownContext(forPaths: paths)
                    return {
                        self.copyToClipboard(md)
                        self.notify(config, title: L10n.t(lang, zh: "已拷贝 Markdown 上下文", en: "Copied Markdown Context"), body: L10n.t(lang, zh: "可直接粘贴给 \(agentName)", en: "Ready to paste into \(agentName)"))
                    }
                }

            case .openDesktopApp:
                let fallbackDir = PathFormatter.cleanPath(request.targetDirectory)
                executeDesktopAppAgent(agent, agentName: agentName, workingDir: fallbackDir, paths: paths, config: config)

            case .launchCLI:
                let referenceText = PathFormatter.aiReferences(paths, prefix: agent.referencePrefix)
                if agent.alsoCopyReference {
                    copyToClipboard(referenceText)
                }
                let resolvedCmd = resolveCLICommand(agent.commandOrApp)
                runInBackground(queue: Self.fileOpsQueue) {
                    let workingDir = self.resolveWorkingDirectory(for: request).path
                    let outcome = TerminalLauncher.launch(terminal: config.defaultTerminal, inDirectory: workingDir, command: resolvedCmd)
                    return {
                        switch outcome {
                        case .executedCommand, .openedDirectoryOnly:
                            let suffix = agent.alsoCopyReference ? L10n.t(lang, zh: "（@路径已放入剪贴板，按 ⌘V 即可引用）", en: " (@path copied, press ⌘V to paste)") : ""
                            self.notify(config, title: L10n.t(lang, zh: "正在启动 \(agentName)", en: "Launching \(agentName)"), body: "\(workingDir)\(suffix)")
                        case .openedNeedsManualCommand(let term, let cmd):
                            let note = agent.alsoCopyReference
                                ? L10n.t(lang, zh: "已打开 \(term.displayName)（剪贴板已保留 @路径）；请运行: \(cmd)", en: "Opened \(term.displayName) (@path kept on clipboard); run: \(cmd)")
                                : L10n.t(lang, zh: "已打开 \(term.displayName)，请手动运行: \(cmd)", en: "Opened \(term.displayName); run manually: \(cmd)")
                            self.notify(config, title: L10n.t(lang, zh: "已打开 \(term.displayName)", en: "Opened \(term.displayName)"), body: note)
                        case .failed(let term, let reason):
                            self.notify(config, title: L10n.t(lang, zh: "启动 \(term.displayName) 失败", en: "Failed to Launch \(term.displayName)"), body: reason)
                        }
                    }
                }

            case .shellHook:
                // Hooks run on their own queue with a hard timeout so a long-running
                // or hung hook can never starve file creation / terminal launches.
                runInBackground(queue: Self.hookQueue) {
                    let workingDir = self.resolveWorkingDirectory(for: request).path
                    let result = Self.runShellHook(
                        command: agent.commandOrApp,
                        workingDir: workingDir,
                        paths: paths,
                        timeout: Self.shellHookTimeout
                    )
                    return {
                        switch result {
                        case .launchFailed(let reason):
                            self.notify(config, title: L10n.t(lang, zh: "执行 \(agentName) 失败", en: "\(agentName) Failed"), body: reason)
                        case .timedOut:
                            self.notify(
                                config,
                                title: L10n.t(lang, zh: "执行 \(agentName) 超时", en: "\(agentName) Timed Out"),
                                body: L10n.t(lang, zh: "超过 \(Int(Self.shellHookTimeout)) 秒已终止；长时间任务请在脚本中用 & 或 nohup 放到后台", en: "Terminated after \(Int(Self.shellHookTimeout))s; background long tasks with & or nohup")
                            )
                        case .exited(let status, let errText):
                            if status == 0 {
                                self.notify(config, title: L10n.t(lang, zh: "已触发 \(agentName)", en: "Triggered \(agentName)"), body: workingDir)
                            } else {
                                let detail = errText.isEmpty ? "exit code \(status)" : String(errText.prefix(160))
                                self.notify(config, title: L10n.t(lang, zh: "执行 \(agentName) 失败", en: "\(agentName) Failed"), body: detail)
                            }
                        }
                    }
                }
            }

        case .openTerminal:
            let explicit = request.argument.flatMap(TerminalKind.init(rawValue:))
            let kind = explicit ?? config.defaultTerminal
            runInBackground(queue: Self.fileOpsQueue) {
                let dirURL = self.resolveWorkingDirectory(for: request)
                let outcome = TerminalLauncher.launch(
                    terminal: kind,
                    inDirectory: dirURL.path,
                    command: nil,
                    allowFallback: explicit == nil
                )
                return {
                    if case .failed(let failedTerm, let reason) = outcome {
                        self.notify(
                            config,
                            title: L10n.t(lang, zh: "打开 \(failedTerm.displayName) 失败", en: "Failed to Open \(failedTerm.displayName)"),
                            body: reason
                        )
                    }
                }
            }

        case .openEditor:
            let kind = request.argument.flatMap(EditorKind.init(rawValue:)) ?? config.defaultEditor
            let fallback = PathFormatter.cleanPath(request.targetDirectory)
            openInEditor(kind, paths: paths, fallbackDir: fallback, config: config)

        case .toggleHiddenFiles:
            toggleFinderHiddenFiles(config: config)

        case .copySHA256:
            copySHA256(for: paths, config: config)

        case .openSettings:
            NotificationCenter.default.post(name: Notification.Name("com.finderagent.openSettingsWindow"), object: nil)
        }
    }

    private func resolveWorkingDirectory(for request: ActionRequest) -> URL {
        let fm = FileManager.default
        if request.selectedPaths.count == 1 {
            let single = PathFormatter.cleanPath(request.selectedPaths[0])
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: single, isDirectory: &isDir), isDir.boolValue {
                return URL(fileURLWithPath: single)
            }
            return URL(fileURLWithPath: single).deletingLastPathComponent()
        }
        return URL(fileURLWithPath: PathFormatter.cleanPath(request.targetDirectory))
    }

    private func executeDesktopAppAgent(
        _ agent: AgentProfile,
        agentName: String,
        workingDir: String,
        paths: [String],
        config: AppConfig
    ) {
        let lang = config.language
        let referenceText = PathFormatter.aiReferences(paths, prefix: agent.referencePrefix)

        guard let appURL = ExecutableResolver.resolveDesktopAppBundle(for: agent.commandOrApp) else {
            notify(config, title: L10n.t(lang, zh: "未找到 \(agentName)", en: "\(agentName) Not Found"), body: L10n.t(lang, zh: "请检查 \(agent.commandOrApp) 是否已安装", en: "Please install \(agent.commandOrApp)"))
            return
        }

        let pasteText = referenceText + " "
        var expectedChangeCount = NSPasteboard.general.changeCount
        if agent.alsoCopyReference || agent.autoPaste {
            expectedChangeCount = copyToClipboard(pasteText)
        }

        // A cold-launched AI app (Claude/ChatGPT) can take several seconds before
        // its chat input exists; pasting into a frontmost-but-windowless app is
        // lost. Poll longer on cold launch and require an on-screen window.
        let wasRunning: Bool = {
            if let bundleID = Bundle(url: appURL)?.bundleIdentifier {
                return !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
            }
            let target = appURL.standardizedFileURL
            return NSWorkspace.shared.runningApplications.contains {
                $0.bundleURL?.standardizedFileURL == target
            }
        }()
        let maxPollAttempts = wasRunning ? 15 : 80
        let settleDelay: TimeInterval = wasRunning ? 0.08 : 0.35

        if agent.autoPaste {
            let openConfig = NSWorkspace.OpenConfiguration()
            openConfig.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: openConfig) { runningApp, _ in
                guard let runningApp else {
                    DispatchQueue.main.async {
                        self.notify(
                            config,
                            title: L10n.t(lang, zh: "已拷贝 @路径", en: "Copied @Path"),
                            body: L10n.t(lang, zh: "未能确认 \(agentName) 启动状态，请手动按 ⌘V 粘贴", en: "Could not confirm \(agentName) launch; press ⌘V manually")
                        )
                    }
                    return
                }

                let targetPID = runningApp.processIdentifier
                func pollAndPaste(attempt: Int) {
                    DispatchQueue.main.async {
                        guard Self.isAccessibilityTrusted() else {
                            Self.requestAccessibilityPermissionOncePerLaunch()
                            let wasGrantedBefore = UserDefaults.standard.bool(forKey: "FinderAgent.wasAccessibilityGranted")
                            let body = wasGrantedBefore
                                ? L10n.t(
                                    lang,
                                    zh: "按 ⌘V 粘贴；版本更新后请在系统设置中先点「-」删旧 FinderAgent 再点「+」重加",
                                    en: "Press ⌘V now; after updating, remove old FinderAgent (-) and re-add (+) in Settings"
                                )
                                : L10n.t(
                                    lang,
                                    zh: "按 ⌘V 粘贴；在「辅助功能」勾选 FinderAgent 后可自动粘贴",
                                    en: "Press ⌘V now; enable FinderAgent in Accessibility for auto-paste"
                                )
                            self.notify(
                                config,
                                title: L10n.t(lang, zh: "已拷贝 @路径并切到 \(agentName)", en: "Copied @Path & Switched to \(agentName)"),
                                body: body
                            )
                            return
                        }

                        if NSPasteboard.general.changeCount != expectedChangeCount {
                            self.notify(
                                config,
                                title: L10n.t(lang, zh: "已取消自动粘贴", en: "Auto-Paste Cancelled"),
                                body: L10n.t(lang, zh: "剪贴板内容已变化，已保留当前剪贴板", en: "Clipboard changed before paste; aborted safely")
                            )
                            return
                        }

                        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
                        if frontPID == targetPID, Self.appHasOnScreenWindow(pid: targetPID) {
                            DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay) {
                                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID,
                                      NSPasteboard.general.changeCount == expectedChangeCount,
                                      Self.isAccessibilityTrusted() else {
                                    self.notify(
                                        config,
                                        title: L10n.t(lang, zh: "已拷贝 @路径", en: "Copied @Path"),
                                        body: L10n.t(lang, zh: "前台窗口已切换，请切回 \(agentName) 后按 ⌘V", en: "Focus changed; switch to \(agentName) and press ⌘V")
                                    )
                                    return
                                }
                                Self.postCommandV()
                                self.notify(
                                    config,
                                    title: L10n.t(lang, zh: "已引用到 \(agentName)", en: "Inserted into \(agentName)"),
                                    body: referenceText
                                )
                            }
                            return
                        }

                        if attempt == 0 || attempt == 5 || (attempt > 0 && attempt % 20 == 0) {
                            runningApp.activate(options: [.activateAllWindows])
                        }

                        if attempt < maxPollAttempts {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                                pollAndPaste(attempt: attempt + 1)
                            }
                        } else {
                            self.notify(
                                config,
                                title: L10n.t(lang, zh: "已拷贝 @路径", en: "Copied @Path"),
                                body: L10n.t(lang, zh: "等待 \(agentName) 窗口激活超时，请手动按 ⌘V 粘贴", en: "Timed out waiting for \(agentName) focus; press ⌘V manually")
                            )
                        }
                    }
                }

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    pollAndPaste(attempt: 0)
                }
            }
        } else {
            // Chat apps don't register the selected files' document types, so
            // open(_:withApplicationAt:) can fail without even activating the
            // app. Just activate it; the reference is already on the clipboard.
            let openConfig = NSWorkspace.OpenConfiguration()
            openConfig.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: openConfig, completionHandler: nil)
            let suffix = agent.alsoCopyReference ? L10n.t(lang, zh: "（@路径已拷贝到剪贴板）", en: " (@path copied)") : ""
            notify(config, title: L10n.t(lang, zh: "已切换到 \(agentName)", en: "Switched to \(agentName)"), body: "\(PathFormatter.fileName(paths.first ?? workingDir))\(suffix)")
        }
    }

    /// True when `pid` owns at least one ordinary on-screen window (layer 0).
    /// Window names are not requested, so this needs no extra permissions.
    static func appHasOnScreenWindow(pid: pid_t) -> Bool {
        guard let infoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return false
        }
        return infoList.contains { info in
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == pid else {
                return false
            }
            if let layer = info[kCGWindowLayer as String] as? Int, layer != 0 {
                return false
            }
            return true
        }
    }

    private func resolveCLICommand(_ command: String) -> String {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
        guard let first = parts.first else { return trimmed }
        if let fullPath = ExecutableResolver.resolveExecutable(first) {
            if parts.count == 2 {
                return "\(PathFormatter.shellEscaped(fullPath)) \(parts[1])"
            }
            return PathFormatter.shellEscaped(fullPath)
        }
        return trimmed
    }

    private func openInEditor(_ editor: EditorKind, paths: [String], fallbackDir: String, config: AppConfig) {
        guard let appURL = ExecutableResolver.resolveAppBundle(editor.appNames, bundleIdentifiers: editor.bundleIdentifiers) else {
            notify(
                config,
                title: L10n.t(config.language, zh: "未安装 \(editor.displayName)", en: "\(editor.displayName) Not Installed"),
                body: L10n.t(config.language, zh: "可在设置中切换默认编辑器", en: "Switch default editor in Settings")
            )
            return
        }
        let urls = (paths.isEmpty ? [fallbackDir] : paths).map { URL(fileURLWithPath: $0) }
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
    }

    private func toggleFinderHiddenFiles(config: AppConfig) {
        let defaults = UserDefaults(suiteName: "com.apple.finder")
        let current = defaults?.bool(forKey: "AppleShowAllFiles") ?? false
        let next = !current
        defaults?.set(next, forKey: "AppleShowAllFiles")
        defaults?.synchronize()

        let kill = Process()
        kill.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        kill.arguments = ["Finder"]
        try? kill.run()

        let lang = config.language
        notify(
            config,
            title: L10n.t(lang, zh: "Finder 隐藏文件", en: "Finder Hidden Files"),
            body: next
                ? L10n.t(lang, zh: "已显示隐藏文件", en: "Hidden files are now visible")
                : L10n.t(lang, zh: "已隐藏系统文件", en: "Hidden files are now hidden")
        )
    }

    static let maxCopyContentBytes = 5 * 1024 * 1024
    private static let heavyQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.finderagent.dispatcher.heavy"
        q.qualityOfService = .userInitiated
        q.maxConcurrentOperationCount = 3
        return q
    }()

    private static let fileOpsQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.finderagent.dispatcher.fileops"
        q.qualityOfService = .userInitiated
        q.maxConcurrentOperationCount = 2
        return q
    }()

    private static let hookQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.finderagent.dispatcher.hooks"
        q.qualityOfService = .utility
        q.maxConcurrentOperationCount = 4
        return q
    }()

    static let shellHookTimeout: TimeInterval = 60

    public enum ShellHookResult: Equatable, Sendable {
        case exited(status: Int32, stderr: String)
        case timedOut
        case launchFailed(String)
    }

    /// Runs a user shell hook with a hard timeout. stderr is drained incrementally
    /// (capped at 4 KB) via readabilityHandler, so a background grandchild that
    /// inherits stderr can no longer block us waiting for EOF.
    public static func runShellHook(
        command: String,
        workingDir: String,
        paths: [String],
        timeout: TimeInterval
    ) -> ShellHookResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        process.currentDirectoryURL = URL(fileURLWithPath: workingDir)
        var env = ProcessInfo.processInfo.environment
        env["FP_CURRENT_DIR"] = workingDir
        env["FP_SELECTED_PATHS"] = paths.joined(separator: "\n")
        env["FP_SELECTION_COUNT"] = "\(paths.count)"
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice

        let errPipe = Pipe()
        process.standardError = errPipe
        let errLock = NSLock()
        var errData = Data()
        let errCap = 4096
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            errLock.lock()
            if errData.count < errCap {
                errData.append(chunk.prefix(errCap - errData.count))
            }
            errLock.unlock()
        }

        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }

        do {
            try process.run()
        } catch {
            errPipe.fileHandleForReading.readabilityHandler = nil
            return .launchFailed(error.localizedDescription)
        }

        var timedOut = false
        if done.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if done.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = done.wait(timeout: .now() + 1)
            }
        }
        errPipe.fileHandleForReading.readabilityHandler = nil
        try? errPipe.fileHandleForReading.close()

        if timedOut {
            return .timedOut
        }
        errLock.lock()
        let text = (String(data: errData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        errLock.unlock()
        return .exited(status: process.terminationStatus, stderr: text)
    }

    /// Runs `work` on a bounded background OperationQueue; the returned closure runs on main.
    private func runInBackground(queue: OperationQueue = AgentDispatcher.heavyQueue, _ work: @escaping () -> (() -> Void)) {
        queue.addOperation {
            let onMain = work()
            DispatchQueue.main.async(execute: onMain)
        }
    }

    public enum FileHashError: LocalizedError, Sendable {
        case notFound(String)
        case readError(String)
        case modifiedDuringRead(String)

        public var errorDescription: String? {
            switch self {
            case .notFound(let path):
                return "File not found: \(path)"
            case .readError(let reason):
                return "File read error: \(reason)"
            case .modifiedDuringRead(let path):
                return "File modified while hashing: \(path)"
            }
        }
    }

    /// Streams the file in 1 MB chunks, failing explicitly on read errors or concurrent modifications.
    public static func computeSHA256Hex(ofFileAt path: String) throws -> String {
        let resolvedPath = URL(fileURLWithPath: PathFormatter.cleanPath(path)).resolvingSymlinksInPath().path
        let fm = FileManager.default
        let preAttrs = try fm.attributesOfItem(atPath: resolvedPath)
        let preSize = preAttrs[.size] as? NSNumber
        let preMTime = preAttrs[.modificationDate] as? Date

        guard let handle = FileHandle(forReadingAtPath: resolvedPath) else {
            throw FileHashError.notFound(resolvedPath)
        }
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk: Data?
            do {
                chunk = try handle.read(upToCount: 1 << 20)
            } catch {
                throw FileHashError.readError(error.localizedDescription)
            }
            guard let data = chunk, !data.isEmpty else {
                break
            }
            hasher.update(data: data)
        }

        let postAttrs = try fm.attributesOfItem(atPath: resolvedPath)
        let postSize = postAttrs[.size] as? NSNumber
        let postMTime = postAttrs[.modificationDate] as? Date
        if preSize != postSize || preMTime != postMTime {
            throw FileHashError.modifiedDuringRead(resolvedPath)
        }

        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256Hex(ofFileAt path: String) -> String? {
        try? computeSHA256Hex(ofFileAt: path)
    }

    private func copySHA256(for paths: [String], config: AppConfig) {
        let lang = config.language
        runInBackground {
            var lines: [String] = []
            var firstError: String?
            for path in paths {
                let resolved = URL(fileURLWithPath: PathFormatter.cleanPath(path)).resolvingSymlinksInPath().path
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: resolved, isDirectory: &isDir), !isDir.boolValue else {
                    continue
                }
                do {
                    let hex = try Self.computeSHA256Hex(ofFileAt: resolved)
                    lines.append(paths.count == 1 ? hex : "\(hex)  \(PathFormatter.fileName(path))")
                } catch {
                    if firstError == nil {
                        firstError = error.localizedDescription
                    }
                }
            }
            guard !lines.isEmpty else {
                let errMsg = firstError ?? L10n.t(lang, zh: "请选择具体文件而非文件夹", en: "Select files, not folders")
                return {
                    self.notify(config, title: L10n.t(lang, zh: "无法计算 SHA-256", en: "Cannot Compute SHA-256"), body: errMsg)
                }
            }
            let out = lines.joined(separator: "\n")
            return {
                self.copyToClipboard(out)
                self.notify(config, title: L10n.t(lang, zh: "已拷贝 SHA-256", en: "Copied SHA-256"), body: out)
            }
        }
    }

    public static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    public static func isAdHocSigned(bundleURL: URL = Bundle.main.bundleURL) -> Bool {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundleURL as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else {
            return false
        }
        var infoCF: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &infoCF) == errSecSuccess,
              let info = infoCF as? [String: Any] else {
            return false
        }
        let flags = (info[kSecCodeInfoFlags as String] as? UInt32) ?? 0
        return (flags & 0x0002) != 0
    }

    public static func requestAccessibilityPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private static let promptLock = NSLock()
    private static var didPromptAccessibilityThisLaunch = false

    /// Auto-paste path: show the system Accessibility prompt at most once per
    /// launch instead of on every invocation (the notification explains the rest).
    static func requestAccessibilityPermissionOncePerLaunch() {
        promptLock.lock()
        let shouldPrompt = !didPromptAccessibilityThisLaunch
        didPromptAccessibilityThisLaunch = true
        promptLock.unlock()
        if shouldPrompt {
            requestAccessibilityPermission()
        }
    }

    public static func postCommandV() {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        let keyV: CGKeyCode = 9
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyV, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyV, keyDown: false) else {
            return
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    @discardableResult
    private func copyToClipboard(_ text: String) -> Int {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        return pb.changeCount
    }

    private func notify(_ config: AppConfig, title: String, body: String) {
        SystemNotifier.notify(enabled: config.showNotifications, title: title, body: body)
    }
}
