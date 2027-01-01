import AppKit
import ApplicationServices
import UndertoneCore

/// Names in the code on screen, such as `fetchUserProfile`. Read when a dictation into a code editor or an AI app
/// starts, and forgotten when it ends. Nothing of it is saved.
enum ScreenNames {
    /// Electron apps, which the Claude app and most new editors are, hide their text until another app asks for it.
    /// It takes them a moment, so this happens when the recording starts.
    static func askToShare(_ app: NSRunningApplication?) {
        guard let app, let bundle = app.bundleURL,
            FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path)
        else { return }
        let e = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 0.1)
        AXUIElementSetAttributeValue(e, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    /// Title of the front window and the file in it.
    static func window(of pid: pid_t) -> (title: String, document: String) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        guard let window: AXUIElement = Focus.copy(app, kAXFocusedWindowAttribute) else { return ("", "") }
        return (Focus.copy(window, kAXTitleAttribute) ?? "", Focus.copy(window, kAXDocumentAttribute) ?? "")
    }

    /// Takes up to `seconds`, so not for the main thread.
    static func read(_ pid: pid_t, seconds: Double = 0.6) -> [String] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        guard let window: AXUIElement = Focus.copy(app, kAXFocusedWindowAttribute) else { return [] }
        let seen = CodeNames.find(in: visibleText(of: window, until: Date().addingTimeInterval(seconds)))
        // VS Code and its relatives draw their text where nobody can read it, but name the file.
        let file = openFile(window).flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map { CodeNames.find(in: $0) } ?? []
        return Array((seen + file.filter { !seen.contains($0) }).prefix(60))
    }

    private static let attributes = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXValueAttribute, kAXChildrenAttribute]

    private static func visibleText(of window: AXUIElement, until end: Date) -> String {
        var text = "", screen = CGRect.null
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth < 70, text.utf8.count < 200_000, Date() < end else { return }
            var out: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(e, attributes as CFArray, [], &out) == .success, let v = out as? [AnyObject], v.count == 5 else { return }
            var at = CGPoint.zero, size = CGSize.zero
            if CFGetTypeID(v[1]) == AXValueGetTypeID(), CFGetTypeID(v[2]) == AXValueGetTypeID() {
                AXValueGetValue(v[1] as! AXValue, .cgPoint, &at)
                AXValueGetValue(v[2] as! AXValue, .cgSize, &size)
            }
            let frame = CGRect(origin: at, size: size)
            if screen.isNull { screen = frame }
            // Scrolled out of view. Groups without a size of their own may still hold something.
            if size.width > 0, size.height > 0, !frame.intersects(screen) { return }
            switch v[0] as? String {
            case kAXStaticTextRole: text += (v[3] as? String ?? "") + "\n"
            case kAXTextAreaRole: text += (visiblePart(of: e) ?? String((v[3] as? String ?? "").prefix(20_000))) + "\n"
            default: break
            }
            for c in v[4] as? [AXUIElement] ?? [] { walk(c, depth + 1) }
        }
        walk(window, 0)
        return text
    }

    /// Xcode and Terminal hold the whole file or session, and say which part shows.
    private static func visiblePart(of e: AXUIElement) -> String? {
        guard let range: AXValue = Focus.copy(e, kAXVisibleCharacterRangeAttribute) else { return nil }
        var r = CFRange()
        guard AXValueGetValue(range, .cfRange, &r), r.length > 0, r.length < 50_000 else { return nil }
        return Focus.string(e, r)
    }

    private static let source: Set<String> = [
        "swift", "ts", "tsx", "js", "jsx", "mjs", "vue", "svelte", "py", "rb", "go", "rs", "java", "kt", "kts", "scala", "c", "h", "cc", "cpp", "hpp", "m",
        "mm", "cs", "ml", "mli", "hs", "ex", "exs", "erl", "clj", "php", "lua", "dart", "r", "jl", "sql", "sh", "zig", "css", "scss", "html", "ipynb",
    ]

    private static func openFile(_ window: AXUIElement) -> URL? {
        guard let path: String = Focus.copy(window, kAXDocumentAttribute), let named = URL(string: path), named.isFileURL else { return nil }
        let url = named.resolvingSymlinksInPath(), home = NSHomeDirectory()
        // Only source code, and only where macOS does not ask the user for permission.
        guard source.contains(url.pathExtension.lowercased()),
            !["\(home)/Desktop/", "\(home)/Documents/", "\(home)/Downloads/", "\(home)/Library/", "/Volumes/"].contains(where: url.path.hasPrefix),
            let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 1 << 20
        else { return nil }
        return url
    }
}
