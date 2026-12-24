//
//  Book3DSceneView.swift
//  Scriptorium
//

import CoreGraphics
import CoreText
import Foundation
import Metal
import PDFKit
import QuartzCore
import SceneKit
import SwiftUI

#if os(macOS)
import AppKit
#elseif os(iOS) || os(visionOS)
import UIKit
#endif

enum BookPageSide: Int, Hashable, Sendable {
    case left = 0
    case right = 1
}

// MARK: - Procedural Textures (Pages, Edges, Walnut Desk, Leather Blotter, Front Cover)

/// Helper per generare texture `CGImage` ad alta risoluzione per pagine PDF,
/// taglio curvo del blocco, scrivania in noce, sottomano in pelle e copertina anteriore animata.
enum BookPageTextureBuilder {
    static func makeTexture(
        page: PDFPage?,
        strokes: [AnnotationStroke],
        pageSize: CGSize,
        scale: CGFloat,
        side: BookPageSide? = nil,
        isExplicitEndPage: Bool = false,
        maxDimension: Int = 1600
    ) -> CGImage? {
        let targetW = max(Int(ceil(pageSize.width * max(scale, 1.5))), 680)
        let targetH = max(Int(ceil(pageSize.height * max(scale, 1.5))), 960)
        let clamp = min(1.0, Double(maxDimension) / Double(max(targetW, targetH)))
        let pixelW = max(Int(Double(targetW) * clamp), 1)
        let pixelH = max(Int(Double(targetH) * clamp), 1)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldSmoothFonts(true)
        ctx.setAllowsFontSmoothing(true)

        // Base pergamena calda avorio
        ctx.setFillColor(CGColor(red: 0.99, green: 0.97, blue: 0.92, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))

        if let page {
            let natural = PDFPageRenderer.displaySize(for: page, box: .cropBox)
            if natural.width > 0, natural.height > 0 {
                let fitScale = min(CGFloat(pixelW) / natural.width, CGFloat(pixelH) / natural.height)
                let drawW = natural.width * fitScale
                let drawH = natural.height * fitScale
                let offsetX = (CGFloat(pixelW) - drawW) * 0.5
                let offsetY = (CGFloat(pixelH) - drawH) * 0.5

                ctx.saveGState()
                ctx.translateBy(x: offsetX, y: offsetY)
                ctx.scaleBy(x: fitScale, y: fitScale)
                ctx.concatenate(page.transform(for: .cropBox))
                page.draw(with: .cropBox, to: ctx)
                ctx.restoreGState()

                if !strokes.isEmpty {
                    ctx.saveGState()
                    ctx.translateBy(x: offsetX, y: offsetY + drawH)
                    ctx.scaleBy(x: 1.0, y: -1.0)
                    drawStrokes(strokes, in: ctx, size: CGSize(width: drawW, height: drawH))
                    ctx.restoreGState()
                }
            }
        } else if isExplicitEndPage {
            ctx.setFillColor(CGColor(red: 0.96, green: 0.92, blue: 0.84, alpha: 1.0))
            ctx.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
        }

        // Patina calda pergamena leggera in multiply + grana organica discreta
        ctx.saveGState()
        ctx.setBlendMode(.multiply)
        ctx.setFillColor(CGColor(red: 0.975, green: 0.948, blue: 0.892, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))

        var rng = SeededGenerator(seed: 0x5C71_88AA_1234)
        for _ in 0..<180 {
            let x = CGFloat(rng.nextUnit()) * CGFloat(pixelW)
            let y = CGFloat(rng.nextUnit()) * CGFloat(pixelH)
            let r = CGFloat(rng.nextRange(0.7...2.1))
            let alpha = rng.nextRange(0.012...0.028)
            ctx.setFillColor(CGColor(red: 0.42, green: 0.32, blue: 0.20, alpha: alpha))
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
        }
        ctx.restoreGState()

        // Ombra morbida di occlusione lungo la piega interna (gutter)
        if let side {
            let gradWidth = CGFloat(pixelW) * 0.15
            let colors = [
                CGColor(red: 0.11, green: 0.07, blue: 0.04, alpha: 0.40),
                CGColor(red: 0.20, green: 0.13, blue: 0.07, alpha: 0.14),
                CGColor(red: 0.22, green: 0.15, blue: 0.09, alpha: 0.0)
            ] as CFArray
            let locations: [CGFloat] = [0.0, 0.35, 1.0]
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
                let start = side == .right
                    ? CGPoint(x: 0, y: 0)
                    : CGPoint(x: CGFloat(pixelW), y: 0)
                let end = side == .right
                    ? CGPoint(x: gradWidth, y: 0)
                    : CGPoint(x: CGFloat(pixelW) - gradWidth, y: 0)
                ctx.drawLinearGradient(gradient, start: start, end: end, options: [])
            }
        }

        return ctx.makeImage()
    }

    /// Texture procedurale a fitte righe di fogli impilati per il taglio curvo del blocco pagine.
    static func makePageEdgeTexture(width: Int = 128, height: Int = 128) -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.setFillColor(CGColor(red: 0.87, green: 0.82, blue: 0.72, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        var rng = SeededGenerator(seed: 0x2F4C_7B9A)
        for x in stride(from: 0, to: width, by: 2) {
            let shade = CGFloat(rng.nextRange(0.08...0.26))
            ctx.setFillColor(CGColor(red: 0.34, green: 0.28, blue: 0.20, alpha: shade))
            ctx.fill(CGRect(x: x, y: 0, width: 1, height: height))
        }

        let colors = [
            CGColor(red: 0.14, green: 0.09, blue: 0.05, alpha: 0.42),
            CGColor(red: 0.14, green: 0.09, blue: 0.05, alpha: 0.08),
            CGColor(red: 0.14, green: 0.09, blue: 0.05, alpha: 0.0)
        ] as CFArray
        let locs: [CGFloat] = [0.0, 0.45, 1.0]
        if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locs) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: width, y: 0), options: [])
        }
        return ctx.makeImage()
    }

    /// Texture della scrivania in tavole di noce antico con venature calde e fughe orizzontali.
    static func makeWalnutDeskTexture(width: Int = 1024, height: Int = 1024) -> CGImage? {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let plankCount = 7
        let plankH = CGFloat(height) / CGFloat(plankCount)
        var rng = SeededGenerator(seed: 0x7712_9AC3)

        for p in 0..<plankCount {
            let y0 = CGFloat(p) * plankH
            let toneShift = CGFloat(rng.nextRange(-0.025...0.025))
            let r = min(max(0.24 + toneShift, 0.14), 0.34)
            let g = min(max(0.155 + toneShift * 0.72, 0.09), 0.23)
            let b = min(max(0.10 + toneShift * 0.50, 0.055), 0.16)
            ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1.0))
            ctx.fill(CGRect(x: 0, y: y0, width: CGFloat(width), height: plankH))

            // Venature organiche nella tavola
            for _ in 0..<32 {
                let y = y0 + CGFloat(rng.nextUnit()) * plankH
                let isDark = rng.nextUnit() > 0.30
                let alpha = CGFloat(rng.nextRange(0.05...0.16))
                ctx.setStrokeColor(
                    isDark
                        ? CGColor(red: 0.07, green: 0.038, blue: 0.02, alpha: alpha)
                        : CGColor(red: 0.44, green: 0.29, blue: 0.17, alpha: alpha * 0.55)
                )
                ctx.setLineWidth(CGFloat(rng.nextRange(0.8...3.4)))
                ctx.beginPath()
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addCurve(
                    to: CGPoint(x: CGFloat(width), y: y + CGFloat(rng.nextRange(-10...10))),
                    control1: CGPoint(x: CGFloat(width) * 0.33, y: y + CGFloat(rng.nextRange(-14...14))),
                    control2: CGPoint(x: CGFloat(width) * 0.66, y: y + CGFloat(rng.nextRange(-14...14)))
                )
                ctx.strokePath()
            }

            // Fuga orizzontale scura tra le tavole di quercia/noce
            ctx.setFillColor(CGColor(red: 0.04, green: 0.022, blue: 0.012, alpha: 0.68))
            ctx.fill(CGRect(x: 0, y: y0, width: CGFloat(width), height: 3.0))
            ctx.setFillColor(CGColor(red: 0.46, green: 0.30, blue: 0.18, alpha: 0.16))
            ctx.fill(CGRect(x: 0, y: y0 + 3.0, width: CGFloat(width), height: 1.5))
        }

        // Vignettatura morbida per tenere lo sguardo raccolto attorno al codice
        let vignette = [
            CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0),
            CGColor(red: 0.04, green: 0.022, blue: 0.012, alpha: 0.45)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: vignette, locations: [0.32, 1.0]) {
            let center = CGPoint(x: CGFloat(width) * 0.5, y: CGFloat(height) * 0.5)
            ctx.drawRadialGradient(
                grad,
                startCenter: center,
                startRadius: CGFloat(width) * 0.18,
                endCenter: center,
                endRadius: CGFloat(width) * 0.62,
                options: [.drawsAfterEndLocation]
            )
        }

        return ctx.makeImage()
    }

    /// Sottomano in cuoio scuro anticato con doppia cornice dorata impressa a caldo.
    static func makeLeatherBlotterTexture(width: Int = 1024, height: Int = 720) -> CGImage? {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let colors = [
            CGColor(red: 0.155, green: 0.115, blue: 0.088, alpha: 1.0),
            CGColor(red: 0.105, green: 0.075, blue: 0.056, alpha: 1.0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0.0, 1.0]) {
            let center = CGPoint(x: CGFloat(width) * 0.5, y: CGFloat(height) * 0.52)
            ctx.drawRadialGradient(
                grad,
                startCenter: center,
                startRadius: 30,
                endCenter: center,
                endRadius: CGFloat(width) * 0.62,
                options: [.drawsAfterEndLocation]
            )
        }

        // Fine grana opaca della pelle
        var rng = SeededGenerator(seed: 0x11AB_4C82)
        for _ in 0..<2400 {
            let x = CGFloat(rng.nextUnit()) * CGFloat(width)
            let y = CGFloat(rng.nextUnit()) * CGFloat(height)
            let r = CGFloat(rng.nextRange(0.7...2.2))
            let dark = rng.nextUnit() > 0.35
            ctx.setFillColor(
                dark
                    ? CGColor(red: 0.04, green: 0.025, blue: 0.015, alpha: rng.nextRange(0.05...0.14))
                    : CGColor(red: 0.42, green: 0.30, blue: 0.20, alpha: rng.nextRange(0.025...0.06))
            )
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
        }

        // Doppio filetto dorato perimetrale
        let outerRect = CGRect(x: 24, y: 24, width: width - 48, height: height - 48)
        let innerRect = outerRect.insetBy(dx: 10, dy: 10)
        ctx.setStrokeColor(CGColor(red: 0.78, green: 0.61, blue: 0.30, alpha: 0.42))
        ctx.setLineWidth(2.4)
        ctx.stroke(outerRect)
        ctx.setStrokeColor(CGColor(red: 0.78, green: 0.61, blue: 0.30, alpha: 0.22))
        ctx.setLineWidth(1.2)
        ctx.stroke(innerRect)

        // Discreti motivi d'angolo in foglia d'oro spenta
        let corners: [CGPoint] = [
            CGPoint(x: outerRect.minX + 20, y: outerRect.minY + 20),
            CGPoint(x: outerRect.maxX - 20, y: outerRect.minY + 20),
            CGPoint(x: outerRect.minX + 20, y: outerRect.maxY - 20),
            CGPoint(x: outerRect.maxX - 20, y: outerRect.maxY - 20)
        ]
        ctx.setStrokeColor(CGColor(red: 0.80, green: 0.63, blue: 0.32, alpha: 0.40))
        ctx.setLineWidth(1.4)
        for c in corners {
            ctx.strokeEllipse(in: CGRect(x: c.x - 6, y: c.y - 6, width: 12, height: 12))
        }

        return ctx.makeImage()
    }

    /// Ombra di contatto morbida e sfumata sotto il codice (nessun rettangolo netto flottante).
    static func makeContactShadowTexture(width: Int = 512, height: Int = 384) -> CGImage? {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))

        // Ombra pura (solo nero + alpha sfumato ben entro i bordi) così scurisce sempre senza aloni chiari
        let shadowColors = [
            CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.72),
            CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.42),
            CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.14),
            CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: shadowColors, locations: [0.0, 0.46, 0.76, 1.0]) {
            let center = CGPoint(x: CGFloat(width) * 0.5, y: CGFloat(height) * 0.5)
            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.scaleBy(x: 1.0, y: CGFloat(height) / CGFloat(width))
            ctx.drawRadialGradient(
                grad,
                startCenter: .zero,
                startRadius: CGFloat(width) * 0.10,
                endCenter: .zero,
                endRadius: CGFloat(width) * 0.46,
                options: []
            )
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    /// Copertina anteriore antica stampata a caldo usata durante l'animazione 3D di apertura del tomo.
    static func makeFrontCoverTexture(title: String, style: AntiqueBindingStyle) -> CGImage? {
        let w = 640
        let h = 900
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let colors = LibraryTextureBuilder.bindingColors(for: style)
        let baseC = CGColor(red: colors.base.0, green: colors.base.1, blue: colors.base.2, alpha: 1.0)
        let edgeC = CGColor(red: colors.edge.0, green: colors.edge.1, blue: colors.edge.2, alpha: 1.0)
        let gold = CGColor(red: colors.ink.0, green: colors.ink.1, blue: colors.ink.2, alpha: 0.94)
        let goldSoft = CGColor(red: colors.ink.0 * 0.86, green: colors.ink.1 * 0.82, blue: colors.ink.2 * 0.74, alpha: 0.55)

        if let grad = CGGradient(
            colorsSpace: cs,
            colors: [edgeC, baseC, edgeC] as CFArray,
            locations: [0.0, 0.45, 1.0]
        ) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: w, y: h), options: [])
        }

        var rng = SeededGenerator(seed: UInt64(abs(title.hashValue) &+ 401))
        for _ in 0..<1400 {
            let x = CGFloat(rng.nextUnit()) * CGFloat(w)
            let y = CGFloat(rng.nextUnit()) * CGFloat(h)
            let r = CGFloat(rng.nextRange(0.7...2.6))
            let dark = rng.nextUnit() > 0.35
            ctx.setFillColor(
                dark
                    ? CGColor(red: 0.06, green: 0.035, blue: 0.018, alpha: rng.nextRange(0.04...0.12))
                    : CGColor(red: 0.92, green: 0.86, blue: 0.72, alpha: rng.nextRange(0.02...0.06))
            )
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
        }

        // Cornice rinascimentale a doppio filetto d'oro
        let frame = CGRect(x: 44, y: 44, width: w - 88, height: h - 88)
        ctx.setStrokeColor(gold)
        ctx.setLineWidth(4.5)
        ctx.stroke(frame)
        ctx.setStrokeColor(goldSoft)
        ctx.setLineWidth(2.0)
        ctx.stroke(frame.insetBy(dx: 16, dy: 16))

        // Cartiglio centrale in pelle scura/cremisi con titolo su più righe
        let cartouche = CGRect(x: 84, y: 430, width: w - 168, height: 220)
        ctx.setFillColor(CGColor(red: colors.label.0, green: colors.label.1, blue: colors.label.2, alpha: 0.94))
        ctx.fill(cartouche)
        ctx.setStrokeColor(gold)
        ctx.setLineWidth(3.0)
        ctx.stroke(cartouche.insetBy(dx: 7, dy: 7))

        let words = title.uppercased().split(separator: " ").map(String.init)
        var lines: [String] = []
        var cur = ""
        for word in words {
            if cur.isEmpty {
                cur = word.count > 16 ? String(word.prefix(15)) + "…" : word
            } else if cur.count + 1 + word.count <= 16 {
                cur += " " + word
            } else {
                lines.append(cur)
                if lines.count == 3 { break }
                cur = word.count > 16 ? String(word.prefix(15)) + "…" : word
            }
        }
        if !cur.isEmpty && lines.count < 3 { lines.append(cur) }
        if lines.isEmpty { lines = ["CODEX"] }

        let fontSize: CGFloat = lines.count >= 3 ? 30 : (lines.count == 2 ? 36 : 42)
        let lineH = fontSize * 1.24
        let startY = cartouche.midY + CGFloat(lines.count) * lineH * 0.5 - lineH * 0.85

        for (i, lineText) in lines.enumerated() {
            let font = CTFontCreateWithName("Georgia" as CFString, fontSize, nil)
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(rawValue: kCTFontAttributeName as String): font,
                NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String): gold
            ]
            let attrStr = NSAttributedString(string: lineText, attributes: attrs)
            let ctLine = CTLineCreateWithAttributedString(attrStr)
            let bounds = CTLineGetBoundsWithOptions(ctLine, .useOpticalBounds)
            ctx.textPosition = CGPoint(
                x: cartouche.midX - bounds.width * 0.5,
                y: startY - CGFloat(i) * lineH
            )
            CTLineDraw(ctLine, ctx)
        }

        // Rosone / fregio dorato sotto il cartiglio
        let cx = CGFloat(w) * 0.5
        let cy: CGFloat = 290
        ctx.setStrokeColor(goldSoft)
        ctx.setLineWidth(2.6)
        ctx.strokeEllipse(in: CGRect(x: cx - 54, y: cy - 54, width: 108, height: 108))
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx, y: cy + 36))
        ctx.addLine(to: CGPoint(x: cx + 36, y: cy))
        ctx.addLine(to: CGPoint(x: cx, y: cy - 36))
        ctx.addLine(to: CGPoint(x: cx - 36, y: cy))
        ctx.closePath()
        ctx.strokePath()

        return ctx.makeImage()
    }

    private static func drawStrokes(_ strokes: [AnnotationStroke], in ctx: CGContext, size: CGSize) {
        ctx.saveGState()
        ctx.setBlendMode(.multiply)
        for stroke in strokes where stroke.tool.isHighlighter {
            strokeCGPath(stroke, in: ctx, size: size)
        }
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setBlendMode(.normal)
        for stroke in strokes where !stroke.tool.isHighlighter {
            strokeCGPath(stroke, in: ctx, size: size)
        }
        ctx.restoreGState()
    }

    private static func strokeCGPath(_ stroke: AnnotationStroke, in ctx: CGContext, size: CGSize) {
        guard let first = stroke.points.first else { return }
        let path = CGMutablePath()
        let cgPoints = stroke.points.map { $0.cgPoint(in: size) }
        path.move(to: cgPoints[0])
        if cgPoints.count == 1 {
            path.addLine(to: CGPoint(x: first.x * size.width + 0.5, y: first.y * size.height + 0.5))
        } else if cgPoints.count == 2 {
            path.addLine(to: cgPoints[1])
        } else {
            for idx in 1..<(cgPoints.count - 1) {
                let c = cgPoints[idx]
                let n = cgPoints[idx + 1]
                let mid = CGPoint(x: (c.x + n.x) * 0.5, y: (c.y + n.y) * 0.5)
                path.addQuadCurve(to: mid, control: c)
            }
            if let last = cgPoints.last {
                path.addLine(to: last)
            }
        }

        let rgba = strokeRGBA(for: stroke.tool)
        ctx.setStrokeColor(CGColor(red: rgba.r, green: rgba.g, blue: rgba.b, alpha: stroke.tool.opacity))
        ctx.setLineWidth(stroke.tool.lineWidth(for: size))
        ctx.setLineCap(stroke.tool.lineCap)
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.strokePath()
    }

    private static func strokeRGBA(for tool: StrokeTool) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        switch tool {
        case .pen: return (0.12, 0.20, 0.38)
        case .pencil: return (0.28, 0.27, 0.25)
        case .highlighterYellow: return (0.99, 0.85, 0.20)
        case .highlighterPink: return (0.97, 0.50, 0.66)
        }
    }
}

// MARK: - SceneKit 3D Book Controller

/// Motore 3D nativo (SceneKit + Metal):
/// - Scrivania in noce antico con sottomano in cuoio e ombra di contatto morbida (mai il libro nel vuoto).
/// - Copertina anteriore articolata con animazione reale di apertura quando si seleziona un volume.
/// - Foglio 3D deformabile con **buffer Metal riutilizzabili** (zero riallocazioni `SCNGeometry` per frame!),
///   **cache LRU** delle texture PDF e **prefetch asincrono** degli spread adiacenti per sfogli fluidi a 60/120fps.
@MainActor
final class Book3DSceneController: NSObject, SCNSceneRendererDelegate {
    let scene = SCNScene()
    private let physics = LeafMeshPhysics()
    private let edgeTexture = BookPageTextureBuilder.makePageEdgeTexture()
    private let deskTexture = BookPageTextureBuilder.makeWalnutDeskTexture()
    private let blotterTexture = BookPageTextureBuilder.makeLeatherBlotterTexture()
    private let contactShadowTexture = BookPageTextureBuilder.makeContactShadowTexture()
    private let metalDevice = MTLCreateSystemDefaultDevice()

    private weak var scnView: SCNView?
    private weak var state: ReaderState?

    // Ambiente scrivania
    private let deskRoot = SCNNode()
    private let deskPlaneNode = SCNNode()
    private let blotterNode = SCNNode()
    private let deskShadowNode = SCNNode()

    // Nodi del libro
    private let bookRoot = SCNNode()
    private let cameraNode = SCNNode()
    private let lampLightNode = SCNNode()
    private let ambientLightNode = SCNNode()

    private let coverBoardNode = SCNNode()
    private let spineTrimNode = SCNNode()
    private let topHeadbandNode = SCNNode()
    private let bottomHeadbandNode = SCNNode()
    private let leftStackNode = SCNNode()
    private let rightStackNode = SCNNode()
    private let leftStaticPageNode = SCNNode()
    private let rightStaticPageNode = SCNNode()
    private let turningLeafRoot = SCNNode()
    private let turningFrontNode = SCNNode()
    private let turningBackNode = SCNNode()
    private let frontCoverPivot = SCNNode()
    private let frontCoverBoardNode = SCNNode()
    private var brassCornerNodes: [SCNNode] = []

    // Materiali riutilizzati (zero riallocazioni ad ogni sfoglio)
    private let leftPageMat = SCNMaterial()
    private let rightPageMat = SCNMaterial()
    private let turningFrontMat = SCNMaterial()
    private let turningBackMat = SCNMaterial()

    // Buffer Metal condivisi aggiornati in-place per sfogli fluidi senza lag
    private var leafPosBuffer: MTLBuffer?
    private var leafFrontNormBuffer: MTLBuffer?
    private var leafBackNormBuffer: MTLBuffer?
    private var leafVertexCount: Int = 0
    private var leafBuffersReady = false

    // Cache LRU delle texture PDF
    private struct TextureCacheKey: Hashable {
        let docKey: String
        let pageIndex: Int
        let side: BookPageSide
        let strokeHash: Int
    }
    private var textureCache: [TextureCacheKey: CGImage] = [:]
    private var textureLRU: [TextureCacheKey] = []
    private let maxCachedTextures = 16
    private var prefetchTask: Task<Void, Never>?

    // Dimensioni 3D normalizzate (altezza pagina = 2.0 unità)
    private var pageHeight: Double = 2.0
    private var pageWidth: Double = 1.40
    private var leftStackHeight: Double = 0.08
    private var rightStackHeight: Double = 0.08

    private var lastSyncedDocumentKey: String?
    private var lastSyncedSpreadIndex: Int = -1
    private var lastSyncedAnnotationsHash: Int = 0
    private var lastTurnRequestID: Int = 0
    private var lastZoomRequestID: Int = 0
    private var lastOpenAnimationID: Int = -1
    private var lastIsLampLit: Bool = true
    private var lastIsAnnotating: Bool = false
    private var displayScale: CGFloat = 2.0

    // Stato camera 3D smorzata
    private let baseCameraZ: Double = 5.65
    private let baseCameraX: Double = -0.10
    private let baseCameraTiltY: Double = -0.98

    private var currentZoom: Double = 1.0
    private var targetZoom: Double = 1.0
    private var currentPanX: Double = 0.0
    private var targetPanX: Double = 0.0
    private var currentPanY: Double = 0.0
    private var targetPanY: Double = 0.0
    private var currentTiltY: Double = -0.98
    private var targetTiltY: Double = -0.98
    private var currentBookScale: Double = 1.0
    private var targetBookScale: Double = 1.0
    private var currentBookOffsetX: Double = 0.0
    private var targetBookOffsetX: Double = 0.0
    private var isPanningCamera = false
    private var lastPanPoint: CGPoint = .zero
    private var lastReportedZoom: Double = 1.0

    // Animazione apertura reale della copertina rigida
    private struct OpeningSequence {
        var startTime: TimeInterval
        var duration: Double
        var shouldFlickLastLeaf: Bool
        var didTriggerFlick: Bool
        var progress: Double
    }
    private var openingSequence: OpeningSequence?

    // Stato interattivo dello sfoglio fisico
    private struct ActiveTurn {
        let direction: PageTurnDirection
        let fromSpread: Int
        let toSpread: Int
        var parameters: LeafTurnParameters
        var startTime: TimeInterval
        var isAnimating: Bool
        var targetProgress: Double
        var startProgress: Double
        var dragStartProgress: Double
        var duration: Double
        var isDragging: Bool
    }

    private var activeTurn: ActiveTurn?
    private var dragStartPoint: CGPoint = .zero
    private var dragSpanPixels: CGFloat = 260
    private var lastUpdateTime: TimeInterval = 0
    private var isRenderTickInFlight = false

    // Cache rettangoli 2D delle pagine per allineare `AnnotationCanvasView`
    var onPageRectsChanged: ((CGRect, CGRect) -> Void)?
    private var lastProjectedLeftRect: CGRect = .zero
    private var lastProjectedRightRect: CGRect = .zero

    override init() {
        super.init()
        configurePaperMaterial(leftPageMat)
        configurePaperMaterial(rightPageMat)
        configurePaperMaterial(turningFrontMat)
        configurePaperMaterial(turningBackMat)
        setupScene()
        setupReusableTurningLeafBuffers()
    }

    private func configurePaperMaterial(_ mat: SCNMaterial) {
        mat.lightingModel = .lambert
        mat.diffuse.contents = platformColor(r: 0.97, g: 0.93, b: 0.85, a: 1.0)
        mat.diffuse.minificationFilter = .linear
        mat.diffuse.magnificationFilter = .linear
        mat.diffuse.mipFilter = .linear
        mat.isDoubleSided = false
    }

    func attach(to view: SCNView, state: ReaderState, displayScale: CGFloat) {
        self.scnView = view
        self.state = state
        self.displayScale = displayScale
        view.scene = scene
        view.pointOfView = cameraNode
        view.delegate = self
        view.rendersContinuously = true
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false
        view.isPlaying = true
        view.backgroundColor = platformColor(r: 0.11, g: 0.072, b: 0.048, a: 1.0)
        syncWithState(force: true)
    }

    // MARK: - Scene Construction

    private func setupScene() {
        scene.background.contents = platformColor(r: 0.11, g: 0.072, b: 0.048, a: 1.0)
        scene.rootNode.addChildNode(deskRoot)
        scene.rootNode.addChildNode(bookRoot)

        // Fotocamera leggermente inclinata per mostrare scrittoio, sottomano, taglio curvo e arco dello sfoglio
        let camera = SCNCamera()
        camera.fieldOfView = 30
        camera.zNear = 0.2
        camera.zFar = 34
        camera.wantsHDR = false
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(baseCameraX, baseCameraTiltY, baseCameraZ)
        cameraNode.look(at: SCNVector3(0, -0.02, 0.06))
        scene.rootNode.addChildNode(cameraNode)

        // Luce calda principale (lampada a olio in alto a destra) con ombre forward veloci e morbide
        let lampLight = SCNLight()
        lampLight.type = .spot
        lampLight.color = platformColor(r: 1.0, g: 0.93, b: 0.80, a: 1.0)
        lampLight.intensity = 780
        lampLight.spotInnerAngle = 54
        lampLight.spotOuterAngle = 118
        lampLight.attenuationStartDistance = 6.0
        lampLight.attenuationEndDistance = 20.0
        lampLight.castsShadow = true
        lampLight.shadowMode = .forward
        lampLight.shadowMapSize = CGSize(width: 1024, height: 1024)
        lampLight.shadowRadius = 2.6
        lampLight.shadowColor = platformColor(r: 0.05, g: 0.03, b: 0.015, a: 0.42)
        lampLight.shadowBias = 0.008
        lampLight.zNear = 1.0
        lampLight.zFar = 16.0
        lampLightNode.light = lampLight
        lampLightNode.position = SCNVector3(2.8, 1.8, 5.2)
        lampLightNode.look(at: SCNVector3(-0.08, 0, 0.04))
        scene.rootNode.addChildNode(lampLightNode)

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = platformColor(r: 0.94, g: 0.89, b: 0.81, a: 1.0)
        ambient.intensity = 370
        ambientLightNode.light = ambient
        scene.rootNode.addChildNode(ambientLightNode)

        let fillNode = SCNNode()
        let fillLight = SCNLight()
        fillLight.type = .directional
        fillLight.color = platformColor(r: 0.96, g: 0.92, b: 0.86, a: 1.0)
        fillLight.intensity = 140
        fillNode.light = fillLight
        fillNode.position = SCNVector3(-3.2, -1.0, 4.4)
        fillNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(fillNode)

        // Scrivania in noce antico a tutto schermo (sotto la copertina)
        let deskGeo = SCNPlane(width: 24.0, height: 16.0)
        let deskMat = SCNMaterial()
        deskMat.lightingModel = .lambert
        deskMat.diffuse.contents = deskTexture ?? platformColor(r: 0.22, g: 0.145, b: 0.095, a: 1.0)
        deskGeo.materials = [deskMat]
        deskPlaneNode.geometry = deskGeo
        deskPlaneNode.position = SCNVector3(0, 0, -0.072)
        deskRoot.addChildNode(deskPlaneNode)

        // Sottomano in cuoio scuro con filetto dorato centrato sotto il codice
        let blotterGeo = SCNBox(width: 5.4, height: 3.7, length: 0.012, chamferRadius: 0.004)
        let blotterMat = SCNMaterial()
        blotterMat.lightingModel = .lambert
        blotterMat.diffuse.contents = blotterTexture ?? platformColor(r: 0.13, g: 0.095, b: 0.07, a: 1.0)
        let blotterEdgeMat = SCNMaterial()
        blotterEdgeMat.lightingModel = .lambert
        blotterEdgeMat.diffuse.contents = platformColor(r: 0.10, g: 0.07, b: 0.05, a: 1.0)
        blotterGeo.materials = [blotterMat, blotterEdgeMat, blotterEdgeMat, blotterEdgeMat, blotterEdgeMat, blotterEdgeMat]
        blotterNode.geometry = blotterGeo
        blotterNode.position = SCNVector3(0, 0, -0.065)
        deskRoot.addChildNode(blotterNode)

        // Struttura del codice
        bookRoot.addChildNode(deskShadowNode)
        bookRoot.addChildNode(coverBoardNode)
        bookRoot.addChildNode(spineTrimNode)
        bookRoot.addChildNode(topHeadbandNode)
        bookRoot.addChildNode(bottomHeadbandNode)
        bookRoot.addChildNode(leftStackNode)
        bookRoot.addChildNode(rightStackNode)

        leftStaticPageNode.castsShadow = false
        rightStaticPageNode.castsShadow = false
        bookRoot.addChildNode(leftStaticPageNode)
        bookRoot.addChildNode(rightStaticPageNode)

        turningFrontNode.castsShadow = true
        turningBackNode.castsShadow = true
        turningLeafRoot.addChildNode(turningFrontNode)
        turningLeafRoot.addChildNode(turningBackNode)
        turningLeafRoot.isHidden = true
        bookRoot.addChildNode(turningLeafRoot)

        // Copertina rigida anteriore articolata sul dorso (`x = 0`) per l'animazione di apertura
        frontCoverPivot.addChildNode(frontCoverBoardNode)
        frontCoverPivot.isHidden = true
        bookRoot.addChildNode(frontCoverPivot)

        for _ in 0..<4 {
            let cornerNode = SCNNode()
            brassCornerNodes.append(cornerNode)
            coverBoardNode.addChildNode(cornerNode)
        }

        rebuildBookFrameGeometry()
    }

    private func setupReusableTurningLeafBuffers() {
        let count = LeafMeshPhysics.stationCount * LeafMeshPhysics.rowCount
        leafVertexCount = count

        guard let device = metalDevice else { return }
        let byteLen = count * MemoryLayout<SIMD3<Float>>.stride
        guard let posBuf = device.makeBuffer(length: byteLen, options: .storageModeShared),
              let fNormBuf = device.makeBuffer(length: byteLen, options: .storageModeShared),
              let bNormBuf = device.makeBuffer(length: byteLen, options: .storageModeShared) else {
            return
        }

        self.leafPosBuffer = posBuf
        self.leafFrontNormBuffer = fNormBuf
        self.leafBackNormBuffer = bNormBuf

        let uvPoints = physics.frontTexCoords.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
        let backUVPoints = physics.backTexCoords.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
        let frontUVSource = SCNGeometrySource(textureCoordinates: uvPoints)
        let backUVSource = SCNGeometrySource(textureCoordinates: backUVPoints)

        let posSource = SCNGeometrySource(
            buffer: posBuf,
            vertexFormat: .float3,
            semantic: .vertex,
            vertexCount: count,
            dataOffset: 0,
            dataStride: MemoryLayout<SIMD3<Float>>.stride
        )
        let fNormSource = SCNGeometrySource(
            buffer: fNormBuf,
            vertexFormat: .float3,
            semantic: .normal,
            vertexCount: count,
            dataOffset: 0,
            dataStride: MemoryLayout<SIMD3<Float>>.stride
        )
        let bNormSource = SCNGeometrySource(
            buffer: bNormBuf,
            vertexFormat: .float3,
            semantic: .normal,
            vertexCount: count,
            dataOffset: 0,
            dataStride: MemoryLayout<SIMD3<Float>>.stride
        )

        let frontElement = SCNGeometryElement(indices: physics.frontIndices, primitiveType: .triangles)
        let backElement = SCNGeometryElement(indices: physics.backIndices, primitiveType: .triangles)

        let frontGeo = SCNGeometry(sources: [posSource, fNormSource, frontUVSource], elements: [frontElement])
        frontGeo.materials = [turningFrontMat]
        let backGeo = SCNGeometry(sources: [posSource, bNormSource, backUVSource], elements: [backElement])
        backGeo.materials = [turningBackMat]

        // Bounding box ampia così il foglio non viene mai tagliato dal frustum culling durante il giro
        let minBound = SCNVector3(-2.6, -1.8, -0.6)
        let maxBound = SCNVector3(2.6, 1.8, 2.2)
        frontGeo.boundingBox = (minBound, maxBound)
        backGeo.boundingBox = (minBound, maxBound)

        turningFrontNode.geometry = frontGeo
        turningBackNode.geometry = backGeo
        leafBuffersReady = true
    }

    private func rebuildBookFrameGeometry() {
        let coverW = pageWidth * 2.0 + 0.30
        let coverH = pageHeight + 0.18
        let coverDepth: Double = 0.048

        // Adatta il sottomano in cuoio alle proporzioni reali del libro aperto
        let blotterGeo = SCNBox(width: coverW + 1.45, height: coverH + 0.92, length: 0.012, chamferRadius: 0.004)
        if let existingMats = blotterNode.geometry?.materials {
            blotterGeo.materials = existingMats
        }
        blotterNode.geometry = blotterGeo

        let box = SCNBox(width: coverW, height: coverH, length: coverDepth, chamferRadius: 0.014)
        let leatherMat = SCNMaterial()
        leatherMat.lightingModel = .lambert
        leatherMat.diffuse.contents = platformColor(r: 0.21, g: 0.145, b: 0.11, a: 1.0)
        box.materials = [leatherMat]
        coverBoardNode.geometry = box
        coverBoardNode.position = SCNVector3(0, 0, -coverDepth * 0.5 - 0.006)
        coverBoardNode.castsShadow = true

        let spineBox = SCNBox(width: 0.10, height: coverH + 0.004, length: 0.010, chamferRadius: 0.003)
        let spineMat = SCNMaterial()
        spineMat.lightingModel = .lambert
        spineMat.diffuse.contents = platformColor(r: 0.13, g: 0.088, b: 0.068, a: 1.0)
        spineBox.materials = [spineMat]
        spineTrimNode.geometry = spineBox
        spineTrimNode.position = SCNVector3(0, 0, -0.003)

        let brassMat = SCNMaterial()
        brassMat.lightingModel = .blinn
        brassMat.diffuse.contents = platformColor(r: 0.62, g: 0.46, b: 0.22, a: 1.0)
        brassMat.specular.contents = platformColor(r: 0.85, g: 0.72, b: 0.42, a: 1.0)
        brassMat.shininess = 0.45
        let cornerSize = 0.085
        let cornerGeo = SCNBox(width: cornerSize, height: cornerSize, length: 0.008, chamferRadius: 0.002)
        cornerGeo.materials = [brassMat]
        let cx = coverW * 0.5 - cornerSize * 0.48
        let cy = coverH * 0.5 - cornerSize * 0.48
        let offsets: [(Double, Double)] = [(-cx, cy), (cx, cy), (-cx, -cy), (cx, -cy)]
        for (idx, node) in brassCornerNodes.enumerated() {
            node.geometry = cornerGeo
            node.position = SCNVector3(offsets[idx].0, offsets[idx].1, -0.006)
        }

        // Ombra morbida sfumata (contact AO) appoggiata direttamente sul sottomano
        let shadowPlane = SCNPlane(width: coverW + 1.05, height: coverH + 0.88)
        let shadowMat = SCNMaterial()
        shadowMat.lightingModel = .constant
        shadowMat.diffuse.contents = contactShadowTexture ?? platformColor(r: 0.0, g: 0.0, b: 0.0, a: 0.42)
        shadowMat.writesToDepthBuffer = false
        shadowPlane.materials = [shadowMat]
        deskShadowNode.geometry = shadowPlane
        deskShadowNode.position = SCNVector3(-0.08, -0.06, -coverDepth - 0.009)

        // Capitelli tessuti bordeaux alle estremità della rilegatura centrale
        let bandGeo = SCNBox(width: 0.12, height: 0.028, length: 0.036, chamferRadius: 0.006)
        let bandMat = SCNMaterial()
        bandMat.lightingModel = .lambert
        bandMat.diffuse.contents = platformColor(r: 0.48, g: 0.11, b: 0.13, a: 1.0)
        bandGeo.materials = [bandMat]
        topHeadbandNode.geometry = bandGeo
        topHeadbandNode.position = SCNVector3(0, pageHeight * 0.5 - 0.014, 0.018)
        bottomHeadbandNode.geometry = bandGeo
        bottomHeadbandNode.position = SCNVector3(0, -pageHeight * 0.5 + 0.014, 0.018)

        rebuildArticulatedFrontCover()
        updateStackBlocks()
        updateStaticPageMeshes()
    }

    private func rebuildArticulatedFrontCover() {
        let boardW = pageWidth + 0.14
        let boardH = pageHeight + 0.16
        let boardDepth = 0.042

        let coverTitle = state?.documentTitle ?? "Scriptorium"
        let colorIndex = state?.libraryEntries.first(where: { $0.id == state?.currentDocumentKey })?.coverColorIndex ?? 0
        let style = LibraryTextureBuilder.style(for: colorIndex)
        let frontCoverTex = BookPageTextureBuilder.makeFrontCoverTexture(title: coverTitle, style: style)
        let palette = LibraryTextureBuilder.bindingColors(for: style)

        let outerMat = SCNMaterial()
        outerMat.lightingModel = .lambert
        outerMat.diffuse.contents = frontCoverTex ?? platformColor(r: palette.base.0, g: palette.base.1, b: palette.base.2, a: 1.0)

        let innerEndpaperMat = SCNMaterial()
        innerEndpaperMat.lightingModel = .lambert
        innerEndpaperMat.diffuse.contents = platformColor(r: 0.90, g: 0.85, b: 0.74, a: 1.0)

        let edgeMat = SCNMaterial()
        edgeMat.lightingModel = .lambert
        edgeMat.diffuse.contents = platformColor(r: palette.edge.0, g: palette.edge.1, b: palette.edge.2, a: 1.0)

        // Materiale [0] = +Z (risguardo interno quando aperta), materiale [2] = -Z (copertina esterna frontale quando chiusa a +π!)
        let geo = SCNBox(width: boardW, height: boardH, length: boardDepth, chamferRadius: 0.010)
        geo.materials = [innerEndpaperMat, edgeMat, outerMat, edgeMat, edgeMat, edgeMat]
        frontCoverBoardNode.geometry = geo
        frontCoverBoardNode.position = SCNVector3(-boardW * 0.5, 0, 0)
        frontCoverBoardNode.castsShadow = true
    }

    private func updateStackBlocks() {
        let edgeMat = SCNMaterial()
        edgeMat.lightingModel = .lambert
        if let edgeTexture {
            edgeMat.diffuse.contents = edgeTexture
        } else {
            edgeMat.diffuse.contents = platformColor(r: 0.84, g: 0.77, b: 0.65, a: 1.0)
        }
        edgeMat.isDoubleSided = true

        let leftData = physics.restingBlockSkirts(side: -1.0, pageWidth: pageWidth, pageHeight: pageHeight, stackHeight: leftStackHeight)
        let rightData = physics.restingBlockSkirts(side: 1.0, pageWidth: pageWidth, pageHeight: pageHeight, stackHeight: rightStackHeight)

        let leftGeo = makeStaticSCNGeometry(
            positions: leftData.positions,
            normals: leftData.normals,
            texCoords: leftData.texCoords,
            indices: leftData.indices
        )
        leftGeo.materials = [edgeMat]
        leftStackNode.geometry = leftGeo

        let rightGeo = makeStaticSCNGeometry(
            positions: rightData.positions,
            normals: rightData.normals,
            texCoords: rightData.texCoords,
            indices: rightData.indices
        )
        rightGeo.materials = [edgeMat]
        rightStackNode.geometry = rightGeo
    }

    private func updateStaticPageMeshes() {
        let leftGeoData = physics.restingGeometry(side: -1.0, pageWidth: pageWidth, pageHeight: pageHeight, stackHeight: leftStackHeight)
        let rightGeoData = physics.restingGeometry(side: 1.0, pageWidth: pageWidth, pageHeight: pageHeight, stackHeight: rightStackHeight)

        let leftGeo = makeStaticSCNGeometry(
            positions: leftGeoData.positions,
            normals: leftGeoData.normals,
            texCoords: physics.backTexCoords,
            indices: physics.backIndices
        )
        leftGeo.materials = [leftPageMat]
        leftStaticPageNode.geometry = leftGeo

        let rightGeo = makeStaticSCNGeometry(
            positions: rightGeoData.positions,
            normals: rightGeoData.normals,
            texCoords: physics.frontTexCoords,
            indices: physics.frontIndices
        )
        rightGeo.materials = [rightPageMat]
        rightStaticPageNode.geometry = rightGeo
    }

    private func makeStaticSCNGeometry(
        positions: [SIMD3<Float>],
        normals: [SIMD3<Float>],
        texCoords: [SIMD2<Float>],
        indices: [UInt32]
    ) -> SCNGeometry {
        let posVectors = positions.map { SCNVector3($0.x, $0.y, $0.z) }
        let normVectors = normals.map { SCNVector3($0.x, $0.y, $0.z) }
        let uvPoints = texCoords.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
        let vertexSource = SCNGeometrySource(vertices: posVectors)
        let normalSource = SCNGeometrySource(normals: normVectors)
        let uvSource = SCNGeometrySource(textureCoordinates: uvPoints)
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [vertexSource, normalSource, uvSource], elements: [element])
    }

    // MARK: - State Synchronization

    var isAnnotating: Bool {
        lastIsAnnotating
    }

    private func emitProjectedPageRectsDeferred() {
        DispatchQueue.main.async { [weak self] in
            self?.emitProjectedPageRects()
        }
    }

    func syncWithState(force: Bool = false) {
        guard let state else { return }

        if force || lastIsLampLit != state.isLampLit {
            lastIsLampLit = state.isLampLit
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.35
            lampLightNode.light?.intensity = state.isLampLit ? 780 : 210
            ambientLightNode.light?.intensity = state.isLampLit ? 370 : 230
            SCNTransaction.commit()
        }

        let isAnnotating = state.selectedTool != .none
        if force || lastIsAnnotating != isAnnotating {
            lastIsAnnotating = isAnnotating
            targetTiltY = isAnnotating ? 0.0 : baseCameraTiltY
            if isAnnotating && openingSequence != nil {
                finishOpeningImmediately()
            }
            emitProjectedPageRectsDeferred()
        }

        let docChanged = (lastSyncedDocumentKey != state.currentDocumentKey)
        let wantsOpenAnimation = (lastOpenAnimationID != state.openAnimationID)

        if force || docChanged || wantsOpenAnimation {
            let shouldAnimateOpen = wantsOpenAnimation && state.hasDocument
            lastSyncedDocumentKey = state.currentDocumentKey
            lastOpenAnimationID = state.openAnimationID

            activeTurn = nil
            turningLeafRoot.isHidden = true
            if docChanged {
                clearTextureCache()
            }

            if let refPage = state.leftPage ?? state.rightPage {
                let nat = PDFPageRenderer.displaySize(for: refPage)
                if nat.width > 0, nat.height > 0 {
                    let ratio = min(max(Double(nat.width / nat.height), 0.52), 0.95)
                    pageWidth = pageHeight * ratio
                }
            }

            updateStackThicknesses(from: state)
            rebuildBookFrameGeometry()
            refreshRestingTextures(forSpread: state.currentSpreadIndex)
            lastSyncedSpreadIndex = state.currentSpreadIndex
            lastSyncedAnnotationsHash = annotationsHash(for: state, spread: state.currentSpreadIndex)
            scheduleNeighborPrefetch(around: state.currentSpreadIndex)

            targetZoom = 1.0
            targetPanX = 0.0
            targetPanY = 0.0
            targetBookScale = 1.0
            targetBookOffsetX = 0.0
            targetTiltY = state.selectedTool != .none ? 0.0 : baseCameraTiltY

            if shouldAnimateOpen {
                startOpeningSequence(hasSavedSpread: state.currentSpreadIndex > 0)
            } else {
                openingSequence = nil
                frontCoverPivot.isHidden = true
                leftStackNode.isHidden = false
                leftStaticPageNode.isHidden = false
                coverBoardNode.isHidden = false
                spineTrimNode.isHidden = false
                deskShadowNode.isHidden = false
                currentZoom = targetZoom
                currentTiltY = targetTiltY
                currentBookScale = targetBookScale
                currentBookOffsetX = 0.0
                applyCameraTransform()
            }
            emitProjectedPageRectsDeferred()
        } else if activeTurn == nil && openingSequence == nil {
            let currentHash = annotationsHash(for: state, spread: state.currentSpreadIndex)
            if lastSyncedSpreadIndex != state.currentSpreadIndex || lastSyncedAnnotationsHash != currentHash {
                if lastSyncedAnnotationsHash != currentHash {
                    invalidateCachedTextures(forSpread: state.currentSpreadIndex)
                }
                updateStackThicknesses(from: state)
                updateStackBlocks()
                updateStaticPageMeshes()
                refreshRestingTextures(forSpread: state.currentSpreadIndex)
                lastSyncedSpreadIndex = state.currentSpreadIndex
                lastSyncedAnnotationsHash = currentHash
                scheduleNeighborPrefetch(around: state.currentSpreadIndex)
            }
        }

        if state.zoomRequestID != lastZoomRequestID {
            lastZoomRequestID = state.zoomRequestID
            if !force {
                if openingSequence != nil {
                    finishOpeningImmediately()
                }
                // Non muta `state.zoomLevel` sincrono dentro `updateNSView`; `stepCameraSmoothing` aggiorna la camera al tick successivo
                setTargetZoom(state.requestedZoomLevel, notifyState: false)
            }
        }

        if state.turnRequestID != lastTurnRequestID {
            lastTurnRequestID = state.turnRequestID
            if !force {
                triggerAnimatedTurn(direction: state.requestedTurnDirection)
            }
        }
    }

    private func startOpeningSequence(hasSavedSpread: Bool) {
        openingSequence = OpeningSequence(
            startTime: CACurrentMediaTime(),
            duration: 1.05,
            shouldFlickLastLeaf: hasSavedSpread,
            didTriggerFlick: false,
            progress: 0.0
        )

        // Stato iniziale: tomo chiuso, leggermente sollevato e centrato sul sottomano
        currentZoom = 0.86
        currentTiltY = -1.42
        currentBookScale = 0.88
        currentBookOffsetX = -pageWidth * 0.5
        currentPanX = 0.0
        currentPanY = -0.08

        applyOpeningPose(progress: 0.0)
        applyCameraTransform()
    }

    private func applyOpeningPose(progress rawP: Double) {
        let p = min(max(rawP, 0.0), 1.0)
        // Ease-in-out cubico morbido
        let eased = p < 0.5
            ? 4.0 * p * p * p
            : 1.0 - pow(-2.0 * p + 2.0, 3.0) / 2.0

        // Angolo della copertina: da +π (chiusa sul blocco destro) a 0 (aperta piatta a sinistra)
        let coverAngle = Double.pi * (1.0 - eased)
        frontCoverPivot.isHidden = (p >= 0.995)
        // Solleva la cerniera sopra la gobba curva delle pagine mentre la copertina è chiusa: zero compenetrazioni!
        let closedClearance = rightStackHeight + pageWidth * 0.052 + 0.030
        let hingeZ = Float(closedClearance * (1.0 - eased) + 0.012)
        frontCoverPivot.position = SCNVector3(0, 0, hingeZ)
        frontCoverPivot.eulerAngles = SCNVector3(0, Float(coverAngle), 0)

        // Il blocco sinistro e l'ombra estesa compaiono appena la copertina supera la verticale
        let leftRevealed = coverAngle < (Double.pi * 0.54)
        leftStackNode.isHidden = !leftRevealed
        leftStaticPageNode.isHidden = !leftRevealed
        coverBoardNode.isHidden = !leftRevealed
        spineTrimNode.isHidden = !leftRevealed
        deskShadowNode.isHidden = !leftRevealed

        // Centra il tomo chiuso sul sottomano e lo fa scorrere al centro dello spread mentre si apre
        currentBookOffsetX = -pageWidth * 0.5 * (1.0 - eased)
        targetBookOffsetX = 0.0
        currentBookScale = 0.88 + 0.12 * eased
        currentTiltY = -1.42 + (targetTiltY - (-1.42)) * eased
        currentZoom = 0.86 + (1.0 - 0.86) * eased
    }

    private func updateStackThicknesses(from state: ReaderState) {
        let minH = 0.042
        let maxH = 0.23
        leftStackHeight = minH + (maxH - minH) * state.readRatio
        rightStackHeight = minH + (maxH - minH) * state.remainingRatio
    }

    private func annotationsHash(for state: ReaderState, spread: Int) -> Int {
        var hasher = Hasher()
        let leftIdx = spread * 2
        let rightIdx = leftIdx + 1
        hasher.combine(strokeHash(state.strokes(for: leftIdx)))
        hasher.combine(-1)
        hasher.combine(strokeHash(state.strokes(for: rightIdx)))
        return hasher.finalize()
    }

    private func strokeHash(_ strokes: [AnnotationStroke]) -> Int {
        guard !strokes.isEmpty else { return 0 }
        var hasher = Hasher()
        for stroke in strokes {
            hasher.combine(stroke.id)
            hasher.combine(stroke.points.count)
        }
        return hasher.finalize()
    }

    // MARK: - LRU Texture Cache & Async Prefetch

    private func clearTextureCache() {
        prefetchTask?.cancel()
        prefetchTask = nil
        textureCache.removeAll()
        textureLRU.removeAll()
    }

    private func invalidateCachedTextures(forSpread spread: Int) {
        let leftIdx = spread * 2
        let rightIdx = leftIdx + 1
        let keysToRemove = textureCache.keys.filter { $0.pageIndex == leftIdx || $0.pageIndex == rightIdx }
        for key in keysToRemove {
            textureCache.removeValue(forKey: key)
        }
        textureLRU.removeAll { keysToRemove.contains($0) }
    }

    private func cachedTexture(pageIndex: Int?, side: BookPageSide) -> CGImage? {
        guard let state, let doc = state.pdfDocument, let docKey = state.currentDocumentKey else { return nil }
        let validIndex = (pageIndex != nil && pageIndex! >= 0 && pageIndex! < doc.pageCount) ? pageIndex! : -1
        let strokes = validIndex >= 0 ? state.strokes(for: validIndex) : []
        let key = TextureCacheKey(
            docKey: docKey,
            pageIndex: validIndex,
            side: side,
            strokeHash: strokeHash(strokes)
        )

        if let hit = textureCache[key] {
            if let idx = textureLRU.firstIndex(of: key) {
                textureLRU.remove(at: idx)
                textureLRU.append(key)
            }
            return hit
        }

        let page = validIndex >= 0 ? doc.page(at: validIndex) : nil
        guard let image = BookPageTextureBuilder.makeTexture(
            page: page,
            strokes: strokes,
            pageSize: CGSize(width: 900, height: 1280),
            scale: displayScale,
            side: side,
            isExplicitEndPage: validIndex < 0,
            maxDimension: 1536
        ) else {
            return nil
        }

        storeInCache(image, for: key)
        return image
    }

    private func storeInCache(_ image: CGImage, for key: TextureCacheKey) {
        textureCache[key] = image
        textureLRU.append(key)
        while textureLRU.count > maxCachedTextures {
            let oldest = textureLRU.removeFirst()
            textureCache.removeValue(forKey: oldest)
        }
    }

    private func scheduleNeighborPrefetch(around spread: Int) {
        guard let state, let doc = state.pdfDocument, let docKey = state.currentDocumentKey else { return }
        prefetchTask?.cancel()

        let scale = displayScale
        let pageCount = doc.pageCount
        let targets: [(Int, BookPageSide)] = [
            ((spread + 1) * 2, .left),
            ((spread + 1) * 2 + 1, .right),
            ((spread - 1) * 2, .left),
            ((spread - 1) * 2 + 1, .right)
        ]

        // Pre-cattura `PDFPage` e tratti su MainActor, poi rasterizza in background a bassa priorità
        let jobs: [(TextureCacheKey, PDFPage?, [AnnotationStroke], Bool)] = targets.compactMap { idx, side in
            guard idx >= -1 && idx < pageCount else { return nil }
            let strokes = idx >= 0 ? state.strokes(for: idx) : []
            let key = TextureCacheKey(docKey: docKey, pageIndex: idx, side: side, strokeHash: strokeHash(strokes))
            if textureCache[key] != nil { return nil }
            return (key, idx >= 0 ? doc.page(at: idx) : nil, strokes, idx < 0)
        }

        guard !jobs.isEmpty else { return }
        prefetchTask = Task { @MainActor [weak self] in
            // Attende un attimo dopo l'apertura/atterraggio poi prepara le pagine adiacenti senza bloccare la UI
            try? await Task.sleep(for: .milliseconds(120))
            for (key, page, strokes, isEnd) in jobs {
                if Task.isCancelled { return }
                guard let self, self.state?.currentDocumentKey == docKey else { return }
                if self.textureCache[key] != nil { continue }
                if let img = BookPageTextureBuilder.makeTexture(
                    page: page,
                    strokes: strokes,
                    pageSize: CGSize(width: 900, height: 1280),
                    scale: scale,
                    side: key.side,
                    isExplicitEndPage: isEnd,
                    maxDimension: 1536
                ) {
                    self.storeInCache(img, for: key)
                }
                await Task.yield()
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
    }

    private func refreshRestingTextures(forSpread spread: Int) {
        let leftIdx = spread * 2
        let rightIdx = leftIdx + 1
        leftPageMat.diffuse.contents = cachedTexture(pageIndex: leftIdx, side: .left)
        rightPageMat.diffuse.contents = cachedTexture(pageIndex: rightIdx, side: .right)
    }

    // MARK: - Interactive & Animated Turn Control

    func triggerAnimatedTurn(direction: PageTurnDirection) {
        guard let state, state.hasDocument else { return }

        if openingSequence != nil {
            finishOpeningImmediately()
        }
        if let existing = activeTurn {
            completeTurnImmediately(existing)
        }

        let fromSpread = state.currentSpreadIndex
        guard let toSpread = state.targetSpreadIndex(for: direction, from: fromSpread) else { return }

        beginTurnSession(
            direction: direction,
            fromSpread: fromSpread,
            toSpread: toSpread,
            pivotV: 0.25,
            curlAngle: direction == .forward ? 0.22 : -0.22,
            cone: 0.85,
            startProgress: direction == .forward ? 0.0 : 1.0,
            isDragging: false
        )

        activeTurn?.isAnimating = true
        activeTurn?.startTime = CACurrentMediaTime()
        activeTurn?.startProgress = direction == .forward ? 0.0 : 1.0
        activeTurn?.targetProgress = direction == .forward ? 1.0 : 0.0
        activeTurn?.duration = 0.72
    }

    private func beginTurnSession(
        direction: PageTurnDirection,
        fromSpread: Int,
        toSpread: Int,
        pivotV: Double,
        curlAngle: Double,
        cone: Double,
        startProgress: Double,
        isDragging: Bool
    ) {
        let oldLeftIdx = fromSpread * 2
        let oldRightIdx = oldLeftIdx + 1
        let newLeftIdx = toSpread * 2
        let newRightIdx = newLeftIdx + 1

        let isForward = (direction == .forward)
        leftPageMat.diffuse.contents = cachedTexture(pageIndex: isForward ? oldLeftIdx : newLeftIdx, side: .left)
        rightPageMat.diffuse.contents = cachedTexture(pageIndex: isForward ? newRightIdx : oldRightIdx, side: .right)
        turningFrontMat.diffuse.contents = cachedTexture(pageIndex: isForward ? oldRightIdx : newRightIdx, side: .right)
        turningBackMat.diffuse.contents = cachedTexture(pageIndex: isForward ? newLeftIdx : oldLeftIdx, side: .left)

        let initialParams = LeafTurnParameters(
            progress: startProgress,
            bend: 0,
            curlAmount: 0.90,
            curlPower: 0.86,
            curlSpan: 1.65,
            curlAngle: curlAngle,
            pivotU: 0.72,
            pivotV: pivotV,
            cone: cone
        )
        turningLeafRoot.isHidden = false
        updateTurningLeafGeometry(parameters: initialParams)

        activeTurn = ActiveTurn(
            direction: direction,
            fromSpread: fromSpread,
            toSpread: toSpread,
            parameters: initialParams,
            startTime: CACurrentMediaTime(),
            isAnimating: false,
            targetProgress: startProgress,
            startProgress: startProgress,
            dragStartProgress: startProgress,
            duration: 0.5,
            isDragging: isDragging
        )
    }

    /// Aggiorna direttamente i vertici e le normali nei buffer Metal condivisi — **zero riallocazioni** per frame!
    private func updateTurningLeafGeometry(parameters: LeafTurnParameters) {
        let geoData = physics.computeGeometry(
            parameters: parameters,
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            rightStackHeight: rightStackHeight,
            leftStackHeight: leftStackHeight
        )

        if leafBuffersReady,
           let posBuf = leafPosBuffer,
           let fNormBuf = leafFrontNormBuffer,
           let bNormBuf = leafBackNormBuffer {
            let count = min(geoData.positions.count, leafVertexCount)
            let posPtr = posBuf.contents().assumingMemoryBound(to: SIMD3<Float>.self)
            let fPtr = fNormBuf.contents().assumingMemoryBound(to: SIMD3<Float>.self)
            let bPtr = bNormBuf.contents().assumingMemoryBound(to: SIMD3<Float>.self)
            for i in 0..<count {
                posPtr[i] = geoData.positions[i]
                let n = geoData.normals[i]
                fPtr[i] = n
                bPtr[i] = -n
            }
            return
        }

        // Fallback sicuro nel caso improbabile in cui Metal non sia disponibile
        let backNormals = geoData.normals.map { -$0 }
        let frontGeo = makeStaticSCNGeometry(positions: geoData.positions, normals: geoData.normals, texCoords: physics.frontTexCoords, indices: physics.frontIndices)
        frontGeo.materials = [turningFrontMat]
        let backGeo = makeStaticSCNGeometry(positions: geoData.positions, normals: backNormals, texCoords: physics.backTexCoords, indices: physics.backIndices)
        backGeo.materials = [turningBackMat]
        turningFrontNode.geometry = frontGeo
        turningBackNode.geometry = backGeo
    }

    private func completeTurnImmediately(_ session: ActiveTurn) {
        guard let state else { return }
        activeTurn = nil
        turningLeafRoot.isHidden = true
        let didCommit = (session.direction == .forward && session.targetProgress > 0.5)
            || (session.direction == .backward && session.targetProgress < 0.5)
        if didCommit {
            state.commitTurn(to: session.toSpread, direction: session.direction)
        }
        updateStackThicknesses(from: state)
        updateStackBlocks()
        updateStaticPageMeshes()
        refreshRestingTextures(forSpread: state.currentSpreadIndex)
        lastSyncedSpreadIndex = state.currentSpreadIndex
        lastSyncedAnnotationsHash = annotationsHash(for: state, spread: state.currentSpreadIndex)
        scheduleNeighborPrefetch(around: state.currentSpreadIndex)
    }

    private func finishOpeningImmediately() {
        openingSequence = nil
        frontCoverPivot.isHidden = true
        leftStackNode.isHidden = false
        leftStaticPageNode.isHidden = false
        coverBoardNode.isHidden = false
        spineTrimNode.isHidden = false
        deskShadowNode.isHidden = false
        currentBookOffsetX = 0.0
        targetBookOffsetX = 0.0
        currentBookScale = 1.0
        currentTiltY = targetTiltY
        currentZoom = targetZoom
        applyCameraTransform()
    }

    // MARK: - Pointer / Touch Interaction

    func handleDragBegan(at point: CGPoint, viewSize: CGSize) {
        guard let state, state.hasDocument, state.selectedTool == .none else { return }
        if openingSequence != nil { finishOpeningImmediately() }

        // Afferrabile sia mentre è in volo sia se è stato fermato a mezz'aria da un tocco
        if var existing = activeTurn {
            existing.isAnimating = false
            existing.isDragging = true
            existing.dragStartProgress = existing.parameters.progress
            activeTurn = existing
            dragStartPoint = point
            dragSpanPixels = max(viewSize.width * 0.44, 180)
            return
        }

        dragStartPoint = point
        dragSpanPixels = max(viewSize.width * 0.44, 180)
    }

    func handleDragChanged(at point: CGPoint, viewSize: CGSize) {
        guard let state, state.hasDocument, state.selectedTool == .none else { return }
        let dx = point.x - dragStartPoint.x

        if activeTurn == nil {
            guard abs(dx) > 6 else { return }
            let direction: PageTurnDirection = dx < 0 ? .forward : .backward
            let fromSpread = state.currentSpreadIndex
            guard let toSpread = state.targetSpreadIndex(for: direction, from: fromSpread) else { return }

            #if os(macOS)
            let normY = min(max(Double(dragStartPoint.y / max(viewSize.height, 1)), 0.0), 1.0)
            #else
            let normY = 1.0 - min(max(Double(dragStartPoint.y / max(viewSize.height, 1)), 0.0), 1.0)
            #endif
            let cornerBias = (normY - 0.5) * 2.0
            let angle = cornerBias * 0.46
            let cone = abs(cornerBias) > 0.35 ? 1.45 : 0.45

            beginTurnSession(
                direction: direction,
                fromSpread: fromSpread,
                toSpread: toSpread,
                pivotV: normY,
                curlAngle: angle,
                cone: cone,
                startProgress: direction == .forward ? 0.0 : 1.0,
                isDragging: true
            )
            dragStartPoint = point
        } else if var paused = activeTurn, !paused.isDragging {
            paused.isAnimating = false
            paused.isDragging = true
            paused.dragStartProgress = paused.parameters.progress
            activeTurn = paused
            dragStartPoint = point
        }

        guard var session = activeTurn, session.isDragging else { return }
        let deltaT = Double(-dx / dragSpanPixels)
        let newT = min(max(session.dragStartProgress + deltaT, 0.0), 1.0)
        session.parameters.progress = newT
        session.parameters.bend = sin(newT * Double.pi) * (session.direction == .forward ? -0.26 : 0.26)
        session.parameters.curlAmount = 1.02 * sin(newT * Double.pi) + 0.14
        activeTurn = session
        updateTurningLeafGeometry(parameters: session.parameters)
    }

    func handleDragEnded(velocityX: CGFloat, viewSize: CGSize) {
        guard var session = activeTurn, session.isDragging else { return }
        session.isDragging = false

        let p = session.parameters.progress
        let shouldFinish: Bool
        if session.direction == .forward {
            shouldFinish = (p >= 0.32 || velocityX < -420)
            session.targetProgress = shouldFinish ? 1.0 : 0.0
        } else {
            shouldFinish = (p <= 0.68 || velocityX > 420)
            session.targetProgress = shouldFinish ? 0.0 : 1.0
        }

        let remaining = abs(session.targetProgress - p)
        session.startProgress = p
        session.startTime = CACurrentMediaTime()
        session.duration = max(0.22, 0.60 * remaining)
        session.isAnimating = true
        activeTurn = session
    }

    func handleTap(at point: CGPoint, viewSize: CGSize) {
        guard let state, state.hasDocument, state.selectedTool == .none else { return }
        if openingSequence != nil {
            finishOpeningImmediately()
            return
        }
        // Se il foglio era già trascinato/fermato senza drag, completalo o riprendi il moto invece di bloccarlo
        if var existing = activeTurn {
            if existing.isAnimating {
                existing.isAnimating = false
                existing.isDragging = false
                activeTurn = existing
                return
            }
            if existing.isDragging {
                handleDragEnded(velocityX: 0, viewSize: viewSize)
                return
            }
            completeTurnImmediately(existing)
        }

        let normX = point.x / max(viewSize.width, 1)
        if normX >= 0.68 && state.canGoForward {
            triggerAnimatedTurn(direction: .forward)
        } else if normX <= 0.32 && state.canGoBackward {
            triggerAnimatedTurn(direction: .backward)
        }
    }

    // MARK: - Camera Zoom & Pan Control

    var isZoomedIn: Bool {
        targetZoom > 1.04
    }

    func setTargetZoom(
        _ newZoom: Double,
        focalPoint: CGPoint? = nil,
        viewSize: CGSize = .zero,
        notifyState: Bool = true
    ) {
        let clamped = min(max(newZoom, ReaderState.minZoomLevel), ReaderState.maxZoomLevel)
        if let focalPoint, viewSize.width > 0, viewSize.height > 0, clamped > targetZoom {
            let nx = Double(focalPoint.x / viewSize.width) - 0.5
            #if os(macOS)
            let ny = Double(focalPoint.y / viewSize.height) - 0.5
            #else
            let ny = 0.5 - Double(focalPoint.y / viewSize.height)
            #endif
            targetPanX += nx * (pageWidth * 1.1) * ((clamped - targetZoom) / clamped)
            targetPanY += ny * (pageHeight * 0.9) * ((clamped - targetZoom) / clamped)
        }
        targetZoom = clamped
        clampTargetPan()
        if notifyState, let state {
            state.syncZoomLevelFromCamera(clamped)
        }
    }

    func adjustZoom(byFactor factor: Double, focalPoint: CGPoint? = nil, viewSize: CGSize = .zero) {
        setTargetZoom(targetZoom * factor, focalPoint: focalPoint, viewSize: viewSize)
    }

    func handleDoubleTap(at point: CGPoint, viewSize: CGSize) {
        guard let state, state.hasDocument, state.selectedTool == .none else { return }
        if targetZoom > 1.15 {
            setTargetZoom(1.0)
        } else {
            setTargetZoom(1.85, focalPoint: point, viewSize: viewSize)
        }
    }

    func beginCameraPan(at point: CGPoint) {
        isPanningCamera = true
        lastPanPoint = point
    }

    func continueCameraPan(at point: CGPoint, viewSize: CGSize) {
        guard isPanningCamera else { return }
        let dx = point.x - lastPanPoint.x
        let dy = point.y - lastPanPoint.y
        lastPanPoint = point
        #if os(macOS)
        panCamera(deltaX: dx, deltaY: dy, viewSize: viewSize)
        #else
        panCamera(deltaX: dx, deltaY: -dy, viewSize: viewSize)
        #endif
    }

    func endCameraPan() {
        isPanningCamera = false
    }

    func panCamera(deltaX: CGFloat, deltaY: CGFloat, viewSize: CGSize) {
        guard viewSize.width > 0, viewSize.height > 0 else { return }
        let worldScale = (2.9 / max(currentZoom, 0.7)) / Double(min(viewSize.width, viewSize.height))
        targetPanX -= Double(deltaX) * worldScale
        targetPanY -= Double(deltaY) * worldScale
        clampTargetPan()
    }

    private func clampTargetPan() {
        let excess = max(targetZoom - 1.0, 0.0)
        let maxPanX = pageWidth * 0.92 * (excess / max(targetZoom, 1.0)) + 0.06 * excess
        let maxPanY = pageHeight * 0.56 * (excess / max(targetZoom, 1.0)) + 0.05 * excess
        targetPanX = min(max(targetPanX, -maxPanX), maxPanX)
        targetPanY = min(max(targetPanY, -maxPanY), maxPanY)
    }

    private func stepCameraSmoothing() {
        let factor = 0.16
        var changed = false

        func lerpStep(_ current: inout Double, to target: Double) {
            let diff = target - current
            if abs(diff) > 0.0008 {
                current += diff * factor
                changed = true
            } else if current != target {
                current = target
                changed = true
            }
        }

        lerpStep(&currentZoom, to: targetZoom)
        lerpStep(&currentPanX, to: targetPanX)
        lerpStep(&currentPanY, to: targetPanY)
        lerpStep(&currentTiltY, to: targetTiltY)
        lerpStep(&currentBookScale, to: targetBookScale)
        lerpStep(&currentBookOffsetX, to: targetBookOffsetX)

        if changed {
            applyCameraTransform()
            if let state, abs(lastReportedZoom - currentZoom) > 0.02 {
                lastReportedZoom = currentZoom
                // Quando non c'è una richiesta toolbar pendente aggiorna il livello letto da UI/scorciatoie
                if abs(targetZoom - state.requestedZoomLevel) < 0.02 {
                    state.zoomLevel = min(max(currentZoom, ReaderState.minZoomLevel), ReaderState.maxZoomLevel)
                }
            }
        }
    }

    private func applyCameraTransform() {
        let z = baseCameraZ / max(currentZoom, 0.65)
        let xOffset = currentPanX + (lastIsAnnotating ? 0.0 : baseCameraX / max(currentZoom, 0.8))
        let yTilt = currentTiltY / max(currentZoom * 0.92, 0.92)
        cameraNode.position = SCNVector3(xOffset, currentPanY + yTilt, z)
        cameraNode.look(at: SCNVector3(currentPanX, currentPanY - 0.02, 0.06))
        let s = Float(currentBookScale)
        bookRoot.scale = SCNVector3(s, s, s)
        bookRoot.position = SCNVector3(Float(currentBookOffsetX), 0, 0)
    }

    // MARK: - SCNSceneRendererDelegate (Single-Flight Non-Piling Tick)

    nonisolated func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isRenderTickInFlight else { return }
            self.isRenderTickInFlight = true
            defer { self.isRenderTickInFlight = false }
            let now = CACurrentMediaTime()
            self.lastUpdateTime = now
            self.stepOpeningSequence(at: now)
            if self.openingSequence == nil {
                self.stepCameraSmoothing()
            }
            self.stepAnimation(at: now)
            self.emitProjectedPageRects()
        }
    }

    private func stepOpeningSequence(at time: TimeInterval) {
        guard var seq = openingSequence else { return }
        let elapsed = max(0.0, time - seq.startTime)
        let rawT = min(elapsed / max(seq.duration, 0.1), 1.0)
        seq.progress = rawT
        applyOpeningPose(progress: rawT)
        applyCameraTransform()

        // Se si riapre un volume alla pagina salvata, fa cadere un foglio soffice a fine apertura
        if seq.shouldFlickLastLeaf && !seq.didTriggerFlick && rawT >= 0.72,
           let state, state.currentSpreadIndex > 0 {
            seq.didTriggerFlick = true
            openingSequence = seq
            let saved = state.currentSpreadIndex
            let prev = saved - 1
            beginTurnSession(
                direction: .forward,
                fromSpread: prev,
                toSpread: saved,
                pivotV: 0.22,
                curlAngle: 0.28,
                cone: 1.05,
                startProgress: 0.0,
                isDragging: false
            )
            activeTurn?.isAnimating = true
            activeTurn?.startTime = time
            activeTurn?.startProgress = 0.0
            activeTurn?.targetProgress = 1.0
            activeTurn?.duration = 0.56
        } else {
            openingSequence = seq
        }

        if rawT >= 1.0 {
            openingSequence = nil
            frontCoverPivot.isHidden = true
            leftStackNode.isHidden = false
            leftStaticPageNode.isHidden = false
            coverBoardNode.isHidden = false
            spineTrimNode.isHidden = false
            deskShadowNode.isHidden = false
            currentBookOffsetX = 0.0
            currentBookScale = 1.0
            currentTiltY = targetTiltY
            currentZoom = targetZoom
            applyCameraTransform()
        }
    }

    private func stepAnimation(at time: TimeInterval) {
        guard var session = activeTurn, session.isAnimating else { return }
        let elapsed = max(0.0, time - session.startTime)
        let rawT = min(elapsed / max(session.duration, 0.05), 1.0)
        let eased = 1.0 - pow(1.0 - rawT, 3.2)
        let p = session.startProgress + (session.targetProgress - session.startProgress) * eased
        session.parameters.progress = p

        let lift = sin(p * Double.pi)
        session.parameters.bend = lift * (session.targetProgress > session.startProgress ? -0.32 : 0.32)
        session.parameters.curlAmount = lift * 0.94
        activeTurn = session

        updateTurningLeafGeometry(parameters: session.parameters)

        if rawT >= 1.0 {
            completeTurnImmediately(session)
        }
    }

    private func emitProjectedPageRects() {
        guard let scnView, let onPageRectsChanged else { return }
        guard scnView.bounds.width > 10, scnView.bounds.height > 10 else { return }
        let leftRect = projectPageRect(side: -1.0, in: scnView)
        let rightRect = projectPageRect(side: 1.0, in: scnView)
        guard leftRect.width > 10, leftRect.height > 10, rightRect.width > 10, rightRect.height > 10 else { return }
        func moved(_ a: CGRect, _ b: CGRect) -> Bool {
            abs(a.minX - b.minX) > 0.75
                || abs(a.minY - b.minY) > 0.75
                || abs(a.width - b.width) > 0.75
                || abs(a.height - b.height) > 0.75
        }
        if moved(leftRect, lastProjectedLeftRect) || moved(rightRect, lastProjectedRightRect) {
            lastProjectedLeftRect = leftRect
            lastProjectedRightRect = rightRect
            onPageRectsChanged(leftRect, rightRect)
        }
    }

    func projectPageRect(side: Double, in view: SCNView) -> CGRect {
        let z = Float((side < 0 ? leftStackHeight : rightStackHeight) + pageWidth * 0.015)
        let x0 = Float((side < 0 ? -pageWidth : 0) + currentBookOffsetX)
        let x1 = Float((side < 0 ? 0 : pageWidth) + currentBookOffsetX)
        let y0 = Float(-pageHeight * 0.5)
        let y1 = Float(pageHeight * 0.5)

        let pTL = view.projectPoint(SCNVector3(x0, y1, z))
        let pTR = view.projectPoint(SCNVector3(x1, y1, z))
        let pBL = view.projectPoint(SCNVector3(x0, y0, z))
        let pBR = view.projectPoint(SCNVector3(x1, y0, z))

        let xs = [CGFloat(pTL.x), CGFloat(pTR.x), CGFloat(pBL.x), CGFloat(pBR.x)]
        let ys = [CGFloat(pTL.y), CGFloat(pTR.y), CGFloat(pBL.y), CGFloat(pBR.y)]
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else {
            return .zero
        }

        #if os(macOS)
        // Su macOS `SCNView.projectPoint` ha origine in basso a sinistra: `maxY` è il bordo superiore.
        let h = view.bounds.height
        return CGRect(x: minX, y: h - maxY, width: max(maxX - minX, 0), height: max(maxY - minY, 0))
        #else
        return CGRect(x: minX, y: minY, width: max(maxX - minX, 0), height: max(maxY - minY, 0))
        #endif
    }

    /// Esposto per la verifica visiva offscreen della sequenza di apertura.
    func setPreviewState(openProgress: Double?) {
        if let p = openProgress {
            applyOpeningPose(progress: p)
            applyCameraTransform()
        } else {
            finishOpeningImmediately()
        }
    }

    #if os(macOS)
    private func platformColor(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
    #else
    private func platformColor(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) -> UIColor {
        UIColor(red: r, green: g, blue: b, alpha: a)
    }
    #endif
}

// MARK: - Multiplatform SwiftUI Representable

#if os(macOS)
final class InteractiveBookSCNView: SCNView {
    weak var controller: Book3DSceneController?
    private var mouseDownLocation: CGPoint?
    private var didDrag = false
    private var isOptionPanning = false
    private var lastEventTime: TimeInterval = 0
    private var lastDragX: CGFloat = 0
    private var estimatedVelocityX: CGFloat = 0

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Quando uno strumento di annotazione è attivo lascia il 100% degli eventi mouse/trackpad all'overlay SwiftUI
        if controller?.isAnnotating == true {
            return nil
        }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        mouseDownLocation = loc
        didDrag = false
        lastEventTime = event.timestamp
        lastDragX = loc.x
        estimatedVelocityX = 0

        if event.modifierFlags.contains(.option) || event.modifierFlags.contains(.shift) {
            isOptionPanning = true
            controller?.beginCameraPan(at: loc)
        } else {
            isOptionPanning = false
            controller?.handleDragBegan(at: loc, viewSize: bounds.size)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownLocation else { return }
        let loc = convert(event.locationInWindow, from: nil)
        if hypot(loc.x - start.x, loc.y - start.y) > 5 {
            didDrag = true
        }
        if isOptionPanning {
            controller?.continueCameraPan(at: loc, viewSize: bounds.size)
            return
        }
        let dt = max(event.timestamp - lastEventTime, 0.008)
        estimatedVelocityX = (loc.x - lastDragX) / CGFloat(dt)
        lastDragX = loc.x
        lastEventTime = event.timestamp
        controller?.handleDragChanged(at: loc, viewSize: bounds.size)
    }

    override func mouseUp(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        if isOptionPanning {
            controller?.endCameraPan()
        } else if didDrag {
            controller?.handleDragEnded(velocityX: estimatedVelocityX, viewSize: bounds.size)
        } else if event.clickCount == 2 {
            controller?.handleDoubleTap(at: loc, viewSize: bounds.size)
        } else {
            controller?.handleTap(at: loc, viewSize: bounds.size)
        }
        mouseDownLocation = nil
        didDrag = false
        isOptionPanning = false
    }

    override func rightMouseDown(with event: NSEvent) {
        controller?.beginCameraPan(at: convert(event.locationInWindow, from: nil))
    }

    override func rightMouseDragged(with event: NSEvent) {
        controller?.continueCameraPan(at: convert(event.locationInWindow, from: nil), viewSize: bounds.size)
    }

    override func rightMouseUp(with event: NSEvent) {
        controller?.endCameraPan()
    }

    override func otherMouseDown(with event: NSEvent) {
        controller?.beginCameraPan(at: convert(event.locationInWindow, from: nil))
    }

    override func otherMouseDragged(with event: NSEvent) {
        controller?.continueCameraPan(at: convert(event.locationInWindow, from: nil), viewSize: bounds.size)
    }

    override func otherMouseUp(with event: NSEvent) {
        controller?.endCameraPan()
    }

    override func magnify(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let factor = 1.0 + Double(event.magnification)
        controller?.adjustZoom(byFactor: factor, focalPoint: loc, viewSize: bounds.size)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let controller else { return }
        let loc = convert(event.locationInWindow, from: nil)
        let wantsZoomModifier = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option)

        if wantsZoomModifier || !event.hasPreciseScrollingDeltas {
            // Rotella mouse classica o ⌘/⌥+scroll: zooma sempre avanti e indietro senza mai rimanere bloccato
            let delta = Double(event.scrollingDeltaY)
            if abs(delta) > 0.01 {
                let scale = event.hasPreciseScrollingDeltas ? 0.012 : 0.06
                let factor = exp(delta * scale)
                controller.adjustZoom(byFactor: factor, focalPoint: loc, viewSize: bounds.size)
            }
        } else if controller.isZoomedIn {
            // Trackpad zoomato: scorrimento a due dita esplora la pagina; pinch (magnify) torna indietro
            controller.panCamera(
                deltaX: event.scrollingDeltaX * 1.4,
                deltaY: -event.scrollingDeltaY * 1.4,
                viewSize: bounds.size
            )
        } else if abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
            let factor = exp(Double(event.scrollingDeltaY) * 0.010)
            controller.adjustZoom(byFactor: factor, focalPoint: loc, viewSize: bounds.size)
        }
    }
}

struct Book3DSceneView: NSViewRepresentable {
    @Bindable var state: ReaderState
    var onPageRectsChanged: ((CGRect, CGRect) -> Void)?

    @Environment(\.displayScale) private var displayScale

    func makeCoordinator() -> Book3DSceneController {
        Book3DSceneController()
    }

    func makeNSView(context: Context) -> InteractiveBookSCNView {
        let view = InteractiveBookSCNView()
        view.controller = context.coordinator
        context.coordinator.onPageRectsChanged = onPageRectsChanged
        context.coordinator.attach(to: view, state: state, displayScale: displayScale)
        return view
    }

    func updateNSView(_ nsView: InteractiveBookSCNView, context: Context) {
        context.coordinator.onPageRectsChanged = onPageRectsChanged
        context.coordinator.syncWithState()
    }
}
#else
struct Book3DSceneView: UIViewRepresentable {
    @Bindable var state: ReaderState
    var onPageRectsChanged: ((CGRect, CGRect) -> Void)?

    @Environment(\.displayScale) private var displayScale

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        context.coordinator.sceneController.onPageRectsChanged = onPageRectsChanged
        context.coordinator.sceneController.attach(to: view, state: state, displayScale: displayScale)

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.require(toFail: doubleTap)

        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.sceneController.onPageRectsChanged = onPageRectsChanged
        context.coordinator.sceneController.syncWithState()
    }

    @MainActor
    final class Coordinator: NSObject {
        let sceneController = Book3DSceneController()

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let loc = gesture.location(in: view)
            let useCameraPan = gesture.numberOfTouches >= 2 || sceneController.isZoomedIn

            switch gesture.state {
            case .began:
                if useCameraPan {
                    sceneController.beginCameraPan(at: loc)
                } else {
                    sceneController.handleDragBegan(at: loc, viewSize: view.bounds.size)
                }
            case .changed:
                if useCameraPan {
                    sceneController.continueCameraPan(at: loc, viewSize: view.bounds.size)
                } else {
                    sceneController.handleDragChanged(at: loc, viewSize: view.bounds.size)
                }
            case .ended, .cancelled, .failed:
                if useCameraPan {
                    sceneController.endCameraPan()
                } else {
                    let velocity = gesture.velocity(in: view)
                    sceneController.handleDragEnded(velocityX: velocity.x, viewSize: view.bounds.size)
                }
            default:
                break
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let view = gesture.view else { return }
            if gesture.state == .changed {
                let loc = gesture.location(in: view)
                sceneController.adjustZoom(byFactor: Double(gesture.scale), focalPoint: loc, viewSize: view.bounds.size)
                gesture.scale = 1.0
            }
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view else { return }
            sceneController.handleDoubleTap(at: gesture.location(in: view), viewSize: view.bounds.size)
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view else { return }
            sceneController.handleTap(at: gesture.location(in: view), viewSize: view.bounds.size)
        }
    }
}
#endif
