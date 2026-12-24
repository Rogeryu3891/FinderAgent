import AppKit
import Foundation

public struct ReleaseInfo: Codable, Equatable, Sendable {
    public let tagName: String
    public let version: String
    public let title: String
    public let notes: String
    public let htmlURL: URL
    public let dmgURL: URL?
    public let dmgFileName: String?
    public let sha256URL: URL?
    public let publishedAt: String?

    public init(
        tagName: String,
        version: String,
        title: String,
        notes: String,
        htmlURL: URL,
        dmgURL: URL?,
        dmgFileName: String?,
        sha256URL: URL?,
        publishedAt: String?
    ) {
        self.tagName = tagName
        self.version = version
        self.title = title
        self.notes = notes
        self.htmlURL = htmlURL
        self.dmgURL = dmgURL
        self.dmgFileName = dmgFileName
        self.sha256URL = sha256URL
        self.publishedAt = publishedAt
    }
}

public enum UpdateError: LocalizedError, Equatable, Sendable {
    case invalidRepo
    case httpError(Int)
    case noReleaseFound
    case missingDMGAsset
    case missingSHA256Asset
    case invalidChecksumFile
    case checksumMismatch(expected: String, actual: String)
    case mountFailed(String)
    case invalidBundle
    case bundleMetadataMismatch(String)
    case notWritable(String)
    case installFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidRepo:
            return "Invalid GitHub repository format (expected owner/repo)."
        case .httpError(let code):
            return "GitHub API returned HTTP \(code)."
        case .noReleaseFound:
            return "No GitHub Release found for this repository."
        case .missingDMGAsset:
            return "Latest release does not contain a valid HTTPS .dmg asset."
        case .missingSHA256Asset:
            return "Latest release does not contain a valid HTTPS .sha256 asset."
        case .invalidChecksumFile:
            return "Could not parse a valid SHA-256 digest from the .sha256 asset."
        case .checksumMismatch(let expected, let actual):
            return "SHA-256 checksum mismatch (expected \(expected.prefix(12))..., got \(actual.prefix(12))...)."
        case .mountFailed(let detail):
            return "Failed to mount update DMG: \(detail)"
        case .invalidBundle:
            return "Downloaded FinderAgent.app failed signature or structure verification."
        case .bundleMetadataMismatch(let detail):
            return "Downloaded bundle metadata mismatch: \(detail)"
        case .notWritable(let path):
            return "Install location is not writable: \(path)"
        case .installFailed(let detail):
            return "Failed to apply update: \(detail)"
        }
    }
}

public enum UpdateService {
    public static let expectedAppBundleID = "com.finderagent.app"
    public static let expectedExtBundleID = "com.finderagent.app.FinderSync"

    private struct GitHubReleaseDTO: Decodable {
        struct AssetDTO: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: URL
        let published_at: String?
        let assets: [AssetDTO]
    }

    public static func normalizedVersion(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        if let dash = trimmed.firstIndex(of: "-") {
            trimmed = String(trimmed[..<dash])
        }
        if let plus = trimmed.firstIndex(of: "+") {
            trimmed = String(trimmed[..<plus])
        }
        return trimmed
    }

    public static func isNewerVersion(remote: String, current: String) -> Bool {
        let rParts = normalizedVersion(remote).split(separator: ".").map { Int($0) ?? 0 }
        let cParts = normalizedVersion(current).split(separator: ".").map { Int($0) ?? 0 }
        let maxCount = max(rParts.count, cParts.count)
        guard maxCount > 0 else { return false }

        for i in 0..<maxCount {
            let rv = i < rParts.count ? rParts[i] : 0
            let cv = i < cParts.count ? cParts[i] : 0
            if rv != cv {
                return rv > cv
            }
        }
        return false
    }

    public static func parseExpectedSHA256(from text: String) -> String? {
        let tokens = text.components(separatedBy: .whitespacesAndNewlines)
        let hexChars = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
        for token in tokens where token.count == 64 {
            if token.unicodeScalars.allSatisfy({ hexChars.contains($0) }) {
                return token.lowercased()
            }
        }
        return nil
    }

    public static func selectAssets(
        from assets: [(name: String, downloadURL: URL)]
    ) -> (dmg: (name: String, url: URL)?, sha256: URL?) {
        let dmgCandidates = assets.filter { $0.name.lowercased().hasSuffix(".dmg") }
        let preferredDMG = dmgCandidates.first(where: { $0.name.lowercased().contains("arm64") }) ?? dmgCandidates.first

        var shaURL: URL?
        if let dmg = preferredDMG {
            let exactName = "\(dmg.name).sha256".lowercased()
            shaURL = assets.first(where: { $0.name.lowercased() == exactName })?.downloadURL
                ?? assets.first(where: { $0.name.lowercased().hasSuffix(".sha256") })?.downloadURL
        }
        return (preferredDMG.map { ($0.name, $0.downloadURL) }, shaURL)
    }

    public static func isValidRepoSlug(_ repo: String) -> Bool {
        let pattern = #"^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$"#
        return repo.range(of: pattern, options: .regularExpression) != nil
    }

    public static func isAllowedDownloadHost(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return false
        }
        if host == "github.com" || host == "api.github.com" {
            return true
        }
        return host.hasSuffix(".githubusercontent.com")
    }

    public static func checkLatestRelease(
        repo: String,
        currentVersion: String
    ) async throws -> (release: ReleaseInfo, isUpdateAvailable: Bool) {
        let trimmedRepo = repo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidRepoSlug(trimmedRepo),
              let url = URL(string: "https://api.github.com/repos/\(trimmedRepo)/releases/latest") else {
            throw UpdateError.invalidRepo
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("FinderAgent/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.httpError(-1)
        }
        if http.statusCode == 404 {
            throw UpdateError.noReleaseFound
        }
        guard (200...299).contains(http.statusCode) else {
            throw UpdateError.httpError(http.statusCode)
        }

        let dto = try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
        let selected = selectAssets(from: dto.assets.map { ($0.name, $0.browser_download_url) })
        let release = ReleaseInfo(
            tagName: dto.tag_name,
            version: normalizedVersion(dto.tag_name),
            title: dto.name ?? dto.tag_name,
            notes: dto.body ?? "",
            htmlURL: dto.html_url,
            dmgURL: selected.dmg?.url,
            dmgFileName: selected.dmg?.name,
            sha256URL: selected.sha256,
            publishedAt: dto.published_at
        )
        let newer = isNewerVersion(remote: release.tagName, current: currentVersion)
        return (release, newer)
    }

    public static func verifyStagedBundleMetadata(at appURL: URL, expectedVersion: String) throws {
        let appPlistURL = appURL.appendingPathComponent("Contents/Info.plist")
        let extPlistURL = appURL.appendingPathComponent("Contents/PlugIns/FinderAgentSync.appex/Contents/Info.plist")

        guard let appDict = NSDictionary(contentsOf: appPlistURL) as? [String: Any],
              let appID = appDict["CFBundleIdentifier"] as? String,
              let appVer = appDict["CFBundleShortVersionString"] as? String else {
            throw UpdateError.bundleMetadataMismatch("Missing app Info.plist fields.")
        }
        guard appID == expectedAppBundleID else {
            throw UpdateError.bundleMetadataMismatch("Unexpected app bundle ID: \(appID)")
        }
        let normAppVer = normalizedVersion(appVer)
        let normExpected = normalizedVersion(expectedVersion)
        if !normExpected.isEmpty && normAppVer != normExpected {
            throw UpdateError.bundleMetadataMismatch("App version \(normAppVer) != release \(normExpected)")
        }

        guard let extDict = NSDictionary(contentsOf: extPlistURL) as? [String: Any],
              let extID = extDict["CFBundleIdentifier"] as? String else {
            throw UpdateError.bundleMetadataMismatch("Missing FinderSync Info.plist fields.")
        }
        guard extID == expectedExtBundleID else {
            throw UpdateError.bundleMetadataMismatch("Unexpected extension bundle ID: \(extID)")
        }
    }

    public static func updateLogURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/FinderAgent/update.log")
    }

    public static func downloadAndApplyUpdate(
        release: ReleaseInfo,
        currentBundleURL: URL = Bundle.main.bundleURL,
        onStage: @escaping @Sendable (String) -> Void
    ) async throws {
        guard let dmgURL = release.dmgURL, isAllowedDownloadHost(dmgURL) else {
            throw UpdateError.missingDMGAsset
        }
        guard let shaURL = release.sha256URL, isAllowedDownloadHost(shaURL) else {
            throw UpdateError.missingSHA256Asset
        }

        let destAppURL: URL
        if currentBundleURL.path.hasSuffix(".app") {
            destAppURL = currentBundleURL
        } else {
            destAppURL = URL(fileURLWithPath: "/Applications/FinderAgent.app")
        }

        let parentDir = destAppURL.deletingLastPathComponent().path
        guard FileManager.default.isWritableFile(atPath: parentDir) else {
            throw UpdateError.notWritable(parentDir)
        }

        let fm = FileManager.default
        let stageDir = fm.temporaryDirectory.appendingPathComponent("FinderAgentUpdate-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)

        var handedOffToUpdater = false
        defer {
            if !handedOffToUpdater {
                try? fm.removeItem(at: stageDir)
            }
        }

        onStage("downloading")
        var dmgRequest = URLRequest(url: dmgURL, timeoutInterval: 300)
        dmgRequest.setValue("FinderAgent", forHTTPHeaderField: "User-Agent")
        let progressDelegate = DownloadProgressDelegate { percent in
            onStage("downloading \(percent)%")
        }
        let (downloadedTmp, dmgResp) = try await URLSession.shared.download(for: dmgRequest, delegate: progressDelegate)
        guard let dmgHTTP = dmgResp as? HTTPURLResponse else {
            throw UpdateError.httpError(-1)
        }
        guard (200...299).contains(dmgHTTP.statusCode) else {
            throw UpdateError.httpError(dmgHTTP.statusCode)
        }

        let stagedDMG = stageDir.appendingPathComponent("FinderAgent.dmg")
        try? fm.removeItem(at: stagedDMG)
        try fm.moveItem(at: downloadedTmp, to: stagedDMG)

        onStage("verifying_sha256")
        var shaReq = URLRequest(url: shaURL, timeoutInterval: 20)
        shaReq.setValue("FinderAgent", forHTTPHeaderField: "User-Agent")
        let (shaData, shaResp) = try await URLSession.shared.data(for: shaReq)
        guard let shaHTTP = shaResp as? HTTPURLResponse else {
            throw UpdateError.httpError(-1)
        }
        guard (200...299).contains(shaHTTP.statusCode) else {
            throw UpdateError.httpError(shaHTTP.statusCode)
        }
        guard let shaText = String(data: shaData, encoding: .utf8),
              let expected = parseExpectedSHA256(from: shaText) else {
            throw UpdateError.invalidChecksumFile
        }

        // Hashing a multi-MB DMG, hdiutil attach, ditto, and codesign are all
        // blocking calls that can take seconds; run them on a GCD queue instead
        // of blocking a Swift-concurrency cooperative thread.
        let releaseVersion = release.version
        let stagedApp = try await offloadBlocking {
            try verifyChecksumAndStageBundle(
                stagedDMG: stagedDMG,
                stageDir: stageDir,
                expectedSHA256: expected,
                releaseVersion: releaseVersion,
                onStage: onStage
            )
        }

        onStage("installing")
        let logFile = updateLogURL()
        try? fm.createDirectory(at: logFile.deletingLastPathComponent(), withIntermediateDirectories: true)

        let scriptURL = stageDir.appendingPathComponent("apply_update.sh")
        let script = """
        #!/bin/zsh
        set -uo pipefail
        OLD_PID="$1"
        NEW_APP="$2"
        DEST_APP="$3"
        STAGE_DIR="$4"
        LOG_FILE="$5"

        mkdir -p "$(dirname "$LOG_FILE")"
        if [[ -f "$LOG_FILE" ]]; then
          LOG_SIZE=$(stat -f%z "$LOG_FILE" 2>/dev/null || echo 0)
          if (( LOG_SIZE > 524288 )); then
            tail -n 500 "$LOG_FILE" > "${LOG_FILE}.tmp" && mv "${LOG_FILE}.tmp" "$LOG_FILE"
          fi
        fi
        exec >> "$LOG_FILE" 2>&1
        echo "=== FinderAgent update started at $(date) ==="

        find_target_pids() {
          local target_bin="$1"
          ps -ax -o pid=,comm= | awk -v target="$target_bin" '{
            pid=$1
            sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "")
            if ($0 == target) print pid
          }'
        }

        cleanup() {
          rm -rf "$STAGE_DIR"
        }
        trap cleanup EXIT

        EXITED=0
        for _ in {1..40}; do
          if ! kill -0 "$OLD_PID" 2>/dev/null; then
            EXITED=1
            break
          fi
          sleep 0.2
        done
        if [[ "$EXITED" != "1" ]]; then
          echo "ERROR: Old process PID=$OLD_PID did not exit within 8s; aborting update."
          exit 1
        fi

        pkill -x FinderAgentSync 2>/dev/null || true

        BAK="${DEST_APP}.bak"
        rm -rf "$BAK"
        if [[ -e "$DEST_APP" ]]; then
          mv "$DEST_APP" "$BAK" || { echo "ERROR: Failed to move old app to backup"; exit 1; }
        fi

        if ! mv "$NEW_APP" "$DEST_APP"; then
          echo "ERROR: Failed to move new app into place; restoring backup"
          [[ -e "$BAK" ]] && mv "$BAK" "$DEST_APP"
          exit 1
        fi

        /usr/bin/xattr -cr "$DEST_APP" 2>/dev/null || true
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST_APP" || true
        /usr/bin/pluginkit -a "$DEST_APP/Contents/PlugIns/FinderAgentSync.appex" || true
        /usr/bin/pluginkit -e use -i com.finderagent.app.FinderSync || true
        /usr/bin/open "$DEST_APP"

        TARGET_BIN="$DEST_APP/Contents/MacOS/FinderAgent"
        HEALTHY=0
        for _ in {1..30}; do
          if [[ -n "$(find_target_pids "$TARGET_BIN")" ]]; then
            sleep 0.5
            if [[ -n "$(find_target_pids "$TARGET_BIN")" ]]; then
              HEALTHY=1
              break
            fi
          fi
          sleep 0.2
        done

        if [[ "$HEALTHY" == "1" ]]; then
          rm -rf "$BAK"
          echo "UPDATE_SUCCESS at $(date)"
        else
          echo "ROLLBACK_TRIGGERED at $(date): new app failed health check"
          for pid in $(find_target_pids "$TARGET_BIN"); do
            kill "$pid" 2>/dev/null || true
          done
          pkill -x FinderAgentSync 2>/dev/null || true
          rm -rf "$DEST_APP"
          if [[ -e "$BAK" ]]; then
            mv "$BAK" "$DEST_APP"
            /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST_APP" || true
            /usr/bin/pluginkit -a "$DEST_APP/Contents/PlugIns/FinderAgentSync.appex" || true
            /usr/bin/pluginkit -e use -i com.finderagent.app.FinderSync || true
            /usr/bin/open "$DEST_APP"
          fi
          exit 1
        fi
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let pid = "\(ProcessInfo.processInfo.processIdentifier)"
        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/zsh")
        launcher.arguments = [scriptURL.path, pid, stagedApp.path, destAppURL.path, stageDir.path, logFile.path]
        launcher.standardOutput = FileHandle.nullDevice
        launcher.standardError = FileHandle.nullDevice
        try launcher.run()
        handedOffToUpdater = true

        await MainActor.run {
            NSApp.terminate(nil)
        }
    }

    /// Runs a blocking closure on a GCD background queue so it never occupies a
    /// thread from the Swift-concurrency cooperative pool.
    private static func offloadBlocking<T: Sendable>(
        _ body: @escaping @Sendable () throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    continuation.resume(returning: try body())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Synchronous (blocking) part of the update pipeline: SHA-256 check,
    /// DMG mount, ditto copy, metadata & codesign verification.
    private static func verifyChecksumAndStageBundle(
        stagedDMG: URL,
        stageDir: URL,
        expectedSHA256: String,
        releaseVersion: String,
        onStage: @escaping @Sendable (String) -> Void
    ) throws -> URL {
        let fm = FileManager.default
        let actual = try AgentDispatcher.computeSHA256Hex(ofFileAt: stagedDMG.path)
        if actual.lowercased() != expectedSHA256 {
            throw UpdateError.checksumMismatch(expected: expectedSHA256, actual: actual)
        }

        onStage("extracting")
        let mountDir = stageDir.appendingPathComponent("mnt", isDirectory: true)
        try fm.createDirectory(at: mountDir, withIntermediateDirectories: true)
        let attach = runSync("/usr/bin/hdiutil", arguments: ["attach", stagedDMG.path, "-nobrowse", "-readonly", "-mountpoint", mountDir.path])
        if attach.status != 0 {
            throw UpdateError.mountFailed(attach.stderr.isEmpty ? attach.stdout : attach.stderr)
        }
        defer {
            _ = runSync("/usr/bin/hdiutil", arguments: ["detach", mountDir.path, "-quiet"])
        }

        let mountedApp = mountDir.appendingPathComponent("FinderAgent.app")
        let mountedBin = mountedApp.appendingPathComponent("Contents/MacOS/FinderAgent")
        let mountedExt = mountedApp.appendingPathComponent("Contents/PlugIns/FinderAgentSync.appex")
        guard fm.fileExists(atPath: mountedBin.path), fm.fileExists(atPath: mountedExt.path) else {
            throw UpdateError.invalidBundle
        }

        let stagedApp = stageDir.appendingPathComponent("FinderAgent.app")
        let ditto = runSync("/usr/bin/ditto", arguments: [mountedApp.path, stagedApp.path])
        guard ditto.status == 0 else {
            throw UpdateError.installFailed(ditto.stderr)
        }

        _ = runSync("/usr/bin/xattr", arguments: ["-cr", stagedApp.path])
        try verifyStagedBundleMetadata(at: stagedApp, expectedVersion: releaseVersion)

        let verify = runSync("/usr/bin/codesign", arguments: ["--verify", "--deep", "--strict", stagedApp.path])
        guard verify.status == 0 else {
            throw UpdateError.invalidBundle
        }
        return stagedApp
    }

    private static func runSync(_ executable: String, arguments: [String]) -> (status: Int32, stdout: String, stderr: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        do {
            try p.run()
        } catch {
            try? outPipe.fileHandleForReading.close()
            try? errPipe.fileHandleForReading.close()
            return (-1, "", error.localizedDescription)
        }

        // Drain stdout and stderr concurrently before waitUntilExit() to prevent
        // 64 KB pipe buffer deadlocks on verbose output.
        var outData = Data()
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        p.waitUntilExit()
        group.wait()

        let out = String(data: outData, encoding: .utf8) ?? ""
        let err = String(data: errData, encoding: .utf8) ?? ""
        return (p.terminationStatus, out, err)
    }
}

/// Reports download progress (whole percent, throttled to >= 2% steps) for the
/// async `URLSession.download(for:delegate:)` call. The async API still moves
/// the finished file and returns its URL; this delegate only observes progress.
private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Int) -> Void
    private let lock = NSLock()
    private var lastReported = -1

    init(onProgress: @escaping @Sendable (Int) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Completion is delivered through the async download(for:) return value.
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let percent = min(100, Int(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) * 100))
        lock.lock()
        let shouldReport = percent >= lastReported + 2 || (percent == 100 && lastReported != 100)
        if shouldReport {
            lastReported = percent
        }
        lock.unlock()
        if shouldReport {
            onProgress(percent)
        }
    }
}
