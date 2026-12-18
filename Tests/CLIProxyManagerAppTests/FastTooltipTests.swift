import Foundation
import SwiftUI
import XCTest
@testable import CLIProxyManagerApp

final class FastTooltipTests: XCTestCase {
    func testDefaultDelayAndTextNormalization() {
        XCTAssertEqual(FastTooltipConfiguration.defaultDelayMilliseconds, 400)
        XCTAssertNil(normalizedFastTooltipText(nil))
        XCTAssertNil(normalizedFastTooltipText("   \n"))
        XCTAssertEqual(normalizedFastTooltipText("  Reset available  "), "Reset available")
    }

    @MainActor
    func testBubbleSizeDoesNotDependOnProposedSize() {
        let texts = [
            "7d  2026년 12월 19일 오후 8:00",
            "5h  2026년 12월 18일 오후 8:00\n7d  2026년 12월 19일 오후 8:00",
            String(repeating: "Usage could not be loaded. ", count: 8)
        ]
        let proposals = [
            CGSize.zero,
            CGSize(width: 88, height: 45),
            CGSize(width: 10_000, height: 10_000)
        ]

        for text in texts {
            let controller = NSHostingController(rootView: FastTooltipBubble(text: text))
            let idealSize = controller.view.fittingSize
            XCTAssertLessThanOrEqual(idealSize.width, FastTooltipConfiguration.maximumWidth + 20)

            for proposal in proposals {
                XCTAssertEqual(controller.sizeThatFits(in: proposal), idealSize, "\(text) at \(proposal)")
            }
        }

        let short = NSHostingController(rootView: FastTooltipBubble(text: texts[0])).view.fittingSize
        let long = NSHostingController(rootView: FastTooltipBubble(text: texts[2])).view.fittingSize
        XCTAssertLessThan(short.height, 40)
        XCTAssertGreaterThan(long.height, short.height)
    }

    func testNilTooltipSkipsStatefulModifier() throws {
        let source = try appSource(relativePath: "Views/FastTooltip.swift")
        let extensionRange = try XCTUnwrap(source.range(of: "extension View"))
        let extensionSource = String(source[extensionRange.lowerBound...])

        XCTAssertTrue(extensionSource.contains("@ViewBuilder"))
        XCTAssertTrue(extensionSource.contains("if let text = normalizedFastTooltipText(text)"))
        XCTAssertTrue(extensionSource.contains("FastTooltipModifier(text: text"))
        XCTAssertTrue(
            extensionSource.contains(
                """
                } else {
                            self
                        }
                """
            )
        )
    }

    func testTooltipSourceUsesSharedAdaptivePopoverSurface() throws {
        let source = try appSource(relativePath: "Views/FastTooltip.swift")

        XCTAssertTrue(source.contains(".onHover"))
        XCTAssertTrue(source.contains(".popover("))
        XCTAssertTrue(source.contains(".regularMaterial"))
        XCTAssertFalse(source.contains("accessibilityReduceMotion"))
        XCTAssertTrue(source.contains("accessibilityReduceTransparency"))
        XCTAssertTrue(source.contains("accessibilityContrast"))
        XCTAssertTrue(source.contains("Task.sleep"))
        XCTAssertFalse(source.contains(".transition("))
        XCTAssertFalse(source.contains(".scale("))
        XCTAssertFalse(source.contains("BrandPalette.statusError"))
    }

    private func appSource(relativePath: String) throws -> String {
        try String(
            contentsOf: repositoryRoot()
                .appendingPathComponent("Sources/CLIProxyManagerApp")
                .appendingPathComponent(relativePath),
            encoding: .utf8
        )
    }

    private func repositoryRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
