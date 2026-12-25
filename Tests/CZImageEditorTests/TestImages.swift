import UIKit
import XCTest

/// The colors used to tell the four quadrants of a test image apart.
enum QuadrantColor: Equatable {
    case red, green, blue, yellow, other

    /// Filters shift colors slightly, so this only looks at which channels dominate.
    init(red: UInt8, green: UInt8, blue: UInt8) {
        switch (red > 170, green > 170, blue > 170) {
        case (true, false, false): self = .red
        case (false, true, false): self = .green
        case (false, false, true): self = .blue
        case (true, true, false): self = .yellow
        default: self = .other
        }
    }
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
}

extension UIImage {
    /// The color at a position given as a fraction of the image's size, as the user would see it
    /// (that is, after `imageOrientation` has been applied).
    func color(atX x: CGFloat, y: CGFloat) throws -> QuadrantColor {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
        let cgImage = try XCTUnwrap(upright.cgImage)

        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = pixel.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1,
                                          bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            let column = (x * CGFloat(cgImage.width)).rounded(.down)
            let row = (y * CGFloat(cgImage.height)).rounded(.down)
            guard let single = cgImage.cropping(to: CGRect(x: column, y: row, width: 1, height: 1)) else { return false }
            context.draw(single, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        XCTAssertTrue(drawn, "Could not read a pixel")

        return QuadrantColor(red: pixel[0], green: pixel[1], blue: pixel[2])
    }
}

/// Checks the colors near the four corners of an image.
func assertCorners(of image: UIImage,
                   topLeft: QuadrantColor, topRight: QuadrantColor,
                   bottomLeft: QuadrantColor, bottomRight: QuadrantColor,
                   file: StaticString = #filePath, line: UInt = #line) throws {
    XCTAssertEqual(try image.color(atX: 0.1, y: 0.1), topLeft, "top left", file: file, line: line)
    XCTAssertEqual(try image.color(atX: 0.9, y: 0.1), topRight, "top right", file: file, line: line)
    XCTAssertEqual(try image.color(atX: 0.1, y: 0.9), bottomLeft, "bottom left", file: file, line: line)
    XCTAssertEqual(try image.color(atX: 0.9, y: 0.9), bottomRight, "bottom right", file: file, line: line)
}

func assertSize(_ actual: CGSize, _ expected: CGSize, accuracy: CGFloat = 0.001,
                file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(actual.width, expected.width, accuracy: accuracy, "width", file: file, line: line)
    XCTAssertEqual(actual.height, expected.height, accuracy: accuracy, "height", file: file, line: line)
}
