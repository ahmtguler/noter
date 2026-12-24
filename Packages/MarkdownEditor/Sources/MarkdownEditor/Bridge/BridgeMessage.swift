import Foundation

/// An inbound message plus the document it refers to. See `DocumentSession`.
struct InboundEnvelope: Decodable {
    let message: InboundMessage
    let generation: Int?

    private enum CodingKeys: String, CodingKey {
        case generation
    }

    init(from decoder: Decoder) throws {
        message = try InboundMessage(from: decoder)
        // Lenient: a malformed number shouldn't cost the user their edit.
        let container = try decoder.container(keyedBy: CodingKeys.self)
        generation = try? container.decodeIfPresent(Int.self, forKey: .generation)
    }
}

/// Messages the JS layer can send to Swift. Decoded from the `kind` field.
enum InboundMessage: Decodable {
    case ready
    case textChanged(text: String)
    case selectionChanged(styles: Set<MarkdownStyle>)
    case logging(level: String, message: String)
    case openURL(url: String)
    /// Hover landed on an existing link long enough to show the inspect
    /// popover (Copy / Edit). `range` is the doc range of the entire link
    /// (`[text](url)`); `rect` is the bounds of the visible text in
    /// WKWebView coords.
    case linkInspect(payload: LinkInspectPayload)
    /// User pressed the Link toolbar button with a non-empty selection.
    /// `range` is the selection in the doc; `rect` is the selection's bounds
    /// in WKWebView coords (so the popover can anchor there).
    case linkCreateRequest(payload: LinkCreatePayload)

    enum CodingKeys: String, CodingKey {
        case kind
        case text
        case styles
        case level
        case message
        case url
        case from
        case to
        case rect
    }

    /// Whether the message describes the open document, and so means nothing
    /// once that document has been replaced.
    var concernsDocument: Bool {
        switch self {
        case .textChanged, .selectionChanged, .linkInspect, .linkCreateRequest: true
        case .ready, .logging, .openURL: false
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case "ready":
            self = .ready
        case "textChanged":
            self = try .textChanged(text: container.decode(String.self, forKey: .text))
        case "selectionChanged":
            // Decoded leniently. Decoding straight into Set<MarkdownStyle>
            // makes one unrecognised string throw and drop the whole message,
            // so if the JS STYLE_NAMES list ever gains a style the Swift enum
            // doesn't have, the entire toolbar would stop updating rather than
            // one button — and the only symptom would be NSLog spam. Unknown
            // names are skipped instead.
            let names = try container.decode([String].self, forKey: .styles)
            self = .selectionChanged(styles: Set(names.compactMap(MarkdownStyle.init(rawValue:))))
        case "log":
            self = try .logging(
                level: container.decode(String.self, forKey: .level),
                message: container.decode(String.self, forKey: .message)
            )
        case "openURL":
            self = try .openURL(url: container.decode(String.self, forKey: .url))
        case "linkInspect":
            self = try .linkInspect(payload: LinkInspectPayload(from: decoder))
        case "linkCreateRequest":
            self = try .linkCreateRequest(payload: LinkCreatePayload(from: decoder))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .kind,
                in: container,
                debugDescription: "Unknown message kind \(kind)"
            )
        }
    }
}

struct ViewportRect: Decodable, Equatable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

struct LinkInspectPayload: Decodable, Equatable {
    let url: String
    let from: Int
    let to: Int
    let rect: ViewportRect
}

struct LinkCreatePayload: Decodable, Equatable {
    let from: Int
    let to: Int
    let rect: ViewportRect
}

/// Messages Swift sends to JS. Encoded as JSON and applied via `evaluateJavaScript`.
enum OutboundMessage {
    /// Loads a document. `generation` comes back with every message about it.
    case setText(String, generation: Int)
    case applyConfig(EditorConfiguration)
    case execute(command: BridgeCommand, arg: String?)
    /// Force the web content's CSS cursor to the default arrow (or restore it).
    /// Used when an app overlay covers the editor so the WKWebView stops
    /// asserting its I-beam and fighting the overlay's cursor.
    case setCursorSuppressed(Bool)

    func javascript() -> String {
        switch self {
        case let .setText(text, generation):
            return "window.bridge.setText(\(jsString(text)), \(generation))"
        case let .applyConfig(config):
            let json = (try? JSONEncoder().encode(config)) ?? Data()
            let raw = String(data: json, encoding: .utf8) ?? "{}"
            return "window.bridge.applyConfig(\(raw))"
        case let .execute(command, arg):
            let argLiteral = arg.map { jsString($0) } ?? "null"
            return "window.bridge.exec(\(jsString(command.rawValue)), \(argLiteral))"
        case let .setCursorSuppressed(suppressed):
            return "window.bridge.setCursorSuppressed(\(suppressed))"
        }
    }

    /// Encodes a String as a JSON string literal so it survives `evaluateJavaScript`.
    private func jsString(_ value: String) -> String {
        let data = (try? JSONEncoder().encode(value)) ?? Data("\"\"".utf8)
        return String(data: data, encoding: .utf8) ?? "\"\""
    }
}

/// Command names known by the JS side. Strings keep the wire-format stable
/// across builds; renames in Swift don't accidentally break the bridge.
enum BridgeCommand: String {
    case bold
    case italic
    case underline
    case strikethrough
    case code
    case codeBlock
    case heading
    case bulletList
    case numberedList
    case todo
    case quote
    case link
    case focus
    /// Apply / replace a link on a doc range. `arg` is JSON
    /// `{"from": Int, "to": Int, "url": String}`.
    case linkApply
    /// Remove a link, leaving the text in place. `arg` is JSON
    /// `{"from": Int, "to": Int}` covering the existing link.
    case linkRemove
}
