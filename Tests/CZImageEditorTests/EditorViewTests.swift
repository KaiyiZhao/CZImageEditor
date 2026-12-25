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

    /// The view rotates the picture on screen and Core Image rotates the saved one, so compare the two.
    func testShownPictureMatchesTheSavedOne() async throws {
        guard #available(iOS 16, *) else { throw XCTSkip("ImageRenderer needs iOS 16") }
        for photo in try TestImages.photosInEveryOrientation() {
            let vm = CZImageEditorViewModel()
            vm.frameSize = CGSize(width: 200, height: 200)
            let attributes = ImageEditorParameters.Attributes(steadyPanOffset: CGSize(width: 20, height: 10),
                                                              steadyZoomScale: 2.5,
                                                              savedRotationPercent: 0.5 + 30.0 / 360) // 30 degrees
            await vm.initializeVM(fullImage: photo, parameters: ImageEditorParameters(attributes: attributes),
                                  filters: [], thumbnailMaxSize: 1600)

            let zoomScale = vm.initZoomScale * vm.steadyZoomScale
            let picture = PictureView(image: try XCTUnwrap(vm.targetImage),
                                      rotation: Angle(degrees: vm.rotatedDegrees),
                                      zoomScale: zoomScale,
                                      offset: (vm.steadyPanOffset * zoomScale).rotatedVector(radians: vm.rotatedAngle))
            let framed = Color.clear.overlay { picture }.frame(width: 200, height: 200).clipped()
            let shown = try XCTUnwrap(ImageRenderer(content: framed).uiImage)
            assertSize(shown.size, CGSize(width: 200, height: 200))
            let confirmed = await vm.confirmedResult()
            let saved = try XCTUnwrap(confirmed).image

            var comparedColors: Set<QuadrantColor> = []
            for x in stride(from: 0.05, to: 1, by: 0.1) {
                for y in stride(from: 0.05, to: 1, by: 0.1) {
                    let shownColor = try shown.color(atX: x, y: y)
                    let savedColor = try saved.color(atX: x, y: y)
                    // Colors blend where two quadrants meet.
                    if shownColor == .other || savedColor == .other { continue }
                    XCTAssertEqual(shownColor, savedColor, "at \(x), \(y), orientation \(photo.imageOrientation.rawValue)")
                    comparedColors.insert(shownColor)
                }
            }
            XCTAssertEqual(comparedColors, [.red, .green, .blue, .yellow])
        }
    }
}
