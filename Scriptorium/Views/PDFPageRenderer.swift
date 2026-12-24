//
//  PDFPageRenderer.swift
//  Scriptorium
//

import CoreGraphics
import PDFKit
import SwiftUI

#if os(macOS)
import AppKit
#elseif os(iOS) || os(visionOS)
import UIKit
#endif

/// Helper multiplatform che renderizza una `PDFPage` ad alta risoluzione su `Image`.
enum PDFPageRenderer {
    /// Dimensione effettiva della pagina tenendo conto della rotazione PDF.
    static func displaySize(for page: PDFPage, box: PDFDisplayBox = .cropBox) -> CGSize {
        let bounds = page.bounds(for: box)
        let normalizedRotation = ((page.rotation % 360) + 360) % 360
        if normalizedRotation == 90 || normalizedRotation == 270 {
            return CGSize(width: bounds.height, height: bounds.width)
        }
        return bounds.size
    }

    /// Renderizza la `PDFPage` in un `CGImage` ad alta risoluzione.
    static func renderCGImage(
        for page: PDFPage,
        targetSize: CGSize,
        scale: CGFloat = 2.0,
        box: PDFDisplayBox = .cropBox
    ) -> CGImage? {
        let pageSize = displaySize(for: page, box: box)
        guard pageSize.width > 0, pageSize.height > 0,
              targetSize.width > 0, targetSize.height > 0 else {
            return nil
        }

        let effectiveScale = max(scale, 2.0)
        let aspectFitScale = min(
            targetSize.width / pageSize.width,
            targetSize.height / pageSize.height
        )
        let renderedWidth = max(Int(ceil(pageSize.width * aspectFitScale * effectiveScale)), 1)
        let renderedHeight = max(Int(ceil(pageSize.height * aspectFitScale * effectiveScale)), 1)

        // Mantiene un tetto sicuro per evitare picchi di memoria su finestre molto grandi.
        let maxDimension: CGFloat = 3200
        let clampFactor = min(
            1.0,
            maxDimension / CGFloat(max(renderedWidth, renderedHeight))
        )
        let pixelWidth = max(Int(CGFloat(renderedWidth) * clampFactor), 1)
        let pixelHeight = max(Int(CGFloat(renderedHeight) * clampFactor), 1)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.interpolationQuality = .high
        context.setShouldAntialias(true)
        context.setAllowsAntialiasing(true)
        context.setShouldSmoothFonts(true)
        context.setAllowsFontSmoothing(true)

        // Sfondo carta bianco puro: la tinta calda viene applicata sopra con multiply.
        context.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0))
        context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))

        let drawRect = CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight)
        let transform = page.transform(for: box)
        let scaleX = drawRect.width / pageSize.width
        let scaleY = drawRect.height / pageSize.height

        context.saveGState()
        context.scaleBy(x: scaleX, y: scaleY)
        context.concatenate(transform)
        page.draw(with: box, to: context)
        context.restoreGState()

        return context.makeImage()
    }

    /// Converte la `PDFPage` renderizzata in una `Image` SwiftUI multiplatform.
    static func renderImage(
        for page: PDFPage,
        targetSize: CGSize,
        scale: CGFloat = 2.0,
        box: PDFDisplayBox = .cropBox
    ) -> Image? {
        guard let cgImage = renderCGImage(
            for: page,
            targetSize: targetSize,
            scale: scale,
            box: box
        ) else {
            return nil
        }

        #if os(macOS)
        let pointSize = NSSize(
            width: max(targetSize.width, 1),
            height: max(targetSize.height, 1)
        )
        let nsImage = NSImage(cgImage: cgImage, size: pointSize)
        return Image(nsImage: nsImage)
        #elseif os(iOS)
        let uiImage = UIImage(cgImage: cgImage, scale: max(scale, 2.0), orientation: .up)
        return Image(uiImage: uiImage)
        #else
        let uiImage = UIImage(cgImage: cgImage, scale: max(scale, 2.0), orientation: .up)
        return Image(uiImage: uiImage)
        #endif
    }
}

/// Vista SwiftUI leggera che renderizza una `PDFPage` alla dimensione richiesta.
struct PDFPageImageView: View {
    let page: PDFPage
    let targetSize: CGSize

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let image = PDFPageRenderer.renderImage(
            for: page,
            targetSize: targetSize,
            scale: displayScale
        ) {
            image
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        } else {
            Color.white
        }
    }
}
