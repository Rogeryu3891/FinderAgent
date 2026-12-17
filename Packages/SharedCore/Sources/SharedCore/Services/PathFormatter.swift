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
        if cleaned.contains(where: { $0.isWhitespace }) {
            return "\(prefix)\"\(cleaned)\""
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

    public static func markdownContext(forPaths paths: [String], maxBytesPerFile: Int = 512 * 1024) -> String {
        let fm = FileManager.default
        var blocks: [String] = []

        for raw in paths {
            let path = cleanPath(raw)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir) else {
                blocks.append("- `\(path)` (not found)")
                continue
            }

            if isDir.boolValue {
                let entries = (try? fm.contentsOfDirectory(atPath: path))?.sorted().prefix(50) ?? []
                let listing = entries.map { "  - \($0)" }.joined(separator: "\n")
                blocks.append("### Directory: `\(path)`\n\(listing.isEmpty ? "  (empty)" : listing)")
                continue
            }

            if let attrs = try? fm.attributesOfItem(atPath: path),
               let size = attrs[.size] as? Int,
               size > maxBytesPerFile {
                blocks.append("### File: `\(path)`\n> Skipped content (\(size) bytes exceeds limit of \(maxBytesPerFile) bytes).")
                continue
            }

            if let data = fm.contents(atPath: path),
               let text = String(data: data, encoding: .utf8) {
                let lang = languageHint(forPath: path)
                blocks.append("### File: `\(path)`\n```\(lang)\n\(text)\n```")
            } else {
                blocks.append("### File: `\(path)`\n> Binary or non-UTF-8 file.")
            }
        }

        return blocks.joined(separator: "\n\n")
    }
}
