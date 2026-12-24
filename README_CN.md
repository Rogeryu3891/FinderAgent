# FinderAgent

<p align="center">
  <strong>AI 时代的 macOS Finder 右键增强与 AI Agent 一键引用工具</strong><br>
  <a href="./README.md">English</a> | 简体中文
</p>

<p align="center">
  <a href="https://github.com/Rogeryu3891/FinderAgent/releases/latest">下载最新版本</a> ·
  <a href="#核心功能">核心功能</a> ·
  <a href="#安装与授权指南">安装与授权</a> ·
  <a href="#从源码构建">从源码构建</a>
</p>

---

**FinderAgent** 是一款纯原生 Swift / SwiftUI 打造的轻量 macOS 工具（适配 macOS 14–27.3，Apple Silicon），专为开发者与 AI 工作流重构 Finder 右键菜单。

它不仅完整覆盖并增强了 *Easy New File* 的经典能力（模板新建文件、剪贴板新建文件、多格式路径拷贝、多终端与编辑器打开），还原生打通了 **AI Agent 一键引用工作流**——在 Finder 选中文件、文件夹或空白处，一键把路径或上下文投喂给 **Gemini / Antigravity、Anthropic Claude、OpenAI Codex / ChatGPT** 或任意自定义 AI Agent。

<p align="center">
  <img src="./docs/images/finder-context-menu.png" alt="FinderAgent 右键菜单与 AI Agent 投喂效果" width="900">
</p>

## 为什么做 FinderAgent？

* **本地盘、外接硬盘、SMB 网络共享盘全覆盖**：采用 **「非沙盒主程序 + 沙盒薄 FinderSync 扩展」** 架构，既合规通过 macOS `PlugInKit` 校验，又自动动态监听 `/` 与所有 `/Volumes/*`（含外接 SSD 与 `smbfs` NAS 共享盘），实际文件创建与 CLI 调度通过 `finderagent://` 交给非沙盒主程序执行，彻底告别 App Store 沙盒逐目录授权与权限报错。
* **AI-Native 对话框直填**：支持把 `@/绝对路径 ` 一键发送到 **Antigravity、ChatGPT、Claude、Codex CLI、Claude Code、Gemini CLI、`agy`**，桌面端客户端支持自动切窗口并 `⌘V` 粘贴到聊天输入框。
* **中英文实时热切换（`中文 | EN`）**：在主界面右上角或菜单栏一键切换，主窗口、Finder 右键一级/二级全部子菜单与系统通知同步生效，无需重启 Finder。
* **内置诊断中心**：一眼查看 FinderSync 扩展状态、辅助功能权限、已监听挂载卷与本机探测到的 CLI 路径，提供「打开系统扩展设置」「一键重启 Finder」「一键同步配置」。
* **GitHub Release 在线自动更新**：启动后及每 6 小时自动检测 GitHub 最新 Release，支持一键下载安装包、SHA-256 与签名校验、原子替换升级并自动重新注册 Finder 扩展。

---

## 核心功能

### 1. 引用给 AI Agent（Send to AI Agent）
在 Finder 任意**文件、文件夹或空白处**右键 → **引用给 AI Agent**：
* **桌面端 AI 客户端（自动切窗口 + 自动粘贴 `@路径`）**：
  * 内置 **Antigravity (Gemini)**、**ChatGPT 桌面端**、**Claude 桌面端**
  * 自动拷贝 `@/绝对路径 `（末尾预留空格方便直接提问），切到目标客户端并自动 `⌘V` 贴入对话框（需开启一次系统「辅助功能 / System & App Protection Override」权限）。
* **终端 CLI Agent**：
  * 内置 **Antigravity CLI (`agy`)**、**Gemini CLI (`gemini`)**、**Claude Code (`claude`)**、**Codex CLI (`codex`)**
  * 使用你指定的终端自动进入当前目录并拉起对应 CLI，同时可选把 `@路径` 预放入剪贴板。
* **通用 AI 辅助动作**：
  * **拷贝 `@路径` 引用**：零延迟生成 `@/abs/path`（含空格路径自动加引号）。
  * **拷贝 Markdown 上下文**：将选中的文本/代码文件（或目录列表）打包为带绝对路径标题的 Markdown 代码块，方便直接粘贴给任意网页版/桌面端大模型。
* **完全可自定义**：在设置页的 **AI Agents** 中自由新增、编辑、排序或停用任意自定义 Agent（支持桌面 App、CLI 命令、引用拷贝、自定义 Shell Hook 并注入 `FP_CURRENT_DIR` 与 `FP_SELECTED_PATHS` 环境变量）。

### 2. 新建文件（超越 Easy New File）
* **内置常用模板**：`.md`、`.txt`、`.json`、`.yaml`、`.py`、`.sh`（脚本自动赋 `+x` 执行权限），重名自动递增（`script 2.sh`）。
* **从剪贴板新建文件**：
  * 剪贴板为图片 → 自动保存为 `Clipboard-YYYYMMDD-HHMMSS.png`。
  * 剪贴板为文本/代码 → 自动识别 `.json` / `.sh` / `.py` / `.md` / `.txt` 并保存。
* **自定义模板目录**：将任意文件放入 `~/Library/Application Support/FinderAgent/Templates/` 即可自动出现在右键 **新建文件** 子菜单，支持 `{{date}}`、`{{datetime}}`、`{{filename}}` 变量替换。

### 3. 路径拷贝与实用工具
* **拷贝绝对路径**：空白处拷贝当前目录，选中项支持单选/多选（自动去除末尾 `/`、完整支持中文和空格）。
* **更多拷贝格式**：Shell 转义路径、`file://` URL、仅拷贝名称、UTF-8 文本内容拷贝。
* **实用工具**：计算并拷贝 **SHA-256** 校验值、一键切换显示/隐藏系统隐藏文件。

### 4. 开发者终端与编辑器
* **终端适配**：**iTerm2**（支持通过 Bundle ID `com.googlecode.iterm2` 跨路径自动定位）、**Rex**、**系统终端 (Terminal)**、**Ghostty**、**Warp**、**WezTerm**、**Kitty**。
* **编辑器适配**：**VS Code**、**Antigravity IDE**、**Cursor**、**Zed**、**Xcode**、**Sublime Text**。

### 5. 设置中心与中英文热切换（`中文 | EN`）

<p align="center">
  <img src="./docs/images/settings-preview.png" alt="FinderAgent 设置中心与中英文实时切换界面" width="840">
</p>

---

## 安装与授权指南

### 方式一：直接下载 Release 安装包（Apple Silicon）
1. 前往 [Releases 页面](https://github.com/Rogeryu3891/FinderAgent/releases/latest) 下载最新的 `FinderAgent-x.y-arm64.dmg`。
2. 打开 DMG，将 **`FinderAgent.app`** 拖入 **`Applications（应用程序）`**。
3. 由于 Release 采用开源本地签名（尚未经过 Apple 公证），首次安装请在终端执行一次去除隔离属性：
   ```zsh
   xattr -cr /Applications/FinderAgent.app
   ```
4. 打开 **FinderAgent**。
5. **启用 Finder 右键扩展**：
   * 在 **FinderAgent → 诊断（Diagnostics）** 点击 **打开系统扩展设置**（或手动进入 **System Settings → General → Login Items & Extensions → By Category → Finder (`ⓘ`) / File Providers**），勾选 **FinderAgent Extension**。
   * 如旧 Finder 窗口未刷新菜单，在诊断页点一次 **重启 Finder**。

### macOS 27.3 专属：`System & App Protection Override` 授权方法（开启 AI 对话框自动粘贴）

在 **macOS 27.3** 中，苹果将原来的「隐私与安全性 → 辅助功能（Accessibility）」更名并迁移到了 **`System & App Protection Override`**。开启此权限后，右键点击 **发送到 Antigravity / ChatGPT / Claude** 即可自动切窗口并把 `@/绝对路径 ` 通过 `⌘V` 粘贴到聊天输入框中：

<p align="center">
  <img src="./docs/images/macos27-protection-override.png" alt="macOS 27.3 System and App Protection Override 授权步骤图示" width="900">
</p>

1. 打开 **FinderAgent → 诊断（Diagnostics）**，点击 **「开启辅助功能（Grant Accessibility）」**，系统会自动跳转到 **`System & App Protection Override`** 页面。
2. 新安装的本地 App 默认不会自动出现在列表里：请点击页面**最左下角的 `+` 号**（或直接把 `/Applications/FinderAgent.app` 拖进列表区域）。
3. 在弹出的选择框中进入 **`Applications（应用程序）`**，选中 **`FinderAgent.app`** 点击 **Open**，按提示用指纹或密码确认，并确认其权限开关已开启。
4. 切回 **FinderAgent → 诊断（Diagnostics）** 点击 **刷新（Refresh）**，状态变为绿色 **「辅助功能已授权（支持自动 ⌘V 粘贴）」** 即完成。

> **说明**：即使不开启该权限，点击桌面端 AI Agent 仍会自动把 `@/绝对路径 ` 拷贝到剪贴板并切到目标 App，手动按一次 `⌘V` 即可使用。

---

## 从源码构建

仅需 macOS 14+ 和 Xcode Command Line Tools（`swiftc`），无需打开 Xcode IDE：

```zsh
git clone https://github.com/Rogeryu3891/FinderAgent.git
cd FinderAgent
chmod +x scripts/build_local.sh scripts/package_dmg.sh

# 一键编译、签名、安装到 /Applications/FinderAgent.app 并注册 FinderSync 扩展
./scripts/build_local.sh
open /Applications/FinderAgent.app
```

本地打包 `.dmg` 发布包：

```zsh
./scripts/package_dmg.sh "$(cat VERSION)"
```

运行单元测试：

```zsh
cd Packages/SharedCore && swift test
```

---

## 仓库结构

```text
FinderAgent/
├── App/                      # 非沙盒 SwiftUI 主应用（菜单栏 + 设置中心 + 诊断中心）
├── FinderSyncExt/            # 沙盒薄 FinderSync 扩展（.appex，XPC tag 安全分发）
├── Packages/SharedCore/      # Swift Package：配置存储、路径格式化、模板引擎、CLI 探测、
│                             # 多终端启动器、AI 调度器、中英文双语 L10n
├── scripts/                  # build_local.sh、package_dmg.sh、generate_icon.swift
├── project.yml               # XcodeGen 工程配置文件
└── .github/workflows/        # GitHub Actions CI & Release 自动化流水线
```

## 开源协议

[MIT](./LICENSE)
