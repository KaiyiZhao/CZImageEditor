import XCTest
@testable import CZImageEditor

final class GeometryTests: XCTestCase {
    func testRotatedVectorAroundOrigin() {
        let rotated = CGSize(width: 10, height: 0).rotatedVector(radians: .pi / 2)
        assertSize(rotated, CGSize(width: 0, height: 10))
    }

    func testRotatedVectorAroundCenter() {
        let rotated = CGSize(width: 3, height: 1).rotatedVector(radians: .pi, center: CGSize(width: 1, height: 1))
        assertSize(rotated, CGSize(width: -1, height: 1))
    }

    func testRotatingBackRestoresVector() {
        let vector = CGSize(width: 12.5, height: -40)
        assertSize(vector.rotatedVector(radians: 0.7).rotatedVector(radians: -0.7), vector)
    }

    func testRatios() {
        let frame = CGSize(width: 100, height: 100)
        let picture = CGSize(width: 400, height: 200)
        XCTAssertEqual(frame.maxRatio(with: picture), 0.5)
        XCTAssertEqual(frame.minRatio(with: picture), 0.25)
    }

    func testThereIsNoFrameWithoutImageOrLayout() {
        let size = CGSize(width: 400, height: 600)
        for frame in [FrameType.origin, .fourByThree, .square, .threeByFour, .circle] {
            XCTAssertEqual(frame.frameSize(imageSize: .zero, campusSize: size), .zero)
            XCTAssertEqual(frame.frameSize(imageSize: size, campusSize: .zero), .zero)
        }
    }

    func testFrameSizes() {
        let campus = CGSize(width: 400, height: 600)
        let image = CGSize(width: 1000, height: 500)

        assertSize(FrameType.origin.frameSize(imageSize: image, campusSize: campus), CGSize(width: 360, height: 180))
        assertSize(FrameType.fourByThree.frameSize(imageSize: image, campusSize: campus), CGSize(width: 360, height: 270))
        assertSize(FrameType.square.frameSize(imageSize: image, campusSize: campus), CGSize(width: 360, height: 360))
        assertSize(FrameType.threeByFour.frameSize(imageSize: image, campusSize: campus), CGSize(width: 405, height: 540))
        assertSize(FrameType.circle.frameSize(imageSize: image, campusSize: campus), CGSize(width: 320, height: 320))
    }
}
