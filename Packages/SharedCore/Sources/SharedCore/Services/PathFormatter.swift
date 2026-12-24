import Foundation

public enum PathFormatter {
    public static func cleanPath(_ raw: String) -> String {
        var path = raw
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    public static func shellEscaped(_ path: String) -> String {
        let cleaned = cleanPath(path)
        let safeCharset = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "/._-:@+"))
        if !cleaned.isEmpty && cleaned.unicodeScalars.allSatisfy({ safeCharset.contains($0) }) {
            return cleaned
        }
        let escaped = cleaned.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }

    public static func fileURLString(_ path: String) -> String {
        URL(fileURLWithPath: cleanPath(path)).absoluteString
    }

    public static func fileName(_ path: String) -> String {
        URL(fileURLWithPath: cleanPath(path)).lastPathComponent
    }

    public static func aiReference(_ path: String, prefix: String = "@") -> String {
        let cleaned = cleanPath(path)
        if cleaned.contains(where: { $0.isWhitespace }) || cleaned.contains("\"") {
            // Quote the path, escaping any embedded double quotes so the
            // reference survives paths like `/tmp/say "hi".txt` intact.
            let escaped = cleaned.replacingOccurrences(of: "\"", with: "\\\"")
            return "\(prefix)\"\(escaped)\""
        }
        return "\(prefix)\(cleaned)"
    }

    public static func aiReferences(_ paths: [String], prefix: String = "@") -> String {
        paths.map { aiReference($0, prefix: prefix) }.joined(separator: "\n")
    }

    public static func languageHint(forPath path: String) -> String {
        switch URL(fileURLWithPath: path).pathExtension.lowercased() {
        case "swift": return "swift"
        case "py": return "python"
        case "js", "mjs", "cjs": return "javascript"
        case "ts", "mts", "cts": return "typescript"
        case "tsx": return "tsx"
        case "jsx": return "jsx"
        case "json": return "json"
        case "yaml", "yml": return "yaml"
        case "sh", "zsh", "bash": return "bash"
        case "md", "markdown": return "markdown"
        case "html", "htm": return "html"
        case "css": return "css"
        case "go": return "go"
        case "rs": return "rust"
        case "java": return "java"
        case "c", "h": return "c"
        case "cpp", "cc", "hpp": return "cpp"
        case "sql": return "sql"
        case "xml", "plist": return "xml"
        case "toml": return "toml"
        default: return ""
        }
    }

    public enum LimitedReadResult: Equatable, Sendable {
        case ok(Data)
        case exceededLimit(limit: Int)
        case failed(String)
    }

    /// Resolves symlinks and reads at most `maxBytes` bytes via FileHandle so large
    /// files or symlinks to huge files never exhaust memory.
    public static func readLimitedData(atPath path: String, maxBytes: Int) -> LimitedReadResult {
        let resolvedPath = URL(fileURLWithPath: cleanPath(path)).resolvingSymlinksInPath().path
        // Cheap size pre-check: reject oversized regular files without reading
        // `maxBytes` of data first (matters on SMB/NFS volumes).
        if let attrs = try? FileManager.default.attributesOfItem(atPath: resolvedPath),
           (attrs[.type] as? FileAttributeType) == .typeRegular,
           let size = (attrs[.size] as? NSNumber)?.intValue,
           size > maxBytes {
            return .exceededLimit(limit: maxBytes)
        }
        guard let handle = FileHandle(forReadingAtPath: resolvedPath) else {
            return .failed("Cannot open file for reading.")
        }
        defer { try? handle.close() }

        var collected = Data()
        let chunkLimit = 64 * 1024
        while collected.count <= maxBytes {
            let remaining = (maxBytes + 1) - collected.count
            let toRead = min(chunkLimit, max(1, remaining))
            do {
                guard let chunk = try handle.read(upToCount: toRead), !chunk.isEmpty else {
                    break
                }
                collected.append(chunk)
                if collected.count > maxBytes {
                    return .exceededLimit(limit: maxBytes)
                }
            } catch {
                return .failed(error.localizedDescription)
            }
        }
        return .ok(collected)
    }

    public static func codeFence(for content: String) -> String {
        var maxRun = 0
        var currentRun = 0
        for ch in content {
            if ch == "`" {
                currentRun += 1
                if currentRun > maxRun {
                    maxRun = currentRun
                }
            } else {
                currentRun = 0
            }
        }
        return String(repeating: "`", count: max(3, maxRun + 1))
    }

    public static func markdownContext(
        forPaths paths: [String],
        maxBytesPerFile: Int = 512 * 1024,
        maxTotalBytes: Int = 8 * 1024 * 1024,
        maxFileCount: Int = 100
    ) -> String {
        let fm = FileManager.default
        var blocks: [String] = []
        var totalBytes = 0
        var processedFiles = 0

        for raw in paths {
            if processedFiles >= maxFileCount {
                blocks.append("> Reached max file limit (\(maxFileCount)). Remaining items skipped.")
                break
            }
            if totalBytes >= maxTotalBytes {
                blocks.append("> Reached total Markdown output limit (\(maxTotalBytes) bytes). Remaining items skipped.")
                break
            }

            let path = cleanPath(raw)
            let resolvedURL = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: resolvedURL.path, isDirectory: &isDir) else {
                blocks.append("- `\(path)` (not found)")
                continue
            }

            if isDir.boolValue {
                let entries = (try? fm.contentsOfDirectory(atPath: resolvedURL.path))?.sorted().prefix(50) ?? []
                let listing = entries.map { "  - \($0)" }.joined(separator: "\n")
                let block = "### Directory: `\(path)`\n\(listing.isEmpty ? "  (empty)" : listing)"
                blocks.append(block)
                totalBytes += block.utf8.count
                processedFiles += 1
                continue
            }

            processedFiles += 1
            let remainingBudget = maxTotalBytes - totalBytes
            if remainingBudget < maxBytesPerFile,
               let size = (try? fm.attributesOfItem(atPath: resolvedURL.path))?[.size] as? NSNumber,
               size.intValue > remainingBudget {
                // The file itself may be small; it is the shared total budget that
                // ran out, so say that instead of a misleading per-file limit.
                blocks.append("> Reached total Markdown output limit (\(maxTotalBytes) bytes). Remaining items skipped.")
                break
            }
            let effectiveLimit = min(maxBytesPerFile, max(0, remainingBudget))
            switch readLimitedData(atPath: path, maxBytes: effectiveLimit) {
            case .ok(let data):
                if let text = String(data: data, encoding: .utf8) {
                    let lang = languageHint(forPath: path)
                    let fence = codeFence(for: text)
                    let block = "### File: `\(path)`\n\(fence)\(lang)\n\(text)\n\(fence)"
                    blocks.append(block)
                    totalBytes += block.utf8.count
                } else {
                    let block = "### File: `\(path)`\n> Binary or non-UTF-8 file."
                    blocks.append(block)
                    totalBytes += block.utf8.count
                }
            case .exceededLimit(let limit):
                let block = "### File: `\(path)`\n> Skipped content (exceeds limit of \(limit) bytes)."
                blocks.append(block)
                totalBytes += block.utf8.count
            case .failed(let reason):
                let block = "### File: `\(path)`\n> Failed to read file: \(reason)"
                blocks.append(block)
                totalBytes += block.utf8.count
            }
        }

        return blocks.joined(separator: "\n\n")
    }
}
