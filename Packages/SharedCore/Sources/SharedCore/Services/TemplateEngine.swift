import AppKit
import Darwin
import Foundation

public enum TemplateError: LocalizedError, Equatable {
    case emptyClipboard
    case templateNotFound(String)
    case invalidTemplateName(String)
    case directoryUnavailable(String)
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyClipboard:
            return "Clipboard does not contain text or image data."
        case .templateNotFound(let name):
            return "Template '\(name)' was not found."
        case .invalidTemplateName(let name):
            return "Invalid template name: '\(name)'."
        case .directoryUnavailable(let path):
            return "Target directory is unavailable: \(path)"
        case .writeFailed(let detail):
            return "Failed to write file: \(detail)"
        }
    }
}

public enum ClipboardPayload: Sendable {
    case png(Data)
    case tiff(Data)
    case text(String)
}

public enum TemplateEngine {
    public static func candidateURL(in directory: URL, preferredFileName: String, index: Int) -> URL {
        if index <= 1 {
            return directory.appendingPathComponent(preferredFileName)
        }
        let baseURL = directory.appendingPathComponent(preferredFileName)
        let ext = baseURL.pathExtension
        let stem = baseURL.deletingPathExtension().lastPathComponent
        let candidateName = ext.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(ext)"
        return directory.appendingPathComponent(candidateName)
    }

    public static func uniqueURL(in directory: URL, preferredFileName: String) -> URL {
        let fm = FileManager.default
        var index = 1
        while index <= 1000 {
            let candidate = candidateURL(in: directory, preferredFileName: preferredFileName, index: index)
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
        return directory.appendingPathComponent("\(UUID().uuidString)-\(preferredFileName)")
    }

    private static func createExclusive(
        in directory: URL,
        preferredFileName: String,
        permissions: mode_t = 0o644,
        contentForFileName: (String) throws -> Data
    ) throws -> URL {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else {
            throw TemplateError.directoryUnavailable(directory.path)
        }

        for index in 1...1000 {
            let candidate = candidateURL(in: directory, preferredFileName: preferredFileName, index: index)
            let fd = Darwin.open(candidate.path, O_CREAT | O_EXCL | O_WRONLY, permissions)
            if fd < 0 {
                if errno == EEXIST {
                    continue
                }
                throw TemplateError.writeFailed(String(cString: strerror(errno)))
            }

            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            do {
                let data = try contentForFileName(candidate.lastPathComponent)
                if !data.isEmpty {
                    try handle.write(contentsOf: data)
                }
                try handle.close()
                return candidate
            } catch {
                try? handle.close()
                try? fm.removeItem(at: candidate)
                throw error
            }
        }

        throw TemplateError.writeFailed("Exceeded 1000 collision attempts in \(directory.path)")
    }

    private static let formatterLock = NSLock()
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()
    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    public static func renderVariables(in text: String, fileName: String, now: Date = Date()) -> String {
        formatterLock.lock()
        let dateStr = dateFormatter.string(from: now)
        let dateTimeStr = dateTimeFormatter.string(from: now)
        formatterLock.unlock()

        return text
            .replacingOccurrences(of: "{{date}}", with: dateStr)
            .replacingOccurrences(of: "{{datetime}}", with: dateTimeStr)
            .replacingOccurrences(of: "{{filename}}", with: fileName)
    }

    public static func inferTextExtension(for content: String) -> String {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#!/") {
            // Only the shebang line decides the interpreter; a shell script that
            // merely mentions python later on must stay `.sh`.
            let shebang = trimmed.prefix(while: { $0 != "\n" && $0 != "\r" })
            return shebang.contains("python") ? "py" : "sh"
        }
        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) {
            if let data = trimmed.data(using: .utf8),
               (try? JSONSerialization.jsonObject(with: data)) != nil {
                return "json"
            }
        }
        if trimmed.hasPrefix("# ") || trimmed.contains("\n## ") || trimmed.contains("```") {
            return "md"
        }
        return "txt"
    }

    @discardableResult
    public static func createBuiltInFile(
        template: BuiltInTemplate,
        in directory: URL
    ) throws -> URL {
        let perms: mode_t = template.isExecutable ? 0o755 : 0o644
        let url = try createExclusive(in: directory, preferredFileName: template.defaultFileName, permissions: perms) { fileName in
            let rendered = renderVariables(in: template.initialContent, fileName: fileName)
            guard let data = rendered.data(using: .utf8) else {
                throw TemplateError.writeFailed("UTF-8 encoding failed")
            }
            return data
        }
        if template.isExecutable {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        return url
    }

    @discardableResult
    public static func createFromCustomTemplate(
        templateName: String,
        templatesDirectory: URL,
        in targetDirectory: URL
    ) throws -> URL {
        let trimmed = templateName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != ".",
              trimmed != "..",
              !trimmed.contains("/"),
              !trimmed.contains("\\") else {
            throw TemplateError.invalidTemplateName(templateName)
        }

        let fm = FileManager.default
        let baseDir = templatesDirectory.standardizedFileURL
        let sourceURL = baseDir.appendingPathComponent(trimmed).standardizedFileURL
        guard sourceURL.deletingLastPathComponent() == baseDir else {
            throw TemplateError.invalidTemplateName(templateName)
        }
        guard fm.fileExists(atPath: sourceURL.path) else {
            throw TemplateError.templateNotFound(trimmed)
        }

        let rawData = try Data(contentsOf: sourceURL)
        return try createExclusive(in: targetDirectory, preferredFileName: trimmed) { fileName in
            if let text = String(data: rawData, encoding: .utf8), text.contains("{{") {
                let rendered = renderVariables(in: text, fileName: fileName)
                if let renderedData = rendered.data(using: .utf8) {
                    return renderedData
                }
            }
            return rawData
        }
    }

    /// Reads clipboard on the main thread so disk writes can run asynchronously off-main.
    public static func readClipboardPayload() -> ClipboardPayload? {
        let pb = NSPasteboard.general
        if let pngData = pb.data(forType: .png) {
            return .png(pngData)
        }
        if let tiffData = pb.data(forType: .tiff) {
            return .tiff(tiffData)
        }
        if let text = pb.string(forType: .string), !text.isEmpty {
            return .text(text)
        }
        return nil
    }

    @discardableResult
    public static func writeClipboardPayload(
        _ payload: ClipboardPayload,
        in directory: URL,
        now: Date = Date()
    ) throws -> URL {
        formatterLock.lock()
        let stamp = stampFormatter.string(from: now)
        formatterLock.unlock()

        switch payload {
        case .png(let data):
            return try createExclusive(in: directory, preferredFileName: "Clipboard-\(stamp).png") { _ in data }

        case .tiff(let tiffData):
            guard let rep = NSBitmapImageRep(data: tiffData),
                  let pngData = rep.representation(using: .png, properties: [:]) else {
                throw TemplateError.emptyClipboard
            }
            return try createExclusive(in: directory, preferredFileName: "Clipboard-\(stamp).png") { _ in pngData }

        case .text(let text):
            let ext = inferTextExtension(for: text)
            let isExec = (ext == "sh" || ext == "py")
            let perms: mode_t = isExec ? 0o755 : 0o644
            let url = try createExclusive(in: directory, preferredFileName: "Clipboard-\(stamp).\(ext)", permissions: perms) { _ in
                guard let data = text.data(using: .utf8) else {
                    throw TemplateError.writeFailed("UTF-8 encoding failed")
                }
                return data
            }
            if isExec {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            }
            return url
        }
    }

    @discardableResult
    public static func createFromClipboard(in directory: URL, now: Date = Date()) throws -> URL {
        guard let payload = readClipboardPayload() else {
            throw TemplateError.emptyClipboard
        }
        return try writeClipboardPayload(payload, in: directory, now: now)
    }
}
