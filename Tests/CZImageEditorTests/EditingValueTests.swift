import CoreImage
import XCTest
@testable import CZImageEditor

final class EditingValueTests: XCTestCase {
    func testMiddleOfEverySliderIsItsDefault() {
        XCTAssertEqual(EditOption.rotation.calculatedValue(percent: 0.5), 0, accuracy: 0.0001)
        XCTAssertEqual(EditOption.brightness.calculatedValue(percent: 0.5), 0, accuracy: 0.0001)
        XCTAssertEqual(EditOption.contrast.calculatedValue(percent: 0.5), 1, accuracy: 0.0001)
        XCTAssertEqual(EditOption.saturation.calculatedValue(percent: 0.5), 1, accuracy: 0.0001)
        XCTAssertEqual(EditOption.warmth.calculatedValue(percent: 0.5), 6500, accuracy: 0.0001)
        XCTAssertEqual(EditOption.sharpen.calculatedValue(percent: 0.5), 0.4, accuracy: 0.0001)
    }

    func testRotationRange() {
        XCTAssertEqual(EditOption.rotation.calculatedValue(percent: 0), -180, accuracy: 0.0001)
        XCTAssertEqual(EditOption.rotation.calculatedValue(percent: 1), 180, accuracy: 0.0001)
    }

    func testDefaultAttributesAreEqual() {
        XCTAssertEqual(ImageEditorParameters().attributes, ImageEditorParameters.Attributes())
    }

    func testAnyChangeMakesAttributesDifferent() {
        typealias Attributes = ImageEditorParameters.Attributes
        let changed: [Attributes] = [
            Attributes(appliedFilter: CZVividFilter()),
            Attributes(steadyPanOffset: CGSize(width: 1, height: 0)),
            Attributes(steadyZoomScale: 1.5),
            Attributes(savedRotationPercent: 0.6),
            Attributes(savedBrightnessPercent: 0.6),
            Attributes(savedContrastPercent: 0.6),
            Attributes(savedSaturationPercent: 0.6),
            Attributes(savedSharpenPercent: 0.6),
            Attributes(savedWarmthPercent: 0.6),
        ]
        for attributes in changed {
            XCTAssertNotEqual(attributes, Attributes())
        }
    }
}

final class CustomFilterTests: XCTestCase {
    private let filters: [(filter: CIFilter, name: String)] = [
        (CZOriginalFilter(), "Normal"),
        (CZCrystalFilter(), "Crystal"),
        (CZVividFilter(), "Vivid"),
        (CZAirFilter(), "Air"),
    ]

    func testDisplayNames() {
        for (filter, name) in filters {
            XCTAssertEqual(filter.attributes[kCIAttributeFilterDisplayName] as? String, name)
        }
    }

    func testFiltersNeedAnInputImage() {
        for (filter, name) in filters {
            XCTAssertNil(filter.outputImage, name)
            filter.setValue(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 10, height: 10)),
                            forKey: kCIInputImageKey)
            XCTAssertNotNil(filter.outputImage, name)
        }
    }

    func testFiltersKeepTheSizeOfTheImage() {
        let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 10, height: 10))
        for (filter, name) in filters {
            filter.setValue(image, forKey: kCIInputImageKey)
            XCTAssertEqual(filter.outputImage?.extent, image.extent, name)
        }
    }

    func testFiltersAreAvailableByNameOnceRegistered() {
        CustomFiltersVendor.registerFilters()
        XCTAssertTrue(CIFilter(name: "CZOriginal") is CZOriginalFilter)
        XCTAssertTrue(CIFilter(name: "CZCrystal") is CZCrystalFilter)
        XCTAssertTrue(CIFilter(name: "CZVivid") is CZVividFilter)
        XCTAssertTrue(CIFilter(name: "CZAir") is CZAirFilter)
    }
}
