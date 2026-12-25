import UIKit
import XCTest

/// The colors used to tell the four quadrants of a test image apart.
enum QuadrantColor: Equatable {
    case red, green, blue, yellow, other
}

enum TestImages {
    /// An image with a different color in each quadrant: red | green over blue | yellow.
    static func quadrants(size: CGSize, scale: CGFloat = 1) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        let half = CGSize(width: size.width / 2, height: size.height / 2)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let quadrants: [(UIColor, CGPoint)] = [
                (.init(red: 1, green: 0, blue: 0, alpha: 1), .zero),
                (.init(red: 0, green: 1, blue: 0, alpha: 1), CGPoint(x: half.width, y: 0)),
                (.init(red: 0, green: 0, blue: 1, alpha: 1), CGPoint(x: 0, y: half.height)),
                (.init(red: 1, green: 1, blue: 0, alpha: 1), CGPoint(x: half.width, y: half.height)),
            ]
            for (color, origin) in quadrants {
                color.setFill()
                context.fill(CGRect(origin: origin, size: half))
            }
        }
    }

    /// Photos that are all shown at 400 x 200, one for every way a photo can be stored.
    static func photosInEveryOrientation() throws -> [UIImage] {
        let orientations: [UIImage.Orientation] = [.up, .upMirrored, .down, .downMirrored,
                                                   .left, .leftMirrored, .right, .rightMirrored]
        return try orientations.map { orientation in
            let isSideways = [.left, .leftMirrored, .right, .rightMirrored].contains(orientation)
            let storedSize = isSideways ? CGSize(width: 200, height: 400) : CGSize(width: 400, height: 200)
            let stored = try XCTUnwrap(quadrants(size: storedSize).cgImage)
            return UIImage(cgImage: stored, scale: 1, orientation: orientation)
        }
    }
}

/// The colors of an image as the user would see it, that is, after `imageOrientation` has been applied.
struct ColorMap {
    private let width: Int
    private let height: Int
    private var pixels: [UInt8]

    init(_ image: UIImage) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let upright = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        let cgImage = try XCTUnwrap(upright.cgImage)
        width = cgImage.width
        height = cgImage.height
        pixels = [UInt8](repeating: 0, count: width * height * 4)

        let size = CGSize(width: width, height: height)
        let bytesPerRow = width * 4
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: Int(size.width), height: Int(size.height),
                                          bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(cgImage, in: CGRect(origin: .zero, size: size))
            return true
        }
        XCTAssertTrue(drawn, "Could not read the pixels")
    }

    /// The color at a position given as a fraction of the image's size.
    func color(atX x: CGFloat, y: CGFloat) -> QuadrantColor {
        let column = min(width - 1, Int(x * CGFloat(width)))
        let row = min(height - 1, Int(y * CGFloat(height)))
        let i = (row * width + column) * 4

        // Filters shift colors slightly, so only look at which channels dominate.
        switch (pixels[i] > 170, pixels[i + 1] > 170, pixels[i + 2] > 170) {
        case (true, false, false): return .red
        case (false, true, false): return .green
        case (false, false, true): return .blue
        case (true, true, false): return .yellow
        default: return .other
        }
    }
}

extension UIImage {
    func color(atX x: CGFloat, y: CGFloat) throws -> QuadrantColor {
        try ColorMap(self).color(atX: x, y: y)
    }
}

/// Checks the colors near the four corners of an image.
func assertCorners(of image: UIImage,
                   topLeft: QuadrantColor, topRight: QuadrantColor,
                   bottomLeft: QuadrantColor, bottomRight: QuadrantColor,
                   file: StaticString = #filePath, line: UInt = #line) throws {
    let colors = try ColorMap(image)
    XCTAssertEqual(colors.color(atX: 0.1, y: 0.1), topLeft, "top left", file: file, line: line)
    XCTAssertEqual(colors.color(atX: 0.9, y: 0.1), topRight, "top right", file: file, line: line)
    XCTAssertEqual(colors.color(atX: 0.1, y: 0.9), bottomLeft, "bottom left", file: file, line: line)
    XCTAssertEqual(colors.color(atX: 0.9, y: 0.9), bottomRight, "bottom right", file: file, line: line)
}

func assertSize(_ actual: CGSize, _ expected: CGSize, accuracy: CGFloat = 0.001,
                file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(actual.width, expected.width, accuracy: accuracy, "width", file: file, line: line)
    XCTAssertEqual(actual.height, expected.height, accuracy: accuracy, "height", file: file, line: line)
}
