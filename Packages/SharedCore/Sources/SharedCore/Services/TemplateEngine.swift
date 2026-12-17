import AppKit
import Foundation

public enum TemplateError: LocalizedError {
    case emptyClipboard
    case templateNotFound(String)
    case directoryUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .emptyClipboard:
            return "Clipboard does not contain text or image data."
        case .templateNotFound(let name):
            return "Template '\(name)' was not found."
        case .directoryUnavailable(let path):
            return "Target directory is unavailable: \(path)"
        }
    }
}

public enum TemplateEngine {
    public static func uniqueURL(in directory: URL, preferredFileName: String) -> URL {
        let fm = FileManager.default
        let baseURL = directory.appendingPathComponent(preferredFileName)
        if !fm.fileExists(atPath: baseURL.path) {
            return baseURL
        }

        let ext = baseURL.pathExtension
        let stem = baseURL.deletingPathExtension().lastPathComponent

        var index = 2
        while true {
            let candidateName = ext.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(ext)"
            let candidateURL = directory.appendingPathComponent(candidateName)
            if !fm.fileExists(atPath: candidateURL.path) {
                return candidateURL
            }
            index += 1
        }
    }

    public static func renderVariables(in text: String, fileName: String, now: Date = Date()) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateStr = dateFormatter.string(from: now)

        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let dateTimeStr = dateFormatter.string(from: now)

        return text
            .replacingOccurrences(of: "{{date}}", with: dateStr)
            .replacingOccurrences(of: "{{datetime}}", with: dateTimeStr)
            .replacingOccurrences(of: "{{filename}}", with: fileName)
    }

    public static func inferTextExtension(for content: String) -> String {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#!/") {
            return trimmed.contains("python") ? "py" : "sh"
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
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else {
            throw TemplateError.directoryUnavailable(directory.path)
        }

        let targetURL = uniqueURL(in: directory, preferredFileName: template.defaultFileName)
        let rendered = renderVariables(in: template.initialContent, fileName: targetURL.lastPathComponent)
        guard let data = rendered.data(using: .utf8) else {
            throw TemplateError.directoryUnavailable(directory.path)
        }
        try data.write(to: targetURL, options: .atomic)
        if template.isExecutable {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: targetURL.path)
        }
        return targetURL
    }

    @discardableResult
    public static func createFromCustomTemplate(
        templateName: String,
        templatesDirectory: URL,
        in targetDirectory: URL
    ) throws -> URL {
        let fm = FileManager.default
        let sourceURL = templatesDirectory.appendingPathComponent(templateName)
        guard fm.fileExists(atPath: sourceURL.path) else {
            throw TemplateError.templateNotFound(templateName)
        }

        let destinationURL = uniqueURL(in: targetDirectory, preferredFileName: templateName)
        if let rawData = fm.contents(atPath: sourceURL.path),
           let text = String(data: rawData, encoding: .utf8),
           text.contains("{{") {
            let rendered = renderVariables(in: text, fileName: destinationURL.lastPathComponent)
            try rendered.write(to: destinationURL, atomically: true, encoding: .utf8)
        } else {
            try fm.copyItem(at: sourceURL, to: destinationURL)
        }
        return destinationURL
    }

    @discardableResult
    public static func createFromClipboard(in directory: URL, now: Date = Date()) throws -> URL {
        let pb = NSPasteboard.general
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: now)

        if let pngData = pb.data(forType: .png) {
            let url = uniqueURL(in: directory, preferredFileName: "Clipboard-\(stamp).png")
            try pngData.write(to: url, options: .atomic)
            return url
        }

        if let tiffData = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiffData),
           let pngData = rep.representation(using: .png, properties: [:]) {
            let url = uniqueURL(in: directory, preferredFileName: "Clipboard-\(stamp).png")
            try pngData.write(to: url, options: .atomic)
            return url
        }

        if let text = pb.string(forType: .string), !text.isEmpty {
            let ext = inferTextExtension(for: text)
            let url = uniqueURL(in: directory, preferredFileName: "Clipboard-\(stamp).\(ext)")
            try text.write(to: url, atomically: true, encoding: .utf8)
            if ext == "sh" || ext == "py" {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            }
            return url
        }

        throw TemplateError.emptyClipboard
    }
}
