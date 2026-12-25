//
//  CZImageEditorViewModel.swift
//  TestingForPhotoEditor
//
//  Created by Kaiyi Zhao on 8/1/22.
//

import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

class CZImageEditorViewModel: ObservableObject {
    @Published var originImage: UIImage? = nil
    @Published var targetImage: UIImage? = nil
    @Published var filteredImages: [FilteredImage] = []
    var originFullImage: UIImage? = nil
    
    var frameSize: CGSize = .zero
    
    @Published var selectedFilter: CIFilter? = nil
    let context = CIContext()
    var filters: [CIFilter] = []
    
    // Editing values
    @Published var steadyPanOffset: CGSize = .zero
    @Published var steadyZoomScale: CGFloat = 1
    @Published var rotationPercent: Double = 0.5
    @Published var brightnessPercent: Double = 0.5
    @Published var contrastPercent: Double = 0.5
    @Published var saturationPercent: Double = 0.5
    @Published var sharpenPercent: Double = 0.5
    @Published var warmthPercent: Double = 0.5
    
    var roundedZoomScale: Double {
        round(steadyZoomScale * 10000) / 10000.0
    }
    var rotatedAngle: Double {
        Angle(degrees: rotatedDegrees).radians
    }
    var rotatedDegrees: Double {
        EditOption.rotation.calculatedValue(percent: rotationPercent)
    }
    var initZoomScale: CGFloat {
        guard let originalPictureSize = originImage?.size else { return 1 }
        return frameSize.maxRatio(with: originalPictureSize)
    }
    
    func initializeVM(fullImage: UIImage, parameters: ImageEditorParameters, filters: [CIFilter], thumbnailMaxSize: CGFloat) async {
        let imageSize = fullImage.size
        let targetSize = imageSize * CGSize(width: thumbnailMaxSize, height: thumbnailMaxSize).minRatio(with: imageSize)
        
        var editingImage = fullImage
        if max(imageSize.width, imageSize.height) > thumbnailMaxSize, let thumbnail = await fullImage.byPreparingThumbnail(ofSize: targetSize) {
            editingImage = thumbnail
        }
        await MainActor.run { [editingImage] in
            // Publishing originImage makes the view load the filter previews, so set what they need first.
            self.filters = filters
            originFullImage = fullImage
            originImage = editingImage
            targetImage = editingImage
            loadAttributes(attributes: parameters.attributes)
            applyFiltersToTarget()
        }
    }
    
    func loadAttributes(attributes: ImageEditorParameters.Attributes) {
        setSelectedFilter(attributes.appliedFilter)
        steadyPanOffset = attributes.steadyPanOffset
        steadyZoomScale = attributes.steadyZoomScale
        rotationPercent = attributes.savedRotationPercent
        brightnessPercent = attributes.savedBrightnessPercent
        contrastPercent = attributes.savedContrastPercent
        saturationPercent = attributes.savedSaturationPercent
        sharpenPercent = attributes.savedSharpenPercent
        warmthPercent = attributes.savedWarmthPercent
    }
    
    func outputAttributes() -> ImageEditorParameters.Attributes {
        .init(appliedFilter: selectedFilter, steadyPanOffset: steadyPanOffset, steadyZoomScale: roundedZoomScale, savedRotationPercent: rotationPercent, savedBrightnessPercent: brightnessPercent, savedContrastPercent: contrastPercent, savedSaturationPercent: saturationPercent, savedSharpenPercent: sharpenPercent, savedWarmthPercent: warmthPercent)
    }
    
    func outputParameters() -> ImageEditorParameters {
        ImageEditorParameters(fullOriginalImage: originFullImage, attributes: outputAttributes())
    }
    
    func selectFilter(_ filter: CIFilter) {
        setSelectedFilter(filter)
        applyFiltersToTarget()
    }
    
    private func setSelectedFilter(_ filter: CIFilter?) {
        // The original filter doesn't change the image, so it is the same as having no filter.
        selectedFilter = filter is CZOriginalFilter ? nil : filter
    }
    
    /// Shows the original image again. Nothing is saved until the user confirms.
    func revertChanges() {
        loadAttributes(attributes: .init())
        targetImage = originImage
    }
    
    /// The edited image in full size with the parameters that produced it, or nil if it can't be created.
    func confirmedResult() -> (image: UIImage, parameters: ImageEditorParameters)? {
        guard let originFullImage = originFullImage,
              let finalImage = cropImage(originalImage: originFullImage, applyColorFilters: true)
        else { return nil }
        return (finalImage, outputParameters())
    }
    
    func loadFilterPreviews() async {
        guard let originImage = originImage, let editImage = cropImage(originalImage: originImage, applyColorFilters: false) else { return }
        await MainActor.run {
            filteredImages.removeAll(keepingCapacity: true)
        }
        
        let ciImage = CIImage(image: editImage)
        
        for (id, filter) in filters.enumerated() {
            filter.setValue(ciImage, forKey: kCIInputImageKey)
            guard let outputImage = filter.outputImage else { continue }
            
            if let cgimg = context.createCGImage(outputImage, from: outputImage.extent) {
                DispatchQueue.main.async { [weak self] in
                    if self?.filteredImages.contains(where: { $0.id == id }) == false {
                        let displayName = (filter.attributes[kCIAttributeFilterDisplayName] as? String) ?? "Unknown"
                        self?.filteredImages.append(FilteredImage(id: id, image: UIImage(cgImage: cgimg), filter: filter, name: displayName))
                    }
                }
            }
        }
    }
    
    func cropImage(originalImage: UIImage, applyColorFilters: Bool) -> UIImage? {
        guard frameSize != .zero, let alteredOriginalImage = applyColorFilters ? applyFilters(input: originalImage) : originalImage.rotate(radians: Float(rotatedAngle)),
              let cgImg = alteredOriginalImage.cgImage
        else { return nil }
        
//        print("alteredOriginalImage:\(alteredOriginalImage), orientation: \(originalImage.imageOrientation)")
        
        let fullWidth = alteredOriginalImage.size.width
        let editingWidth = targetImage?.size.width ?? fullWidth
        let extraScale = fullWidth / editingWidth
        

        let zoomScale = initZoomScale * steadyZoomScale / extraScale
        let panOffsetBeforeRotation = steadyPanOffset * extraScale
        let panOffset = panOffsetBeforeRotation.rotatedVector(radians: rotatedAngle)
        
        // adjust frame rect based on picture orientation
        // (without color filters the image is redrawn upright, so don't use the orientation of originalImage)
        let orientation = alteredOriginalImage.imageOrientation
        let scaledFrameSize = frameSize / zoomScale
        
        var adjustedPanOffset: CGSize = panOffset
        switch orientation {
        case .up:
//            print("orientation: up 5") // checked
            break
        case .upMirrored:
//            print("orientation: upMirrored")
            adjustedPanOffset = panOffset.reverseWidth()
        case .down:
//            print("orientation: down") // checked
            adjustedPanOffset = panOffset.reverseWidthHeight()
        case .downMirrored:
//            print("orientation: downMirrored")
            adjustedPanOffset = panOffset.reverseHeight()
        case .left:
//            print("orientation: left") // checked
            adjustedPanOffset = panOffset.rotatedVector(radians: Double.pi / 2)
        case .leftMirrored:
//            print("orientation: leftMirrored")
            adjustedPanOffset = panOffset.rotatedVector(radians: Double.pi / 2).reverseWidth()
        case .right:
//            print("orientation: right") // checked
            adjustedPanOffset = panOffset.rotatedVector(radians: -Double.pi / 2)
        case .rightMirrored:
//            print("orientation: rightMirrored")
            adjustedPanOffset = panOffset.rotatedVector(radians: -Double.pi / 2).reverseWidth()
        @unknown default: break
        }
//        print("panOffset: \(panOffset), adjustedPanOffset: \(adjustedPanOffset)")
        
        var adjustedPicCenter = alteredOriginalImage.size.center
        var adjustedFrameSize = scaledFrameSize
        switch orientation {
        case .up, .upMirrored, .down, .downMirrored: break
        case .left, .leftMirrored, .right, .rightMirrored:
            adjustedPicCenter = CGPoint(x: adjustedPicCenter.y, y: adjustedPicCenter.x)
            adjustedFrameSize = CGSize(width: scaledFrameSize.height, height: scaledFrameSize.width)
        @unknown default: break
        }
        
        let frameCenter = adjustedPicCenter - adjustedPanOffset
        let frameOrigin = frameCenter - (adjustedFrameSize / 2)
        // sizes are in points, but CGImage is cropped in pixels
        let pixelsPerPoint = alteredOriginalImage.scale
        let cropRect = CGRect(origin: frameOrigin, size: adjustedFrameSize)
            .applying(CGAffineTransform(scaleX: pixelsPerPoint, y: pixelsPerPoint))

        guard let croppedImage = cgImg.cropping(to: cropRect) else { return nil }
        
        return UIImage(cgImage: croppedImage, scale: alteredOriginalImage.scale, orientation: alteredOriginalImage.imageOrientation)
    }
    
    func applyFiltersToTarget() {
        guard let originImage = originImage else { return }
        targetImage = applyFilters(input: originImage)
    }
    
    func applyFilters(input: UIImage) -> UIImage? {
        var ciImage = CIImage(image: input)

        // apply rotation (positive angles are counterclockwise in Core Image)
        // The pixels are rotated before imageOrientation is applied, and mirroring them turns the rotation around.
        let isMirrored = [.upMirrored, .downMirrored, .leftMirrored, .rightMirrored].contains(input.imageOrientation)
        ciImage = ciImage?.applyingFilter("CIAffineTransform",
                                          parameters: [kCIInputTransformKey: CGAffineTransform(rotationAngle: isMirrored ? rotatedAngle : -rotatedAngle)])
        
        // apply selected filter
        if let selectedFilter = selectedFilter {
            selectedFilter.setValue(ciImage, forKey: kCIInputImageKey)
            ciImage = selectedFilter.outputImage ?? ciImage
        }
        
        // apply saturation brightness contrast
        let calSaturation = EditOption.saturation.calculatedValue(percent: saturationPercent)
        let calBrightness = EditOption.brightness.calculatedValue(percent: brightnessPercent)
        let calContrast = EditOption.contrast.calculatedValue(percent: contrastPercent)
        
        ciImage = ciImage?.applyingFilter("CIColorControls",
                               parameters: [kCIInputContrastKey: calContrast, // default: 1.0
                                          kCIInputSaturationKey: calSaturation, // default: 1.0
                                          kCIInputBrightnessKey: calBrightness]) // default: 0.0
        
        // apply temperature filter
        let calWarmth = EditOption.warmth.calculatedValue(percent: warmthPercent)
        ciImage = ciImage?.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: calWarmth, y: 0)])
        
        // apply Sharpness filter
        let calSharpen = EditOption.sharpen.calculatedValue(percent: sharpenPercent)
        ciImage = ciImage?.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: calSharpen])
        
        guard let outputImage = ciImage else { return nil }
        if let cgimg = context.createCGImage(outputImage, from: outputImage.extent) {
            return UIImage(cgImage: cgimg, scale: input.scale, orientation: input.imageOrientation)
        }
        return nil
    }
}
