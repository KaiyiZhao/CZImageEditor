import Combine
import CoreImage
import SwiftUI
import XCTest
@testable import CZImageEditor

@MainActor
final class ViewModelTests: XCTestCase {
    private func makeViewModel(image: UIImage,
                               frameSize: CGSize = CGSize(width: 100, height: 100),
                               attributes: ImageEditorParameters.Attributes = .init(),
                               filters: [CIFilter] = []) async -> CZImageEditorViewModel {
        let vm = CZImageEditorViewModel()
        vm.frameSize = frameSize
        await vm.initializeVM(fullImage: image,
                              parameters: ImageEditorParameters(attributes: attributes),
                              filters: filters,
                              thumbnailMaxSize: 1600)
        return vm
    }

    // MARK: - Loading

    func testSmallImageIsEditedAtFullSize() async {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let vm = await makeViewModel(image: image)
        XCTAssertTrue(vm.originImage === image)
        XCTAssertTrue(vm.originFullImage === image)
        XCTAssertNotNil(vm.targetImage)
    }

    func testLargeImageIsEditedAsThumbnail() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 3200, height: 1600))
        let vm = await makeViewModel(image: image)
        assertSize(try XCTUnwrap(vm.originImage).size, CGSize(width: 1600, height: 800), accuracy: 1)
        XCTAssertTrue(vm.originFullImage === image)
    }

    func testSavedAttributesAreLoadedAndReturned() async {
        let attributes = ImageEditorParameters.Attributes(appliedFilter: CZAirFilter(),
                                                          steadyPanOffset: CGSize(width: 3, height: 4),
                                                          steadyZoomScale: 1.5,
                                                          savedRotationPercent: 0.6,
                                                          savedBrightnessPercent: 0.1,
                                                          savedContrastPercent: 0.2,
                                                          savedSaturationPercent: 0.3,
                                                          savedSharpenPercent: 0.4,
                                                          savedWarmthPercent: 0.7)
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 40, height: 20)),
                                     attributes: attributes)
        XCTAssertEqual(vm.outputParameters().attributes, attributes)
    }

    func testEverythingIsReadyWhenImageIsPublished() async {
        let vm = CZImageEditorViewModel()
        var filterCountWhenPublished: Int?
        var hadFullImageWhenPublished = false
        let subscription = vm.$originImage.sink { image in
            guard image != nil else { return }
            filterCountWhenPublished = vm.filters.count
            hadFullImageWhenPublished = vm.originFullImage != nil
        }
        await vm.initializeVM(fullImage: TestImages.quadrants(size: CGSize(width: 40, height: 20)),
                              parameters: ImageEditorParameters(),
                              filters: [CZOriginalFilter(), CZAirFilter()],
                              thumbnailMaxSize: 1600)
        subscription.cancel()

        XCTAssertEqual(filterCountWhenPublished, 2)
        XCTAssertTrue(hadFullImageWhenPublished)
    }

    // MARK: - Cropping

    func testCropKeepsCenterOfImage() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let vm = await makeViewModel(image: image)
        let cropped = try XCTUnwrap(vm.cropImage(originalImage: image, applyColorFilters: true))
        assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 1)
        try assertCorners(of: cropped, topLeft: .red, topRight: .green, bottomLeft: .blue, bottomRight: .yellow)
    }

    func testCropFollowsPan() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let vm = await makeViewModel(image: image,
                                     attributes: .init(steadyPanOffset: CGSize(width: 100, height: 0)))
        let cropped = try XCTUnwrap(vm.cropImage(originalImage: image, applyColorFilters: true))
        assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 1)
        try assertCorners(of: cropped, topLeft: .red, topRight: .red, bottomLeft: .blue, bottomRight: .blue)
    }

    func testCropFollowsZoom() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let vm = await makeViewModel(image: image, attributes: .init(steadyZoomScale: 2))
        let cropped = try XCTUnwrap(vm.cropImage(originalImage: image, applyColorFilters: true))
        assertSize(cropped.size, CGSize(width: 100, height: 100), accuracy: 1)
        try assertCorners(of: cropped, topLeft: .red, topRight: .green, bottomLeft: .blue, bottomRight: .yellow)
    }

    func testCropFollowsClockwiseRotation() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let vm = await makeViewModel(image: image, attributes: .init(savedRotationPercent: 0.75)) // 90 degrees
        for applyColorFilters in [true, false] {
            let cropped = try XCTUnwrap(vm.cropImage(originalImage: image, applyColorFilters: applyColorFilters))
            assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 2)
            try assertCorners(of: cropped, topLeft: .blue, topRight: .red, bottomLeft: .yellow, bottomRight: .green)
        }
    }

    func testCropOfFullImageUsesFullResolution() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 3200, height: 1600))
        let vm = await makeViewModel(image: image)
        let cropped = try XCTUnwrap(vm.cropImage(originalImage: image, applyColorFilters: true))
        assertSize(cropped.size, CGSize(width: 1600, height: 1600), accuracy: 2)
        try assertCorners(of: cropped, topLeft: .red, topRight: .green, bottomLeft: .blue, bottomRight: .yellow)
    }

    func testPanIsScaledToFullImage() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 3200, height: 1600))
        let vm = await makeViewModel(image: image,
                                     attributes: .init(steadyPanOffset: CGSize(width: 400, height: 0)))
        let cropped = try XCTUnwrap(vm.cropImage(originalImage: image, applyColorFilters: true))
        assertSize(cropped.size, CGSize(width: 1600, height: 1600), accuracy: 2)
        try assertCorners(of: cropped, topLeft: .red, topRight: .red, bottomLeft: .blue, bottomRight: .blue)
    }

    func testPanRotatesWithImage() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let vm = await makeViewModel(image: image,
                                     attributes: .init(steadyPanOffset: CGSize(width: 100, height: 0),
                                                       savedRotationPercent: 0.75)) // 90 degrees
        let cropped = try XCTUnwrap(vm.cropImage(originalImage: image, applyColorFilters: true))
        assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 2)
        try assertCorners(of: cropped, topLeft: .blue, topRight: .red, bottomLeft: .blue, bottomRight: .red)
    }

    /// The same 400 x 200 pixels on screen for every way a photo can be stored.
    private func photosInEveryOrientation() throws -> [UIImage] {
        let orientations: [UIImage.Orientation] = [.up, .upMirrored, .down, .downMirrored,
                                                   .left, .leftMirrored, .right, .rightMirrored]
        return try orientations.map { orientation in
            let isSideways = [.left, .leftMirrored, .right, .rightMirrored].contains(orientation)
            let storedSize = isSideways ? CGSize(width: 200, height: 400) : CGSize(width: 400, height: 200)
            let stored = try XCTUnwrap(TestImages.quadrants(size: storedSize).cgImage)
            return UIImage(cgImage: stored, scale: 1, orientation: orientation)
        }
    }

    func testRotationIsClockwiseInEveryOrientation() async throws {
        for image in try photosInEveryOrientation() {
            let vm = await makeViewModel(image: image,
                                         attributes: .init(steadyPanOffset: CGSize(width: 100, height: 0),
                                                           savedRotationPercent: 0.75)) // 90 degrees
            // The left half of the picture is in the frame, and its bottom ends up on the left.
            let top = try image.color(atX: 0.1, y: 0.1)
            let bottom = try image.color(atX: 0.1, y: 0.9)
            for applyColorFilters in [true, false] {
                let cropped = try XCTUnwrap(vm.cropImage(originalImage: image, applyColorFilters: applyColorFilters))
                try XCTContext.runActivity(named: "Orientation \(image.imageOrientation.rawValue)") { _ in
                    assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 2)
                    try assertCorners(of: cropped, topLeft: bottom, topRight: top, bottomLeft: bottom, bottomRight: top)
                }
            }
        }
    }

    func testCropFollowsPanInEveryOrientation() async throws {
        for image in try photosInEveryOrientation() {
            let vm = await makeViewModel(image: image,
                                         attributes: .init(steadyPanOffset: CGSize(width: 100, height: 0)))
            let cropped = try XCTUnwrap(vm.cropImage(originalImage: image, applyColorFilters: true))

            // Panning right leaves only the left half of the picture in the frame.
            let top = try image.color(atX: 0.1, y: 0.1)
            let bottom = try image.color(atX: 0.1, y: 0.9)
            XCTAssertNotEqual(top, bottom)
            try XCTContext.runActivity(named: "Orientation \(image.imageOrientation.rawValue)") { _ in
                assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 1)
                try assertCorners(of: cropped, topLeft: top, topRight: top, bottomLeft: bottom, bottomRight: bottom)
            }
        }
    }

    func testCropOfRetinaImage() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200), scale: 2)
        let vm = await makeViewModel(image: image)
        for applyColorFilters in [true, false] {
            let cropped = try XCTUnwrap(vm.cropImage(originalImage: image, applyColorFilters: applyColorFilters))
            XCTAssertEqual(cropped.scale, 2)
            assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 1)
            try assertCorners(of: cropped, topLeft: .red, topRight: .green, bottomLeft: .blue, bottomRight: .yellow)
        }
    }

    /// Photos taken in portrait are stored sideways, with an orientation that turns them upright.
    private func sidewaysPhoto() throws -> UIImage {
        let stored = try XCTUnwrap(TestImages.quadrants(size: CGSize(width: 200, height: 400)).cgImage)
        let photo = UIImage(cgImage: stored, scale: 1, orientation: .right)
        assertSize(photo.size, CGSize(width: 400, height: 200))
        return photo
    }

    func testCropOfSidewaysPhoto() async throws {
        let image = try sidewaysPhoto()
        let vm = await makeViewModel(image: image,
                                     attributes: .init(steadyPanOffset: CGSize(width: 100, height: 0)))
        let cropped = try XCTUnwrap(vm.cropImage(originalImage: image, applyColorFilters: true))
        assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 1)
        try assertCorners(of: cropped, topLeft: .blue, topRight: .blue, bottomLeft: .yellow, bottomRight: .yellow)
    }

    func testPreviewCropOfSidewaysPhoto() async throws {
        let image = try sidewaysPhoto()
        let vm = await makeViewModel(image: image, frameSize: CGSize(width: 100, height: 50))
        let cropped = try XCTUnwrap(vm.cropImage(originalImage: image, applyColorFilters: false))
        assertSize(cropped.size, CGSize(width: 400, height: 200), accuracy: 1)
        try assertCorners(of: cropped, topLeft: .blue, topRight: .red, bottomLeft: .yellow, bottomRight: .green)
    }

    func testCropNeedsAFrame() async {
        let image = TestImages.quadrants(size: CGSize(width: 40, height: 20))
        let vm = await makeViewModel(image: image, frameSize: .zero)
        XCTAssertNil(vm.cropImage(originalImage: image, applyColorFilters: true))
    }

    // MARK: - Color edits

    func testColorEditsChangeTheImage() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 40, height: 20))

        let gray = await makeViewModel(image: image, attributes: .init(savedSaturationPercent: 0.25)) // saturation 0
        XCTAssertEqual(try image.color(atX: 0.1, y: 0.1), .red)
        XCTAssertEqual(try XCTUnwrap(gray.targetImage).color(atX: 0.1, y: 0.1), .other)

        let filtered = await makeViewModel(image: image, attributes: .init(appliedFilter: InvertFilter()))
        XCTAssertEqual(try XCTUnwrap(filtered.targetImage).color(atX: 0.1, y: 0.9), .yellow)
    }

    // MARK: - Choosing, reverting and confirming

    func testChoosingNormalIsNotAChange() async {
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 40, height: 20)))
        vm.selectFilter(CZOriginalFilter())
        XCTAssertEqual(vm.outputAttributes(), ImageEditorParameters.Attributes())

        let loaded = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 40, height: 20)),
                                         attributes: .init(appliedFilter: CZOriginalFilter()))
        XCTAssertEqual(loaded.outputAttributes(), ImageEditorParameters.Attributes())

        let vivid = CZVividFilter()
        vm.selectFilter(vivid)
        XCTAssertTrue(vm.outputAttributes().appliedFilter === vivid)

        vm.selectFilter(CZOriginalFilter())
        XCTAssertEqual(vm.outputAttributes(), ImageEditorParameters.Attributes())
    }

    func testRevertRestoresOriginalButKeepsItForLater() async {
        let image = TestImages.quadrants(size: CGSize(width: 40, height: 20))
        let vm = await makeViewModel(image: image,
                                     attributes: .init(appliedFilter: CZAirFilter(),
                                                       steadyZoomScale: 2,
                                                       savedBrightnessPercent: 0.9))
        vm.revertChanges()
        XCTAssertEqual(vm.outputAttributes(), ImageEditorParameters.Attributes())
        XCTAssertTrue(vm.targetImage === image)
        XCTAssertTrue(vm.outputParameters().fullOriginalImage === image)
    }

    func testChoosingFilterUpdatesTheShownImage() async throws {
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 40, height: 20)))
        XCTAssertEqual(try XCTUnwrap(vm.targetImage).color(atX: 0.1, y: 0.9), .blue)
        vm.selectFilter(InvertFilter())
        XCTAssertEqual(try XCTUnwrap(vm.targetImage).color(atX: 0.1, y: 0.9), .yellow)
    }

    func testConfirmReturnsFullSizeImageWithAllEdits() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 3200, height: 1600)) // edited as a 1600 x 800 thumbnail
        let attributes = ImageEditorParameters.Attributes(appliedFilter: InvertFilter(), steadyZoomScale: 2)
        let vm = await makeViewModel(image: image, attributes: attributes)
        let result = try XCTUnwrap(vm.confirmedResult())
        assertSize(result.image.size, CGSize(width: 800, height: 800), accuracy: 2)
        XCTAssertEqual(try result.image.color(atX: 0.1, y: 0.9), .yellow, "inverted blue")
        XCTAssertEqual(try result.image.color(atX: 0.9, y: 0.9), .blue, "inverted yellow")
        XCTAssertEqual(result.parameters.attributes, attributes)
        XCTAssertTrue(result.parameters.fullOriginalImage === image)
    }

    func testConfirmReportsFailure() async {
        XCTAssertNil(CZImageEditorViewModel().confirmedResult(), "No image loaded")
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 40, height: 20)), frameSize: .zero)
        XCTAssertNil(vm.confirmedResult(), "No frame to crop to")
    }

    // MARK: - Filter previews

    func testFilterWithoutOutputDoesNotHideOtherPreviews() async throws {
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 40, height: 20)),
                                     filters: [NoOutputFilter(), CZAirFilter()])
        await vm.loadFilterPreviews()
        for _ in 0..<100 where vm.filteredImages.isEmpty {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(vm.filteredImages.map(\.name), ["Air"])
    }

    func testFilterPreviewsAreLoadedForEveryFilter() async throws {
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 40, height: 20)),
                                     filters: [CZOriginalFilter(), CZCrystalFilter(), CZVividFilter(), CZAirFilter()])
        await vm.loadFilterPreviews()
        for _ in 0..<100 where vm.filteredImages.count < 4 {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(vm.filteredImages.sorted { $0.id < $1.id }.map(\.name), ["Normal", "Crystal", "Vivid", "Air"])
    }
}

private final class NoOutputFilter: CIFilter {
    @objc dynamic var inputImage: CIImage?
    override var outputImage: CIImage? { nil }
}

private final class InvertFilter: CIFilter {
    @objc dynamic var inputImage: CIImage?
    override var outputImage: CIImage? { inputImage?.applyingFilter("CIColorInvert") }
}
