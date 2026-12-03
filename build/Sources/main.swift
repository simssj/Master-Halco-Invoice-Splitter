import Cocoa
import PDFKit

// MARK: - Splitting logic

enum SplitError: LocalizedError {
    case cannotOpen
    case noInvoicesFound
    
    var errorDescription: String? {
        switch self {
        case .cannotOpen: return "Couldn't open that PDF."
        case .noInvoicesFound: return "No invoices found (looked for \"Page 1 of N\" markers)."
        }
    }
}

struct SplitResult {
    let folderURL: URL
    let invoiceCount: Int
    let warnings: [String]
}

func firstMatch(_ pattern: String, in text: String) -> [String]? {
    guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    guard let m = re.firstMatch(in: text, options: [], range: range) else { return nil }
    return (1..<m.numberOfRanges).compactMap { i in
        Range(m.range(at: i), in: text).map { String(text[$0]) }
    }
}

func splitInvoices(pdfURL: URL) throws -> SplitResult {
    guard let doc = PDFDocument(url: pdfURL) else { throw SplitError.cannotOpen }

    struct Group {
        var invoice: String?
        var pages: [Int] = []
        var expected: Int?
    }
    var groups: [Group] = []
    var warnings: [String] = []

    for i in 0..<doc.pageCount {
        let text = doc.page(at: i)?.string ?? ""

        // "Page 1 of 4" starts a new invoice; later pages continue it.
        let pageInfo = firstMatch(#"Page\s+(\d+)\s+of\s+(\d+)"#, in: text)
        let pageNum = pageInfo.flatMap { Int($0[0]) }
        let pageTotal = pageInfo.flatMap { Int($0[1]) }
        let invoiceNum = firstMatch(#"(?:SUMMARY\s+)?INVOICE\s*(?:No\.?|#|Number)?\s*:?\s*(\d{9})"#, in: text)?.first

        if pageNum == 1 || groups.isEmpty {
            groups.append(Group(invoice: invoiceNum, pages: [i], expected: pageTotal))
        } else {
            groups[groups.count - 1].pages.append(i)
            if groups[groups.count - 1].invoice == nil { groups[groups.count - 1].invoice = invoiceNum }
        }
    }

    guard !groups.isEmpty else { throw SplitError.noInvoicesFound }

    let baseName = pdfURL.deletingPathExtension().lastPathComponent
    let dir = pdfURL.deletingLastPathComponent()
    var workDir = dir.appendingPathComponent("\(baseName) - invoices")
    var k = 2
    while FileManager.default.fileExists(atPath: workDir.path) {
        workDir = dir.appendingPathComponent("\(baseName) - invoices \(k)")
        k += 1
    }
    try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

    var usedNames = Set<String>()
    for g in groups {
        let first = (g.pages.first ?? 0) + 1
        let last = (g.pages.last ?? 0) + 1
        var name = g.invoice.map { "Invoice_\($0)" } ?? "Invoice_pages_\(first)-\(last)"
        if g.invoice == nil { warnings.append("Pages \(first)–\(last): couldn't read an invoice number.") }
        if let exp = g.expected, exp != g.pages.count {
            warnings.append("\(name): expected \(exp) pages but found \(g.pages.count).")
        }
        var unique = name
        var n = 2
        while usedNames.contains(unique) { unique = "\(name)_\(n)"; n += 1 }
        name = unique
        usedNames.insert(name)

        let out = PDFDocument()
        for (idx, p) in g.pages.enumerated() {
            if let page = doc.page(at: p)?.copy() as? PDFPage {
                out.insert(page, at: idx)
            }
        }
        out.write(to: workDir.appendingPathComponent("\(name).pdf"))
    }

    return SplitResult(folderURL: workDir, invoiceCount: groups.count, warnings: warnings)
}

// MARK: - UI

final class DropView: NSView {
    var onDrop: (([URL]) -> Void)?
    private let label = NSTextField(wrappingLabelWithString: "Drop a PDF of invoices here")
    private let border = CAShapeLayer()
    private var highlighted = false { didSet { refreshColors() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        registerForDraggedTypes([.fileURL])

        border.fillColor = nil
        border.lineWidth = 2
        border.lineDashPattern = [8, 6]
        layer?.addSublayer(border)

        label.font = .systemFont(ofSize: 16, weight: .medium)
        label.alignment = .center
        label.isSelectable = false
        label.drawsBackground = false
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 32),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -32),
        ])
        refreshColors()
    }
    required init?(coder: NSCoder) { fatalError() }

    func setStatus(_ text: String) { label.stringValue = text }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() { refreshColors() }

    override func viewDidChangeEffectiveAppearance() { refreshColors() }

    override func layout() {
        super.layout()
        // Layer geometry changes should not animate (avoids shimmer while resizing).
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        border.frame = bounds
        border.path = CGPath(roundedRect: bounds.insetBy(dx: 16, dy: 16),
                             cornerWidth: 14, cornerHeight: 14, transform: nil)
        CATransaction.commit()
    }

    private func refreshColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            border.strokeColor = (highlighted ? NSColor.controlAccentColor
                                              : NSColor.tertiaryLabelColor).cgColor
            border.fillColor = highlighted
                ? NSColor.controlAccentColor.withAlphaComponent(0.08).cgColor : nil
            CATransaction.commit()
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        highlighted = true
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { highlighted = false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        highlighted = false
        let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let pdfs = urls.filter { $0.pathExtension.lowercased() == "pdf" }
        guard !pdfs.isEmpty else { return false }
        onDrop?(pdfs)
        return true
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var dropView: DropView!
    private var busy = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        ensureWindow()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // Files dropped on the Dock icon or opened via "Open With".
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        ensureWindow()
        process(filenames.map { URL(fileURLWithPath: $0) }.filter { $0.pathExtension.lowercased() == "pdf" })
        sender.reply(toOpenOrPrint: .success)
    }

    func ensureWindow() {
        if window != nil { window.makeKeyAndOrderFront(nil); return }
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 280),
                          styleMask: [.titled, .closable, .miniaturizable],
                          backing: .buffered, defer: false)
        window.title = "Master Halco Invoice Splitter"
        window.isOpaque = true
        window.backgroundColor = .windowBackgroundColor
        window.center()
        dropView = DropView(frame: NSRect(x: 0, y: 0, width: 440, height: 280))
        dropView.onDrop = { [weak self] urls in self?.process(urls) }
        window.contentView = dropView
        window.makeKeyAndOrderFront(nil)
    }

    func process(_ urls: [URL]) {
        guard !urls.isEmpty, !busy else { return }
        busy = true
        dropView.setStatus("Splitting…")
        DispatchQueue.global(qos: .userInitiated).async {
            var lines: [String] = []
            var folders: [URL] = []
            for url in urls {
                do {
                    let r = try splitInvoices(pdfURL: url)
                    folders.append(r.folderURL)
                    var line = "\(url.lastPathComponent): \(r.invoiceCount) invoice\(r.invoiceCount == 1 ? "" : "s") → \(r.folderURL.lastPathComponent)"
                    if !r.warnings.isEmpty { line += "\n⚠️ " + r.warnings.joined(separator: "\n⚠️ ") }
                    lines.append(line)
                } catch {
                    lines.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
            }
            DispatchQueue.main.async {
                self.busy = false
                self.dropView.setStatus("Done!\n\n" + lines.joined(separator: "\n\n") + "\n\nDrop another PDF to continue.")
                if !folders.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(folders) }
            }
        }
    }

    func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Master Halco Invoice Splitter", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
