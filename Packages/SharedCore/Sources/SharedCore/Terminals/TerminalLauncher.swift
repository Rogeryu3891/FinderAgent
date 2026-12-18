import AppKit
import Foundation

public enum TerminalLaunchOutcome: Equatable, Sendable {
    case executedCommand(TerminalKind)
    case openedDirectoryOnly(TerminalKind)
    case openedNeedsManualCommand(TerminalKind, command: String)
    case failed(TerminalKind, reason: String)

    public var isSuccess: Bool {
        if case .failed = self { return false }
        return true
    }
}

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

    private static func runAppleScript(_ source: String, timeoutSeconds: TimeInterval = 8) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        process.standardOutput = FileHandle.nullDevice
        let errPipe = Pipe()
        process.standardError = errPipe

        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            done.signal()
        }

        do {
            try process.run()
        } catch {
            try? errPipe.fileHandleForReading.close()
            return error.localizedDescription
        }

        var errData = Data()
        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        if done.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            process.terminate()
            _ = done.wait(timeout: .now() + 1)
            readGroup.wait()
            return "AppleScript timed out after \(Int(timeoutSeconds))s."
        }
        readGroup.wait()

        if process.terminationStatus != 0 {
            let errText = (String(data: errData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return errText.isEmpty ? "osascript exited with status \(process.terminationStatus)" : errText
        }
        return nil
    }

    public static func launch(
        terminal preferred: TerminalKind,
        inDirectory directory: String,
        command: String? = nil,
        allowFallback: Bool = true
    ) -> TerminalLaunchOutcome {
        let terminal: TerminalKind
        if ExecutableResolver.isTerminalInstalled(preferred) {
            terminal = preferred
        } else if allowFallback {
            terminal = ExecutableResolver.detectBestTerminal()
        } else {
            return .failed(preferred, reason: "\(preferred.displayName) is not installed.")
        }

        let trimmedCmd = command?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveCmd = (trimmedCmd?.isEmpty == false) ? trimmedCmd : nil
        let fullShell = buildShellCommand(directory: directory, command: effectiveCmd)

        switch terminal {
        case .iTerm2:
            return launchITerm2(shellCommand: fullShell, hasCommand: effectiveCmd != nil)
        case .rex:
            return launchRex(directory: directory, command: effectiveCmd, fullShell: fullShell)
        case .appleTerminal:
            return launchAppleTerminal(shellCommand: fullShell, hasCommand: effectiveCmd != nil)
        case .ghostty:
            return launchGhostty(directory: directory, command: effectiveCmd)
        case .warp:
            return launchWarp(directory: directory, command: effectiveCmd)
        case .wezterm:
            return launchWezTerm(directory: directory, command: effectiveCmd)
        case .kitty:
            return launchKitty(directory: directory, command: effectiveCmd)
        }
    }

    @discardableResult
    public static func open(
        terminal preferred: TerminalKind,
        inDirectory directory: String,
        command: String? = nil,
        allowFallback: Bool = true
    ) -> Bool {
        launch(terminal: preferred, inDirectory: directory, command: command, allowFallback: allowFallback).isSuccess
    }

    private static func launchITerm2(shellCommand: String, hasCommand: Bool) -> TerminalLaunchOutcome {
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
        if let err = runAppleScript(script) {
            return .failed(.iTerm2, reason: err)
        }
        return hasCommand ? .executedCommand(.iTerm2) : .openedDirectoryOnly(.iTerm2)
    }

    private static func launchAppleTerminal(shellCommand: String, hasCommand: Bool) -> TerminalLaunchOutcome {
        let escaped = escapeForAppleScript(shellCommand)
        let script = """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
        if let err = runAppleScript(script) {
            return .failed(.appleTerminal, reason: err)
        }
        return hasCommand ? .executedCommand(.appleTerminal) : .openedDirectoryOnly(.appleTerminal)
    }

    private static func launchRex(directory: String, command: String?, fullShell: String) -> TerminalLaunchOutcome {
        if let rexCLI = ExecutableResolver.resolveExecutable("rex") {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: rexCLI)
            if let cmd = command {
                process.arguments = ["run", "--cwd", directory, "--", "/bin/zsh", "-lc", cmd]
            } else {
                process.arguments = ["tab", "new", "--cwd", directory]
            }
            if (try? process.run()) != nil {
                if let appURL = ExecutableResolver.resolveAppBundle(TerminalKind.rex.appNames, bundleIdentifiers: TerminalKind.rex.bundleIdentifiers) {
                    NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
                }
                return command != nil ? .executedCommand(.rex) : .openedDirectoryOnly(.rex)
            }
        }

        if let appURL = ExecutableResolver.resolveAppBundle(TerminalKind.rex.appNames, bundleIdentifiers: TerminalKind.rex.bundleIdentifiers) {
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open([URL(fileURLWithPath: directory)], withApplicationAt: appURL, configuration: config)
            // Never overwrite user's clipboard (@path AI reference may be stored there)
            if let cmd = command {
                return .openedNeedsManualCommand(.rex, command: cmd)
            }
            return .openedDirectoryOnly(.rex)
        }

        return launchAppleTerminal(shellCommand: fullShell, hasCommand: command != nil)
    }

    private static func launchGhostty(directory: String, command: String?) -> TerminalLaunchOutcome {
        if let appURL = ExecutableResolver.resolveAppBundle(TerminalKind.ghostty.appNames, bundleIdentifiers: TerminalKind.ghostty.bundleIdentifiers) {
            let bin = appURL.appendingPathComponent("Contents/MacOS/ghostty").path
            if FileManager.default.isExecutableFile(atPath: bin) {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: bin)
                var args = ["--working-directory=\(directory)"]
                if let cmd = command {
                    args += ["-e", "/bin/zsh", "-lc", "\(cmd); exec /bin/zsh"]
                }
                process.arguments = args
                do {
                    try process.run()
                    return command != nil ? .executedCommand(.ghostty) : .openedDirectoryOnly(.ghostty)
                } catch {
                    return .failed(.ghostty, reason: error.localizedDescription)
                }
            }
        }
        return launchAppleTerminal(shellCommand: buildShellCommand(directory: directory, command: command), hasCommand: command != nil)
    }

    private static func launchWarp(directory: String, command: String?) -> TerminalLaunchOutcome {
        if let appURL = ExecutableResolver.resolveAppBundle(TerminalKind.warp.appNames, bundleIdentifiers: TerminalKind.warp.bundleIdentifiers) {
            NSWorkspace.shared.open([URL(fileURLWithPath: directory)], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
            // Never overwrite clipboard; preserve @path AI reference
            if let cmd = command {
                return .openedNeedsManualCommand(.warp, command: cmd)
            }
            return .openedDirectoryOnly(.warp)
        }
        return launchAppleTerminal(shellCommand: buildShellCommand(directory: directory, command: command), hasCommand: command != nil)
    }

    private static func launchWezTerm(directory: String, command: String?) -> TerminalLaunchOutcome {
        if let bin = ExecutableResolver.resolveExecutable("wezterm") {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: bin)
            var args = ["start", "--cwd", directory]
            if let cmd = command {
                args += ["--", "/bin/zsh", "-lc", "\(cmd); exec /bin/zsh"]
            }
            process.arguments = args
            do {
                try process.run()
                return command != nil ? .executedCommand(.wezterm) : .openedDirectoryOnly(.wezterm)
            } catch {
                return .failed(.wezterm, reason: error.localizedDescription)
            }
        }
        return launchAppleTerminal(shellCommand: buildShellCommand(directory: directory, command: command), hasCommand: command != nil)
    }

    private static func launchKitty(directory: String, command: String?) -> TerminalLaunchOutcome {
        if let bin = ExecutableResolver.resolveExecutable("kitty") {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: bin)
            var args = ["--directory", directory]
            if let cmd = command {
                args += ["/bin/zsh", "-lc", "\(cmd); exec /bin/zsh"]
            }
            process.arguments = args
            do {
                try process.run()
                return command != nil ? .executedCommand(.kitty) : .openedDirectoryOnly(.kitty)
            } catch {
                return .failed(.kitty, reason: error.localizedDescription)
            }
        }
        return launchAppleTerminal(shellCommand: buildShellCommand(directory: directory, command: command), hasCommand: command != nil)
    }
}
