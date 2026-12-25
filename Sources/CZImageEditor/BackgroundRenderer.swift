//
//  BackgroundRenderer.swift
//  CZImageEditor
//

@preconcurrency import CoreImage

/// Renders images one after another without blocking the main thread.
///
/// A CIImage is only a description of the work to do, and it can't be changed. That makes it cheap to create on the
/// main thread, where the filters and the editing values live, and safe to render on another one.
final class BackgroundRenderer {
    private let queue = DispatchQueue(label: "CZImageEditor.BackgroundRenderer", qos: .userInitiated)
    private let createCGImage: (CIImage, CGRect) -> CGImage?
    
    init(createCGImage: @escaping (CIImage, CGRect) -> CGImage?) {
        self.createCGImage = createCGImage
    }
    
    convenience init() {
        let context = CIContext()
        self.init { image, rect in context.createCGImage(image, from: rect) }
    }
    
    func render(_ image: CIImage, from rect: CGRect) async -> CGImage? {
        guard rect.width >= 1, rect.height >= 1 else { return nil }
        let createCGImage = createCGImage
        return await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: createCGImage(image, rect))
            }
        }
    }
}
