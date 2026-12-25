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
    private func show(_ editor: CZImageEditor) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UIHostingController(rootView: editor)
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    /// Shows the whole editor in a window and waits until it has loaded its image and filter previews.
    func testEditorLoadsWithEveryFrame() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        for frame in [FrameType.origin, .fourByThree, .square, .threeByFour, .circle] {
            let savedFilter = SpyFilter()
            let previewedFilter = SpyFilter()
            let parameters = ImageEditorParameters(attributes: .init(appliedFilter: savedFilter))
            let editor = CZImageEditor(image: .constant(image), parameters: .constant(parameters), frame: frame,
                                       filters: [previewedFilter])
            let window = show(editor)
            for _ in 0..<200 where !(savedFilter.wasUsed && previewedFilter.wasUsed) {
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            XCTAssertTrue(savedFilter.wasUsed, "The editor never loaded its image (\(frame))")
            XCTAssertTrue(previewedFilter.wasUsed, "The editor never loaded the filter previews (\(frame))")
            window.isHidden = true
        }
    }

    /// The view model leaves the rotation to the view, so check what is on the screen.
    func testPictureIsShownRotated() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let parameters = ImageEditorParameters(attributes: .init(savedRotationPercent: 0.75)) // 90 degrees clockwise
        let window = show(CZImageEditor(image: .constant(image), parameters: .constant(parameters), frame: .square, filters: []))
        defer { window.isHidden = true }

        var centers: [QuadrantColor: CGPoint] = [:]
        for _ in 0..<100 where centers.count < 4 {
            try await Task.sleep(nanoseconds: 100_000_000)
            centers = colorCenters(in: window)
        }
        let red = try XCTUnwrap(centers[.red], "Only found \(centers)")
        let green = try XCTUnwrap(centers[.green], "Only found \(centers)")
        let blue = try XCTUnwrap(centers[.blue], "Only found \(centers)")
        let yellow = try XCTUnwrap(centers[.yellow], "Only found \(centers)")

        // blue | red over yellow | green
        XCTAssertLessThan(blue.x, red.x)
        XCTAssertLessThan(yellow.x, green.x)
        XCTAssertLessThan(blue.y, yellow.y)
        XCTAssertLessThan(red.y, green.y)
    }

    /// The middle of the area that each color of the test image covers. Ignores small areas, such as red text.
    private func colorCenters(in window: UIWindow) -> [QuadrantColor: CGPoint] {
        let width = Int(window.bounds.width), height = Int(window.bounds.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let snapshot = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }

        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            guard let cgImage = snapshot.cgImage,
                  let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        }

        var sums: [QuadrantColor: (x: Int, y: Int, count: Int)] = [:]
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let color = QuadrantColor(red: pixels[i], green: pixels[i + 1], blue: pixels[i + 2])
                guard color != .other else { continue }
                let sum = sums[color, default: (0, 0, 0)]
                sums[color] = (sum.x + x, sum.y + y, sum.count + 1)
            }
        }
        return sums.filter { $0.value.count > 1000 }
            .mapValues { CGPoint(x: $0.x / $0.count, y: $0.y / $0.count) }
    }
}
