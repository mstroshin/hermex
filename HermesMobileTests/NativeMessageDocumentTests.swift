import XCTest
@testable import HermesMobile

final class NativeMessageDocumentTests: XCTestCase {
    private let card = #"{"type":"card","title":"Visit","facts":[{"label":"City","value":"Montevideo"}]}"#
    private let table = #"{"type":"table","title":"Options","columns":["Name","Price"],"rows":[["A","10"],["B",""]]}"#
    private let form = #"{"type":"form","title":"/unused","fields":[{"id":"count","label":"Count","type":"number","required":true},{"id":"time","label":"Time","type":"choice","options":["AM","PM"]},{"id":"notes","label":"Notes","type":"text"}]}"#

    private func document(_ components: [String], version: Int = 1) -> String {
        "{\"version\":\(version),\"blocks\":[\(components.joined(separator: ","))]}"
    }

    func testKeepsComponentOrderAndPreservesEmptyTableCells() throws {
        let blocks = try XCTUnwrap(NativeMessageDocument.decode(document([card, table, form])))
        XCTAssertEqual(blocks.count, 3)
        guard case .card(let summary) = blocks[0], case .table(let comparison) = blocks[1], case .form(let input) = blocks[2] else {
            return XCTFail("Expected a card, a table and a form in that order")
        }
        XCTAssertEqual(summary.facts?.first?.value, "Montevideo")
        XCTAssertNil(summary.image)
        XCTAssertEqual(summary.layout, .imageTop)
        XCTAssertEqual(comparison.rows.last, ["B", ""])
        XCTAssertEqual(input.fields.map(\.id), ["count", "time", "notes"])
    }

    func testExampleAdvertisedToTheAgentRendersAllThreeComponents() throws {
        let opening = "```" + NativeMessageDocument.language + "\n"
        let note = HermesREST.platformNote
        let start = try XCTUnwrap(note.range(of: opening)?.upperBound)
        let end = try XCTUnwrap(note[start...].range(of: "\n```")?.lowerBound)
        let blocks = try XCTUnwrap(NativeMessageDocument.decode(String(note[start..<end])))
        XCTAssertEqual(blocks.count, 3)
        guard case .card(let card) = blocks[0], case .table = blocks[1], case .form = blocks[2] else {
            return XCTFail("The platform hint must demonstrate supported native controls")
        }
        XCTAssertNotNil(card.image)
    }

    private func imageCard(src: String, alt: String = "Museum entrance", layout: String? = nil) throws -> NativeMessageCard? {
        var card: [String: Any] = ["type": "card", "title": "Museum", "image": ["src": src, "alt": alt]]
        if let layout { card["layout"] = layout }
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "blocks": [card]])
        guard case .card(let parsed) = NativeMessageDocument.decode(String(decoding: data, as: UTF8.self))?.first else { return nil }
        return parsed
    }

    func testImageOnlyCardRoutesRemoteAndHostSources() throws {
        for path in ["/workspace/visit photo.HEIC", #"C:\pictures\museum.jpg"#] {
            let card = try XCTUnwrap(imageCard(src: path))
            XCTAssertEqual(card.image?.reference.source, .localPath(path))
            XCTAssertEqual(card.layout, .imageTop)
        }
        for url in ["https://photos.example/visit?id=7", "https://photos.example/image.php?format=jpeg"] {
            let card = try XCTUnwrap(imageCard(src: url))
            XCTAssertEqual(card.image?.reference.source, .remoteURL(try XCTUnwrap(URL(string: url))))
            XCTAssertEqual(card.image?.reference.accessibilityName, "Museum entrance")
        }
    }

    func testAllImageLayoutsCanBeSelectedAndUnknownLayoutFallsBack() throws {
        let layouts: [NativeMessageCard.Layout] = [.imageTop, .imageLeading, .imageTrailing, .imageBottom]
        for layout in layouts {
            XCTAssertEqual(try imageCard(src: "/photos/visit.png", layout: layout.rawValue)?.layout, layout)
        }
        XCTAssertNil(try imageCard(src: "/photos/visit.png", layout: "overlay"))
    }

    func testInvalidImageSourceOrMissingDescriptionLeavesCodeVisible() throws {
        for src in ["https:///photo.png", "http://photos.example/p.png", "https://u:p@photos.example/p.png",
                    "https://photos.example:70000/p.png", "https://photos.example/bad%0Aname", "//photos.example/p.png",
                    "file:///tmp/photo.png", "data:image/png;base64,AA==", "photo.png", "/tmp/../photo.png", "/tmp/photo.svg"] {
            XCTAssertNil(try imageCard(src: src), src)
        }
        XCTAssertNil(try imageCard(src: "/photos/visit.png", alt: " "))
        XCTAssertNil(try imageCard(src: "/photos/visit.png", alt: String(repeating: "x", count: 513)))
    }

    func testEntireFenceFallsBackWhenAnyBlockCannotRender() {
        let invalidTable = table.replacingOccurrences(of: #"["B",""]"#, with: #"["B"]"#)
        let duplicateField = form.replacingOccurrences(of: #""id":"time""#, with: #""id":"count""#)
        let duplicateOption = form.replacingOccurrences(of: #"["AM","PM"]"#, with: #"["AM","AM"]"#)
        for json in ["{", document([card], version: 2), document([card, #"{"type":"script"}"#]), document([invalidTable]),
                     document([duplicateField]), document([duplicateOption]), document([]), document(Array(repeating: card, count: 9)),
                     String(repeating: " ", count: 32 * 1024) + document([card])] {
            XCTAssertNil(NativeMessageDocument.decode(json))
        }
    }

    func testFormProducesAnOrdinaryChatReplyOnlyForValidInput() throws {
        let blocks = try XCTUnwrap(NativeMessageDocument.decode(document([form])))
        guard case let .form(form) = blocks.first else { return XCTFail("Expected a form") }
        XCTAssertNil(form.response(values: [:]))
        XCTAssertNil(form.response(values: ["count": "2 people"]))
        XCTAssertNil(form.response(values: ["count": "2", "time": "night"]))
        XCTAssertNil(form.response(values: ["count": "2", "notes": String(repeating: "x", count: 2_001)]))
        let reply = try XCTUnwrap(form.response(values: ["time": "AM", "count": " 1,5 ", "extra": "ignored"]))
        XCTAssertFalse(reply.hasPrefix("/"))
        XCTAssertTrue(reply.hasSuffix("\nCount: 1,5\nTime: AM"))
    }
}
