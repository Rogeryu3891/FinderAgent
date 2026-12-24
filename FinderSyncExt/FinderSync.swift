import Cocoa
import Darwin
import FinderSync
import os.log
import SharedCore

private let logger = Logger(subsystem: "com.finderagent.app.FinderSync", category: "FinderSync")

// MARK: - Process-wide shared state
//
// Finder may instantiate the FIFinderSync principal class more than once in the
// same extension process. Everything that must survive between "menu built" and
// "menu item clicked" (config cache, tag -> action table, volume observers) lives
// here instead of on the instance, so a click routed to a different instance can
// still be resolved.
final class ExtensionState: @unchecked Sendable {
    static let shared = ExtensionState()

    struct Payload {
        let kind: ActionKind
        let argument: String?
    }

    private let lock = NSLock()
    // Serialize cold reads with background reloads without blocking cache hits.
    private let configReloadLock = NSLock()
    private let configStore = ConfigStore()
    private var cachedConfig: AppConfig = .default
    private var cachedConfigMTime: Date?
    private var hasLoadedConfig = false
    private var lastStatCheck: Date = .distantPast
    private let statThrottleInterval: TimeInterval = 3.0
    private static let isoFormatter = ISO8601DateFormatter()

    var requestsDirectory: URL { configStore.requestsDirectory }

    // Stable tag table: one tag per distinct (kind, argument) pair for the whole
    // process lifetime. Bounded by the number of distinct actions, never reset,
    // so a tag handed to Finder can always be resolved.
    private var tagsByKey: [String: Int] = [:]
    private var payloadsByTag: [Int: Payload] = [:]
    private var nextTag = 1000

    private var symbolCache: [String: NSImage] = [:]
    private var observersInstalled = false
    private let volumeQueue = DispatchQueue(label: "com.finderagent.FinderSync.volumes", qos: .utility)
    private var pendingVolumeRefresh: DispatchWorkItem?
    private var pendingRebindWork: DispatchWorkItem?
    private var lastMountSignature: [String: String] = [:]
    private var lastDiagnosticsWrite: Date = .distantPast
    private let diagnosticsThrottleInterval: TimeInterval = 30.0
    private var monitoredRootsCount: Int = 1

    private init() {}

    // MARK: Config (cached; reloaded off-main on notification or throttled mtime check)

    func config() -> AppConfig {
        let now = Date()
        lock.lock()
        if hasLoadedConfig {
            let cached = cachedConfig
            let shouldCheck = now.timeIntervalSince(lastStatCheck) >= statThrottleInterval
            if shouldCheck {
                lastStatCheck = now
            }
            lock.unlock()
            if shouldCheck {
                reloadConfigAsync(force: false)
            }
            return cached
        }
        lock.unlock()

        // Cold-start fallback if the pre-warm on volumeQueue hasn't finished yet.
        return reloadConfigSync(force: false)
    }

    @discardableResult
    private func reloadConfigSync(force: Bool) -> AppConfig {
        configReloadLock.lock()
        defer { configReloadLock.unlock() }

        let now = Date()
        let url = configStore.primaryConfigURL
        let mtime = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date

        lock.lock()
        let needsLoad = force || !hasLoadedConfig || mtime != cachedConfigMTime
        if !needsLoad {
            lastStatCheck = now
            let cached = cachedConfig
            lock.unlock()
            return cached
        }
        lock.unlock()

        let loaded = configStore.load()

        lock.lock()
        defer { lock.unlock() }
        cachedConfig = loaded
        cachedConfigMTime = mtime
        hasLoadedConfig = true
        lastStatCheck = now
        pruneTagsLocked(for: cachedConfig)
        return cachedConfig
    }

    func reloadConfigAsync(force: Bool) {
        volumeQueue.async { [weak self] in
            _ = self?.reloadConfigSync(force: force)
        }
    }

    func invalidateConfig() {
        reloadConfigAsync(force: true)
    }

    // MARK: Tag registry

    func tag(for kind: ActionKind, argument: String?) -> Int {
        let key = "\(kind.rawValue)|\(argument ?? "")"
        lock.lock()
        defer { lock.unlock() }
        if let existing = tagsByKey[key] {
            return existing
        }
        let assigned = nextTag
        nextTag += 1
        tagsByKey[key] = assigned
        payloadsByTag[assigned] = Payload(kind: kind, argument: argument)
        return assigned
    }

    func payload(for tag: Int) -> Payload? {
        lock.lock()
        defer { lock.unlock() }
        return payloadsByTag[tag]
    }

    private func pruneTagsLocked(for config: AppConfig) {
        guard payloadsByTag.count > 300 else { return }
        var validKeys: Set<String> = [
            "\(ActionKind.copyPath.rawValue)|",
            "\(ActionKind.copyShellPath.rawValue)|",
            "\(ActionKind.copyFileURL.rawValue)|",
            "\(ActionKind.copyFileName.rawValue)|",
            "\(ActionKind.copyFileContent.rawValue)|",
            "\(ActionKind.copySHA256.rawValue)|",
            "\(ActionKind.toggleHiddenFiles.rawValue)|",
            "\(ActionKind.openSettings.rawValue)|",
            "\(ActionKind.newFromClipboard.rawValue)|"
        ]
        for agent in config.agents { validKeys.insert("\(ActionKind.sendToAgent.rawValue)|\(agent.id)") }
        for tpl in config.enabledBuiltInTemplates { validKeys.insert("\(ActionKind.newBuiltInFile.rawValue)|\(tpl.rawValue)") }
        for custom in config.customTemplateNames { validKeys.insert("\(ActionKind.newCustomTemplate.rawValue)|\(custom)") }
        for term in TerminalKind.allCases { validKeys.insert("\(ActionKind.openTerminal.rawValue)|\(term.rawValue)") }
        for editor in EditorKind.allCases { validKeys.insert("\(ActionKind.openEditor.rawValue)|\(editor.rawValue)") }

        for (key, tag) in tagsByKey where !validKeys.contains(key) {
            tagsByKey.removeValue(forKey: key)
            payloadsByTag.removeValue(forKey: tag)
        }
    }

    func recordMenuBuilt(elapsedMs: Double) {
        let now = Date()
        lock.lock()
        let isSlow = elapsedMs >= 50
        guard isSlow || now.timeIntervalSince(lastDiagnosticsWrite) >= diagnosticsThrottleInterval else {
            lock.unlock()
            return
        }
        lastDiagnosticsWrite = now
        let rootsCount = monitoredRootsCount
        let dir = configStore.primaryDirectory
        lock.unlock()

        volumeQueue.async {
            let snapshot = ExtensionDiagnosticsSnapshot(
                lastMenuBuildMs: (elapsedMs * 100).rounded() / 100,
                lastMenuTimestamp: Self.isoFormatter.string(from: now),
                monitoredRootsCount: rootsCount
            )
            let url = dir.appendingPathComponent("diagnostics.json")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    // MARK: SF Symbol cache (menus are rebuilt on every right-click)

    func symbol(_ name: String) -> NSImage? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = symbolCache[name] {
            return cached
        }
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        if let image {
            symbolCache[name] = image
        }
        return image
    }

    // MARK: Observers & monitored directories (installed once per process)

    func installObserversIfNeeded() {
        lock.lock()
        if observersInstalled {
            lock.unlock()
            return
        }
        observersInstalled = true
        lock.unlock()

        let wsCenter = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didMountNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification
        ] {
            wsCenter.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                self?.scheduleVolumeRefresh(delay: 0.5, forceRebind: true)
            }
        }
        wsCenter.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: nil) { [weak self] _ in
            self?.scheduleVolumeRefresh(delay: 0.5, forceRebind: false)
        }

        DistributedNotificationCenter.default().addObserver(
            forName: ConfigStore.configChangedNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.reloadConfigAsync(force: true)
            logger.notice("Config change notification received; reloading off-main")
        }
    }

    /// Registers "/" and all currently mounted volumes synchronously in a single
    /// call via kernel-cached `getmntinfo(MNT_NOWAIT)` (<0.1ms, never blocks on
    /// sleeping SMB/NFS shares), eliminating the cold-start race on external/SMB
    /// volumes. Also pre-warms the config cache off-main.
    func ensureMonitoredDirectories() {
        let snapshot = Self.mountedSnapshot()
        lock.lock()
        monitoredRootsCount = snapshot.roots.count
        lastMountSignature = snapshot.signature
        lock.unlock()

        let controller = FIFinderSyncController.default()
        if (controller.directoryURLs ?? []) != snapshot.roots {
            controller.directoryURLs = snapshot.roots
        }
        logger.notice("Monitoring \(snapshot.roots.count, privacy: .public) roots (sync init): \(snapshot.roots.map(\.path).sorted().joined(separator: ", "), privacy: .public)")

        reloadConfigAsync(force: false)
    }

    private func scheduleVolumeRefresh(delay: TimeInterval, forceRebind: Bool) {
        lock.lock()
        pendingVolumeRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let snapshot = Self.mountedSnapshot()
            self.lock.lock()
            let fsidChanged = (snapshot.signature != self.lastMountSignature)
            self.lastMountSignature = snapshot.signature
            self.monitoredRootsCount = snapshot.roots.count
            self.lock.unlock()

            DispatchQueue.main.async {
                self.pendingRebindWork?.cancel()
                self.pendingRebindWork = nil

                let controller = FIFinderSyncController.default()
                let current = controller.directoryURLs ?? []
                let needsTwoStepRebind = (forceRebind || fsidChanged) && snapshot.roots.count > 1

                if needsTwoStepRebind {
                    // When an SMB/external volume disconnects and remounts at the exact
                    // same path (e.g. /Volumes/SSD), Finder detaches the old vnode watch
                    // and ignores identical directoryURLs assignments. Briefly resetting
                    // to "/" then re-applying `roots` forces Finder to re-bind the new mount.
                    controller.directoryURLs = [URL(fileURLWithPath: "/")]
                    let rebind = DispatchWorkItem {
                        FIFinderSyncController.default().directoryURLs = snapshot.roots
                        logger.notice("Rebound \(snapshot.roots.count, privacy: .public) roots (fsidChanged=\(fsidChanged, privacy: .public)): \(snapshot.roots.map(\.path).sorted().joined(separator: ", "), privacy: .public)")
                    }
                    self.pendingRebindWork = rebind
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: rebind)
                } else if current != snapshot.roots {
                    controller.directoryURLs = snapshot.roots
                    logger.notice("Monitoring \(snapshot.roots.count, privacy: .public) roots: \(snapshot.roots.map(\.path).sorted().joined(separator: ", "), privacy: .public)")
                }
            }
        }
        pendingVolumeRefresh = work
        lock.unlock()
        volumeQueue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Uses getmntinfo(MNT_NOWAIT), which returns the kernel's cached mount table
    /// and never blocks on a sleeping / unreachable SMB or NFS server (unlike
    /// FileManager.mountedVolumeURLs with resource keys).
    /// Also captures `f_fsid` per mount so same-path SMB remounts are detected.
    static func mountedSnapshot() -> (roots: Set<URL>, signature: [String: String]) {
        var roots: Set<URL> = [URL(fileURLWithPath: "/")]
        var signature: [String: String] = [:]
        var buffer: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&buffer, MNT_NOWAIT)
        guard count > 0, let buffer else {
            return (roots, signature)
        }

        let dontBrowse = UInt32(MNT_DONTBROWSE)
        for index in 0..<Int(count) {
            let entry = buffer[index]
            if entry.f_flags & dontBrowse != 0 {
                continue
            }
            let mountPoint = withUnsafeBytes(of: entry.f_mntonname) { raw -> String in
                guard let base = raw.bindMemory(to: CChar.self).baseAddress else { return "" }
                return String(cString: base)
            }
            if mountPoint.isEmpty || mountPoint == "/" {
                continue
            }
            if mountPoint.hasPrefix("/System/Volumes")
                || mountPoint.hasPrefix("/Volumes/Recovery")
                || mountPoint.contains(".timemachine")
                || mountPoint.hasPrefix("/dev") {
                continue
            }
            roots.insert(URL(fileURLWithPath: mountPoint, isDirectory: true))
            signature[mountPoint] = "\(entry.f_fsid.val.0):\(entry.f_fsid.val.1)"
        }
        return (roots, signature)
    }

    static func mountedRoots() -> Set<URL> {
        mountedSnapshot().roots
    }
}

// MARK: - FinderSync principal class

@objc(FinderSync)
class FinderSync: FIFinderSync {
    private let state = ExtensionState.shared

    override init() {
        super.init()
        // Keep the extension warm: avoid AppKit automatic termination so the next
        // right-click does not pay a cold start (Finder drops slow menu replies).
        ProcessInfo.processInfo.disableAutomaticTermination("FinderAgent FinderSync menu provider")
        ProcessInfo.processInfo.disableSuddenTermination()

        state.installObserversIfNeeded()
        state.ensureMonitoredDirectories()
        logger.notice("FinderAgentSync instance initialized")
    }

    override var toolbarItemName: String { "FinderAgent" }
    override var toolbarItemToolTip: String { L10n.toolbarTooltip(state.config().language) }
    override var toolbarItemImage: NSImage {
        state.symbol("sparkles") ?? NSImage(named: NSImage.actionTemplateName)!
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let start = DispatchTime.now()
        let config = state.config()

        let rootMenu = NSMenu(title: "FinderAgent")
        if config.menuStyle == .submenu && menuKind != .toolbarItemMenu {
            let parent = makeSubmenuItem("FinderAgent", symbol: "sparkles", config: config)
            let sub = NSMenu(title: "FinderAgent")
            populateMenu(sub, config: config)
            parent.submenu = sub
            rootMenu.addItem(parent)
        } else {
            populateMenu(rootMenu, config: config)
        }

        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
        state.recordMenuBuilt(elapsedMs: elapsedMs)
        logger.debug("Built menu kind=\(menuKind.rawValue, privacy: .public) in \(elapsedMs, privacy: .public) ms")
        return rootMenu
    }

    // MARK: Menu construction

    private func populateMenu(_ menu: NSMenu, config: AppConfig) {
        let lang = config.language

        // 1. Copy Absolute Path (handled in-process, zero latency)
        menu.addItem(makeActionItem(L10n.copyAbsolutePath(lang), symbol: "doc.on.clipboard", kind: .copyPath, config: config))

        // 2. Send / Reference to AI Agent
        let activeAgents = config.agents.filter { agent in
            guard agent.enabled else { return false }
            if agent.autoHideIfMissing && !config.availableAgentIDs.isEmpty {
                return config.availableAgentIDs.contains(agent.id)
            }
            return true
        }
        if !activeAgents.isEmpty {
            let aiTitle = L10n.sendToAIAgent(lang)
            let aiRoot = makeSubmenuItem(aiTitle, symbol: "sparkles", config: config)
            let aiMenu = NSMenu(title: aiTitle)
            for agent in activeAgents {
                aiMenu.addItem(makeActionItem(
                    L10n.defaultAgentDisplayName(agent, language: lang),
                    symbol: agent.iconName,
                    kind: .sendToAgent,
                    argument: agent.id,
                    config: config
                ))
            }
            aiRoot.submenu = aiMenu
            menu.addItem(aiRoot)
        }

        // 3. New File
        let newFileTitle = L10n.newFile(lang)
        let newFileRoot = makeSubmenuItem(newFileTitle, symbol: "doc.badge.plus", config: config)
        let newFileMenu = NSMenu(title: newFileTitle)
        if config.enableClipboardNewFile {
            newFileMenu.addItem(makeActionItem(L10n.newFromClipboard(lang), symbol: "clipboard", kind: .newFromClipboard, config: config))
            newFileMenu.addItem(.separator())
        }
        for tpl in config.enabledBuiltInTemplates {
            newFileMenu.addItem(makeActionItem(
                L10n.templateDisplayName(tpl, language: lang),
                symbol: "doc.text",
                kind: .newBuiltInFile,
                argument: tpl.rawValue,
                config: config
            ))
        }
        if !config.customTemplateNames.isEmpty {
            newFileMenu.addItem(.separator())
            for customName in config.customTemplateNames {
                newFileMenu.addItem(makeActionItem(customName, symbol: "doc.on.doc", kind: .newCustomTemplate, argument: customName, config: config))
            }
        }
        newFileRoot.submenu = newFileMenu
        menu.addItem(newFileRoot)

        // 4. Open Here (terminals & editors)
        let openTitle = L10n.openHere(lang)
        let openRoot = makeSubmenuItem(openTitle, symbol: "terminal", config: config)
        let openMenu = NSMenu(title: openTitle)
        openMenu.addItem(makeActionItem(
            L10n.terminalItem(lang, name: L10n.terminalDisplayName(config.defaultTerminal, language: lang)),
            symbol: "terminal",
            kind: .openTerminal,
            argument: config.defaultTerminal.rawValue,
            config: config
        ))
        let extraTerminals = (config.installedTerminals.isEmpty ? [.iTerm2, .rex, .appleTerminal] : config.installedTerminals)
            .filter { $0 != config.defaultTerminal }
        for term in extraTerminals {
            openMenu.addItem(makeActionItem(
                L10n.terminalDisplayName(term, language: lang),
                symbol: "apple.terminal",
                kind: .openTerminal,
                argument: term.rawValue,
                config: config
            ))
        }
        openMenu.addItem(.separator())
        openMenu.addItem(makeActionItem(
            L10n.editorItem(lang, name: config.defaultEditor.displayName),
            symbol: "chevron.left.forwardslash.chevron.right",
            kind: .openEditor,
            argument: config.defaultEditor.rawValue,
            config: config
        ))
        let extraEditors = (config.installedEditors.isEmpty ? [.vscode, .antigravityIDE, .cursor, .zed] : config.installedEditors)
            .filter { $0 != config.defaultEditor }
        for editor in extraEditors {
            openMenu.addItem(makeActionItem(editor.displayName, symbol: "hammer", kind: .openEditor, argument: editor.rawValue, config: config))
        }
        openRoot.submenu = openMenu
        menu.addItem(openRoot)

        // 5. More Actions
        if config.enableMoreCopyFormats || config.enableUtilities {
            let moreTitle = L10n.moreActions(lang)
            let moreRoot = makeSubmenuItem(moreTitle, symbol: "ellipsis.circle", config: config)
            let moreMenu = NSMenu(title: moreTitle)
            if config.enableMoreCopyFormats {
                moreMenu.addItem(makeActionItem(L10n.copyShellPath(lang), symbol: "terminal.fill", kind: .copyShellPath, config: config))
                moreMenu.addItem(makeActionItem(L10n.copyFileURL(lang), symbol: "link", kind: .copyFileURL, config: config))
                moreMenu.addItem(makeActionItem(L10n.copyNameOnly(lang), symbol: "textformat", kind: .copyFileName, config: config))
                moreMenu.addItem(makeActionItem(L10n.copyFileContent(lang), symbol: "doc.plaintext", kind: .copyFileContent, config: config))
            }
            if config.enableUtilities {
                if config.enableMoreCopyFormats {
                    moreMenu.addItem(.separator())
                }
                moreMenu.addItem(makeActionItem(L10n.copySHA256(lang), symbol: "number.square", kind: .copySHA256, config: config))
                moreMenu.addItem(makeActionItem(L10n.toggleHiddenFiles(lang), symbol: "eye", kind: .toggleHiddenFiles, config: config))
            }
            moreMenu.addItem(.separator())
            moreMenu.addItem(makeActionItem(L10n.openSettings(lang), symbol: "gearshape", kind: .openSettings, config: config))
            moreRoot.submenu = moreMenu
            menu.addItem(moreRoot)
        }
    }

    private func makeSubmenuItem(_ title: String, symbol: String, config: AppConfig) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        if config.showIcons {
            item.image = state.symbol(symbol)
        }
        return item
    }

    private func makeActionItem(
        _ title: String,
        symbol: String,
        kind: ActionKind,
        argument: String? = nil,
        config: AppConfig
    ) -> NSMenuItem {
        // NSMenuItem.representedObject does not survive Finder's XPC bridge; only
        // `tag` does. Tags are stable per (kind, argument) for the process lifetime.
        let item = NSMenuItem(title: title, action: #selector(handleTaggedMenuAction(_:)), keyEquivalent: "")
        item.target = self
        item.tag = state.tag(for: kind, argument: argument)
        if config.showIcons {
            item.image = state.symbol(symbol)
        }
        return item
    }

    // MARK: Actions

    @objc private func handleTaggedMenuAction(_ sender: NSMenuItem) {
        guard let payload = state.payload(for: sender.tag) else {
            logger.error("No payload for tag=\(sender.tag, privacy: .public)")
            return
        }
        logger.notice("Action kind=\(payload.kind.rawValue, privacy: .public) arg=\(payload.argument ?? "nil", privacy: .public)")

        let context = currentContext()
        let paths = context.selected.isEmpty ? [context.directory] : context.selected

        // Pure clipboard actions run in-process: no host-app round trip.
        switch payload.kind {
        case .copyPath:
            copyDirect(paths.joined(separator: "\n"))
            return
        case .copyShellPath:
            copyDirect(paths.map(PathFormatter.shellEscaped).joined(separator: " "))
            return
        case .copyFileURL:
            copyDirect(paths.map(PathFormatter.fileURLString).joined(separator: "\n"))
            return
        case .copyFileName:
            copyDirect(paths.map(PathFormatter.fileName).joined(separator: "\n"))
            return
        case .sendToAgent:
            if let agentID = payload.argument,
               let agent = state.config().agents.first(where: { $0.id == agentID }),
               agent.mode == .copyReference {
                copyDirect(PathFormatter.aiReferences(paths, prefix: agent.referencePrefix))
                return
            }
        default:
            break
        }

        dispatchToHost(kind: payload.kind, argument: payload.argument, context: context)
    }

    private func copyDirect(_ text: String) {
        guard !text.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    private func currentContext() -> (directory: String, selected: [String]) {
        let controller = FIFinderSyncController.default()
        let selected = (controller.selectedItemURLs() ?? []).map { PathFormatter.cleanPath($0.path) }
        let directory: String
        if let target = controller.targetedURL() {
            directory = PathFormatter.cleanPath(target.path)
        } else if let first = selected.first {
            directory = URL(fileURLWithPath: first).deletingLastPathComponent().path
        } else {
            directory = Self.realHomeDirectory
        }
        return (directory, selected)
    }

    /// NSHomeDirectory() inside the sandboxed extension returns the container
    /// (~/Library/Containers/<id>/Data); resolve the user's real home instead.
    private static let realHomeDirectory: String = {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return String(cString: dir)
        }
        return "/Users/\(NSUserName())"
    }()

    private func dispatchToHost(kind: ActionKind, argument: String?, context: (directory: String, selected: [String])) {
        let cfg = state.config()
        let request = ActionRequest(
            kind: kind,
            targetDirectory: context.directory,
            selectedPaths: context.selected,
            argument: argument
        )
        guard let url = request.toURL(ipcToken: cfg.ipcToken, requestsDirectory: state.requestsDirectory) else {
            logger.error("Failed to build finderagent:// URL")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.open(url, configuration: configuration) { _, error in
            if let error {
                logger.error("Host dispatch failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
