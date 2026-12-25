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
                               filters: [CIFilter] = [],
                               renderer: BackgroundRenderer = BackgroundRenderer()) async -> CZImageEditorViewModel {
        let vm = CZImageEditorViewModel(renderer: renderer)
        vm.frameSize = frameSize
        await vm.initializeVM(fullImage: image,
                              parameters: ImageEditorParameters(attributes: attributes),
                              filters: filters,
                              thumbnailMaxSize: 1600)
        return vm
    }

    private func crop(_ image: UIImage, with vm: CZImageEditorViewModel, applyColorFilters: Bool,
                      file: StaticString = #filePath, line: UInt = #line) async throws -> UIImage {
        let cropped = await vm.cropImage(originalImage: image, applyColorFilters: applyColorFilters)
        return try XCTUnwrap(cropped, file: file, line: line)
    }

    /// Color edits are rendered in the background, so give them up to 5 seconds to show up.
    private func waitUntil(_ condition: () throws -> Bool,
                           file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<500 {
            if try condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("Timed out", file: file, line: line)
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

    func testLargeRetinaImageIsEditedAsThumbnail() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 1500, height: 750), scale: 2) // 3000 x 1500 pixels
        let vm = await makeViewModel(image: image)
        let editingImage = try XCTUnwrap(vm.originImage)
        assertSize(editingImage.size * editingImage.scale, CGSize(width: 1600, height: 800), accuracy: 1)

        let cropped = try await crop(image, with: vm, applyColorFilters: true)
        XCTAssertEqual(cropped.scale, 2)
        assertSize(cropped.size, CGSize(width: 750, height: 750), accuracy: 2)
        try assertCorners(of: cropped, topLeft: .red, topRight: .green, bottomLeft: .blue, bottomRight: .yellow)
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
        let cropped = try await crop(image, with: vm, applyColorFilters: true)
        assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 1)
        try assertCorners(of: cropped, topLeft: .red, topRight: .green, bottomLeft: .blue, bottomRight: .yellow)
    }

    func testCropFollowsPan() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let vm = await makeViewModel(image: image,
                                     attributes: .init(steadyPanOffset: CGSize(width: 100, height: 0)))
        let cropped = try await crop(image, with: vm, applyColorFilters: true)
        assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 1)
        try assertCorners(of: cropped, topLeft: .red, topRight: .red, bottomLeft: .blue, bottomRight: .blue)
    }

    func testCropFollowsZoom() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let vm = await makeViewModel(image: image, attributes: .init(steadyZoomScale: 2))
        let cropped = try await crop(image, with: vm, applyColorFilters: true)
        assertSize(cropped.size, CGSize(width: 100, height: 100), accuracy: 1)
        try assertCorners(of: cropped, topLeft: .red, topRight: .green, bottomLeft: .blue, bottomRight: .yellow)
    }

    func testCropFollowsClockwiseRotation() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let vm = await makeViewModel(image: image, attributes: .init(savedRotationPercent: 0.75)) // 90 degrees
        for applyColorFilters in [true, false] {
            let cropped = try await crop(image, with: vm, applyColorFilters: applyColorFilters)
            assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 2)
            try assertCorners(of: cropped, topLeft: .blue, topRight: .red, bottomLeft: .yellow, bottomRight: .green)
        }
    }

    func testCropOfFullImageUsesFullResolution() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 3200, height: 1600))
        let vm = await makeViewModel(image: image)
        let cropped = try await crop(image, with: vm, applyColorFilters: true)
        assertSize(cropped.size, CGSize(width: 1600, height: 1600), accuracy: 2)
        try assertCorners(of: cropped, topLeft: .red, topRight: .green, bottomLeft: .blue, bottomRight: .yellow)
    }

    func testRightAnglesDoNotAddTransparentEdges() async throws {
        // The height of the thumbnail is rounded, so the frame is a little larger than the picture.
        let image = TestImages.quadrants(size: CGSize(width: 2400, height: 1600))
        for (percent, frame, rotatedSize) in [(0.25, FrameType.square, CGSize(width: 1600, height: 2400)),
                                              (0.75, .square, CGSize(width: 1600, height: 2400)),
                                              (1, .origin, CGSize(width: 2400, height: 1600))] {
            let vm = await makeViewModel(image: image, attributes: .init(savedRotationPercent: percent))
            vm.frameSize = frame.frameSize(imageSize: try XCTUnwrap(vm.originImage).size, campusSize: CGSize(width: 390, height: 500))
            let cropped = try await crop(image, with: vm, applyColorFilters: true)
            try XCTContext.runActivity(named: "Rotation \(vm.rotatedDegrees)") { _ in
                assertSize(cropped.size, CGSize(width: frame == .origin ? 2400 : 1600, height: 1600), accuracy: 2)
                XCTAssertLessThanOrEqual(cropped.size.width, rotatedSize.width)
                XCTAssertLessThanOrEqual(cropped.size.height, rotatedSize.height)
                let colors = try ColorMap(cropped)
                for position in [0.1, 0.9] {
                    XCTAssertNotEqual(colors.color(atX: position, y: 0), .other, "top")
                    XCTAssertNotEqual(colors.color(atX: position, y: 1), .other, "bottom")
                    XCTAssertNotEqual(colors.color(atX: 0, y: position), .other, "left")
                    XCTAssertNotEqual(colors.color(atX: 1, y: position), .other, "right")
                }
            }
        }
    }

    func testPanIsScaledToFullImage() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 3200, height: 1600))
        let vm = await makeViewModel(image: image,
                                     attributes: .init(steadyPanOffset: CGSize(width: 400, height: 0)))
        let cropped = try await crop(image, with: vm, applyColorFilters: true)
        assertSize(cropped.size, CGSize(width: 1600, height: 1600), accuracy: 2)
        try assertCorners(of: cropped, topLeft: .red, topRight: .red, bottomLeft: .blue, bottomRight: .blue)
    }

    func testPanRotatesWithImage() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let vm = await makeViewModel(image: image,
                                     attributes: .init(steadyPanOffset: CGSize(width: 100, height: 0),
                                                       savedRotationPercent: 0.75)) // 90 degrees
        let cropped = try await crop(image, with: vm, applyColorFilters: true)
        assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 2)
        try assertCorners(of: cropped, topLeft: .blue, topRight: .red, bottomLeft: .blue, bottomRight: .red)
    }

    func testRotationIsClockwiseInEveryOrientation() async throws {
        for image in try TestImages.photosInEveryOrientation() {
            let vm = await makeViewModel(image: image,
                                         attributes: .init(steadyPanOffset: CGSize(width: 100, height: 0),
                                                           savedRotationPercent: 0.75)) // 90 degrees
            // The left half of the picture is in the frame, and its bottom ends up on the left.
            let top = try image.color(atX: 0.1, y: 0.1)
            let bottom = try image.color(atX: 0.1, y: 0.9)
            for applyColorFilters in [true, false] {
                let cropped = try await crop(image, with: vm, applyColorFilters: applyColorFilters)
                try XCTContext.runActivity(named: "Orientation \(image.imageOrientation.rawValue)") { _ in
                    assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 2)
                    try assertCorners(of: cropped, topLeft: bottom, topRight: top, bottomLeft: bottom, bottomRight: top)
                }
            }
        }
    }

    func testCropFollowsPanInEveryOrientation() async throws {
        for image in try TestImages.photosInEveryOrientation() {
            let vm = await makeViewModel(image: image,
                                         attributes: .init(steadyPanOffset: CGSize(width: 100, height: 0)))
            let cropped = try await crop(image, with: vm, applyColorFilters: true)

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
            let cropped = try await crop(image, with: vm, applyColorFilters: applyColorFilters)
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
        let cropped = try await crop(image, with: vm, applyColorFilters: true)
        assertSize(cropped.size, CGSize(width: 200, height: 200), accuracy: 1)
        try assertCorners(of: cropped, topLeft: .blue, topRight: .blue, bottomLeft: .yellow, bottomRight: .yellow)
    }

    func testPreviewCropOfSidewaysPhoto() async throws {
        let image = try sidewaysPhoto()
        let vm = await makeViewModel(image: image, frameSize: CGSize(width: 100, height: 50))
        let cropped = try await crop(image, with: vm, applyColorFilters: false)
        assertSize(cropped.size, CGSize(width: 400, height: 200), accuracy: 1)
        try assertCorners(of: cropped, topLeft: .blue, topRight: .red, bottomLeft: .yellow, bottomRight: .green)
    }

    func testCropNeedsAFrame() async {
        let image = TestImages.quadrants(size: CGSize(width: 40, height: 20))
        let vm = await makeViewModel(image: image, frameSize: .zero)
        let cropped = await vm.cropImage(originalImage: image, applyColorFilters: true)
        XCTAssertNil(cropped)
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
        try await waitUntil { try vm.targetImage?.color(atX: 0.1, y: 0.9) == .yellow }
    }

    func testConfirmReturnsFullSizeImageWithAllEdits() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 3200, height: 1600)) // edited as a 1600 x 800 thumbnail
        let attributes = ImageEditorParameters.Attributes(appliedFilter: InvertFilter(), steadyZoomScale: 2)
        let vm = await makeViewModel(image: image, attributes: attributes)
        let confirmed = await vm.confirmedResult()
        let result = try XCTUnwrap(confirmed)
        assertSize(result.image.size, CGSize(width: 800, height: 800), accuracy: 2)
        XCTAssertEqual(try result.image.color(atX: 0.1, y: 0.9), .yellow, "inverted blue")
        XCTAssertEqual(try result.image.color(atX: 0.9, y: 0.9), .blue, "inverted yellow")
        XCTAssertEqual(result.parameters.attributes, attributes)
        XCTAssertTrue(result.parameters.fullOriginalImage === image)
    }

    func testConfirmReportsFailure() async {
        let withoutImage = await CZImageEditorViewModel().confirmedResult()
        XCTAssertNil(withoutImage, "No image loaded")
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 40, height: 20)), frameSize: .zero)
        let withoutFrame = await vm.confirmedResult()
        XCTAssertNil(withoutFrame, "No frame to crop to")
    }

    // MARK: - Filter previews

    func testFilterWithoutOutputDoesNotHideOtherPreviews() async {
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 40, height: 20)),
                                     filters: [NoOutputFilter(), CZAirFilter()])
        await vm.loadFilterPreviews()
        XCTAssertEqual(vm.filteredImages.map(\.name), ["Air"])
    }

    func testFilterPreviewsAreLoadedForEveryFilter() async {
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 40, height: 20)),
                                     filters: [CZOriginalFilter(), CZCrystalFilter(), CZVividFilter(), CZAirFilter()])
        await vm.loadFilterPreviews()
        XCTAssertEqual(vm.filteredImages.map(\.name), ["Normal", "Crystal", "Vivid", "Air"])
    }

    func testFilterPreviewsAreSmall() async throws {
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 1600, height: 1200)),
                                     filters: [CZOriginalFilter()])
        await vm.loadFilterPreviews()
        let preview = try XCTUnwrap(vm.filteredImages.first).image
        assertSize(preview.size, CGSize(width: 300, height: 300), accuracy: 1)
        try assertCorners(of: preview, topLeft: .red, topRight: .green, bottomLeft: .blue, bottomRight: .yellow)
    }

    func testFilterPreviewsAreUpright() async throws {
        for image in try TestImages.photosInEveryOrientation() {
            let vm = await makeViewModel(image: image, frameSize: CGSize(width: 100, height: 50),
                                         filters: [CZOriginalFilter()])
            await vm.loadFilterPreviews()
            let preview = try XCTUnwrap(vm.filteredImages.first).image
            try XCTContext.runActivity(named: "Orientation \(image.imageOrientation.rawValue)") { _ in
                assertSize(preview.size, CGSize(width: 400, height: 200), accuracy: 1)
                try assertCorners(of: preview,
                                  topLeft: image.color(atX: 0.1, y: 0.1), topRight: image.color(atX: 0.9, y: 0.1),
                                  bottomLeft: image.color(atX: 0.1, y: 0.9), bottomRight: image.color(atX: 0.9, y: 0.9))
            }
        }
    }

    func testLatestFilterPreviewsWin() async throws {
        let monitor = RenderMonitor()
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 400, height: 200)),
                                     filters: [CZOriginalFilter(), CZOriginalFilter(), CZOriginalFilter()],
                                     renderer: monitor.makeRenderer())
        let countBefore = monitor.renderCount
        monitor.pause()
        vm.steadyPanOffset = CGSize(width: 100, height: 0) // left half
        let outdated = Task { await vm.loadFilterPreviews() }
        try await waitUntil { monitor.renderCount == countBefore + 1 }
        vm.steadyPanOffset = CGSize(width: -100, height: 0) // right half
        let latest = Task { await vm.loadFilterPreviews() }
        await Task.yield()
        monitor.resume()
        await outdated.value
        await latest.value

        XCTAssertEqual(monitor.renderCount - countBefore, 4, "The outdated run should stop after its first preview")
        XCTAssertEqual(vm.filteredImages.map(\.id), [0, 1, 2])
        for preview in vm.filteredImages {
            try assertCorners(of: preview.image, topLeft: .green, topRight: .green, bottomLeft: .yellow, bottomRight: .yellow)
        }
    }

    // MARK: - Rendering in the background

    func testNothingIsRenderedOnTheMainThread() async throws {
        let monitor = RenderMonitor()
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 40, height: 20)),
                                     filters: [CZOriginalFilter()],
                                     renderer: monitor.makeRenderer())
        vm.selectFilter(InvertFilter())
        try await waitUntil { try vm.targetImage?.color(atX: 0.1, y: 0.9) == .yellow }
        await vm.loadFilterPreviews()
        let result = await vm.confirmedResult()
        XCTAssertNotNil(result)
        XCTAssertEqual(monitor.renderCount, 4, "loading, choosing a filter, one preview and confirming")
        XCTAssertFalse(monitor.usedMainThread)
    }

    func testChangesDuringRenderingLeadToOneMoreImage() async throws {
        let monitor = RenderMonitor()
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 40, height: 20)),
                                     renderer: monitor.makeRenderer())
        let countBefore = monitor.renderCount
        monitor.pause()
        for step in 0...100 {
            vm.saturationPercent = 0.5 - Double(step) * 0.0025 // ends at 0.25, which is gray
            vm.applyFiltersToTarget()
            await Task.yield()
        }
        try await waitUntil { monitor.renderCount == countBefore + 1 }
        monitor.resume()
        try await waitUntil { try vm.targetImage?.color(atX: 0.1, y: 0.1) == .other }
        XCTAssertEqual(monitor.renderCount - countBefore, 2)
    }

    func testChangeWhileReloadingIsDiscarded() async throws {
        let monitor = RenderMonitor()
        let image = TestImages.quadrants(size: CGSize(width: 40, height: 20))
        let vm = await makeViewModel(image: image, renderer: monitor.makeRenderer())
        let countBefore = monitor.renderCount

        // The editor appears again, and the user chooses a filter before it has loaded.
        monitor.pause()
        let reload = Task {
            await vm.initializeVM(fullImage: image, parameters: ImageEditorParameters(), filters: [], thumbnailMaxSize: 1600)
        }
        try await waitUntil { monitor.renderCount == countBefore + 1 }
        vm.selectFilter(InvertFilter())
        await Task.yield()
        monitor.resume()
        await reload.value
        try await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertEqual(vm.outputAttributes(), ImageEditorParameters.Attributes())
        XCTAssertEqual(try XCTUnwrap(vm.targetImage).color(atX: 0.1, y: 0.9), .blue, "the picture has to match the attributes")
    }

    func testFiltersThatMoveOrResizeTheImageKeepItsSize() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let transforms = [CGAffineTransform(scaleX: 1.5, y: 1.5), CGAffineTransform(scaleX: 0.5, y: 0.5),
                          CGAffineTransform(translationX: 40, y: 0)]
        for transform in transforms {
            let vm = await makeViewModel(image: image, attributes: .init(appliedFilter: TransformFilter(transform)))
            assertSize(try XCTUnwrap(vm.targetImage).size, image.size)
        }
    }

    func testChangeDuringRenderingIsNotLost() async throws {
        let vm = await makeViewModel(image: TestImages.quadrants(size: CGSize(width: 1600, height: 800)))
        vm.selectFilter(InvertFilter())
        await Task.yield() // lets rendering start
        vm.selectFilter(CZOriginalFilter())
        vm.saturationPercent = 0.25
        vm.applyFiltersToTarget()
        try await waitUntil {
            try vm.targetImage?.color(atX: 0.1, y: 0.9) == .other && vm.targetImage?.color(atX: 0.1, y: 0.1) == .other
        }
    }

    func testRevertDiscardsUnfinishedRendering() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 1600, height: 800))
        let vm = await makeViewModel(image: image)
        vm.selectFilter(InvertFilter())
        await Task.yield() // lets rendering start
        vm.revertChanges()
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertTrue(vm.targetImage === image)

        // Later edits still work.
        vm.selectFilter(InvertFilter())
        try await waitUntil { try vm.targetImage?.color(atX: 0.1, y: 0.9) == .yellow }
    }

    func testSavedEditsAreShownFromTheStart() async throws {
        let vm = CZImageEditorViewModel()
        var firstShownImage: UIImage?
        let subscription = vm.$targetImage.sink { image in
            firstShownImage = firstShownImage ?? image
        }
        await vm.initializeVM(fullImage: TestImages.quadrants(size: CGSize(width: 40, height: 20)),
                              parameters: ImageEditorParameters(attributes: .init(appliedFilter: InvertFilter())),
                              filters: [],
                              thumbnailMaxSize: 1600)
        subscription.cancel()
        XCTAssertEqual(try XCTUnwrap(firstShownImage).color(atX: 0.1, y: 0.9), .yellow)
    }

    func testRotationIsLeftToTheView() async throws {
        let image = TestImages.quadrants(size: CGSize(width: 400, height: 200))
        let vm = await makeViewModel(image: image, attributes: .init(savedRotationPercent: 0.6))
        let shown = try XCTUnwrap(vm.targetImage)
        assertSize(shown.size, image.size)
        try assertCorners(of: shown, topLeft: .red, topRight: .green, bottomLeft: .blue, bottomRight: .yellow)
    }
}

/// Renders like the editor does, but can be paused and keeps track of what happened.
private final class RenderMonitor {
    private let context = CIContext()
    private let condition = NSCondition()
    private var isPaused = false
    private var startedCount = 0
    private var startedOnMainThread = false

    /// Includes an image that is waiting for resume().
    var renderCount: Int { locked { startedCount } }
    var usedMainThread: Bool { locked { startedOnMainThread } }

    func pause() { locked { isPaused = true } }

    func resume() {
        locked { isPaused = false }
        condition.broadcast()
    }

    func makeRenderer() -> BackgroundRenderer {
        BackgroundRenderer { image, rect in
            self.condition.lock()
            self.startedCount += 1
            if Thread.isMainThread { self.startedOnMainThread = true }
            while self.isPaused && !Thread.isMainThread { self.condition.wait() }
            self.condition.unlock()
            return self.context.createCGImage(image, from: rect)
        }
    }

    private func locked<Value>(_ body: () -> Value) -> Value {
        condition.lock()
        defer { condition.unlock() }
        return body()
    }
}

private final class TransformFilter: CIFilter {
    @objc dynamic var inputImage: CIImage?
    private var transform = CGAffineTransform.identity

    convenience init(_ transform: CGAffineTransform) {
        self.init()
        self.transform = transform
    }

    override var outputImage: CIImage? { inputImage?.transformed(by: transform) }
}

private final class NoOutputFilter: CIFilter {
    @objc dynamic var inputImage: CIImage?
    override var outputImage: CIImage? { nil }
}

private final class InvertFilter: CIFilter {
    @objc dynamic var inputImage: CIImage?
    override var outputImage: CIImage? { inputImage?.applyingFilter("CIColorInvert") }
}
