import AppKit
import Foundation

let outDir = CommandLine.arguments[1]
let fm = FileManager.default
try fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func renderCanvas(width: Int, height: Int, fileName: String, draw: (CGFloat, CGFloat) -> Void) throws {
    let scale = 2
    let pw = width * scale
    let ph = height * scale
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pw,
        pixelsHigh: ph,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { fatalError("bitmap failed") }
    rep.size = NSSize(width: width, height: height)

    NSGraphicsContext.saveGraphicsState()
    let baseCtx = NSGraphicsContext(bitmapImageRep: rep)!
    let cg = baseCtx.cgContext
    cg.translateBy(x: 0, y: CGFloat(height))
    cg.scaleBy(x: 1, y: -1)
    let flippedCtx = NSGraphicsContext(cgContext: cg, flipped: true)
    NSGraphicsContext.current = flippedCtx
    flippedCtx.shouldAntialias = true
    flippedCtx.imageInterpolation = .high

    draw(CGFloat(width), CGFloat(height))

    NSGraphicsContext.restoreGraphicsState()

    guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("png encode failed") }
    try png.write(to: URL(fileURLWithPath: (outDir as NSString).appendingPathComponent(fileName)))
    print("Rendered \(fileName) (\(pw)x\(ph))")
}

func fillRoundedRect(_ rect: CGRect, radius: CGFloat, color: NSColor, shadow: Bool = false, stroke: NSColor? = nil, lineWidth: CGFloat = 1) {
    NSGraphicsContext.saveGraphicsState()
    if shadow {
        let s = NSShadow()
        s.shadowOffset = NSSize(width: 0, height: -8)
        s.shadowBlurRadius = 24
        s.shadowColor = NSColor.black.withAlphaComponent(0.18)
        s.set()
    }
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    color.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()

    if let stroke {
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        stroke.setStroke()
        path.lineWidth = lineWidth
        path.stroke()
    }
}

func drawText(_ text: String, at point: CGPoint, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor, mono: Bool = false) {
    let font = mono
        ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        : NSFont.systemFont(ofSize: size, weight: weight)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color
    ]
    NSAttributedString(string: text, attributes: attrs).draw(at: point)
}

func drawSymbol(_ name: String, in rect: CGRect, pointSize: CGFloat, weight: NSFont.Weight = .medium, color: NSColor) {
    let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    guard let sym = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
    let tinted = NSImage(size: sym.size, flipped: false) { r in
        sym.draw(in: r)
        color.set()
        r.fill(using: .sourceAtop)
        return true
    }
    let w = sym.size.width
    let h = sym.size.height
    let drawRect = CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    tinted.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
}

func drawTrafficLights(x: CGFloat, y: CGFloat) {
    let colors: [NSColor] = [
        NSColor(calibratedRed: 1.0, green: 0.37, blue: 0.34, alpha: 1),
        NSColor(calibratedRed: 1.0, green: 0.74, blue: 0.18, alpha: 1),
        NSColor(calibratedRed: 0.15, green: 0.79, blue: 0.25, alpha: 1)
    ]
    for (i, c) in colors.enumerated() {
        let r = CGRect(x: x + CGFloat(i) * 20, y: y, width: 12, height: 12)
        c.setFill()
        NSBezierPath(ovalIn: r).fill()
    }
}

func drawBadge(_ text: String, x: CGFloat, y: CGFloat, bg: NSColor, fg: NSColor) {
    let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg]
    let str = NSAttributedString(string: text, attributes: attrs)
    let sz = str.size()
    let rect = CGRect(x: x, y: y, width: sz.width + 16, height: 22)
    fillRoundedRect(rect, radius: 11, color: bg)
    str.draw(at: CGPoint(x: x + 8, y: y + 4))
}

func drawStepCircle(_ num: String, center: CGPoint, color: NSColor = NSColor(calibratedRed: 0.12, green: 0.48, blue: 0.98, alpha: 1)) {
    let r = CGRect(x: center.x - 14, y: center.y - 14, width: 28, height: 28)
    color.setFill()
    NSBezierPath(ovalIn: r).fill()
    let font = NSFont.systemFont(ofSize: 14, weight: .bold)
    let str = NSAttributedString(string: num, attributes: [.font: font, .foregroundColor: NSColor.white])
    let sz = str.size()
    str.draw(at: CGPoint(x: center.x - sz.width / 2, y: center.y - sz.height / 2))
}

// =========================================================================
// 1. finder-context-menu.png — Finder Right-Click Menu + AI Handoff Overview
// =========================================================================
try renderCanvas(width: 1080, height: 600, fileName: "finder-context-menu.png") { w, h in
    // Soft wallpaper gradient
    let bgGrad = NSGradient(
        starting: NSColor(calibratedRed: 0.92, green: 0.95, blue: 0.99, alpha: 1),
        ending: NSColor(calibratedRed: 0.86, green: 0.91, blue: 0.98, alpha: 1)
    )!
    bgGrad.draw(in: CGRect(x: 0, y: 0, width: w, height: h), angle: -35)

    // Finder Window
    let win = CGRect(x: 42, y: 40, width: 996, height: 520)
    fillRoundedRect(win, radius: 16, color: .white, shadow: true, stroke: NSColor.black.withAlphaComponent(0.08))

    // Sidebar
    let sidebar = CGRect(x: win.minX, y: win.minY, width: 185, height: win.height)
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: win, xRadius: 16, yRadius: 16).addClip()
    NSColor(calibratedWhite: 0.965, alpha: 1).setFill()
    NSBezierPath(rect: sidebar).fill()
    NSColor(calibratedWhite: 0.90, alpha: 1).setFill()
    NSBezierPath(rect: CGRect(x: sidebar.maxX, y: win.minY, width: 1, height: win.height)).fill()
    // Toolbar separator
    NSBezierPath(rect: CGRect(x: sidebar.maxX, y: win.minY + 52, width: win.width - sidebar.width, height: 1)).fill()
    NSGraphicsContext.restoreGraphicsState()

    drawTrafficLights(x: win.minX + 18, y: win.minY + 20)
    drawText("Favorites", at: CGPoint(x: win.minX + 18, y: win.minY + 62), size: 11, weight: .semibold, color: .secondaryLabelColor)

    let sidebarItems: [(String, String, Bool)] = [
        ("desktopcomputer", "Desktop", false),
        ("doc", "Documents", false),
        ("folder.fill", "demo-app", true),
        ("externaldrive.connected.to.line.below", "NAS / Volumes/SSD", false)
    ]
    for (idx, item) in sidebarItems.enumerated() {
        let y = win.minY + 86 + CGFloat(idx) * 32
        if item.2 {
            fillRoundedRect(CGRect(x: win.minX + 10, y: y - 4, width: 165, height: 28), radius: 7, color: NSColor.systemBlue.withAlphaComponent(0.14))
        }
        drawSymbol(item.0, in: CGRect(x: win.minX + 18, y: y + 1, width: 18, height: 18), pointSize: 13, color: item.2 ? .systemBlue : .secondaryLabelColor)
        drawText(item.1, at: CGPoint(x: win.minX + 42, y: y + 2), size: 13, weight: item.2 ? .semibold : .regular, color: item.2 ? .systemBlue : .labelColor)
    }

    // Finder toolbar title
    drawText("demo-app  —  /Volumes/SSD/Projects/demo-app", at: CGPoint(x: sidebar.maxX + 20, y: win.minY + 17), size: 14, weight: .semibold, color: .labelColor)
    drawBadge("Local + SMB Ready", x: win.maxX - 154, y: win.minY + 15, bg: NSColor.systemGreen.withAlphaComponent(0.15), fg: NSColor(calibratedRed: 0.08, green: 0.56, blue: 0.24, alpha: 1))

    // File rows in background
    let files = [("swift", "App.swift"), ("doc.text", "README.md"), ("folder.fill", "Packages")]
    for (idx, f) in files.enumerated() {
        let y = win.minY + 72 + CGFloat(idx) * 34
        if idx == 0 {
            fillRoundedRect(CGRect(x: sidebar.maxX + 12, y: y - 4, width: 784, height: 30), radius: 7, color: NSColor.systemBlue.withAlphaComponent(0.12))
        }
        drawSymbol(f.0, in: CGRect(x: sidebar.maxX + 22, y: y + 2, width: 18, height: 18), pointSize: 14, color: idx == 2 ? .systemBlue : .secondaryLabelColor)
        drawText(f.1, at: CGPoint(x: sidebar.maxX + 48, y: y + 3), size: 13, weight: idx == 0 ? .medium : .regular, color: .labelColor)
    }

    // Primary Context Menu
    let m1 = CGRect(x: 268, y: 158, width: 256, height: 268)
    fillRoundedRect(m1, radius: 12, color: NSColor(calibratedWhite: 0.99, alpha: 0.98), shadow: true, stroke: NSColor.black.withAlphaComponent(0.12))

    let menu1Items: [(String, String, Bool, Bool)] = [
        ("doc.on.clipboard", "拷贝绝对路径", false, false),
        ("sparkles", "引用给 AI Agent", true, true),
        ("doc.badge.plus", "新建文件", false, true),
        ("terminal", "在此处打开", false, true),
        ("ellipsis.circle", "更多操作", false, true),
        ("gearshape", "FinderAgent 设置...", false, false)
    ]
    for (i, item) in menu1Items.enumerated() {
        let y = m1.minY + 12 + CGFloat(i) * 40
        if item.2 {
            fillRoundedRect(CGRect(x: m1.minX + 6, y: y - 3, width: m1.width - 12, height: 32), radius: 7, color: NSColor(calibratedRed: 0.14, green: 0.49, blue: 0.99, alpha: 1))
        }
        let fg: NSColor = item.2 ? .white : .labelColor
        drawSymbol(item.0, in: CGRect(x: m1.minX + 16, y: y + 3, width: 18, height: 18), pointSize: 14, color: item.2 ? .white : .systemBlue)
        drawText(item.1, at: CGPoint(x: m1.minX + 44, y: y + 4), size: 13.5, weight: item.2 ? .semibold : .regular, color: fg)
        if item.3 {
            drawSymbol("chevron.right", in: CGRect(x: m1.maxX - 28, y: y + 5, width: 14, height: 14), pointSize: 11, color: item.2 ? .white : .tertiaryLabelColor)
        }
    }

    // AI Agent Submenu
    let m2 = CGRect(x: m1.maxX + 6, y: 186, width: 320, height: 332)
    fillRoundedRect(m2, radius: 12, color: NSColor(calibratedWhite: 0.99, alpha: 0.98), shadow: true, stroke: NSColor.black.withAlphaComponent(0.12))

    let aiItems: [(String, String, Bool)] = [
        ("at", "拷贝 @路径 引用", false),
        ("doc.richtext", "拷贝 Markdown 上下文", false),
        ("sparkles", "发送到 Antigravity (Gemini)", true),
        ("terminal", "终端启动 Antigravity CLI (agy)", false),
        ("wand.and.stars", "终端启动 Gemini CLI", false),
        ("bubble.left.and.text.bubble.right", "终端启动 Claude Code (Anthropic)", false),
        ("app.badge", "发送到 Claude 桌面端", false),
        ("chevron.left.forwardslash.chevron.right", "终端启动 Codex CLI (OpenAI)", false),
        ("message", "发送到 ChatGPT 桌面端", false)
    ]
    for (i, item) in aiItems.enumerated() {
        let y = m2.minY + 10 + CGFloat(i) * 34
        if item.2 {
            fillRoundedRect(CGRect(x: m2.minX + 6, y: y - 2, width: m2.width - 12, height: 28), radius: 7, color: NSColor(calibratedRed: 0.14, green: 0.49, blue: 0.99, alpha: 1))
        }
        drawSymbol(item.0, in: CGRect(x: m2.minX + 16, y: y + 3, width: 16, height: 16), pointSize: 13, color: item.2 ? .white : .systemBlue)
        drawText(item.1, at: CGPoint(x: m2.minX + 42, y: y + 4), size: 13, weight: item.2 ? .semibold : .regular, color: item.2 ? .white : .labelColor)
    }

    // Bottom floating toast showing auto-pasted @path result
    let toast = CGRect(x: 268, y: 454, width: 256, height: 78)
    fillRoundedRect(toast, radius: 12, color: NSColor(calibratedRed: 0.11, green: 0.14, blue: 0.21, alpha: 0.96), shadow: true)
    drawText("Auto-Inserted into AI Chat:", at: CGPoint(x: toast.minX + 14, y: toast.minY + 12), size: 11, weight: .semibold, color: NSColor(calibratedRed: 0.55, green: 0.78, blue: 1.0, alpha: 1))
    drawText("@/Volumes/SSD/Projects/", at: CGPoint(x: toast.minX + 14, y: toast.minY + 32), size: 12, weight: .medium, color: .white, mono: true)
    drawText("demo-app/App.swift |", at: CGPoint(x: toast.minX + 14, y: toast.minY + 50), size: 12, weight: .medium, color: .white, mono: true)
}

// =========================================================================
// 2. settings-preview.png — FinderAgent Settings & Live Bilingual Toggle
// =========================================================================
try renderCanvas(width: 960, height: 580, fileName: "settings-preview.png") { w, h in
    let bgGrad = NSGradient(
        starting: NSColor(calibratedRed: 0.94, green: 0.94, blue: 0.98, alpha: 1),
        ending: NSColor(calibratedRed: 0.88, green: 0.92, blue: 0.98, alpha: 1)
    )!
    bgGrad.draw(in: CGRect(x: 0, y: 0, width: w, height: h), angle: -30)

    let win = CGRect(x: 70, y: 40, width: 820, height: 500)
    fillRoundedRect(win, radius: 16, color: NSColor(calibratedWhite: 0.97, alpha: 1), shadow: true, stroke: NSColor.black.withAlphaComponent(0.1))

    drawTrafficLights(x: win.minX + 18, y: win.minY + 18)
    drawText("FinderAgent Settings", at: CGPoint(x: win.midX - 70, y: win.minY + 15), size: 13, weight: .semibold, color: .secondaryLabelColor)

    // Header Row with Language Toggle
    let headerY = win.minY + 52
    drawSymbol("sparkles.rectangle.stack.fill", in: CGRect(x: win.minX + 24, y: headerY, width: 32, height: 32), pointSize: 26, color: .systemBlue)
    drawText("FinderAgent", at: CGPoint(x: win.minX + 66, y: headerY - 1), size: 17, weight: .bold, color: .labelColor)
    drawText("Finder 右键菜单与 AI Agent 投喂增强", at: CGPoint(x: win.minX + 66, y: headerY + 20), size: 12, color: .secondaryLabelColor)

    // Highlighted 中文 | EN segmented control
    let langBox = CGRect(x: win.maxX - 156, y: headerY + 2, width: 126, height: 28)
    fillRoundedRect(langBox, radius: 8, color: NSColor.black.withAlphaComponent(0.06), stroke: NSColor.systemBlue.withAlphaComponent(0.45), lineWidth: 1.5)
    fillRoundedRect(CGRect(x: langBox.minX + 3, y: langBox.minY + 3, width: 58, height: 22), radius: 6, color: .white, shadow: false)
    drawText("中文", at: CGPoint(x: langBox.minX + 18, y: langBox.minY + 6), size: 12, weight: .semibold, color: .labelColor)
    drawText("EN", at: CGPoint(x: langBox.minX + 82, y: langBox.minY + 6), size: 12, weight: .medium, color: .secondaryLabelColor)
    drawSymbol("globe", in: CGRect(x: langBox.minX - 26, y: langBox.minY + 5, width: 18, height: 18), pointSize: 14, color: .systemBlue)

    // Segmented Tabs
    let tabBar = CGRect(x: win.midX - 190, y: win.minY + 102, width: 380, height: 30)
    fillRoundedRect(tabBar, radius: 8, color: NSColor.black.withAlphaComponent(0.05))
    let tabs = ["通用", "AI Agents", "新建模板", "诊断"]
    for (i, t) in tabs.enumerated() {
        let tx = tabBar.minX + CGFloat(i) * 95
        if i == 1 {
            fillRoundedRect(CGRect(x: tx + 2, y: tabBar.minY + 2, width: 91, height: 26), radius: 6, color: .white)
        }
        drawText(t, at: CGPoint(x: tx + (i == 1 ? 16 : 26), y: tabBar.minY + 7), size: 12.5, weight: i == 1 ? .semibold : .regular, color: i == 1 ? .systemBlue : .labelColor)
    }

    // Content Card: AI Agents list
    let card = CGRect(x: win.minX + 24, y: win.minY + 148, width: win.width - 48, height: 326)
    fillRoundedRect(card, radius: 12, color: .white, stroke: NSColor.black.withAlphaComponent(0.08))

    drawText("右键可引用的 AI Agent 列表", at: CGPoint(x: card.minX + 18, y: card.minY + 14), size: 14, weight: .semibold)
    drawBadge("+ 新增 Agent", x: card.maxX - 114, y: card.minY + 12, bg: NSColor.systemBlue.withAlphaComponent(0.14), fg: .systemBlue)

    let rows: [(String, String, String, Bool)] = [
        ("sparkles", "发送到 Antigravity (Gemini)", "桌面端 App · 自动 ⌘V 粘贴 · Antigravity.app", true),
        ("bubble.left.and.text.bubble.right", "终端启动 Claude Code (Anthropic)", "终端启动 CLI Agent · claude", true),
        ("chevron.left.forwardslash.chevron.right", "终端启动 Codex CLI (OpenAI)", "终端启动 CLI Agent · codex", true),
        ("message", "发送到 ChatGPT 桌面端", "桌面端 App · 自动 ⌘V 粘贴 · ChatGPT.app", true),
        ("at", "拷贝 @路径 引用", "拷贝 @路径 引用 · 通用", true)
    ]

    for (i, r) in rows.enumerated() {
        let ry = card.minY + 52 + CGFloat(i) * 52
        if i > 0 {
            NSColor.black.withAlphaComponent(0.06).setFill()
            NSBezierPath(rect: CGRect(x: card.minX + 16, y: ry - 6, width: card.width - 32, height: 1)).fill()
        }
        // Checkbox
        fillRoundedRect(CGRect(x: card.minX + 18, y: ry + 8, width: 18, height: 18), radius: 5, color: .systemBlue)
        drawSymbol("checkmark", in: CGRect(x: card.minX + 21, y: ry + 11, width: 12, height: 12), pointSize: 10, weight: .bold, color: .white)

        drawSymbol(r.0, in: CGRect(x: card.minX + 48, y: ry + 7, width: 22, height: 22), pointSize: 16, color: .systemBlue)
        drawText(r.1, at: CGPoint(x: card.minX + 80, y: ry + 2), size: 13.5, weight: .semibold)
        drawText(r.2, at: CGPoint(x: card.minX + 80, y: ry + 21), size: 11.5, color: .secondaryLabelColor)

        drawBadge("已就绪", x: card.maxX - 156, y: ry + 7, bg: NSColor.systemGreen.withAlphaComponent(0.14), fg: NSColor(calibratedRed: 0.08, green: 0.56, blue: 0.24, alpha: 1))
        fillRoundedRect(CGRect(x: card.maxX - 80, y: ry + 6, width: 58, height: 24), radius: 6, color: NSColor.black.withAlphaComponent(0.05), stroke: NSColor.black.withAlphaComponent(0.1))
        drawText("编辑", at: CGPoint(x: card.maxX - 64, y: ry + 10), size: 12, weight: .medium)
    }
}

// =========================================================================
// 3. macos27-protection-override.png — macOS 27.3 Authorization Step Guide
// =========================================================================
try renderCanvas(width: 1080, height: 560, fileName: "macos27-protection-override.png") { w, h in
    let bgGrad = NSGradient(
        starting: NSColor(calibratedRed: 0.96, green: 0.95, blue: 0.93, alpha: 1),
        ending: NSColor(calibratedRed: 0.91, green: 0.93, blue: 0.97, alpha: 1)
    )!
    bgGrad.draw(in: CGRect(x: 0, y: 0, width: w, height: h), angle: -25)

    drawText("macOS 27.3 Auto-Paste Setup — System & App Protection Override", at: CGPoint(x: 42, y: 24), size: 19, weight: .bold, color: .labelColor)
    drawText("用于开启桌面端 AI 对话框（Antigravity / ChatGPT / Claude）自动 ⌘V 粘贴 @路径", at: CGPoint(x: 42, y: 50), size: 13, color: .secondaryLabelColor)

    // Left Card: FinderAgent Diagnostics
    let left = CGRect(x: 42, y: 92, width: 450, height: 420)
    fillRoundedRect(left, radius: 16, color: NSColor(calibratedWhite: 0.98, alpha: 1), shadow: true, stroke: NSColor.black.withAlphaComponent(0.1))
    drawTrafficLights(x: left.minX + 16, y: left.minY + 16)
    drawText("FinderAgent → 诊断 (Diagnostics)", at: CGPoint(x: left.minX + 92, y: left.minY + 14), size: 13, weight: .semibold, color: .secondaryLabelColor)

    let box1 = CGRect(x: left.minX + 20, y: left.minY + 56, width: left.width - 40, height: 96)
    fillRoundedRect(box1, radius: 10, color: .white, stroke: NSColor.black.withAlphaComponent(0.08))
    drawText("自动粘贴到 AI 对话框（辅助功能权限）", at: CGPoint(x: box1.minX + 14, y: box1.minY + 12), size: 12, weight: .semibold, color: .secondaryLabelColor)
    drawSymbol("exclamationmark.triangle.fill", in: CGRect(x: box1.minX + 14, y: box1.minY + 46, width: 18, height: 18), pointSize: 15, color: .systemOrange)
    drawText("未授权（需添加）", at: CGPoint(x: box1.minX + 38, y: box1.minY + 46), size: 13, weight: .medium, color: .systemOrange)
    let grantBtn = CGRect(x: box1.maxX - 150, y: box1.minY + 40, width: 136, height: 30)
    fillRoundedRect(grantBtn, radius: 8, color: NSColor(calibratedRed: 0.12, green: 0.48, blue: 0.98, alpha: 1))
    drawText("开启辅助功能", at: CGPoint(x: grantBtn.minX + 26, y: grantBtn.minY + 7), size: 13, weight: .semibold, color: .white)
    drawStepCircle("1", center: CGPoint(x: grantBtn.minX - 10, y: grantBtn.minY - 6))

    // Steps summary card on left
    let notes = CGRect(x: left.minX + 20, y: box1.maxY + 20, width: left.width - 40, height: 224)
    fillRoundedRect(notes, radius: 10, color: .white, stroke: NSColor.black.withAlphaComponent(0.08))
    drawText("3 步完成授权 / 3-Step Guide", at: CGPoint(x: notes.minX + 16, y: notes.minY + 14), size: 13.5, weight: .bold)

    let stepsText = [
        ("1", "点击「开启辅助功能 (Grant Accessibility)」", "自动跳转到 macOS 27.3 的 System & App Protection Override"),
        ("2", "点击页面最左下角的「+」按钮", "选择 /Applications/FinderAgent.app 并通过指纹/密码确认"),
        ("3", "确认 FinderAgent 权限已开启并返回点击「刷新」", "状态变为绿色后，右键引用即可自动 ⌘V 贴入 AI 输入框")
    ]
    for (i, st) in stepsText.enumerated() {
        let sy = notes.minY + 52 + CGFloat(i) * 56
        drawStepCircle(st.0, center: CGPoint(x: notes.minX + 26, y: sy + 14))
        drawText(st.1, at: CGPoint(x: notes.minX + 48, y: sy), size: 12.5, weight: .semibold)
        drawText(st.2, at: CGPoint(x: notes.minX + 48, y: sy + 19), size: 11, color: .secondaryLabelColor)
    }

    // Arrow between cards
    drawSymbol("arrow.right.circle.fill", in: CGRect(x: left.maxX + 18, y: 270, width: 36, height: 36), pointSize: 30, color: NSColor(calibratedRed: 0.12, green: 0.48, blue: 0.98, alpha: 1))

    // Right Card: macOS 27.3 System Settings — System & App Protection Override
    let right = CGRect(x: 564, y: 92, width: 474, height: 420)
    fillRoundedRect(right, radius: 16, color: NSColor(calibratedWhite: 0.97, alpha: 1), shadow: true, stroke: NSColor.black.withAlphaComponent(0.1))
    drawTrafficLights(x: right.minX + 16, y: right.minY + 16)
    drawText("System & App Protection Override", at: CGPoint(x: right.minX + 94, y: right.minY + 14), size: 14, weight: .bold)

    // Header info box
    let infoBox = CGRect(x: right.minX + 18, y: right.minY + 48, width: right.width - 36, height: 60)
    fillRoundedRect(infoBox, radius: 10, color: .white, stroke: NSColor.black.withAlphaComponent(0.07))
    drawSymbol("square.3.layers.3d.down.right", in: CGRect(x: infoBox.minX + 14, y: infoBox.minY + 14, width: 30, height: 30), pointSize: 22, color: .systemBlue)
    drawText("System & App Protection Override", at: CGPoint(x: infoBox.minX + 54, y: infoBox.minY + 10), size: 13, weight: .semibold)
    drawText("macOS 27.3 replaces Privacy & Security → Accessibility here", at: CGPoint(x: infoBox.minX + 54, y: infoBox.minY + 30), size: 11.5, color: .secondaryLabelColor)

    // App list
    let listBox = CGRect(x: right.minX + 18, y: infoBox.maxY + 14, width: right.width - 36, height: 224)
    fillRoundedRect(listBox, radius: 10, color: .white, stroke: NSColor.black.withAlphaComponent(0.07))

    let sysApps: [(String, String, Bool)] = [
        ("sparkles.rectangle.stack.fill", "FinderAgent", true),
        ("app.fill", "Antigravity", false),
        ("terminal.fill", "iTerm2 / Rex", false),
        ("wrench.and.screwdriver.fill", "Other Authorized Apps...", false)
    ]
    for (i, a) in sysApps.enumerated() {
        let ay = listBox.minY + 12 + CGFloat(i) * 52
        if a.2 {
            fillRoundedRect(CGRect(x: listBox.minX + 8, y: ay - 4, width: listBox.width - 16, height: 46), radius: 8, color: NSColor.systemBlue.withAlphaComponent(0.09), stroke: NSColor.systemBlue.withAlphaComponent(0.35))
        }
        drawSymbol(a.0, in: CGRect(x: listBox.minX + 18, y: ay + 6, width: 26, height: 26), pointSize: 18, color: a.2 ? .systemBlue : .secondaryLabelColor)
        drawText(a.1, at: CGPoint(x: listBox.minX + 54, y: ay + 3), size: 13.5, weight: a.2 ? .bold : .regular)
        drawText("Control your entire Mac and all apps", at: CGPoint(x: listBox.minX + 54, y: ay + 21), size: 11, color: a.2 ? NSColor(calibratedRed: 0.85, green: 0.22, blue: 0.20, alpha: 1) : .secondaryLabelColor)

        if a.2 {
            // Enabled toggle pill + Step 3 badge
            let pill = CGRect(x: listBox.maxX - 58, y: ay + 8, width: 38, height: 22)
            fillRoundedRect(pill, radius: 11, color: .systemBlue)
            NSColor.white.setFill()
            NSBezierPath(ovalIn: CGRect(x: pill.maxX - 19, y: pill.minY + 3, width: 16, height: 16)).fill()
            drawStepCircle("3", center: CGPoint(x: pill.minX - 18, y: pill.midY))
        }
    }

    // Bottom-left + / - bar with Step 2 callout!
    let plusBtn = CGRect(x: right.minX + 20, y: listBox.maxY + 16, width: 34, height: 28)
    fillRoundedRect(plusBtn, radius: 7, color: NSColor.systemBlue.withAlphaComponent(0.15), stroke: .systemBlue, lineWidth: 2)
    drawText("+", at: CGPoint(x: plusBtn.minX + 11, y: plusBtn.minY + 2), size: 18, weight: .bold, color: .systemBlue)

    let minusBtn = CGRect(x: plusBtn.maxX + 6, y: listBox.maxY + 16, width: 34, height: 28)
    fillRoundedRect(minusBtn, radius: 7, color: NSColor.black.withAlphaComponent(0.05), stroke: NSColor.black.withAlphaComponent(0.12))
    drawText("−", at: CGPoint(x: minusBtn.minX + 11, y: minusBtn.minY + 2), size: 18, weight: .medium, color: .secondaryLabelColor)

    drawStepCircle("2", center: CGPoint(x: minusBtn.maxX + 24, y: plusBtn.midY))
    drawText("Click '+' → Choose /Applications/FinderAgent.app", at: CGPoint(x: minusBtn.maxX + 44, y: plusBtn.minY + 6), size: 12.5, weight: .semibold, color: .systemBlue)
}
