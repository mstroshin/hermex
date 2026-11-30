import Foundation

enum NativeMessageDocument {
    static let language = "hermes-ui"
    static let platformHint = """
        Use Markdown for ordinary replies. When a card, comparison table or input form would help, \
        include a fenced `hermes-ui` JSON block. Example:
        ```hermes-ui
        {"version":1,"blocks":[
          {"type":"card","title":"Visit","body":"Friday morning","image":{"src":"/workspace/photos/harbor.jpg","alt":"Boats moored in the harbor"},"layout":"imageLeading","facts":[{"label":"City","value":"Montevideo"}]},
          {"type":"table","title":"Routes","columns":["Route","Time"],"rows":[["A","20 min"],["B","35 min"]]},
          {"type":"form","title":"Trip details","fields":[{"id":"city","label":"City","type":"text","required":true},{"id":"guests","label":"Guests","type":"number"},{"id":"route","label":"Route","type":"choice","options":["A","B"]}],"submit":"Review answers"}
        ]}
        ```
        Include only the components you need, with labels in the user's language. A card needs body, facts or image. \
        For a photo, use a real HTTPS image URL or an absolute path to a raster image on the Hermes host, plus descriptive alt text. \
        To find a photo online, use the available tools to get a direct image URL. Use only images you found or created. \
        Choose imageTop (default), imageLeading, imageTrailing or imageBottom to place it relative to the text. \
        Table rows have one string per column. Form fields have unique ASCII identifiers. Reviewing a form \
        prepares an editable reply in the composer. The user presses Send. Components contain display data only. \
        Never use them for scripts, tool calls or URL actions. Use up to 8 blocks, 12 facts, 6 columns, 24 rows, 8 fields and 12 choices. \
        Keep a fence within 32 KiB. Unsupported blocks appear as code.
        """

    private struct Envelope: Decodable {
        let version: Int
        let blocks: [NativeMessageBlock]
    }

    static func decode(_ json: String) -> [NativeMessageBlock]? {
        guard json.utf8.count <= 32 * 1024,
              let document = try? JSONDecoder().decode(Envelope.self, from: Data(json.utf8)),
              document.version == 1, (1...8).contains(document.blocks.count),
              document.blocks.allSatisfy(\.isValid) else { return nil }
        return document.blocks
    }
}

enum NativeMessageBlock: Hashable, Decodable, Sendable {
    case card(NativeMessageCard)
    case table(NativeMessageTable)
    case form(NativeMessageForm)

    private enum CodingKeys: String, CodingKey { case type }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .type) {
        case "card": self = .card(try NativeMessageCard(from: decoder))
        case "table": self = .table(try NativeMessageTable(from: decoder))
        case "form": self = .form(try NativeMessageForm(from: decoder))
        default: throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown message component")
        }
    }

    fileprivate var isValid: Bool {
        switch self {
        case let .card(card):
            let facts = card.facts ?? []
            return card.title.isComponentLabel && (card.body != nil || !facts.isEmpty || card.image != nil)
                && (card.body.map { $0.isComponentText(limit: 2_000) } ?? true)
                && (card.image?.isValid ?? true)
                && facts.count <= 12 && facts.allSatisfy { $0.label.isComponentLabel && $0.value.isComponentText(limit: 400) }
        case let .table(table):
            return table.title.isComponentLabel && (1...6).contains(table.columns.count)
                && table.columns.allSatisfy(\.isComponentLabel) && (1...24).contains(table.rows.count)
                && table.rows.allSatisfy { row in row.count == table.columns.count && row.allSatisfy { $0.count <= 400 } }
        case let .form(form):
            return form.title.isComponentLabel && (1...8).contains(form.fields.count)
                && (form.submit.map { $0.isComponentLabel && $0.count <= 80 } ?? true)
                && Set(form.fields.map(\.id)).count == form.fields.count && form.fields.allSatisfy(\.isValid)
        }
    }
}

private extension String {
    var isComponentLabel: Bool {
        isComponentText(limit: 120) && rangeOfCharacter(from: .controlCharacters) == nil
    }

    func isComponentText(limit: Int) -> Bool {
        count <= limit && !trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct NativeMessageCard: Decodable, Hashable, Sendable {
    struct Fact: Decodable, Hashable, Sendable {
        let label: String
        let value: String
    }

    struct Image: Decodable, Hashable, Sendable {
        let src: String
        let alt: String

        var reference: TranscriptMediaReference {
            TranscriptMediaReference(rawReference: src, altText: alt)
        }

        fileprivate var isValid: Bool {
            guard alt.isComponentText(limit: 512), alt.rangeOfCharacter(from: .controlCharacters) == nil,
                  src.utf8.count <= 4_096, src == src.trimmingCharacters(in: .whitespacesAndNewlines),
                  src.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
            if BotAttachmentUpload.isHostAbsolute(src) {
                let parts = src.split { $0 == "/" || $0 == "\\" }
                return !src.hasPrefix("//") && !src.hasSuffix("/") && !src.hasSuffix("\\")
                    && !parts.contains(".") && !parts.contains("..") && reference.isRasterImageCandidate
            }
            guard let components = URLComponents(string: src, encodingInvalidCharacters: false),
                  components.scheme?.lowercased() == "https", let host = components.encodedHost, !host.isEmpty,
                  !host.contains("%"), components.user == nil, components.password == nil,
                  let decoded = src.removingPercentEncoding, decoded.rangeOfCharacter(from: .controlCharacters) == nil,
                  let hostEnd = components.rangeOfHost?.upperBound else { return false }
            if src[hostEnd...].hasPrefix(":") {
                guard let port = components.port, (1...65_535).contains(port) else { return false }
            }
            return true
        }
    }

    enum Layout: String, Decodable, Sendable {
        case imageTop, imageLeading, imageTrailing, imageBottom
    }

    let title: String
    let body: String?
    let facts: [Fact]?
    let image: Image?
    private let imageLayout: Layout?
    var layout: Layout { imageLayout ?? .imageTop }

    private enum CodingKeys: String, CodingKey {
        case title, body, facts, image
        case imageLayout = "layout"
    }
}

struct NativeMessageTable: Decodable, Hashable, Sendable {
    let title: String
    let columns: [String]
    let rows: [[String]]
}

struct NativeMessageForm: Decodable, Hashable, Sendable {
    struct Field: Decodable, Hashable, Sendable {
        enum Kind: String, Decodable, Sendable { case text, number, choice }

        let id: String
        let label: String
        let type: Kind
        let required: Bool?
        let options: [String]?

        fileprivate var isValid: Bool {
            guard label.isComponentLabel,
                  id.range(of: #"\A[A-Za-z][A-Za-z0-9_-]{0,47}\z"#, options: .regularExpression) != nil else { return false }
            guard type == .choice else { return options == nil }
            guard let options, (1...12).contains(options.count), Set(options).count == options.count else { return false }
            return options.allSatisfy { $0.isComponentLabel && $0 == $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
    }

    let title: String
    let fields: [Field]
    let submit: String?

    func validationError(for field: Field, value rawValue: String) -> String? {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            return field.required == true ? String(localized: "\(field.label) is required.") : nil
        }
        if value.count > 2_000 { return String(localized: "Use 2,000 characters or fewer for \(field.label).") }
        switch field.type {
        case .text: return nil
        case .number:
            let valid = value.range(of: #"\A[+-]?(?:[0-9]+(?:[.,][0-9]+)?|[.,][0-9]+)\z"#, options: .regularExpression) != nil
            return valid ? nil : String(localized: "Enter a number for \(field.label).")
        case .choice:
            return field.options?.contains(value) == true ? nil : String(localized: "Choose an option for \(field.label).")
        }
    }

    func response(values: [String: String]) -> String? {
        var lines = [String(localized: "Form response: \(title)")]
        for field in fields {
            let value = (values[field.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard validationError(for: field, value: value) == nil else { return nil }
            if !value.isEmpty { lines.append("\(field.label): \(value)") }
        }
        return lines.joined(separator: "\n")
    }
}
