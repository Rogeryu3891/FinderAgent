# Changelog

Release notes for FinderAgent. The section matching the pushed tag is used as
the GitHub Release body by `.github/workflows/release.yml`.

## v0.30

### Added
- **Updater download progress**: the Settings UI now shows a live percentage while downloading a release DMG.
- **Node version manager support in CLI detection**: `claude`, `gemini`, `codex` and other npm-global CLI agents are now found when installed via **nvm** (newest version first), **volta**, **asdf**, **mise**, **pnpm**, or **fnm** — previously only static paths like `/opt/homebrew/bin` were searched, so agents could show "Not Detected" and be hidden from the Finder menu.
- **Periodic agent re-detection** (every 10 minutes): a CLI agent installed after launch now appears in the right-click menu without reopening Settings.

### Fixed
- **Auto-paste into cold-launched AI apps**: "Send to Antigravity / ChatGPT / Claude" now waits up to ~8 s for the app to show an actual on-screen window before pressing `⌘V`, so the `@path` reference no longer gets pasted into a not-yet-ready chat window.
- **"Send to AI Agent" with auto-paste off** now simply activates the target app; it previously tried to open the selected files as documents, which chat apps don't accept.
- **`@path` references** now escape embedded double quotes in file names.

### Performance
- Updater pipeline (SHA-256 hashing, DMG mount, copy, codesign verification) moved off the Swift-concurrency cooperative thread pool.
- The FinderSync config mirror is only rewritten — and the extension only reloads — when the config bytes actually change.
- Ad-hoc signature check moved off the main thread at launch; background timers use tolerance for better energy behavior.

### 中文摘要
- 更新器显示下载进度百分比；通过 nvm / volta / asdf / mise / pnpm / fnm 安装的 CLI Agent（claude、gemini、codex 等）现在能被正确检测；每 10 分钟自动重新探测，无需重开设置。
- 修复冷启动桌面 AI 应用时自动 ⌘V 粘贴过早的问题（最多等待 8 秒直到窗口真正出现）；关闭自动粘贴时改为仅激活应用；`@路径` 引用转义文件名中的双引号。
- 更新流程阻塞调用移出 Swift 并发线程池；配置镜像仅在内容变化时写入与通知扩展重载；签名检查移出主线程。
