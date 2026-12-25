//
//  PictureView.swift
//  CZImageEditor
//

import SwiftUI

/// The picture behind the frame, the way the user has rotated, zoomed and moved it.
struct PictureView: View {
    let image: UIImage
    let rotation: Angle
    let zoomScale: CGFloat
    let offset: CGSize
    
    var body: some View {
        Image(uiImage: image)
            .rotationEffect(rotation)
            .scaleEffect(zoomScale)
            .offset(offset)
    }
}
