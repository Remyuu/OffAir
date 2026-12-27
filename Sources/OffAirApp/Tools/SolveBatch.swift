import Foundation
import OffAirKit

/// One row represents a text question, a picture or a page. Only its contents go to the service.
struct SolveItem: Sendable {
    enum Input: Sendable {
        case text(String)
        case picture(QuestionImage, name: String)
        case group([QuestionImage], name: String)

        var images: [QuestionImage] {
            switch self {
            case .text: return []
            case .picture(let image, _): return [image]
            case .group(let images, _): return images
            }
        }

        var title: String {
            switch self {
            case .text(let text): return text
            case .picture(_, let name), .group(_, let name): return name
            }
        }

        var byteCount: Int {
            switch self {
            case .text(let text): return text.utf8.count
            case .picture(let picture, _): return picture.data.count
            case .group(let images, _): return images.reduce(0) { $0 + $1.data.count }
            }
        }
    }

    enum State: Sendable {
        case waiting, answering, complete, stopped, failed, refused, truncated

        var label: String {
            switch self {
            case .waiting: return Strings.batchWaiting
            case .answering: return Strings.batchAnswering
            case .complete: return Strings.batchComplete
            case .stopped: return Strings.batchStopped
            case .failed: return Strings.batchFailed
            case .refused: return Strings.batchRefused
            case .truncated: return Strings.batchTruncated
            }
        }

        var needsReview: Bool { self == .failed || self == .truncated || self == .refused }
    }

    let id = UUID()
    let input: Input
    var state = State.waiting
    var answer = ""
    var notice = ""
    var taskName = ""
    var model: String?

    mutating func start() {
        state = .answering
        answer = ""
        notice = ""
    }

    mutating func finish(_ reason: AIFinish.Reason) {
        switch reason {
        case .complete:
            if answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                fail(Strings.batchEmptyAnswer)
            } else {
                state = .complete
            }
        case .refused:
            answer = ""
            state = .refused
            notice = Strings.aiRefused
        case .lengthLimit:
            state = .truncated
            notice = Strings.aiCutOff
        }
    }

    mutating func fail(_ message: String) {
        answer = ""
        state = .failed
        notice = message
    }
}

/// Pending and failed rows are only scheduled by an explicit run or a new import.
struct SolveBatch {
    var items: [SolveItem] = []

    var pending: [Int] {
        items.indices.filter { items[$0].state == .waiting || items[$0].state == .stopped }
    }

    var failed: [Int] {
        items.indices.filter { items[$0].state == .failed || items[$0].state == .truncated }
    }

    /// Credentials and rate limits apply to the whole batch. A bad picture only affects its own row.
    static func shouldPause(after error: Error) -> Bool {
        guard let error = error as? AIError else { return false }
        switch error {
        case .notDeclared, .noProvider, .missingKey, .unreadableKey, .rejectedKey, .rateLimited, .overloaded:
            return true
        case .invalidRequest, .network, .service, .interrupted:
            return false
        }
    }

    /// Keep the original numbering, including a marker for every missing or incomplete answer.
    var answerKey: String {
        items.enumerated().map { index, item in
            let label = item.state == .complete ? "" : "[\(item.state.label)] "
            return "\(index + 1). " + label + item.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        }.joined(separator: "\n")
    }

    /// UTF-8 with a BOM for spreadsheet apps. Treat prompts and model output as data, including
    /// quoted strings, embedded newlines and cells that could otherwise be interpreted as formulas.
    var csv: Data {
        func field(_ value: String) -> String {
            let first = value.drop(while: { $0.isWhitespace }).first
            let prefix = first.map { "=+-@".contains($0) } == true ? "'" : ""
            return "\"" + prefix + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        var lines = [Strings.batchColumns.map(field).joined(separator: ",")]
        for (i, item) in items.enumerated() {
            let values = [String(i + 1), item.input.title, item.taskName, item.state.label, item.answer, item.notice]
            lines.append(values.map(field).joined(separator: ","))
        }
        return Data(("\u{feff}" + lines.joined(separator: "\r\n") + "\r\n").utf8)
    }
}
