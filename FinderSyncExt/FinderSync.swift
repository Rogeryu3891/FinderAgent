import Cocoa
import FinderSync
import os.log
import SharedCore

private let logger = Logger(subsystem: "com.finderagent.app.FinderSync", category: "FinderSync")

@objc(FinderSync)
class FinderSync: FIFinderSync {
    private var config: AppConfig = .default
    private let configStore = ConfigStore()

    private struct MenuPayload {
        let kind: ActionKind
        let argument: String?
        let directClipboardHandler: (() -> Void)?
    }

    private var tagPayloads: [Int: MenuPayload] = [:]
    private var nextTag: Int = 1000

    override init() {
        super.init()
        reloadConfig()
        updateMonitoredDirectories()
        observeSystemNotifications()
        logger.notice("FinderAgentSync initialized")
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
    }

    private func observeSystemNotifications() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(
            self,
            selector: #selector(volumesChanged(_:)),
            name: NSWorkspace.didMountNotification,
            object: nil
        )
        wsCenter.addObserver(
            self,
            selector: #selector(volumesChanged(_:)),
            name: NSWorkspace.didUnmountNotification,
            object: nil
        )

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(configDidChange(_:)),
            name: ConfigStore.configChangedNotification,
            object: nil
        )
    }

    @objc private func volumesChanged(_ notification: Notification) {
        updateMonitoredDirectories()
    }

    @objc private func configDidChange(_ notification: Notification) {
        reloadConfig()
        logger.notice("Reloaded FinderAgent config via distributed notification")
    }

    private func reloadConfig() {
        config = configStore.load()
    }

    private func updateMonitoredDirectories() {
        var urls: Set<URL> = [URL(fileURLWithPath: "/")]
        if let mounted = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeNameKey, .volumeIsBrowsableKey],
            options: [.skipHiddenVolumes]
        ) {
            for url in mounted {
                let path = url.path
                if path.hasPrefix("/Volumes/Recovery") || path.contains(".timemachine") {
                    continue
                }
                urls.insert(url)
            }
        }
        FIFinderSyncController.default().directoryURLs = urls
        logger.notice("Monitoring \(urls.count, privacy: .public) roots: \(urls.map(\.path).sorted().joined(separator: ", "), privacy: .public)")
    }

    override var toolbarItemName: String { "FinderAgent" }
    override var toolbarItemToolTip: String { L10n.toolbarTooltip(config.language) }
    override var toolbarItemImage: NSImage {
        NSImage(systemSymbolName: "sparkles", accessibilityDescription: "FinderAgent")
            ?? NSImage(named: NSImage.actionTemplateName)!
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        reloadConfig()
        if tagPayloads.count > 400 {
            tagPayloads.removeAll(keepingCapacity: true)
            nextTag = 1000
        }

        let rootMenu = NSMenu(title: "FinderAgent")
        if config.menuStyle == .submenu && menuKind != .toolbarItemMenu {
            let parent = makeSubmenuItem("FinderAgent", symbol: "sparkles")
            let sub = NSMenu(title: "FinderAgent")
            populateMenu(sub)
            parent.submenu = sub
            rootMenu.addItem(parent)
            return rootMenu
        }

        populateMenu(rootMenu)
        return rootMenu
    }

    private func populateMenu(_ menu: NSMenu) {
        let lang = config.language

        // 1. Copy Absolute Path (instant direct copy)
        menu.addItem(makeActionItem(
            L10n.copyAbsolutePath(lang),
            symbol: "doc.on.clipboard",
            kind: .copyPath,
            directClipboard: { [weak self] in
                guard let self else { return }
                let paths = self.effectivePaths()
                guard !paths.isEmpty else { return }
                self.copyDirect(paths.joined(separator: "\n"))
            }
        ))

        // 2. Send / Reference to AI Agent submenu
        let activeAgents = config.agents.filter(\.enabled)
        if !activeAgents.isEmpty {
            let aiTitle = L10n.sendToAIAgent(lang)
            let aiRoot = makeSubmenuItem(aiTitle, symbol: "sparkles")
            let aiMenu = NSMenu(title: aiTitle)
            for agent in activeAgents {
                let title = L10n.defaultAgentDisplayName(agent, language: lang)
                if agent.mode == .copyReference {
                    let prefix = agent.referencePrefix
                    aiMenu.addItem(makeActionItem(
                        title,
                        symbol: agent.iconName,
                        kind: .sendToAgent,
                        argument: agent.id,
                        directClipboard: { [weak self] in
                            guard let self else { return }
                            let refs = PathFormatter.aiReferences(self.effectivePaths(), prefix: prefix)
                            self.copyDirect(refs)
                        }
                    ))
                } else {
                    aiMenu.addItem(makeActionItem(
                        title,
                        symbol: agent.iconName,
                        kind: .sendToAgent,
                        argument: agent.id
                    ))
                }
            }
            aiRoot.submenu = aiMenu
            menu.addItem(aiRoot)
        }

        // 3. New File submenu (built-in + custom + clipboard)
        let newFileTitle = L10n.newFile(lang)
        let newFileRoot = makeSubmenuItem(newFileTitle, symbol: "doc.badge.plus")
        let newFileMenu = NSMenu(title: newFileTitle)
        if config.enableClipboardNewFile {
            newFileMenu.addItem(makeActionItem(
                L10n.newFromClipboard(lang),
                symbol: "clipboard",
                kind: .newFromClipboard
            ))
            newFileMenu.addItem(.separator())
        }
        for tpl in config.enabledBuiltInTemplates {
            newFileMenu.addItem(makeActionItem(
                L10n.templateDisplayName(tpl, language: lang),
                symbol: "doc.text",
                kind: .newBuiltInFile,
                argument: tpl.rawValue
            ))
        }
        if !config.customTemplateNames.isEmpty {
            newFileMenu.addItem(.separator())
            for customName in config.customTemplateNames {
                newFileMenu.addItem(makeActionItem(
                    customName,
                    symbol: "doc.on.doc",
                    kind: .newCustomTemplate,
                    argument: customName
                ))
            }
        }
        newFileRoot.submenu = newFileMenu
        menu.addItem(newFileRoot)

        // 4. Open in Terminal / Editor
        let openTitle = L10n.openHere(lang)
        let openRoot = makeSubmenuItem(openTitle, symbol: "terminal")
        let openMenu = NSMenu(title: openTitle)

        openMenu.addItem(makeActionItem(
            L10n.terminalItem(lang, name: L10n.terminalDisplayName(config.defaultTerminal, language: lang)),
            symbol: "terminal",
            kind: .openTerminal,
            argument: config.defaultTerminal.rawValue
        ))

        for term in [TerminalKind.iTerm2, .rex, .appleTerminal] where term != config.defaultTerminal {
            openMenu.addItem(makeActionItem(
                L10n.terminalDisplayName(term, language: lang),
                symbol: "apple.terminal",
                kind: .openTerminal,
                argument: term.rawValue
            ))
        }
        openMenu.addItem(.separator())

        openMenu.addItem(makeActionItem(
            L10n.editorItem(lang, name: config.defaultEditor.displayName),
            symbol: "chevron.left.forwardslash.chevron.right",
            kind: .openEditor,
            argument: config.defaultEditor.rawValue
        ))

        for editor in [EditorKind.vscode, .antigravityIDE, .cursor, .zed] where editor != config.defaultEditor {
            openMenu.addItem(makeActionItem(
                editor.displayName,
                symbol: "hammer",
                kind: .openEditor,
                argument: editor.rawValue
            ))
        }
        openRoot.submenu = openMenu
        menu.addItem(openRoot)

        // 5. More Copy Formats & Utilities
        if config.enableMoreCopyFormats || config.enableUtilities {
            let moreTitle = L10n.moreActions(lang)
            let moreRoot = makeSubmenuItem(moreTitle, symbol: "ellipsis.circle")
            let moreMenu = NSMenu(title: moreTitle)
            if config.enableMoreCopyFormats {
                moreMenu.addItem(makeActionItem(
                    L10n.copyShellPath(lang),
                    symbol: "terminal.fill",
                    kind: .copyShellPath,
                    directClipboard: { [weak self] in
                        guard let self else { return }
                        self.copyDirect(self.effectivePaths().map(PathFormatter.shellEscaped).joined(separator: " "))
                    }
                ))
                moreMenu.addItem(makeActionItem(
                    L10n.copyFileURL(lang),
                    symbol: "link",
                    kind: .copyFileURL,
                    directClipboard: { [weak self] in
                        guard let self else { return }
                        self.copyDirect(self.effectivePaths().map(PathFormatter.fileURLString).joined(separator: "\n"))
                    }
                ))
                moreMenu.addItem(makeActionItem(
                    L10n.copyNameOnly(lang),
                    symbol: "textformat",
                    kind: .copyFileName,
                    directClipboard: { [weak self] in
                        guard let self else { return }
                        self.copyDirect(self.effectivePaths().map(PathFormatter.fileName).joined(separator: "\n"))
                    }
                ))
                moreMenu.addItem(makeActionItem(
                    L10n.copyFileContent(lang),
                    symbol: "doc.plaintext",
                    kind: .copyFileContent
                ))
            }
            if config.enableUtilities {
                if config.enableMoreCopyFormats {
                    moreMenu.addItem(.separator())
                }
                moreMenu.addItem(makeActionItem(
                    L10n.copySHA256(lang),
                    symbol: "number.square",
                    kind: .copySHA256
                ))
                moreMenu.addItem(makeActionItem(
                    L10n.toggleHiddenFiles(lang),
                    symbol: "eye",
                    kind: .toggleHiddenFiles
                ))
            }
            moreMenu.addItem(.separator())
            moreMenu.addItem(makeActionItem(
                L10n.openSettings(lang),
                symbol: "gearshape",
                kind: .openSettings
            ))
            moreRoot.submenu = moreMenu
            menu.addItem(moreRoot)
        }
    }

    private func makeSubmenuItem(_ title: String, symbol: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        if config.showIcons {
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        return item
    }

    private func makeActionItem(
        _ title: String,
        symbol: String,
        kind: ActionKind,
        argument: String? = nil,
        directClipboard: (() -> Void)? = nil
    ) -> NSMenuItem {
        let tag = nextTag
        nextTag += 1
        tagPayloads[tag] = MenuPayload(
            kind: kind,
            argument: argument,
            directClipboardHandler: directClipboard
        )

        let item = NSMenuItem(title: title, action: #selector(handleTaggedMenuAction(_:)), keyEquivalent: "")
        item.target = self
        item.tag = tag
        if config.showIcons {
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        return item
    }

    @objc private func handleTaggedMenuAction(_ sender: NSMenuItem) {
        let tag = sender.tag
        guard let payload = tagPayloads[tag] else {
            logger.error("No payload found for clicked tag=\(tag, privacy: .public)")
            return
        }
        logger.notice("Handling action kind=\(payload.kind.rawValue, privacy: .public) arg=\(payload.argument ?? "nil", privacy: .public)")

        if let direct = payload.directClipboardHandler {
            direct()
            return
        }

        dispatchToHost(kind: payload.kind, argument: payload.argument)
    }

    private func copyDirect(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    private func currentContext() -> (directory: String, selected: [String]) {
        let ctrl = FIFinderSyncController.default()
        let selected = (ctrl.selectedItemURLs() ?? []).map { PathFormatter.cleanPath($0.path) }
        let targetDir: String
        if let dir = ctrl.targetedURL() {
            targetDir = PathFormatter.cleanPath(dir.path)
        } else if let first = selected.first {
            targetDir = URL(fileURLWithPath: first).deletingLastPathComponent().path
        } else {
            targetDir = NSHomeDirectory()
        }
        return (targetDir, selected)
    }

    private func effectivePaths() -> [String] {
        let ctx = currentContext()
        return ctx.selected.isEmpty ? [ctx.directory] : ctx.selected
    }

    private func dispatchToHost(kind: ActionKind, argument: String? = nil) {
        let ctx = currentContext()
        let req = ActionRequest(
            kind: kind,
            targetDirectory: ctx.directory,
            selectedPaths: ctx.selected,
            argument: argument
        )
        guard let url = req.toURL() else {
            logger.error("Failed to build finderagent:// URL")
            return
        }
        let ok = NSWorkspace.shared.open(url)
        logger.notice("Dispatched URL to host ok=\(ok, privacy: .public)")
    }
}
