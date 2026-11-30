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
