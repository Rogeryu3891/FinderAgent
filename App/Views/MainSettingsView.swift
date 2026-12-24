import SharedCore
import SwiftUI

struct MainSettingsView: View {
    @ObservedObject var state: AppState

    private var lang: AppLanguage { state.config.language }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles.rectangle.stack.fill")
                    .font(.title2)
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 1) {
                    Text("FinderAgent")
                        .font(.headline)
                    Text(L10n.t(lang, zh: "Finder 右键菜单与 AI Agent 投喂增强", en: "Finder Context Menu & AI Agent Handoff"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .foregroundStyle(.secondary)
                    Picker("", selection: $state.config.language) {
                        ForEach(AppLanguage.allCases) { option in
                            Text(option.shortLabel).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 112)
                    .onChange(of: state.config.language) { _, _ in
                        state.persistConfig()
                    }
                }
                .help(L10n.t(lang, zh: "实时切换界面与 Finder 右键菜单语言", en: "Switch app & Finder right-click menu language live"))
            }
            .padding(.horizontal, 4)

            if case .available(let release) = state.updateStatus {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.blue)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t(lang, zh: "发现新版本 \(release.tagName)（当前 v\(state.currentAppVersion)）", en: "Update available: \(release.tagName) (current v\(state.currentAppVersion))"))
                            .font(.subheadline.weight(.semibold))
                        if !release.title.isEmpty {
                            Text(release.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(L10n.t(lang, zh: "查看更新日志", en: "Release Notes")) {
                        state.openReleasePage(release)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button(L10n.t(lang, zh: "立即更新", en: "Install Update")) {
                        state.installAvailableUpdate()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(10)
                .background(Color.blue.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else if case .updating(let stage) = state.updateStatus {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text(localizedUpdateStage(stage, lang: lang))
                        .font(.subheadline)
                    Spacer()
                }
                .padding(10)
                .background(Color.blue.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            if state.needsAccessibilityRegrantAfterUpdate {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .foregroundStyle(Color.orange)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t(
                            lang,
                            zh: "版本更新后辅助功能权限已失效（临时签名变更）",
                            en: "Accessibility permission reset after update (ad-hoc signature changed)"
                        ))
                        .font(.subheadline.weight(.semibold))
                        Text(L10n.t(
                            lang,
                            zh: "请在 System & App Protection Override 中先点「-」删除旧的 FinderAgent，再点「+」重新添加。",
                            en: "In System & App Protection Override, remove old FinderAgent (-), then add it back (+)."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L10n.t(lang, zh: "定位 App", en: "Reveal App")) {
                        state.revealAppInFinder()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button(L10n.t(lang, zh: "打开设置", en: "Open Settings")) {
                        state.requestAccessibility()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(10)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            TabView {
                GeneralTab(state: state)
                    .tabItem { Label(L10n.t(lang, zh: "通用", en: "General"), systemImage: "gearshape") }

                AgentsTab(state: state)
                    .tabItem { Label(L10n.t(lang, zh: "AI Agents", en: "AI Agents"), systemImage: "sparkles") }

                TemplatesTab(state: state)
                    .tabItem { Label(L10n.t(lang, zh: "新建模板", en: "Templates"), systemImage: "doc.badge.plus") }

                DiagnosticsTab(state: state)
                    .tabItem { Label(L10n.t(lang, zh: "诊断", en: "Diagnostics"), systemImage: "stethoscope") }
            }
        }
        .padding(16)
        .frame(minWidth: 660, minHeight: 500)
    }
}

private struct GeneralTab: View {
    @ObservedObject var state: AppState
    private var lang: AppLanguage { state.config.language }

    var body: some View {
        Form {
            Section(L10n.t(lang, zh: "语言与右键菜单", en: "Language & Right-Click Menu")) {
                Picker(L10n.t(lang, zh: "界面与右键菜单语言", en: "Interface & Menu Language"), selection: $state.config.language) {
                    ForEach(AppLanguage.allCases) { option in
                        Text(option.fullLabel).tag(option)
                    }
                }
                // Persisted by the header picker's onChange (avoid a duplicate save).

                Picker(L10n.t(lang, zh: "菜单展开方式", en: "Menu Layout"), selection: $state.config.menuStyle) {
                    Text(L10n.t(lang, zh: "一级菜单直接展开（推荐）", en: "Top-Level Direct (Recommended)")).tag(MenuStyle.flat)
                    Text(L10n.t(lang, zh: "折叠到 FinderAgent 子菜单", en: "Fold Under 'FinderAgent' Submenu")).tag(MenuStyle.submenu)
                }
                .onChange(of: state.config.menuStyle) { _, _ in state.schedulePersistConfig() }

                Toggle(L10n.t(lang, zh: "显示菜单图标 (SF Symbols)", en: "Show SF Symbol Icons"), isOn: $state.config.showIcons)
                    .onChange(of: state.config.showIcons) { _, _ in state.schedulePersistConfig() }

                Toggle(L10n.t(lang, zh: "执行操作后显示系统通知", en: "Show macOS Notifications on Action"), isOn: $state.config.showNotifications)
                    .onChange(of: state.config.showNotifications) { _, _ in state.schedulePersistConfig() }

                Toggle(L10n.t(lang, zh: "启用「更多拷贝格式」(Shell / URL / 文件内容)", en: "Enable 'More Copy Formats' (Shell / URL / Content)"), isOn: $state.config.enableMoreCopyFormats)
                    .onChange(of: state.config.enableMoreCopyFormats) { _, _ in state.schedulePersistConfig() }

                Toggle(L10n.t(lang, zh: "启用实用工具 (SHA-256 / 切换隐藏文件)", en: "Enable Utilities (SHA-256 / Hidden Files)"), isOn: $state.config.enableUtilities)
                    .onChange(of: state.config.enableUtilities) { _, _ in state.schedulePersistConfig() }
            }

            Section(L10n.t(lang, zh: "默认开发者工具", en: "Default Developer Tools")) {
                Picker(L10n.t(lang, zh: "默认终端", en: "Default Terminal"), selection: $state.config.defaultTerminal) {
                    ForEach(TerminalKind.allCases) { term in
                        let installed = state.installedTerminalSet.contains(term)
                        let tag = L10n.t(lang, zh: "已安装", en: "Installed")
                        let name = L10n.terminalDisplayName(term, language: lang)
                        Text(installed ? "\(name) (\(tag))" : name)
                            .tag(term)
                    }
                }
                .onChange(of: state.config.defaultTerminal) { _, _ in state.persistConfig() }

                Picker(L10n.t(lang, zh: "默认编辑器", en: "Default Editor"), selection: $state.config.defaultEditor) {
                    ForEach(EditorKind.allCases) { editor in
                        let installed = state.installedEditorSet.contains(editor)
                        let tag = L10n.t(lang, zh: "已安装", en: "Installed")
                        Text(installed ? "\(editor.displayName) (\(tag))" : editor.displayName)
                            .tag(editor)
                    }
                }
                .onChange(of: state.config.defaultEditor) { _, _ in state.persistConfig() }
            }

            if !state.statusMessage.isEmpty {
                Section {
                    Text(state.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section(L10n.t(lang, zh: "软件更新 (GitHub Releases)", en: "Software Updates (GitHub Releases)")) {
                HStack {
                    Text(L10n.t(lang, zh: "当前版本", en: "Current Version"))
                    Spacer()
                    Text("v\(state.currentAppVersion)")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Toggle(L10n.t(lang, zh: "自动检查 GitHub Release 更新", en: "Automatically check for GitHub Releases"), isOn: $state.config.autoCheckUpdates)
                    .onChange(of: state.config.autoCheckUpdates) { _, _ in state.schedulePersistConfig() }

                HStack(spacing: 10) {
                    updateStatusView
                    Spacer()
                    Button(L10n.t(lang, zh: "查看 Releases", en: "Releases Page")) {
                        state.openLatestReleasesPage()
                    }
                    Button(L10n.t(lang, zh: "检查更新", en: "Check for Updates")) {
                        state.checkForUpdates(userInitiated: true)
                    }
                    .disabled(isBusy)

                    if case .available = state.updateStatus {
                        Button(L10n.t(lang, zh: "立即更新并重启", en: "Download & Install")) {
                            state.installAvailableUpdate()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var isBusy: Bool {
        switch state.updateStatus {
        case .checking, .updating:
            return true
        default:
            return false
        }
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch state.updateStatus {
        case .idle:
            Text(L10n.t(lang, zh: "仓库：\(state.config.githubRepo)", en: "Repo: \(state.config.githubRepo)"))
                .font(.caption)
                .foregroundStyle(.secondary)
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(L10n.t(lang, zh: "正在检查更新...", en: "Checking for updates..."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .upToDate(let latest):
            Label(
                L10n.t(lang, zh: "已是最新版本 (\(latest))", en: "Up to date (\(latest))"),
                systemImage: "checkmark.circle.fill"
            )
            .font(.caption)
            .foregroundStyle(Color.green)
        case .available(let release):
            Label(
                L10n.t(lang, zh: "发现新版本 \(release.tagName)", en: "Update available: \(release.tagName)"),
                systemImage: "arrow.down.circle.fill"
            )
            .font(.caption)
            .foregroundStyle(Color.blue)
        case .updating(let stage):
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(localizedUpdateStage(stage, lang: lang))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .failed(let msg):
            Text(L10n.t(lang, zh: "更新检查失败：\(msg)", en: "Update failed: \(msg)"))
                .font(.caption)
                .foregroundStyle(Color.orange)
                .lineLimit(2)
        }
    }
}

private func localizedUpdateStage(_ stage: String, lang: AppLanguage) -> String {
    if stage.hasPrefix("downloading") {
        // "downloading" or "downloading 42%"
        let percent = stage.dropFirst("downloading".count).trimmingCharacters(in: .whitespaces)
        let suffix = percent.isEmpty ? "" : " \(percent)"
        return L10n.t(lang, zh: "正在下载 GitHub Release 安装包...\(suffix)", en: "Downloading GitHub Release DMG...\(suffix)")
    }
    switch stage {
    case "verifying_sha256":
        return L10n.t(lang, zh: "正在校验 SHA-256...", en: "Verifying SHA-256 checksum...")
    case "extracting":
        return L10n.t(lang, zh: "正在校验签名并提取新版本...", en: "Verifying signature & extracting app...")
    case "installing":
        return L10n.t(lang, zh: "正在替换安装并重启 FinderAgent...", en: "Installing & relaunching FinderAgent...")
    default:
        return L10n.t(lang, zh: "正在更新...", en: "Updating...")
    }
}

private struct AgentsTab: View {
    @ObservedObject var state: AppState
    private var lang: AppLanguage { state.config.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t(lang, zh: "右键可引用的 AI Agent 列表", en: "AI Agent Right-Click Targets"))
                        .font(.headline)
                    Text(L10n.t(lang, zh: "勾选或新增后实时同步到 Finder「引用给 AI Agent」子菜单。", en: "Changes sync live to Finder's 'Send to AI Agent' submenu."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    state.editingDraft = AgentDraft(
                        agent: AgentProfile(
                            name: L10n.t(lang, zh: "自定义 Agent", en: "Custom Agent"),
                            vendor: .custom,
                            iconName: "sparkles",
                            mode: .launchCLI,
                            commandOrApp: "claude",
                            referencePrefix: "@",
                            alsoCopyReference: true,
                            enabled: true
                        ),
                        isNew: true
                    )
                } label: {
                    Label(L10n.t(lang, zh: "新增 Agent", en: "Add Agent"), systemImage: "plus")
                }
            }

            List {
                ForEach($state.config.agents) { $agent in
                    HStack(spacing: 12) {
                        Toggle("", isOn: $agent.enabled)
                            .labelsHidden()
                            .onChange(of: agent.enabled) { _, _ in state.persistConfig() }

                        Image(systemName: agent.iconName)
                            .frame(width: 20)
                            .foregroundStyle(.blue)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(L10n.defaultAgentDisplayName(agent, language: lang))
                                    .fontWeight(.medium)
                                let available = state.isAgentAvailable(agent)
                                Text(available ? L10n.t(lang, zh: "已就绪", en: "Ready") : L10n.t(lang, zh: "未检测到", en: "Not Detected"))
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(available ? Color.green.opacity(0.15) : Color.secondary.opacity(0.15))
                                    .foregroundStyle(available ? Color.green : Color.secondary)
                                    .clipShape(Capsule())
                            }
                            Text("\(L10n.actionModeDisplayName(agent.mode, language: lang))\(agent.commandOrApp.isEmpty ? "" : " · \(agent.commandOrApp)")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button(L10n.t(lang, zh: "编辑", en: "Edit")) {
                            state.editingDraft = AgentDraft(agent: agent, isNew: false)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
                .onMove { from, to in
                    state.config.agents.move(fromOffsets: from, toOffset: to)
                    state.persistConfig()
                }
                .onDelete { offsets in
                    state.config.agents.remove(atOffsets: offsets)
                    state.persistConfig()
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
        .sheet(item: $state.editingDraft) { draft in
            AgentEditorSheet(
                draft: draft,
                lang: lang,
                onSave: { updated in
                    if draft.isNew {
                        state.config.agents.append(updated)
                    } else if let idx = state.config.agents.firstIndex(where: { $0.id == updated.id }) {
                        state.config.agents[idx] = updated
                    }
                    state.persistConfig()
                    state.editingDraft = nil
                },
                onDelete: draft.isNew ? nil : {
                    state.config.agents.removeAll { $0.id == draft.agent.id }
                    state.persistConfig()
                    state.editingDraft = nil
                },
                onCancel: {
                    state.editingDraft = nil
                }
            )
        }
    }
}

private struct AgentEditorSheet: View {
    @ObservedObject var draft: AgentDraft
    let lang: AppLanguage
    let onSave: (AgentProfile) -> Void
    let onDelete: (() -> Void)?
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text(draft.isNew ? L10n.t(lang, zh: "新增 AI Agent", en: "Add AI Agent") : L10n.t(lang, zh: "编辑 AI Agent", en: "Edit AI Agent"))
                .font(.headline)

            Form {
                TextField(L10n.t(lang, zh: "显示名称", en: "Display Name"), text: $draft.agent.name)
                Picker(L10n.t(lang, zh: "厂商分类", en: "Vendor"), selection: $draft.agent.vendor) {
                    ForEach(AgentVendor.allCases) { v in
                        Text(L10n.vendorDisplayName(v, language: lang)).tag(v)
                    }
                }
                Picker(L10n.t(lang, zh: "触发模式", en: "Action Mode"), selection: $draft.agent.mode) {
                    ForEach(AgentActionMode.allCases) { m in
                        Text(L10n.actionModeDisplayName(m, language: lang)).tag(m)
                    }
                }
                if draft.agent.mode != .copyReference && draft.agent.mode != .copyMarkdownContext {
                    TextField(
                        draft.agent.mode == .openDesktopApp
                            ? L10n.t(lang, zh: "App 名称 (如 Antigravity.app)", en: "App Name (e.g. Antigravity.app)")
                            : L10n.t(lang, zh: "CLI 命令或 Shell 脚本", en: "CLI Command / Shell Script"),
                        text: $draft.agent.commandOrApp
                    )
                }
                TextField(L10n.t(lang, zh: "SF Symbol 图标名", en: "SF Symbol Icon"), text: $draft.agent.iconName)
                TextField(L10n.t(lang, zh: "引用前缀 (如 @)", en: "Reference Prefix (e.g. @)"), text: $draft.agent.referencePrefix)
                if draft.agent.mode == .openDesktopApp {
                    Toggle(L10n.t(lang, zh: "切到 App 后自动 ⌘V 粘贴到对话框", en: "Auto-paste (⌘V) into chat box after switching"), isOn: $draft.agent.autoPaste)
                }
                Toggle(L10n.t(lang, zh: "启动时同时拷贝 @路径 到剪贴板", en: "Also copy @Path to clipboard on launch"), isOn: $draft.agent.alsoCopyReference)
                Toggle(L10n.t(lang, zh: "未检测到时在右键菜单中隐藏", en: "Auto-hide in Finder menu if not installed"), isOn: $draft.agent.autoHideIfMissing)
                Toggle(L10n.t(lang, zh: "启用", en: "Enabled"), isOn: $draft.agent.enabled)
            }
            .formStyle(.grouped)

            HStack {
                if let onDelete {
                    Button(L10n.t(lang, zh: "删除", en: "Delete"), role: .destructive, action: onDelete)
                }
                Spacer()
                Button(L10n.t(lang, zh: "取消", en: "Cancel"), action: onCancel)
                Button(L10n.t(lang, zh: "保存", en: "Save")) { onSave(draft.agent) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.agent.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 450, height: 430)
    }
}

private struct TemplatesTab: View {
    @ObservedObject var state: AppState
    private var lang: AppLanguage { state.config.language }

    var body: some View {
        Form {
            Section(L10n.t(lang, zh: "剪贴板新建", en: "Clipboard")) {
                Toggle(
                    L10n.t(lang, zh: "启用「从剪贴板新建文件」(图片存 PNG，文本自动判后缀)", en: "Enable 'New File from Clipboard' (Images → PNG, Text → auto ext)"),
                    isOn: $state.config.enableClipboardNewFile
                )
                .onChange(of: state.config.enableClipboardNewFile) { _, _ in state.schedulePersistConfig() }
            }

            Section(L10n.t(lang, zh: "内置新建模板", en: "Built-In Templates")) {
                ForEach(BuiltInTemplate.allCases) { tpl in
                    Toggle(L10n.templateDisplayName(tpl, language: lang), isOn: Binding(
                        get: { state.config.enabledBuiltInTemplates.contains(tpl) },
                        set: { enabled in
                            if enabled {
                                if !state.config.enabledBuiltInTemplates.contains(tpl) {
                                    state.config.enabledBuiltInTemplates.append(tpl)
                                }
                            } else {
                                state.config.enabledBuiltInTemplates.removeAll { $0 == tpl }
                            }
                            state.schedulePersistConfig()
                        }
                    ))
                }
            }

            Section(L10n.t(lang, zh: "自定义模板目录", en: "Custom Templates Folder")) {
                HStack {
                    Text(L10n.t(lang, zh: "已检测到 \(state.config.customTemplateNames.count) 个自定义模板", en: "\(state.config.customTemplateNames.count) custom template(s)"))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.t(lang, zh: "打开目录", en: "Open Folder")) { state.openTemplatesFolder() }
                    Button(L10n.t(lang, zh: "重新扫描", en: "Rescan")) {
                        state.refreshDiagnostics()
                        state.persistConfig(force: true)
                    }
                }
                if !state.config.customTemplateNames.isEmpty {
                    ForEach(state.config.customTemplateNames, id: \.self) { name in
                        Label(name, systemImage: "doc.on.doc")
                    }
                } else {
                    Text(L10n.t(lang, zh: "拖入任意文件到模板目录即可出现在 Finder「新建文件」菜单中，支持 {{date}}、{{datetime}}、{{filename}} 变量。", en: "Drop any file into the Templates folder to add it to Finder's 'New File' menu. Supports {{date}}, {{datetime}}, and {{filename}}."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct DiagnosticsTab: View {
    @ObservedObject var state: AppState
    private let cliCandidates: [String] = AppState.cliCandidates
    private var lang: AppLanguage { state.config.language }

    var body: some View {
        Form {
            Section(L10n.t(lang, zh: "FinderSync 扩展状态", en: "FinderSync Extension Status")) {
                HStack {
                    Label(
                        state.isExtensionEnabled
                            ? L10n.t(lang, zh: "扩展已启用", en: "Extension Enabled")
                            : L10n.t(lang, zh: "扩展未启用", en: "Extension Not Enabled"),
                        systemImage: state.isExtensionEnabled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(state.isExtensionEnabled ? Color.green : Color.orange)
                    Spacer()
                    Button(L10n.t(lang, zh: "刷新", en: "Refresh")) { state.refreshDiagnostics() }
                    Button(L10n.t(lang, zh: "打开系统扩展设置", en: "Open Extensions Settings")) { state.openExtensionsSettings() }
                }
                HStack {
                    Button(L10n.t(lang, zh: "立即同步配置", en: "Sync Config Now")) { state.persistConfig(force: true) }
                    Button(L10n.t(lang, zh: "重启 Finder", en: "Relaunch Finder")) { state.relaunchFinder() }
                    Button(L10n.t(lang, zh: "查看更新日志", en: "Update Log")) { state.openUpdateLog() }
                    Spacer()
                    Button(L10n.t(lang, zh: "恢复默认设置", en: "Reset Defaults"), role: .destructive) { state.resetDefaults() }
                }
                HStack {
                    Label(
                        state.isMirrorSynced
                            ? L10n.t(lang, zh: "主配置与扩展配置已同步", en: "Primary & extension configs in sync")
                            : L10n.t(lang, zh: "扩展配置同步异常：\(state.mirrorSyncError ?? "不一致")", en: "Mirror sync issue: \(state.mirrorSyncError ?? "out of sync")"),
                        systemImage: state.isMirrorSynced ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(state.isMirrorSynced ? Color.green : Color.orange)
                    Spacer()
                    if let diag = state.extensionDiagnostics {
                        Text(L10n.t(lang, zh: "最近菜单耗时: \(String(format: "%.2f", diag.lastMenuBuildMs)) ms", en: "Last menu build: \(String(format: "%.2f", diag.lastMenuBuildMs)) ms"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section(L10n.t(lang, zh: "自动粘贴到 AI 对话框（辅助功能权限）", en: "Auto-Paste into AI Chat Box (Accessibility)")) {
                HStack {
                    Label(
                        state.isAccessibilityGranted
                            ? L10n.t(lang, zh: "辅助功能已授权（支持自动 ⌘V 粘贴）", en: "Accessibility Granted (Auto ⌘V Enabled)")
                            : L10n.t(lang, zh: "未授权（当前仅复制到剪贴板，需手动 ⌘V）", en: "Not Granted (Copies to clipboard; manual ⌘V needed)"),
                        systemImage: state.isAccessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(state.isAccessibilityGranted ? Color.green : Color.orange)
                    Spacer()
                    if !state.isAccessibilityGranted {
                        Button(L10n.t(lang, zh: "定位 App", en: "Reveal App")) {
                            state.revealAppInFinder()
                        }
                    }
                    Button(L10n.t(lang, zh: "开启辅助功能", en: "Grant Accessibility")) {
                        state.requestAccessibility()
                    }
                }
                if !state.isAccessibilityGranted && (state.needsAccessibilityRegrantAfterUpdate || state.isCurrentBuildAdHocSigned) {
                    Text(L10n.t(
                        lang,
                        zh: "提示：若系统列表中已存在 FinderAgent 但仍显示未授权，因新版本临时签名哈希已变更，请选中旧条目点左下角「-」删除后，再点「+」重新添加。",
                        en: "Tip: If FinderAgent is already listed but still shows Not Granted, its ad-hoc signature changed after updating. Select it, click \"-\" to remove the stale entry, then click \"+\" to re-add."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Section(L10n.t(lang, zh: "已监听根目录与挂载卷（本地 + 外接 + SMB）", en: "Monitored Roots & Volumes (Local + External + SMB)")) {
                ForEach(state.monitoredVolumes, id: \.self) { vol in
                    Label(vol, systemImage: vol.contains("SMB") ? "externaldrive.connected.to.line.below" : "internaldrive")
                        .font(.system(.body, design: .monospaced))
                }
            }

            Section(L10n.t(lang, zh: "本机已探测到的 CLI 工具", en: "Detected CLI Agents")) {
                ForEach(cliCandidates, id: \.self) { (cmd: String) in
                    cliRow(cmd)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { state.refreshDiagnostics() }
    }

    @ViewBuilder
    private func cliRow(_ cmd: String) -> some View {
        let resolved = state.cliResolution[cmd]
        HStack {
            Text(cmd).font(.system(.body, design: .monospaced))
            Spacer()
            Text(resolved ?? L10n.t(lang, zh: "未安装", en: "Not found"))
                .font(.caption)
                .foregroundStyle(resolved == nil ? Color.secondary : Color.green)
        }
    }
}
