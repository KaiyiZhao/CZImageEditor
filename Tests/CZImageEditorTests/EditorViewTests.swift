import CoreImage
import SwiftUI
import XCTest
@testable import CZImageEditor

/// Records that the editor asked for its output.
private final class SpyFilter: CIFilter {
    @objc dynamic var inputImage: CIImage?
    private(set) var wasUsed = false

    override var outputImage: CIImage? {
        wasUsed = true
        return inputImage
    }
}

@MainActor
final class EditorViewTests: XCTestCase {
    /// Shows the whole editor in a window and waits until it has loaded its image and filter previews.
    func testEditorLoadsWithEveryFrame() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        for frame in [FrameType.origin, .fourByThree, .square, .threeByFour, .circle] {
            let savedFilter = SpyFilter()
            let previewedFilter = SpyFilter()
            let parameters = ImageEditorParameters(attributes: .init(appliedFilter: savedFilter))
            let editor = CZImageEditor(image: .constant(image), parameters: .constant(parameters), frame: frame,
                                       filters: [previewedFilter])
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
            window.rootViewController = UIHostingController(rootView: editor)
            window.isHidden = false
            window.layoutIfNeeded()
            for _ in 0..<200 where !(savedFilter.wasUsed && previewedFilter.wasUsed) {
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            XCTAssertTrue(savedFilter.wasUsed, "The editor never loaded its image (\(frame))")
            XCTAssertTrue(previewedFilter.wasUsed, "The editor never loaded the filter previews (\(frame))")
            window.isHidden = true
        }
    }
}
