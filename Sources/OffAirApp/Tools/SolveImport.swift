import AppKit
import UniformTypeIdentifiers

/// Read the pasteboard once on the main thread. Decode files, render PDFs and split text off it.
struct SolveImport: Sendable {
    enum Source: Sendable {
        case file(URL), text(String), image(Data), pdf(Data)
    }

    // The queue lives entirely in memory. Stop at either limit and tell the user what happened.
    static let maxItems = 500
    static let maxBytes = 160 * 1024 * 1024
    private let splitQuestions: Bool
    private let capacity: Int
    private var bytesLeft: Int
    private(set) var inputs: [SolveItem.Input] = []
    private(set) var skipped = 0
    private(set) var full = false

    init(existing: [SolveItem], splitQuestions: Bool = true) {
        self.splitQuestions = splitQuestions
        capacity = Self.maxItems - existing.count
        bytesLeft = existing.reduce(Self.maxBytes) { $0 - $1.input.byteCount }
    }

    @MainActor
    static func sources(from board: NSPasteboard) -> [Source] {
        // Finder also supplies a file icon and a path. Neither is a question.
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !files.isEmpty { return files.map(Source.file) }
        let images = (board.pasteboardItems ?? []).compactMap { item -> Source? in
            if let data = item.data(forType: .png) ?? item.data(forType: .tiff) { return .image(data) }
            if let data = item.data(forType: .pdf) { return .pdf(data) }
            return nil
        }
        if !images.isEmpty { return images }
        if let text = board.string(forType: .string) { return [.text(text)] }
        if let images = board.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage] {
            return images.compactMap { $0.tiffRepresentation.map(Source.image) }
        }
        return []
    }

    /// A numbered question keeps its continuation lines and choices. Otherwise a blank line
    /// separates multiline questions, and a simple list has one question on each line.
    static func split(_ text: String) -> [String] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let numbered = #"^(?:第\s*\d+\s*[题題問]|[Qq]\s*\d+\b|[（(]\d+[）)]|\d+(?:[.．](?!\d)|[、:：)）]))"#
        let choice = #"^(?:[（(]?[A-Ha-hＡ-Ｈ][.．、:：)）]|\[[ xX]?\]|[○●□☐])"#
        let starts = lines.indices.filter { lines[$0].range(of: numbered, options: .regularExpression) != nil }
        if starts.first == 0 {
            return zip(starts, starts.dropFirst() + [lines.count]).map { lower, upper in
                lines[lower..<upper].filter { !$0.isEmpty }.joined(separator: "\n")
            }
        }
        if lines.contains("") || lines.contains(where: { $0.range(of: choice, options: .regularExpression) != nil }) {
            return lines.split(whereSeparator: \.isEmpty).map { $0.joined(separator: "\n") }
        }
        return lines
    }

    mutating func add(_ input: SolveItem.Input) {
        guard inputs.count < capacity, input.byteCount <= bytesLeft else { full = true; return }
        bytesLeft -= input.byteCount
        inputs.append(input)
    }

    mutating func read(_ sources: [Source]) async {
        for source in sources {
            guard !Task.isCancelled, !full else { break }
            autoreleasepool {
                switch source {
                case .text(let text): addText(text)
                case .image(let data): addImage(QuestionImage.normalized(from: data), name: Strings.batchClipboard)
                case .pdf(let data):
                    addPDF(CGDataProvider(data: data as CFData).flatMap { CGPDFDocument($0) }, name: "PDF")
                case .file(let url):
                    let type = UTType(filenameExtension: url.pathExtension)
                    if type?.conforms(to: .pdf) == true {
                        addPDF(CGPDFDocument(url as CFURL), name: url.lastPathComponent)
                    } else if type?.conforms(to: .plainText) == true {
                        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
                              data.count <= 4_500_000, let text = String(data: data, encoding: .utf8) else {
                            skipped += 1
                            return
                        }
                        addText(text)
                    } else {
                        addImage(QuestionImage.load(from: url), name: url.lastPathComponent)
                    }
                }
            }
        }
    }

    private mutating func addText(_ text: String) {
        let source = text.trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff}"))
        if !splitQuestions {
            if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { skipped += 1 }
            else { add(.text(source)) }
            return
        }
        let questions = Self.split(source)
        if questions.isEmpty { skipped += 1 }
        for question in questions {
            guard !full, !Task.isCancelled else { return }
            add(.text(question))
        }
    }

    private mutating func addImage(_ image: QuestionImage?, name: String) {
        guard let image else { skipped += 1; return }
        add(.picture(image, name: name))
    }

    private mutating func addPDF(_ document: CGPDFDocument?, name: String) {
        guard let document, document.isUnlocked, document.numberOfPages > 0 else { skipped += 1; return }
        for number in 1...document.numberOfPages {
            guard !full, !Task.isCancelled else { return }
            let picture = autoreleasepool { document.page(at: number).flatMap(Self.render) }
            addImage(picture, name: "\(name) · \(number)")
        }
    }

    private static func render(_ page: CGPDFPage) -> QuestionImage? {
        let box = page.getBoxRect(.cropBox)
        guard !box.isEmpty, box.width.isFinite, box.height.isFinite else { return nil }
        let scale = CGFloat(QuestionImage.maxPixels) / max(box.width, box.height)
        let rotated = page.rotationAngle % 180 != 0
        let width = (rotated ? box.height : box.width) * scale
        let height = (rotated ? box.width : box.height) * scale
        guard width >= 1, height >= 1, width.isFinite, height.isFinite,
              let context = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: context.width, height: context.height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(rect)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: rect, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        guard let image = context.makeImage() else { return nil }
        return QuestionImage.jpeg(image)
    }
}
