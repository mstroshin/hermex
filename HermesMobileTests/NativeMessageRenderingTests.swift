import CoreImage
import SwiftUI
import XCTest
@testable import HermesMobile

@MainActor
final class NativeMessageRenderingTests: XCTestCase {
    private let message = """
        Подготовим поездку.

        ```hermes-ui
        {"version":1,"blocks":[
          {"type":"card","title":"Поездка в Колонию","body":"Однодневная поездка из Монтевидео."},
          {"type":"table","title":"Маршруты","columns":["Транспорт","Время"],"rows":[["Автобус","3 часа"],["Машина","2,5 часа"]]},
          {"type":"form","title":"Участники","fields":[{"id":"guests","label":"Сколько человек?","type":"number","required":true}],"submit":"Проверить ответ"}
        ]}
        ```
        """

    func testCompletedAssistantReplyOffersAnEditableNativeForm() async throws {
        var drafts = [String]()
        let window = try await show(role: "assistant", content: message) { drafts.append($0) }
        defer { close(window) }

        let field = try XCTUnwrap(editors(in: window).first)
        XCTAssertTrue(field.becomeFirstResponder())
        ComposerChipTextView.dismissKeyboard()
        XCTAssertTrue(field.isFirstResponder)
        field.insertText("3")
        XCTAssertEqual(field.text, "3")
        XCTAssertTrue(drafts.isEmpty)
    }

    func testImageCardLoadsItsPhotoFromTheConversation() async throws {
        let path = "/workspace/\(UUID().uuidString).jpg"
        let alt = "A view of the coast"
        let content = """
            ```hermes-ui
            {"version":1,"blocks":[{"type":"card","title":"Coast","layout":"imageLeading","image":{"src":"\(path)","alt":"\(alt)"}}]}
            ```
            """
        let requested = expectation(description: "Use the current chat's image loader")
        let imageData = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
        let window = try await show(role: "assistant", content: content, loadImage: { reference in
            XCTAssertEqual(reference.source, .localPath(path))
            requested.fulfill()
            return imageData
        })
        defer { close(window) }
        await fulfillment(of: [requested], timeout: 5)
    }

    func testShortTableDistributesHeaderAndRowCellsAcrossTheCard() async throws {
        let content = """
            ```hermes-ui
            {"version":1,"blocks":[{"type":"table","title":"Маршруты","columns":["Транспорт","🟥 Время"],"rows":[["Автобус","🟥 3 часа"]]}]}
            ```
            """
        var rendered: UIImage?
        let window = try await show(role: "assistant", content: content, onSnapshot: { rendered = $0 })
        defer { close(window) }

        let snapshot = try XCTUnwrap(rendered)
        let image = CIImage(cgImage: try XCTUnwrap(snapshot.cgImage))
            .transformed(by: CGAffineTransform(scaleX: 1 / snapshot.scale, y: 1 / snapshot.scale))
        let width = Int(image.extent.width)
        var pixels = [UInt8](repeating: 0, count: width * Int(image.extent.height) * 4)
        CIContext().render(image, toBitmap: &pixels, rowBytes: width * 4, bounds: image.extent,
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let markerColumns = stride(from: 0, to: pixels.count, by: 4).compactMap { index -> Int? in
            guard pixels[index] > 180, pixels[index + 1] < 90, pixels[index + 2] < 90 else { return nil }
            return (index / 4) % width
        }
        let leadingEdge = Double(try XCTUnwrap(markerColumns.min())) / Double(width)
        XCTAssertGreaterThan(leadingEdge, 0.45, "The second column should begin near the middle of the card.")
        XCTAssertLessThan(Double(try XCTUnwrap(markerColumns.max())) / Double(width), 0.65)
    }

    func testWideNativeTableScrollsWithinTheCard() async throws {
        let content = """
            ```hermes-ui
            {"version":1,"blocks":[{"type":"table","title":"Routes","columns":["A","B","C","D","E","F"],"rows":[["1","2","3","4","5","6"]]}]}
            ```
            """
        let window = try await show(role: "assistant", content: content)
        defer { close(window) }
        func sidewaysScroller(in view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1 {
                return scroll
            }
            return view.subviews.lazy.compactMap { sidewaysScroller(in: $0) }.first
        }
        let scroll = try XCTUnwrap(sidewaysScroller(in: window))
        XCTAssertLessThan(scroll.bounds.width, window.bounds.width)
        scroll.setContentOffset(CGPoint(x: scroll.contentSize.width - scroll.bounds.width, y: 0), animated: false)
        XCTAssertGreaterThan(scroll.contentOffset.x, 0)
    }

    func testNonInteractiveMessagesCannotOfferFormInput() async throws {
        let cases = [
            ("User message", "user", message, false, true),
            ("Streaming assistant reply", "assistant", message, true, true),
            ("Unsupported version", "assistant", message.replacingOccurrences(of: "\"version\":1", with: "\"version\":2"), false, true),
            ("Read-only transcript", "assistant", message, false, false)
        ]
        for (name, role, content, streaming, permitsDraft) in cases {
            let window = try await show(role: role, content: content, streaming: streaming, permitsDraft: permitsDraft)
            XCTAssertFalse(editors(in: window).contains { $0.isEnabled && $0.canBecomeFirstResponder }, name)
            close(window)
        }
    }

    private func show(
        role: String,
        content: String,
        streaming: Bool = false,
        permitsDraft: Bool = true,
        loadImage: ((TranscriptMediaReference) async -> Data?)? = nil,
        onSnapshot: ((UIImage) -> Void)? = nil,
        onDraft: @escaping (String) -> Void = { _ in XCTFail("Rendering a form must not submit it") }
    ) async throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let appeared = expectation(description: "The message bubble appeared")
        let draft: ((String) -> Void)? = permitsDraft ? onDraft : nil
        let transcript = ScrollView {
            MessageBubbleView(
                message: ChatMessage(role: role, content: content, timestamp: 1, messageId: UUID().uuidString),
                loadTranscriptMediaImage: loadImage,
                transcriptMediaCacheNamespace: "native-message-test",
                isStreaming: streaming
            )
            .padding()
            .onAppear { appeared.fulfill() }
        }
        .nativeMessageDraft(draft)
        .transaction { $0.disablesAnimations = true }
        window.rootViewController = UIHostingController(rootView: transcript)
        window.makeKeyAndVisible()
        await fulfillment(of: [appeared], timeout: 5)
        window.layoutIfNeeded()
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        onSnapshot?(image)
        let attachment = XCTAttachment(image: image)
        attachment.name = "Native message – \(role)"
        attachment.lifetime = .deleteOnSuccess
        add(attachment)
        return window
    }

    private func editors(in view: UIView) -> [UITextField] {
        if let field = view as? UITextField { return [field] }
        return view.subviews.flatMap(editors(in:))
    }

    private func close(_ window: UIWindow) {
        window.endEditing(true)
        window.isHidden = true
        window.rootViewController = nil
    }
}
