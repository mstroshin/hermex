import SwiftUI
import XCTest
@testable import HermesMobile

@MainActor
final class NativeMessageCardLayoutTests: XCTestCase {
    func testPhoneWidthFitsThePhotoBesideTheText() throws {
        let width: CGFloat = 360
        let stacked = try height(for: .imageTop, width: width, typeSize: .large)

        for side in [NativeMessageCard.Layout.imageLeading, .imageTrailing] {
            let beside = try height(for: side, width: width, typeSize: .large)
            XCTAssertGreaterThan(beside, 0)
            XCTAssertLessThan(beside + 40, stacked, "The photo and text should share a row for \(side).")
        }
    }

    func testSidePhotosStackAtNarrowWidthsAndAccessibilitySizes() throws {
        let cases: [(CGFloat, DynamicTypeSize)] = [(240, .large), (600, .accessibility1)]

        for (width, typeSize) in cases {
            let stacked = try height(for: .imageTop, width: width, typeSize: typeSize)
            XCTAssertGreaterThan(stacked, 0)
            for side in [NativeMessageCard.Layout.imageLeading, .imageTrailing] {
                let adapted = try height(for: side, width: width, typeSize: typeSize)
                XCTAssertEqual(adapted, stacked, accuracy: 1, "\(side) at \(width) pt with \(typeSize)")
            }
        }
    }

    private func height(for layout: NativeMessageCard.Layout, width: CGFloat, typeSize: DynamicTypeSize) throws -> CGFloat {
        let document = """
            {"version":1,"blocks":[{"type":"card","title":"Harbor","body":"Morning departure","layout":"\(layout.rawValue)","image":{"src":"/workspace/harbor.jpg","alt":"The harbor"}}]}
            """
        let blocks = try XCTUnwrap(NativeMessageDocument.decode(document))
        let host = UIHostingController(rootView: NativeMessageComponents(blocks: blocks, onSubmit: nil)
            .environment(\.dynamicTypeSize, typeSize)
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true))
        return host.sizeThatFits(in: CGSize(width: width, height: 2_000)).height
    }
}
