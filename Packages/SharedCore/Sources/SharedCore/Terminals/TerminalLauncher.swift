import AppKit
import Foundation

public enum TerminalLauncher {
    public static func buildShellCommand(directory: String, command: String?) -> String {
        let cdPart = "cd \(PathFormatter.shellEscaped(directory))"
        if let cmd = command?.trimmingCharacters(in: .whitespacesAndNewlines), !cmd.isEmpty {
            return "\(cdPart) && \(cmd)"
        }
        return cdPart
    }

    private static func escapeForAppleScript(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func runAppleScript(_ source: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        try? process.run()
    }

    @discardableResult
    public static func open(
        terminal preferred: TerminalKind,
        inDirectory directory: String,
        command: String? = nil,
        allowFallback: Bool = true
    ) -> Bool {
        let terminal: TerminalKind
        if ExecutableResolver.isTerminalInstalled(preferred) {
            terminal = preferred
        } else if allowFallback {
            terminal = ExecutableResolver.detectBestTerminal()
        } else {
            return false
        }

        let fullShell = buildShellCommand(directory: directory, command: command)

        switch terminal {
        case .iTerm2:
            launchITerm2(shellCommand: fullShell)
        case .rex:
            launchRex(directory: directory, command: command, fullShell: fullShell)
        case .appleTerminal:
            launchAppleTerminal(shellCommand: fullShell)
        case .ghostty:
            launchGhostty(directory: directory, command: command)
        case .warp:
            launchWarp(directory: directory, command: command)
        case .wezterm:
            launchWezTerm(directory: directory, command: command)
        case .kitty:
            launchKitty(directory: directory, command: command)
        }
        return true
    }

    private static func launchITerm2(shellCommand: String) {
        let escaped = escapeForAppleScript(shellCommand)
        let script = """
        tell application id "com.googlecode.iterm2"
            activate
            if (count of windows) = 0 then
                create window with default profile
            else
                tell current window
                    create tab with default profile
                end tell
            end if
            tell current session of current window
                write text "\(escaped)"
            end tell
        end tell
        """
        runAppleScript(script)
    }

    private static func launchAppleTerminal(shellCommand: String) {
        let escaped = escapeForAppleScript(shellCommand)
        let script = """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
        runAppleScript(script)
    }

    private static func launchRex(directory: String, command: String?, fullShell: String) {
        if let rexCLI = ExecutableResolver.resolveExecutable("rex") {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: rexCLI)
            if let cmd = command, !cmd.isEmpty {
                process.arguments = ["run", "--cwd", directory, "--", "/bin/zsh", "-lc", cmd]
            } else {
                process.arguments = ["tab", "new", "--cwd", directory]
            }
            if (try? process.run()) != nil {
                if let appURL = ExecutableResolver.resolveAppBundle(TerminalKind.rex.appNames) {
                    NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
                }
                return
            }
        }

        if let appURL = ExecutableResolver.resolveAppBundle(TerminalKind.rex.appNames) {
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open([URL(fileURLWithPath: directory)], withApplicationAt: appURL, configuration: config)
            if let cmd = command, !cmd.isEmpty {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(fullShell, forType: .string)
            }
            return
        }

        launchAppleTerminal(shellCommand: fullShell)
    }

    private static func launchGhostty(directory: String, command: String?) {
        if let appURL = ExecutableResolver.resolveAppBundle(TerminalKind.ghostty.appNames) {
            let bin = appURL.appendingPathComponent("Contents/MacOS/ghostty").path
            if FileManager.default.isExecutableFile(atPath: bin) {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: bin)
                var args = ["--working-directory=\(directory)"]
                if let cmd = command, !cmd.isEmpty {
                    args += ["-e", "/bin/zsh", "-lc", "\(cmd); exec /bin/zsh"]
                }
                process.arguments = args
                try? process.run()
                return
            }
        }
        launchAppleTerminal(shellCommand: buildShellCommand(directory: directory, command: command))
    }

    private static func launchWarp(directory: String, command: String?) {
        if let appURL = ExecutableResolver.resolveAppBundle(TerminalKind.warp.appNames) {
            NSWorkspace.shared.open([URL(fileURLWithPath: directory)], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
            if let cmd = command, !cmd.isEmpty {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(cmd, forType: .string)
            }
            return
        }
        launchAppleTerminal(shellCommand: buildShellCommand(directory: directory, command: command))
    }

    private static func launchWezTerm(directory: String, command: String?) {
        if let bin = ExecutableResolver.resolveExecutable("wezterm") {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: bin)
            var args = ["start", "--cwd", directory]
            if let cmd = command, !cmd.isEmpty {
                args += ["--", "/bin/zsh", "-lc", "\(cmd); exec /bin/zsh"]
            }
            process.arguments = args
            try? process.run()
            return
        }
        launchAppleTerminal(shellCommand: buildShellCommand(directory: directory, command: command))
    }

    private static func launchKitty(directory: String, command: String?) {
        if let bin = ExecutableResolver.resolveExecutable("kitty") {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: bin)
            var args = ["--directory", directory]
            if let cmd = command, !cmd.isEmpty {
                args += ["/bin/zsh", "-lc", "\(cmd); exec /bin/zsh"]
            }
            process.arguments = args
            try? process.run()
            return
        }
        launchAppleTerminal(shellCommand: buildShellCommand(directory: directory, command: command))
    }
}
