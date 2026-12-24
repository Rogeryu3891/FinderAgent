# FinderAgent

<p align="center">
  <strong>Native macOS Finder Right-Click &amp; AI Agent Handoff Supercharger</strong><br>
  English | <a href="./README_CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/Rogeryu3891/FinderAgent/releases/latest">Download Latest Release</a> ·
  <a href="#features">Features</a> ·
  <a href="#installation">Installation</a> ·
  <a href="#build-from-source">Build from Source</a>
</p>

---

**FinderAgent** is a lightweight, native Swift/SwiftUI macOS utility (macOS 14–27.3, Apple Silicon) that upgrades Finder's right-click context menu for modern developer and AI workflows.

It combines everything you expect from classic Finder tools like *Easy New File* (creating files from templates, copying paths, opening terminals/editors) with **one-click AI Agent referencing** — directly sending files, folders, or the current directory to **Gemini / Antigravity, Anthropic Claude, OpenAI Codex / ChatGPT**, or any custom AI Agent.

<p align="center">
  <img src="./docs/images/finder-context-menu.png" alt="FinderAgent Right-Click Context Menu and AI Agent Handoff" width="900">
</p>

## Why FinderAgent?

* **Works on Blank Folder Space, External Drives & SMB Shares**: Uses a **Non-Sandboxed Host App + Sandboxed Thin FinderSync Extension** architecture. Passes macOS `PlugInKit` requirements while dynamically monitoring `/` and all mounted `/Volumes/*` (including external SSDs and `smbfs` NAS shares), delegating file creation & CLI launches cleanly to the host app via `finderagent://`.
* **Built for the AI Agent Era**: Reference any file or directory straight into **Antigravity, ChatGPT, Claude, Codex CLI, Claude Code, Gemini CLI, or `agy`** — with automatic `@path` clipboard formatting and optional **auto-paste (`⌘V`) straight into the AI chat box**.
* **Live Bilingual Switch (`中文 | EN`)**: Switch both the Settings UI and Finder's right-click context menus (including all submenus and notifications) between Chinese and English in real time — no Finder restart required.
* **Built-In Diagnostics**: No more guessing why a Finder extension didn't appear. Inspect extension status, monitored volumes, detected CLI paths, and Accessibility status in one screen.
* **GitHub Releases Auto-Update**: Automatically checks GitHub Releases on launch and every 6 hours, with 1-click SHA-256 verified DMG download, signature check, atomic swap, and automatic FinderSync re-registration.

---

## Features

### 1. Send / Reference to AI Agent
Right-click any **file, folder, or blank folder space** → **Send to AI Agent**:
* **Desktop AI Apps (Auto-Switch & Auto-Paste `@path`)**:
  * **Antigravity (Gemini)**, **ChatGPT Desktop**, **Claude Desktop**
  * Copies `@/abs/path ` (trailing space ready for your prompt), activates the AI app, and automatically pastes it into the chat input box (once Accessibility / *System & App Protection Override* is enabled).
* **Terminal CLI Agents**:
  * **Antigravity CLI (`agy`)**, **Gemini CLI (`gemini`)**, **Claude Code (`claude`)**, **Codex CLI (`codex`)**
  * Opens your preferred terminal in the target folder, launches the CLI agent, and optionally copies `@path` to the clipboard.
* **Universal AI Helpers**:
  * **Copy `@Path` Reference**: Instant `@/abs/path` (auto-quotes paths with spaces).
  * **Copy Markdown Context**: Bundles selected text/code files (or folder listings) into fenced Markdown blocks with absolute path headers for pasting into any web/desktop LLM.
* **Fully Customizable**: Add, edit, reorder, or disable any custom AI Agent (Desktop App, CLI Command, Copy Reference, or custom Shell Hook with `FP_CURRENT_DIR` and `FP_SELECTED_PATHS`).

### 2. Supercharged New File (Beyond Easy New File)
* **Built-In Templates**: `.md`, `.txt`, `.json`, `.yaml`, `.py`, `.sh` (scripts automatically receive `chmod +x`), with collision-safe naming (`script 2.sh`).
* **New File from Clipboard**:
  * Clipboard contains an image → saves directly as `Clipboard-YYYYMMDD-HHMMSS.png`.
  * Clipboard contains text → auto-infers `.json`, `.sh`, `.py`, `.md`, or `.txt`.
* **Custom Templates Folder**: Drop any file into `~/Library/Application Support/FinderAgent/Templates/` to add it to Finder's **New File** submenu. Supports `{{date}}`, `{{datetime}}`, and `{{filename}}` variables.

### 3. Copy Path & Utilities
* **Zero-Latency Absolute Path Copy**: Blank space copies the current folder; selected items copy all paths (strips trailing `/`, preserves UTF-8 / CJK characters and spaces).
* **More Formats**: Shell-escaped path, `file://` URL, file name only, UTF-8 file content copy.
* **Utilities**: Compute & copy **SHA-256** checksum, toggle Finder hidden files.

### 4. Developer Terminals & Editors
* **Terminals**: **iTerm2** (discovered anywhere via Bundle ID `com.googlecode.iterm2`), **Rex**, **Apple Terminal**, **Ghostty**, **Warp**, **WezTerm**, **Kitty**.
* **Editors**: **VS Code**, **Antigravity IDE**, **Cursor**, **Zed**, **Xcode**, **Sublime Text**.

### 5. Settings & Live Bilingual UI (`中文 | EN`)

<p align="center">
  <img src="./docs/images/settings-preview.png" alt="FinderAgent Settings UI with Live Bilingual Toggle and AI Agent Manager" width="840">
</p>

---

## Installation

### Download Prebuilt Release (Apple Silicon)
1. Download the latest `FinderAgent-x.y-arm64.dmg` from the [Releases page](https://github.com/Rogeryu3891/FinderAgent/releases/latest).
2. Open the DMG and drag **`FinderAgent.app`** into **`Applications`**.
3. Because releases are ad-hoc signed (not Apple notarized yet), remove the macOS quarantine flag once in Terminal:
   ```zsh
   xattr -cr /Applications/FinderAgent.app
   ```
4. Launch **FinderAgent** from Applications.
5. **Enable the Finder Extension**:
   * Open **FinderAgent → Diagnostics → Open Extensions Settings** (or **System Settings → General → Login Items & Extensions → By Category → Finder (`ⓘ`)** / **File Providers**) and enable **FinderAgent Extension**.
   * Click **Relaunch Finder** if existing Finder windows haven't refreshed yet.

### macOS 27.3 — System & App Protection Override Setup (Auto-Paste into AI Chat Box)

On **macOS 27.3**, Apple renamed the traditional *Privacy & Security → Accessibility* pane to **`System & App Protection Override`**. Enable this once so **Send to Antigravity / ChatGPT / Claude** can automatically press `⌘V` and insert `@/abs/path ` straight into your active AI chat box:

<p align="center">
  <img src="./docs/images/macos27-protection-override.png" alt="macOS 27.3 System and App Protection Override Setup Guide" width="900">
</p>

1. Open **FinderAgent → Diagnostics** and click **Grant Accessibility** (`开启辅助功能`) — macOS 27.3 opens **System & App Protection Override**.
2. Freshly installed local apps do not appear in the list automatically: click the **`+`** button at the **bottom-left corner** of the window (or drag `/Applications/FinderAgent.app` directly onto the list).
3. Select **`/Applications/FinderAgent.app`**, click **Open**, confirm with Touch ID / password, and make sure **FinderAgent** is enabled.
4. Return to **FinderAgent → Diagnostics** and click **Refresh** — the indicator turns green (**Accessibility Granted**).

> **Note**: Without this permission, FinderAgent still copies `@/abs/path ` to your clipboard and switches to the AI app — you just press `⌘V` manually.

---

## Build from Source

Requires macOS 14+ with Xcode Command Line Tools (`swiftc`). No Xcode GUI required:

```zsh
git clone https://github.com/Rogeryu3891/FinderAgent.git
cd FinderAgent
chmod +x scripts/build_local.sh scripts/package_dmg.sh

# Build, sign, install to /Applications/FinderAgent.app, and register FinderSync
./scripts/build_local.sh
open /Applications/FinderAgent.app
```

Package a `.dmg` release locally:

```zsh
./scripts/package_dmg.sh "$(cat VERSION)"
```

Run unit tests:

```zsh
cd Packages/SharedCore && swift test
```

---

## Architecture

```text
FinderAgent/
├── App/                      # Non-sandboxed SwiftUI host app (MenuBar + Settings + Diagnostics)
├── FinderSyncExt/            # Thin sandboxed FinderSync extension (.appex, XPC tag-based dispatch)
├── Packages/SharedCore/      # Swift Package: ConfigStore, PathFormatter, TemplateEngine,
│                             # ExecutableResolver, TerminalLauncher, AgentDispatcher, L10n
├── scripts/                  # build_local.sh, package_dmg.sh, generate_icon.swift
├── project.yml               # XcodeGen project definition
└── .github/workflows/        # CI & Release automation
```

## License

[MIT](./LICENSE)
