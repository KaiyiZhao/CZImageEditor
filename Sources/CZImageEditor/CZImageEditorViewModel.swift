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

@MainActor
class CZImageEditorViewModel: ObservableObject {
    @Published var originImage: UIImage? = nil
    /// originImage with the filter and color edits. The view does the rotation, zooming and panning.
    @Published var targetImage: UIImage? = nil
    @Published var filteredImages: [FilteredImage] = []
    var originFullImage: UIImage? = nil
    
    var frameSize: CGSize = .zero
    
    @Published var selectedFilter: CIFilter? = nil
    var filters: [CIFilter] = []
    
    private let renderer: BackgroundRenderer
    private var originCIImage: CIImage? = nil
    private var targetRenderTask: Task<Void, Never>? = nil
    private var targetIsOutdated = false
    private var latestPreviewRun = 0
    
    // Editing values
    @Published var steadyPanOffset: CGSize = .zero
    @Published var steadyZoomScale: CGFloat = 1
    @Published var rotationPercent: Double = 0.5
    @Published var brightnessPercent: Double = 0.5
    @Published var contrastPercent: Double = 0.5
    @Published var saturationPercent: Double = 0.5
    @Published var sharpenPercent: Double = 0.5
    @Published var warmthPercent: Double = 0.5
    
    init(renderer: BackgroundRenderer = BackgroundRenderer()) {
        self.renderer = renderer
    }
    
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
        // Rendering time depends on the number of pixels, so ignore the scale of @2x and @3x images here.
        let pixelSize = fullImage.size * fullImage.scale
        var editingImage = fullImage
        if max(pixelSize.width, pixelSize.height) > thumbnailMaxSize, let cgImage = fullImage.cgImage {
            let targetSize = pixelSize * CGSize(width: thumbnailMaxSize, height: thumbnailMaxSize).minRatio(with: pixelSize)
            let unscaledImage = UIImage(cgImage: cgImage, scale: 1, orientation: fullImage.imageOrientation)
            editingImage = await unscaledImage.byPreparingThumbnail(ofSize: targetSize) ?? fullImage
        }
        // Render saved edits before showing anything, so the unedited image doesn't flash up first.
        let editingCIImage = CIImage(image: editingImage)
        var editedImage: UIImage? = nil
        if let editingCIImage = editingCIImage {
            editedImage = await render(colorEdited(editingCIImage, with: parameters.attributes), like: editingImage)
        }
        
        // The saved edits replace changes made while loading.
        cancelTargetRendering()
        // Publishing originImage makes the view load the filter previews, so set what they need first.
        self.filters = filters
        originFullImage = fullImage
        originCIImage = editingCIImage
        originImage = editingImage
        targetImage = editedImage ?? editingImage
        loadAttributes(attributes: parameters.attributes)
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
        cancelTargetRendering()
        loadAttributes(attributes: .init())
        targetImage = originImage
    }
    
    /// The edited image in full size with the parameters that produced it, or nil if it can't be created.
    func confirmedResult() async -> (image: UIImage, parameters: ImageEditorParameters)? {
        guard let originFullImage = originFullImage else { return nil }
        let parameters = outputParameters()
        guard let finalImage = await cropImage(originalImage: originFullImage, applyColorFilters: true) else { return nil }
        return (finalImage, parameters)
    }
    
    // MARK: - Filter previews
    
    /// Replaces the previews one by one. A newer call takes over from one that is still running.
    func loadFilterPreviews() async {
        latestPreviewRun += 1
        let run = latestPreviewRun
        guard let originImage = originImage, let croppedImage = croppedCIImage(of: originImage, applyColorFilters: false) else { return }
        
        // Previews are shown at 100 x 100 points, so 300 pixels are enough for every screen.
        let croppedSize = croppedImage.extent.size
        let previewScale = min(1, 300 / min(croppedSize.width, croppedSize.height))
        let previewRect = CGRect(x: 0, y: 0,
                                 width: (croppedSize.width * previewScale).rounded(.down),
                                 height: (croppedSize.height * previewScale).rounded(.down))
        
        var previews: [FilteredImage] = []
        for (id, filter) in filters.enumerated() {
            filter.setValue(croppedImage, forKey: kCIInputImageKey)
            guard let outputImage = filter.outputImage else { continue }
            
            let previewImage = outputImage.transformed(by: CGAffineTransform(scaleX: previewScale, y: previewScale), highQualityDownsample: true)
            let renderedImage = await renderer.render(previewImage, from: previewRect)
            guard run == latestPreviewRun else { return }
            guard let cgImage = renderedImage else { continue }
            
            let displayName = (filter.attributes[kCIAttributeFilterDisplayName] as? String) ?? "Unknown"
            previews.append(FilteredImage(id: id, image: UIImage(cgImage: cgImage, scale: 1, orientation: originImage.imageOrientation), filter: filter, name: displayName))
            filteredImages = previews + filteredImages.filter { $0.id > id }
        }
        filteredImages = previews
    }
    
    // MARK: - Cropping
    
    func cropImage(originalImage: UIImage, applyColorFilters: Bool) async -> UIImage? {
        guard let croppedImage = croppedCIImage(of: originalImage, applyColorFilters: applyColorFilters) else { return nil }
        return await render(croppedImage, like: originalImage)
    }
    
    /// The part of the rotated image that is inside the frame, with its origin at zero.
    private func croppedCIImage(of image: UIImage, applyColorFilters: Bool) -> CIImage? {
        guard frameSize.width > 0, frameSize.height > 0,
              let originImage = originImage, var ciImage = CIImage(image: image)
        else { return nil }
        
        let imageExtent = ciImage.extent
        if applyColorFilters {
            ciImage = colorEdited(ciImage, with: outputAttributes())
        }
        
        // The frame is in points on the screen, the pan offset in points of originImage. Convert both to pixels of image.
        // Compare the longer sides, because they lose the least when a thumbnail's size is rounded.
        let extraScale = max(image.size.width, image.size.height) / max(originImage.size.width, originImage.size.height)
        let zoomScale = initZoomScale * steadyZoomScale / extraScale
        var framePixelSize = frameSize / zoomScale * image.scale
        var panPixelOffset = (steadyPanOffset * extraScale * image.scale).rotatedVector(radians: rotatedAngle)
        
        // Core Image works on the pixels as they are stored, before the orientation is applied.
        switch image.imageOrientation {
        case .up: break
        case .upMirrored: panPixelOffset = panPixelOffset.reverseWidth()
        case .down: panPixelOffset = panPixelOffset.reverseWidthHeight()
        case .downMirrored: panPixelOffset = panPixelOffset.reverseHeight()
        case .left: panPixelOffset = panPixelOffset.rotatedVector(radians: Double.pi / 2)
        case .leftMirrored: panPixelOffset = panPixelOffset.rotatedVector(radians: Double.pi / 2).reverseWidth()
        case .right: panPixelOffset = panPixelOffset.rotatedVector(radians: -Double.pi / 2)
        case .rightMirrored: panPixelOffset = panPixelOffset.rotatedVector(radians: -Double.pi / 2).reverseWidth()
        @unknown default: break
        }
        switch image.imageOrientation {
        case .left, .leftMirrored, .right, .rightMirrored:
            framePixelSize = CGSize(width: framePixelSize.height, height: framePixelSize.width)
        default: break
        }
        // Mirroring also turns the rotation around. Positive angles are counterclockwise in Core Image.
        let isMirrored = [.upMirrored, .downMirrored, .leftMirrored, .rightMirrored].contains(image.imageOrientation)
        let angle = isMirrored ? rotatedAngle : -rotatedAngle
        
        // Rotate around the center of the image, then move the frame's bottom left corner to zero.
        // The y axis points up here, but down in panPixelOffset.
        let cropSize = CGSize(width: max(1, framePixelSize.width.rounded()), height: max(1, framePixelSize.height.rounded()))
        var transform = CGAffineTransform(translationX: -imageExtent.midX, y: -imageExtent.midY)
            .concatenating(CGAffineTransform(rotationAngle: angle))
            .concatenating(CGAffineTransform(translationX: cropSize.width / 2 + panPixelOffset.width, y: cropSize.height / 2 - panPixelOffset.height))
        // Moving by whole pixels keeps an image that isn't rotated perfectly sharp.
        transform.tx.round()
        transform.ty.round()
        
        let croppedImage = ciImage.transformed(by: transform).cropped(to: CGRect(origin: .zero, size: cropSize))
        guard !croppedImage.extent.isEmpty else { return nil }
        // Rotating by a right angle can make the extent larger by a tiny fraction of a pixel. Rendering would round
        // that up to a whole pixel, which would be transparent.
        return croppedImage.cropped(to: croppedImage.extent.insetBy(dx: 0.001, dy: 0.001).integral)
    }
    
    // MARK: - Color edits
    
    /// Updates targetImage in the background. While one image is being rendered, any number of further changes lead
    /// to only one more, with the latest values, so rendering can't fall behind a slider.
    func applyFiltersToTarget() {
        targetIsOutdated = true
        guard targetRenderTask == nil else { return }
        targetRenderTask = Task {
            while !Task.isCancelled, targetIsOutdated, let originImage = originImage, let originCIImage = originCIImage {
                targetIsOutdated = false
                let editedImage = await render(colorEdited(originCIImage, with: outputAttributes()), like: originImage)
                if !Task.isCancelled, let editedImage = editedImage {
                    targetImage = editedImage
                }
            }
            // After cancelling, targetRenderTask can already be a newer task.
            if !Task.isCancelled {
                targetRenderTask = nil
            }
        }
    }
    
    private func cancelTargetRendering() {
        targetRenderTask?.cancel()
        targetRenderTask = nil
    }
    
    private func colorEdited(_ image: CIImage, with attributes: ImageEditorParameters.Attributes) -> CIImage {
        var editedImage = image
        
        // apply selected filter
        if let filter = attributes.appliedFilter {
            filter.setValue(image, forKey: kCIInputImageKey)
            editedImage = filter.outputImage ?? image
        }
        
        let calSaturation = EditOption.saturation.calculatedValue(percent: attributes.savedSaturationPercent)
        let calBrightness = EditOption.brightness.calculatedValue(percent: attributes.savedBrightnessPercent)
        let calContrast = EditOption.contrast.calculatedValue(percent: attributes.savedContrastPercent)
        let calWarmth = EditOption.warmth.calculatedValue(percent: attributes.savedWarmthPercent)
        let calSharpen = EditOption.sharpen.calculatedValue(percent: attributes.savedSharpenPercent)
        
        editedImage = editedImage
            // apply saturation brightness contrast
            .applyingFilter("CIColorControls",
                            parameters: [kCIInputContrastKey: calContrast, // default: 1.0
                                       kCIInputSaturationKey: calSaturation, // default: 1.0
                                       kCIInputBrightnessKey: calBrightness]) // default: 0.0
            // apply temperature filter
            .applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: calWarmth, y: 0)])
            // apply Sharpness filter
            .applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: calSharpen])
            // some filters, such as blurs, make the image larger
            .cropped(to: image.extent)
        
        // Others make it smaller. Fill it up, so that it always covers the same area as the original.
        if editedImage.extent != image.extent {
            editedImage = editedImage.composited(over: CIImage(color: .clear).cropped(to: image.extent))
        }
        return editedImage
    }
    
    private func render(_ image: CIImage, like original: UIImage) async -> UIImage? {
        guard let cgImage = await renderer.render(image, from: image.extent) else { return nil }
        return UIImage(cgImage: cgImage, scale: original.scale, orientation: original.imageOrientation)
    }
}
