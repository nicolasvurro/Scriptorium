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
    // Texture condivise generate UNA SOLA VOLTA (0 ms all'apertura del tomo)
    static let sharedEdgeTexture: CGImage? = makePageEdgeTexture()
    static let sharedWarmWhiteSurfaceTexture: CGImage? = makeStudioSurfaceTexture(surface: .warmWhite)
    static let sharedDarkBrownSurfaceTexture: CGImage? = makeStudioSurfaceTexture(surface: .darkBrown)
    static let sharedDeskTexture: CGImage? = sharedDarkBrownSurfaceTexture
    static let sharedBlotterTexture: CGImage? = nil
    static let sharedContactShadowTexture: CGImage? = makeContactShadowTexture(width: 256, height: 192)

    private struct SurfaceKey: Hashable {
        let surface: DeskSurface
        let light: AmbientLightPreset
    }
    private static var surfaceCache: [SurfaceKey: CGImage] = [:]

    static func surfaceTexture(for surface: DeskSurface, light: AmbientLightPreset = .daylight) -> CGImage? {
        let key = SurfaceKey(surface: surface, light: light)
        if let hit = surfaceCache[key] { return hit }
        guard let img = makeStudioSurfaceTexture(surface: surface, light: light) else { return nil }
        surfaceCache[key] = img
        return img
    }

    /// Superficie fotografica opaca e atmosferica (bianco caldo o marrone scuro) con effetti di luce ambientale:
    /// luce naturale dalla finestra, alone caldo della lampada a olio, raggio obliquo del tramonto o chiaroscuro serale.
    static func makeStudioSurfaceTexture(
        surface: DeskSurface,
        light: AmbientLightPreset = .daylight,
        width: Int = 512,
        height: Int = 512
    ) -> CGImage? {
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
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

        let c = surface.centerRGB
        let e = surface.edgeRGB
        let isLight = (surface == .warmWhite)
        let w = CGFloat(width)
        let h = CGFloat(height)

        // Base atmosferica coerente con la luce scelta
        let dimFactor: Double = {
            switch light {
            case .daylight: return 1.0
            case .oilLamp: return isLight ? 0.94 : 0.88
            case .sunnyWindow: return isLight ? 0.97 : 0.92
            case .fireside: return isLight ? 0.86 : 0.72
            }
        }()

        let baseColors = [
            CGColor(red: min(c.0 * dimFactor * 1.06, 0.95), green: min(c.1 * dimFactor * 1.04, 0.93), blue: min(c.2 * dimFactor * 1.01, 0.90), alpha: 1.0),
            CGColor(red: c.0 * dimFactor, green: c.1 * dimFactor, blue: c.2 * dimFactor, alpha: 1.0),
            CGColor(red: e.0 * dimFactor * 0.92, green: e.1 * dimFactor * 0.90, blue: e.2 * dimFactor * 0.88, alpha: 1.0)
        ] as CFArray

        let poolCenter: CGPoint = {
            switch light {
            case .daylight: return CGPoint(x: w * 0.42, y: h * 0.56)
            case .oilLamp: return CGPoint(x: w * 0.66, y: h * 0.58)
            case .sunnyWindow: return CGPoint(x: w * 0.36, y: h * 0.62)
            case .fireside: return CGPoint(x: w * 0.34, y: h * 0.48)
            }
        }()

        if let grad = CGGradient(colorsSpace: cs, colors: baseColors, locations: [0.0, 0.48, 1.0]) {
            ctx.drawRadialGradient(
                grad,
                startCenter: poolCenter,
                startRadius: 0,
                endCenter: poolCenter,
                endRadius: max(w, h) * 0.72,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // Effetto luce ambientale specifico sul piano d'appoggio
        switch light {
        case .daylight:
            // Morbido gradiente direzionale da finestra in alto a sinistra
            let dayColors = [
                CGColor(red: 1.0, green: 0.985, blue: 0.95, alpha: isLight ? 0.14 : 0.10),
                CGColor(red: 0.08, green: 0.06, blue: 0.04, alpha: isLight ? 0.05 : 0.18)
            ] as CFArray
            if let g = CGGradient(colorsSpace: cs, colors: dayColors, locations: [0.0, 1.0]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
            }

        case .oilLamp:
            // Caldo alone ambrato della lampada a olio sull'angolo superiore destro
            let lampColors = [
                CGColor(red: 1.0, green: 0.78, blue: 0.42, alpha: isLight ? 0.24 : 0.28),
                CGColor(red: 0.96, green: 0.68, blue: 0.30, alpha: isLight ? 0.09 : 0.12),
                CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0)
            ] as CFArray
            if let g = CGGradient(colorsSpace: cs, colors: lampColors, locations: [0.0, 0.45, 1.0]) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: w * 0.68, y: h * 0.60), startRadius: 0, endCenter: CGPoint(x: w * 0.68, y: h * 0.60), endRadius: w * 0.48, options: [.drawsBeforeStartLocation])
            }

        case .sunnyWindow:
            // Raggio di sole obliquo del tardo pomeriggio con ombre morbide dei montanti della finestra
            ctx.saveGState()
            ctx.translateBy(x: w * 0.46, y: h * 0.56)
            ctx.rotate(by: -0.44)
            let beamAlpha: CGFloat = isLight ? 0.22 : 0.24
            let panePositions: [CGFloat] = [-130, -32, 66]
            for px in panePositions {
                let rect = CGRect(x: px, y: -h * 0.7, width: 82, height: h * 1.4)
                let beamColors = [
                    CGColor(red: 1.0, green: 0.88, blue: 0.62, alpha: 0.0),
                    CGColor(red: 1.0, green: 0.88, blue: 0.62, alpha: beamAlpha),
                    CGColor(red: 1.0, green: 0.88, blue: 0.62, alpha: beamAlpha),
                    CGColor(red: 1.0, green: 0.88, blue: 0.62, alpha: 0.0)
                ] as CFArray
                if let g = CGGradient(colorsSpace: cs, colors: beamColors, locations: [0.0, 0.22, 0.78, 1.0]) {
                    ctx.saveGState()
                    ctx.clip(to: rect)
                    ctx.drawLinearGradient(g, start: CGPoint(x: rect.minX, y: 0), end: CGPoint(x: rect.maxX, y: 0), options: [])
                    ctx.restoreGState()
                }
            }
            ctx.restoreGState()

        case .fireside:
            // Caldo chiaroscuro da camino a sinistra con ombre profonde sul lato opposto
            let emberColors = [
                CGColor(red: 1.0, green: 0.62, blue: 0.28, alpha: isLight ? 0.22 : 0.26),
                CGColor(red: 0.90, green: 0.48, blue: 0.18, alpha: isLight ? 0.07 : 0.10),
                CGColor(red: 0.04, green: 0.02, blue: 0.01, alpha: isLight ? 0.12 : 0.28)
            ] as CFArray
            if let g = CGGradient(colorsSpace: cs, colors: emberColors, locations: [0.0, 0.42, 1.0]) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: w * 0.26, y: h * 0.52), startRadius: 0, endCenter: CGPoint(x: w * 0.26, y: h * 0.52), endRadius: w * 0.66, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        }

        // Grana minerale opaca finissima (rimuove l'aspetto digitale piatto senza creare legno o rumore)
        var rng = SeededGenerator(seed: surface == .warmWhite ? 0xA11B_2034 : 0xB22C_4098)
        for _ in 0..<650 {
            let x = CGFloat(rng.nextUnit()) * w
            let y = CGFloat(rng.nextUnit()) * h
            let r = CGFloat(rng.nextRange(0.7...1.9))
            let alpha = CGFloat(rng.nextRange(isLight ? 0.008...0.020 : 0.010...0.024))
            let dark = rng.nextUnit() > 0.45
            ctx.setFillColor(
                dark
                    ? CGColor(red: 0.08, green: 0.06, blue: 0.04, alpha: alpha)
                    : CGColor(red: 0.98, green: 0.95, blue: 0.90, alpha: alpha * 0.6)
            )
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
        }

        return ctx.makeImage()
    }

    // Cache leggera in memoria per le copertine reali (pagina 1 del PDF) condivisa tra libreria e apertura
    struct CachedCover {
        let image: CGImage
        let aspect: Double
    }
    private static var coverCache: [String: CachedCover] = [:]

    static func cachedRealCoverInfo(forKey key: String, page: PDFPage?) -> CachedCover? {
        if let hit = coverCache[key] { return hit }
        guard let page else { return nil }
        let nat = PDFPageRenderer.displaySize(for: page, box: .cropBox)
        let aspect = (nat.width > 0 && nat.height > 0)
            ? min(max(Double(nat.width / nat.height), 0.56), 0.84)
            : 0.68
        guard let image = makeTexture(
            page: page,
            strokes: [],
            pageSize: CGSize(width: 640, height: 900),
            scale: 1.5,
            side: nil,
            isExplicitEndPage: false,
            maxDimension: 960
        ) else {
            return nil
        }
        let cached = CachedCover(image: image, aspect: aspect)
        coverCache[key] = cached
        return cached
    }

    static func cachedRealCover(forKey key: String, page: PDFPage?) -> CGImage? {
        cachedRealCoverInfo(forKey: key, page: page)?.image
    }

    static func cachedRealCoverInfo(forKey key: String, fileURL: URL) -> CachedCover? {
        if let hit = coverCache[key] { return hit }
        guard let doc = PDFDocument(url: fileURL), let page = doc.page(at: 0) else { return nil }
        return cachedRealCoverInfo(forKey: key, page: page)
    }

    static func cachedRealCover(forKey key: String, fileURL: URL) -> CGImage? {
        cachedRealCoverInfo(forKey: key, fileURL: fileURL)?.image
    }

    // Cache thread-safe della texture base della carta (vergatura + fibre + foxing calcolati UNA volta sola per stile!)
    private static let paperOverlayLock = NSLock()
    private static var paperOverlayCache: [Int: CGImage] = [:]

    static func paperGrainOverlay(for paper: PaperSettings) -> CGImage? {
        let key = paper.appearanceHash
        paperOverlayLock.lock()
        if let hit = paperOverlayCache[key] {
            paperOverlayLock.unlock()
            return hit
        }
        paperOverlayLock.unlock()

        let w = 768
        let h = 1080
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let tint = paper.resolvedTintRGB
        ctx.setFillColor(CGColor(red: tint.0, green: tint.1, blue: tint.2, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        var rng = SeededGenerator(seed: 0x5C71_88AA_1234)
        let tooth = min(max(paper.tooth, 0.0), 1.0)
        let laid = max(paper.type.laidLines, tooth * 0.25)

        // Vergatura orizzontale delicata (visibile su Vergata/Avorio/Uso mano)
        if laid > 0.05 {
            let lineAlphaBase = laid * (0.010 + tooth * 0.016)
            for y in stride(from: 0, to: h, by: 5) {
                let alpha = CGFloat(rng.nextRange(lineAlphaBase * 0.5...lineAlphaBase))
                ctx.setFillColor(CGColor(red: 0.52, green: 0.43, blue: 0.32, alpha: alpha))
                ctx.fill(CGRect(x: 0, y: y, width: w, height: 1))
            }
            if paper.type.laidLines > 0.5 {
                let step = max(w / 12, 48)
                for x in stride(from: step / 2, to: w, by: step) {
                    ctx.setFillColor(CGColor(red: 0.48, green: 0.39, blue: 0.28, alpha: CGFloat(0.018 * paper.type.laidLines)))
                    ctx.fill(CGRect(x: x, y: 0, width: 1, height: h))
                }
            }
        }

        // Sottili fibre di cotone proporzionali alla grana scelta
        let fiberCount = Int(20 + tooth * 200)
        ctx.setLineWidth(0.75)
        for _ in 0..<fiberCount {
            let x = CGFloat(rng.nextUnit()) * CGFloat(w)
            let y = CGFloat(rng.nextUnit()) * CGFloat(h)
            let len = CGFloat(rng.nextRange(4.0...12.0))
            let ang = CGFloat(rng.nextRange(-0.5...0.5))
            let alpha = CGFloat(rng.nextRange(0.008...(0.016 + tooth * 0.022)))
            ctx.setStrokeColor(CGColor(red: 0.46, green: 0.36, blue: 0.25, alpha: alpha))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addLine(to: CGPoint(x: x + cos(ang) * len, y: y + sin(ang) * len))
            ctx.strokePath()
        }

        // Foxing e bordatura morbida solo quando l'età > 0
        if paper.age > 0.04 {
            let spots = Int(paper.age * 70)
            for _ in 0..<spots {
                let x = CGFloat(rng.nextUnit()) * CGFloat(w)
                let y = CGFloat(rng.nextUnit()) * CGFloat(h)
                let r = CGFloat(rng.nextRange(1.0...3.8))
                let alpha = CGFloat(rng.nextRange(0.015...0.055) * paper.age)
                ctx.setFillColor(CGColor(red: 0.56, green: 0.38, blue: 0.20, alpha: alpha))
                ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
            }
        }

        guard let img = ctx.makeImage() else { return nil }
        paperOverlayLock.lock()
        paperOverlayCache[key] = img
        if paperOverlayCache.count > 12 {
            let dropKey = paperOverlayCache.keys.first { $0 != key }
            if let dropKey { paperOverlayCache.removeValue(forKey: dropKey) }
        }
        paperOverlayLock.unlock()
        return img
    }

    static func makeTexture(
        page: PDFPage?,
        strokes: [AnnotationStroke],
        pageSize: CGSize,
        scale: CGFloat,
        side: BookPageSide? = nil,
        isExplicitEndPage: Bool = false,
        maxDimension: Int = 1800,
        paper: PaperSettings = .defaultSettings
    ) -> CGImage? {
        // Adatta sempre il rapporto pixel della texture alle dimensioni REALI del cropBox PDF:
        // zero bande vuote laterali (letterbox) a sinistra e a destra!
        let naturalSize: CGSize? = page.flatMap { p in
            let s = PDFPageRenderer.displaySize(for: p, box: .cropBox)
            return (s.width > 0 && s.height > 0) ? s : nil
        }
        let refAspect: CGFloat
        if let naturalSize {
            refAspect = naturalSize.width / naturalSize.height
        } else {
            refAspect = max(pageSize.width / max(pageSize.height, 1), 0.4)
        }

        let baseH = max(Int(ceil(pageSize.height * max(scale, 1.8))), 1300)
        var pixelH = min(baseH, maxDimension)
        var pixelW = max(Int(round(CGFloat(pixelH) * refAspect)), 1)
        if pixelW > maxDimension {
            pixelW = maxDimension
            pixelH = max(Int(round(CGFloat(pixelW) / max(refAspect, 0.1))), 1)
        }

        // Usa esplicitamente sRGB: evita il mismatch gamma lineare di DeviceRGB che sbiadisce l'inchiostro!
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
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
        // Disattiva font smoothing LCD subpixel che assottiglia e schiarisce i caratteri serif su texture 3D
        ctx.setShouldSmoothFonts(false)
        ctx.setAllowsFontSmoothing(false)

        // Base bianca pura: la patina reale viene applicata in un unico passaggio `.multiply` sotto
        ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))

        if let page, let natural = naturalSize {
            let scaleX = CGFloat(pixelW) / natural.width
            let scaleY = CGFloat(pixelH) / natural.height

            ctx.saveGState()
            ctx.scaleBy(x: scaleX, y: scaleY)
            ctx.concatenate(page.transform(for: .cropBox))
            page.draw(with: .cropBox, to: ctx)
            ctx.restoreGState()

            if !strokes.isEmpty {
                ctx.saveGState()
                ctx.translateBy(x: 0, y: CGFloat(pixelH))
                ctx.scaleBy(x: 1.0, y: -1.0)
                drawStrokes(strokes, in: ctx, size: CGSize(width: pixelW, height: pixelH))
                ctx.restoreGState()
            }
        } else if isExplicitEndPage {
            ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0))
            ctx.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
        }

        // Patina della carta (tinta, grana, vergatura ed età) pre-calcolata in cache -> 1 solo blit multiply (~0.3 ms!)
        ctx.saveGState()
        ctx.setBlendMode(.multiply)
        if let overlay = paperGrainOverlay(for: paper) {
            ctx.draw(overlay, in: CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
        } else {
            let tint = paper.resolvedTintRGB
            ctx.setFillColor(CGColor(red: tint.0, green: tint.1, blue: tint.2, alpha: 1.0))
            ctx.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
        }
        ctx.restoreGState()

        // Nessuna banda d'ombra artificiale dipinta: solo una sottilissima linea di cucitura al margine (2.2%)
        // così tutta l'ombreggiatura nella piega centrale nasce in modo naturale dalla vera geometria 3D!
        if let side {
            let seamWidth = CGFloat(pixelW) * 0.022
            let colors = [
                CGColor(red: 0.14, green: 0.10, blue: 0.06, alpha: 0.14),
                CGColor(red: 0.18, green: 0.13, blue: 0.08, alpha: 0.0)
            ] as CFArray
            let locations: [CGFloat] = [0.0, 1.0]
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
                let start = side == .right
                    ? CGPoint(x: 0, y: 0)
                    : CGPoint(x: CGFloat(pixelW), y: 0)
                let end = side == .right
                    ? CGPoint(x: seamWidth, y: 0)
                    : CGPoint(x: CGFloat(pixelW) - seamWidth, y: 0)
                ctx.drawLinearGradient(gradient, start: start, end: end, options: [])
            }
        }

        return ctx.makeImage()
    }

    /// Texture procedurale fine e delicata per il taglio di fogli sottili impilati.
    static func makePageEdgeTexture(width: Int = 256, height: Int = 256) -> CGImage? {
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

        ctx.setFillColor(CGColor(red: 0.94, green: 0.90, blue: 0.82, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        var rng = SeededGenerator(seed: 0x2F4C_7B9A)
        for x in 0..<width {
            let isLine = (x % 2 == 0)
            let shade = CGFloat(rng.nextRange(isLine ? 0.08...0.22 : 0.01...0.05))
            ctx.setFillColor(CGColor(red: 0.34, green: 0.27, blue: 0.19, alpha: shade))
            ctx.fill(CGRect(x: x, y: 0, width: 1, height: height))
        }

        let colors = [
            CGColor(red: 0.15, green: 0.10, blue: 0.06, alpha: 0.30),
            CGColor(red: 0.15, green: 0.10, blue: 0.06, alpha: 0.06),
            CGColor(red: 0.15, green: 0.10, blue: 0.06, alpha: 0.0)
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
            CGColor(red: 0.115, green: 0.082, blue: 0.060, alpha: 1.0),
            CGColor(red: 0.075, green: 0.052, blue: 0.038, alpha: 1.0)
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

        // Fine grana opaca della pelle (leggera e veloce da generare)
        var rng = SeededGenerator(seed: 0x11AB_4C82)
        for _ in 0..<420 {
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
                startRadius: 0,
                endCenter: .zero,
                endRadius: CGFloat(width) * 0.46,
                options: [.drawsBeforeStartLocation]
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

// MARK: - Background Thread-Safe PDF Raster Worker

/// Coda seriale dedicata con istanza `PDFDocument` propria per rasterizzare pagine fuori dal Main Thread
/// (evita i blocchi durante apertura del tomo e prefetch degli spread adiacenti).
private final class PDFTextureWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "scriptorium.pdf.raster", qos: .userInitiated)
    private var cachedURL: URL?
    private var cachedDocument: PDFDocument?
    private var generation: Int = 0
    private let lock = NSLock()

    func resetGeneration() -> Int {
        lock.lock()
        generation += 1
        let gen = generation
        lock.unlock()
        return gen
    }

    func currentGeneration() -> Int {
        lock.lock()
        let gen = generation
        lock.unlock()
        return gen
    }

    func renderAsync(
        url: URL,
        generation expectedGen: Int,
        pageIndex: Int,
        side: BookPageSide,
        strokes: [AnnotationStroke],
        scale: CGFloat,
        maxDimension: Int,
        paper: PaperSettings,
        completion: @escaping @Sendable (CGImage?) -> Void
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.currentGeneration() != expectedGen { return }

            let doc: PDFDocument?
            if self.cachedURL == url, let existing = self.cachedDocument {
                doc = existing
            } else {
                let loaded = PDFDocument(url: url)
                self.cachedURL = url
                self.cachedDocument = loaded
                doc = loaded
            }

            guard self.currentGeneration() == expectedGen else { return }
            let isEnd = pageIndex < 0 || (doc.map { pageIndex >= $0.pageCount } ?? true)
            let page = isEnd ? nil : doc?.page(at: pageIndex)

            let image = BookPageTextureBuilder.makeTexture(
                page: page,
                strokes: strokes,
                pageSize: CGSize(width: 900, height: 1280),
                scale: scale,
                side: side,
                isExplicitEndPage: isEnd,
                maxDimension: maxDimension,
                paper: paper
            )
            if self.currentGeneration() == expectedGen {
                completion(image)
            }
        }
    }
}

// MARK: - Lock-Protected Render Thread Bridge (Zero Main-Thread SCNTransaction Deadlock)

private final class BookRenderBridge: @unchecked Sendable {
    struct TickEvents: Sendable {
        var triggerOpeningFlick = false
        var finishedOpening = false
        var stepActiveTurn = false
        var dt: Double = 1.0 / 60.0
        var now: TimeInterval = 0
        var emitOverlayRects = false
    }

    private let lock = NSLock()
    var lastUpdateTime: TimeInterval = 0

    // Camera state
    var baseCameraZ: Double = 5.65
    var baseCameraX: Double = 0.0
    var isAnnotating: Bool = false
    var currentZoom: Double = 1.0
    var targetZoom: Double = 1.0
    var currentPanX: Double = 0.0
    var targetPanX: Double = 0.0
    var currentPanY: Double = 0.0
    var targetPanY: Double = 0.0
    var currentTiltY: Double = -1.24
    var targetTiltY: Double = -1.24
    var currentBookScale: Double = 1.0
    var targetBookScale: Double = 1.0
    var currentBookOffsetX: Double = 0.0
    var targetBookOffsetX: Double = 0.0

    // Flame state
    var hasFlame: Bool = false
    var flameAmp: Double = 0.032
    var baseKeyLightIntensity: CGFloat = 720

    // Opening state
    var openingActive: Bool = false
    var openingStartTime: TimeInterval?
    var openingDuration: Double = 1.15
    var openingShouldFlick: Bool = false
    var openingDidTriggerFlick: Bool = false
    var openingRightStackHeight: Double = 0.08
    var openingPageWidth: Double = 1.40

    // Turn & overlay flags
    var hasActiveTurn: Bool = false
    var isPanningCamera: Bool = false
    var needsOverlayRects: Bool = false

    // Scene node references (assigned once in init)
    nonisolated(unsafe) var cameraNode: SCNNode?
    nonisolated(unsafe) var bookRoot: SCNNode?
    nonisolated(unsafe) var lampLightNode: SCNNode?
    nonisolated(unsafe) var frontCoverPivot: SCNNode?
    nonisolated(unsafe) var leftStackNode: SCNNode?
    nonisolated(unsafe) var leftStaticPageNode: SCNNode?
    nonisolated(unsafe) var coverBoardNode: SCNNode?
    nonisolated(unsafe) var leftEndpaperNode: SCNNode?
    nonisolated(unsafe) var spineTrimNode: SCNNode?
    nonisolated(unsafe) var spineHollowNode: SCNNode?
    nonisolated(unsafe) var deskShadowNode: SCNNode?

    func withLock<T>(_ body: (BookRenderBridge) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(self)
    }

    func stepOnRenderThread() -> TickEvents {
        let now = CACurrentMediaTime()
        var events = TickEvents()
        events.now = now

        lock.lock()
        let dt = lastUpdateTime > 0 ? min(max(now - lastUpdateTime, 0.001), 0.05) : (1.0 / 60.0)
        lastUpdateTime = now
        events.dt = dt

        let camNode = cameraNode
        let rootNode = bookRoot
        let lightNode = lampLightNode
        let pivotNode = frontCoverPivot
        let lStack = leftStackNode
        let lPage = leftStaticPageNode
        let lBoard = coverBoardNode
        let lEnd = leftEndpaperNode
        let sTrim = spineTrimNode
        let sHollow = spineHollowNode
        let shadow = deskShadowNode

        var applyCam = false
        var applyOpen = false
        var openCoverAngle: Double = 0
        var openHingeZ: Float = 0.012
        var openPivotHidden = true
        var openLeftRevealed = true

        if openingActive {
            if openingStartTime == nil {
                openingStartTime = now
            }
            let elapsed = max(0.0, now - (openingStartTime ?? now))
            let rawP = min(elapsed / max(openingDuration, 0.1), 1.0)
            let eased = rawP < 0.5
                ? 4.0 * rawP * rawP * rawP
                : 1.0 - pow(-2.0 * rawP + 2.0, 3.0) / 2.0

            openCoverAngle = Double.pi * (1.0 - eased)
            openPivotHidden = (rawP >= 0.995)
            let closedClearance = openingRightStackHeight + openingPageWidth * 0.052 + 0.030
            openHingeZ = Float(closedClearance * (1.0 - eased) + 0.012)
            openLeftRevealed = openCoverAngle < (Double.pi * 0.54)

            currentBookOffsetX = -openingPageWidth * 0.5 * (1.0 - eased)
            targetBookOffsetX = 0.0
            currentBookScale = 0.88 + 0.12 * eased
            currentTiltY = -1.42 + (targetTiltY - (-1.42)) * eased
            currentZoom = 0.86 + (1.0 - 0.86) * eased
            applyCam = true
            applyOpen = true

            if openingShouldFlick && !openingDidTriggerFlick && rawP >= 0.72 {
                openingDidTriggerFlick = true
                events.triggerOpeningFlick = true
            }
            if rawP >= 1.0 {
                openingActive = false
                openPivotHidden = true
                openLeftRevealed = true
                currentBookOffsetX = 0.0
                currentBookScale = 1.0
                currentTiltY = targetTiltY
                currentZoom = targetZoom
                events.finishedOpening = true
            }
        } else {
            let factor = 1.0 - exp(-dt * 14.0)
            func lerpStep(_ current: inout Double, to target: Double) {
                let diff = target - current
                if abs(diff) > 0.0008 {
                    current += diff * factor
                    applyCam = true
                } else if current != target {
                    current = target
                    applyCam = true
                }
            }
            lerpStep(&currentZoom, to: targetZoom)
            lerpStep(&currentPanX, to: targetPanX)
            lerpStep(&currentPanY, to: targetPanY)
            lerpStep(&currentTiltY, to: targetTiltY)
            lerpStep(&currentBookScale, to: targetBookScale)
            lerpStep(&currentBookOffsetX, to: targetBookOffsetX)
        }

        let z = baseCameraZ / max(currentZoom, 0.65)
        let xOffset = currentPanX + (isAnnotating ? 0.0 : baseCameraX / max(currentZoom, 0.8))
        let yTilt = currentTiltY / max(currentZoom * 0.92, 0.92)
        let panX = currentPanX
        let panY = currentPanY
        let scale = Float(currentBookScale)
        let offsetX = Float(currentBookOffsetX)

        let flameOn = hasFlame
        let amp = flameAmp
        let baseInt = baseKeyLightIntensity

        events.stepActiveTurn = hasActiveTurn
        let isStepping = abs(targetZoom - currentZoom) > 0.015 || isPanningCamera
        events.emitOverlayRects = needsOverlayRects && !isStepping
        lock.unlock()

        if applyOpen {
            pivotNode?.isHidden = openPivotHidden
            pivotNode?.position = SCNVector3(0, 0, openHingeZ)
            pivotNode?.eulerAngles = SCNVector3(0, Float(openCoverAngle), 0)
            lStack?.isHidden = !openLeftRevealed
            lPage?.isHidden = !openLeftRevealed
            lBoard?.isHidden = !openLeftRevealed
            lEnd?.isHidden = !openLeftRevealed
            sTrim?.isHidden = !openLeftRevealed
            sHollow?.isHidden = !openLeftRevealed
            shadow?.isHidden = !openLeftRevealed
        }

        if applyCam, let camNode, let rootNode {
            camNode.position = SCNVector3(xOffset, panY + yTilt, z)
            camNode.look(at: SCNVector3(panX, panY + 0.04, 0.08))
            rootNode.scale = SCNVector3(scale, scale, scale)
            rootNode.position = SCNVector3(offsetX, 0, 0)
        }

        if flameOn, let lightNode {
            let breath = 1.0 + amp * sin(now * 3.1) + (amp * 0.55) * sin(now * 7.4 + 1.2)
            lightNode.light?.intensity = baseInt * CGFloat(breath)
        }

        return events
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
    private let renderBridge = BookRenderBridge()
    private var physics = LeafMeshPhysics()
    private let edgeTexture = BookPageTextureBuilder.sharedEdgeTexture
    private let contactShadowTexture = BookPageTextureBuilder.sharedContactShadowTexture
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
    private let fillLightNode = SCNNode()

    private let coverBoardNode = SCNNode()
    private let rightCoverBoardNode = SCNNode()
    private let leftEndpaperNode = SCNNode()
    private let rightEndpaperNode = SCNNode()
    private let spineTrimNode = SCNNode()
    private let spineHollowNode = SCNNode()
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
    private let pdfWorker = PDFTextureWorker()
    private var activeRenderGeneration: Int = 0

    // Dimensioni 3D normalizzate (altezza pagina = 2.0 unità; spessore scalato su pagine reali e grammatura)
    private var pageHeight: Double = 2.0
    private var pageWidth: Double = 1.40
    private var leftStackHeight: Double = 0.08
    private var rightStackHeight: Double = 0.08
    private var coverBoardDepth: Double = 0.022
    private var cachedBlockShape: OpenBlockShape?

    private var lastSyncedDocumentKey: String?
    private var lastSyncedSpreadIndex: Int = -1
    private var lastSyncedAnnotationsHash: Int = 0
    private var lastTurnRequestID: Int = 0
    private var lastZoomRequestID: Int = 0
    private var lastOpenAnimationID: Int = -1
    private var lastIsLampLit: Bool = true
    private var lastIsAnnotating: Bool = false
    private var lastPaperHash: Int = 0
    private var lastDeskSurface: DeskSurface = .darkBrown
    private var lastAmbientLight: AmbientLightPreset = .daylight
    private var baseKeyLightIntensity: CGFloat = 720
    private var displayScale: CGFloat = 2.0

    // Stato camera 3D smorzata: inquadratura monumentale e vicina (il volume riempie ~82% della scena come su Folio!)
    private let baseCameraZ: Double = 5.65
    private let baseCameraX: Double = 0.0
    private let baseCameraTiltY: Double = -1.24

    private var currentZoom: Double = 1.0
    private var targetZoom: Double = 1.0
    private var currentPanX: Double = 0.0
    private var targetPanX: Double = 0.0
    private var currentPanY: Double = 0.0
    private var targetPanY: Double = 0.0
    private var currentTiltY: Double = -1.24
    private var targetTiltY: Double = -1.24
    private var currentBookScale: Double = 1.0
    private var targetBookScale: Double = 1.0
    private var currentBookOffsetX: Double = 0.0
    private var targetBookOffsetX: Double = 0.0
    private var isPanningCamera = false
    private var lastPanPoint: CGPoint = .zero

    // Animazione apertura reale della copertina rigida
    private struct OpeningSequence {
        // Impostato al primo frame effettivamente renderizzato così nessuno stall di mount si "mangia" l'animazione
        var startTime: TimeInterval?
        var duration: Double
        var shouldFlickLastLeaf: Bool
        var didTriggerFlick: Bool
        var progress: Double
    }
    private var openingSequence: OpeningSequence?

    // Stato fisico del bordo libero (molla smorzata + inerzia + flutter sottile stile carta reale)
    private struct LeafTipState {
        var bend: Double
        var velocity: Double = 0
        var lastAngle: Double
        var angularVelocity: Double = 0
        var angularAccel: Double = 0
        var settleTime: Double = 0
        var flutter: Double = 0
        var phase: Double = Double.random(in: 0...(Double.pi * 2.0))
    }

    // Stato interattivo dello sfoglio fisico
    private struct ActiveTurn {
        enum Mode {
            case auto
            case drag
            case settle
        }
        let direction: PageTurnDirection
        let fromSpread: Int
        let toSpread: Int
        var mode: Mode
        var parameters: LeafTurnParameters
        var elapsed: Double = 0
        var duration: Double
        var targetProgress: Double
        var progressVelocity: Double = 0
        var dragDist: Double = 0
        var lastDragX: CGFloat = 0
        var tip: LeafTipState
        var isPaused: Bool = false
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
        configurePaperMaterial(leftPageMat, isTurning: false)
        configurePaperMaterial(rightPageMat, isTurning: false)
        configurePaperMaterial(turningFrontMat, isTurning: true)
        configurePaperMaterial(turningBackMat, isTurning: true)
        setupScene()
        setupReusableTurningLeafBuffers()
        renderBridge.withLock { b in
            b.cameraNode = cameraNode
            b.bookRoot = bookRoot
            b.lampLightNode = lampLightNode
            b.frontCoverPivot = frontCoverPivot
            b.leftStackNode = leftStackNode
            b.leftStaticPageNode = leftStaticPageNode
            b.coverBoardNode = coverBoardNode
            b.leftEndpaperNode = leftEndpaperNode
            b.spineTrimNode = spineTrimNode
            b.spineHollowNode = spineHollowNode
            b.deskShadowNode = deskShadowNode
        }
    }

    /// Shader GPU a costo zero (`0 ms` CPU!) ispirato a `bookmats.js` di Folio:
    /// approfondisce percettivamente i tratti sottili/scansionati (che mediati su pixel appaiono grigio pallido)
    /// fino a renderli inchiostro tipografico nero nitido, senza alterare minimamente il colore della carta.
    private static let crispInkSurfaceModifier = """
    vec3 col = _surface.diffuse.rgb;
    float lum = dot(col, vec3(0.299, 0.587, 0.114));
    // Sui PDF scansionati/sottili i tratti arrivano anche a luminanza ~0.78: li rinforza solo dove c'è inchiostro
    float inkMask = smoothstep(0.84, 0.28, lum);
    float normLum = clamp(lum / 0.84, 0.0, 1.0);
    float gain = mix(1.0, pow(max(normLum, 0.001), 1.45), inkMask);
    _surface.diffuse.rgb = col * gain;
    """

    /// Shader leggero che elimina il look "plastico" della carta:
    /// solleva morbidamente le zone in ombra della curva senza imporre una tinta gialla su carte bianche/fredde.
    private static let velvetyPaperFragmentModifier = """
    float ndv = clamp(abs(dot(normalize(_surface.normal), normalize(_surface.view))), 0.0, 1.0);
    float tilt = 1.0 - ndv;
    float luma = dot(_output.color.rgb, vec3(0.299, 0.587, 0.114));
    float paperMask = smoothstep(0.18, 0.56, luma);
    float inShadow = smoothstep(0.76, 0.28, luma);
    // Preserva la tinta naturale della carta (bianca, avorio, giornale, ecc.) schiarendo dolcemente la curva
    vec3 chroma = luma > 0.001 ? (_output.color.rgb / luma) : vec3(1.0);
    vec3 softLift = chroma * (0.66 + 0.30 * luma);
    _output.color.rgb = mix(_output.color.rgb, max(_output.color.rgb, softLift), tilt * inShadow * paperMask * 0.72);
    """

    private func configurePaperMaterial(_ mat: SCNMaterial, isTurning: Bool) {
        mat.lightingModel = .lambert
        mat.diffuse.contents = platformColor(r: 0.98, g: 0.95, b: 0.89, a: 1.0)
        mat.diffuse.minificationFilter = .linear
        mat.diffuse.magnificationFilter = .linear
        mat.diffuse.mipFilter = .linear
        // Anisotropia 16x: impedisce al mipmap obliquo di sfocare e schiarire i caratteri serif!
        mat.diffuse.maxAnisotropy = 16.0
        mat.specular.contents = platformColor(r: 0, g: 0, b: 0, a: 1.0)
        mat.shininess = 0.0
        mat.isDoubleSided = false
        if isTurning {
            mat.shaderModifiers = [
                .surface: Self.crispInkSurfaceModifier,
                .fragment: Self.velvetyPaperFragmentModifier
            ]
        } else {
            mat.shaderModifiers = [
                .surface: Self.crispInkSurfaceModifier
            ]
        }
    }

    func attach(to view: SCNView, state: ReaderState, displayScale: CGFloat) {
        self.scnView = view
        self.state = state
        self.displayScale = displayScale
        view.scene = scene
        view.pointOfView = cameraNode
        view.delegate = self
        view.rendersContinuously = true
        view.preferredFramesPerSecond = 60
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false
        view.isPlaying = true
        view.backgroundColor = platformColor(r: 0.11, g: 0.072, b: 0.048, a: 1.0)
        syncWithState(force: true)
    }

    // MARK: - Scene Construction

    private func setupScene() {
        scene.background.contents = platformColor(r: 0.11, g: 0.072, b: 0.048, a: 1.0)
        // Ambiente caldo dello Scriptorium condiviso con la libreria (zero costo extra)
        scene.lightingEnvironment.contents = ScriptoriumMaterials.environmentMap
        scene.lightingEnvironment.intensity = 0.14
        scene.rootNode.addChildNode(deskRoot)
        scene.rootNode.addChildNode(bookRoot)

        // Fotocamera leggermente inclinata per mostrare curva del dorso, spessore a ventaglio e morbido arco dello sfoglio
        let camera = SCNCamera()
        camera.fieldOfView = 24
        camera.zNear = 0.2
        camera.zFar = 38
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.exposureOffset = 0.0
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(baseCameraX, baseCameraTiltY, baseCameraZ)
        cameraNode.look(at: SCNVector3(0, 0.04, 0.08))
        scene.rootNode.addChildNode(cameraNode)

        // Luce principale da sinistra-alto (stile Folio): illumina calda le pagine e scolpisce in ombra
        // naturale la valle del dorso e il taglio a ventaglio sul bordo destro!
        let lampLight = SCNLight()
        lampLight.type = .spot
        lampLight.color = platformColor(r: 1.0, g: 0.95, b: 0.86, a: 1.0)
        lampLight.intensity = 720
        lampLight.spotInnerAngle = 52
        lampLight.spotOuterAngle = 96
        lampLight.attenuationStartDistance = 8.0
        lampLight.attenuationEndDistance = 26.0
        lampLight.castsShadow = true
        lampLight.shadowMode = .forward
        lampLight.shadowMapSize = CGSize(width: 1024, height: 1024)
        lampLight.shadowRadius = 4.2
        lampLight.shadowColor = platformColor(r: 0.08, g: 0.05, b: 0.03, a: 0.36)
        lampLight.shadowBias = 0.008
        lampLight.zNear = 1.0
        lampLight.zFar = 14.0
        lampLight.categoryBitMask = 1
        lampLightNode.light = lampLight
        lampLightNode.position = SCNVector3(-2.6, 1.65, 4.6)
        lampLightNode.look(at: SCNVector3(0.05, 0, 0.08))
        scene.rootNode.addChildNode(lampLightNode)

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = platformColor(r: 0.96, g: 0.93, b: 0.88, a: 1.0)
        ambient.intensity = 290
        ambientLightNode.light = ambient
        scene.rootNode.addChildNode(ambientLightNode)

        let fillLight = SCNLight()
        fillLight.type = .directional
        fillLight.color = platformColor(r: 0.98, g: 0.95, b: 0.90, a: 1.0)
        fillLight.intensity = 155
        fillLightNode.light = fillLight
        fillLightNode.position = SCNVector3(2.8, -0.8, 4.2)
        fillLightNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(fillLightNode)

        // Superficie minimalista opaca a tutto schermo (senza macchie o cornici)
        let deskGeo = SCNPlane(width: 26.0, height: 18.0)
        let deskMat = SCNMaterial()
        deskMat.lightingModel = .constant
        deskMat.diffuse.contents = BookPageTextureBuilder.surfaceTexture(for: .darkBrown, light: .daylight)
            ?? platformColor(r: 0.18, g: 0.14, b: 0.115, a: 1.0)
        deskGeo.materials = [deskMat]
        deskPlaneNode.geometry = deskGeo
        deskPlaneNode.position = SCNVector3(0, 0, -0.072)
        deskPlaneNode.categoryBitMask = 2
        deskPlaneNode.castsShadow = false
        deskRoot.addChildNode(deskPlaneNode)

        blotterNode.isHidden = true
        deskRoot.addChildNode(blotterNode)

        // Struttura del codice (due piatti arrotondati + risguardi interni + dorso cavo curvo + capitelli)
        bookRoot.addChildNode(deskShadowNode)
        bookRoot.addChildNode(coverBoardNode)
        bookRoot.addChildNode(rightCoverBoardNode)
        bookRoot.addChildNode(leftEndpaperNode)
        bookRoot.addChildNode(rightEndpaperNode)
        bookRoot.addChildNode(spineTrimNode)
        bookRoot.addChildNode(spineHollowNode)
        bookRoot.addChildNode(topHeadbandNode)
        bookRoot.addChildNode(bottomHeadbandNode)
        bookRoot.addChildNode(leftStackNode)
        bookRoot.addChildNode(rightStackNode)

        leftStaticPageNode.castsShadow = false
        rightStaticPageNode.castsShadow = false
        bookRoot.addChildNode(leftStaticPageNode)
        bookRoot.addChildNode(rightStaticPageNode)

        // Rendering order 2 sul foglio in volo: elimina ogni residuo di Z-fighting vicino a t = 0 e t = 1!
        turningFrontNode.castsShadow = true
        turningBackNode.castsShadow = true
        turningFrontNode.renderingOrder = 2
        turningBackNode.renderingOrder = 2
        turningLeafRoot.addChildNode(turningFrontNode)
        turningLeafRoot.addChildNode(turningBackNode)
        turningLeafRoot.isHidden = true
        bookRoot.addChildNode(turningLeafRoot)

        // Copertina rigida anteriore articolata sul dorso (`x = 0`) per l'animazione di apertura
        frontCoverPivot.addChildNode(frontCoverBoardNode)
        frontCoverPivot.isHidden = true
        bookRoot.addChildNode(frontCoverPivot)

        // Nessun angolare metallico cubico sporgente: copertina pulita e fotografica
        brassCornerNodes.removeAll()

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

    /// Costruisce un vero arco cavo organico (tunnel a volta sotto la cucitura del dorso) + dorso curvo in tela.
    private func makeCurvedSpineHollowGeometry(
        leftFoot: Double,
        rightFoot: Double,
        gutterZ: Double,
        height: Double
    ) -> SCNGeometry {
        let segs = 16
        let halfH = Float(height * 0.5)
        var verts: [SCNVector3] = []
        var norms: [SCNVector3] = []
        var indices: [UInt32] = []

        // Profilo ad arco morbido da (-leftFoot, 0) passando per (0, gutterZ) fino a (+rightFoot, 0)
        var archX: [Float] = []
        var archZ: [Float] = []
        for i in 0...segs {
            let t = Double(i) / Double(segs) // 0 = sinistra, 1 = destra
            let x = -leftFoot + t * (leftFoot + rightFoot)
            let bell = sin(t * Double.pi)
            let z = max(gutterZ * pow(bell, 0.78), 0.002)
            archX.append(Float(x))
            archZ.append(Float(z))
        }

        // 1. Tappo inferiore (lato del lettore y = -halfH) con vero arco curvo nero/ombra
        let botCenterIdx = UInt32(verts.count)
        verts.append(SCNVector3(Float((rightFoot - leftFoot) * 0.5), -halfH, 0.0))
        norms.append(SCNVector3(0, -1, 0))
        for i in 0...segs {
            verts.append(SCNVector3(archX[i], -halfH, archZ[i]))
            norms.append(SCNVector3(0, -1, 0))
        }
        for i in 0..<segs {
            indices.append(contentsOf: [botCenterIdx, botCenterIdx + UInt32(i + 2), botCenterIdx + UInt32(i + 1)])
        }

        // 2. Tappo superiore (y = +halfH)
        let topCenterIdx = UInt32(verts.count)
        verts.append(SCNVector3(Float((rightFoot - leftFoot) * 0.5), halfH, 0.0))
        norms.append(SCNVector3(0, 1, 0))
        for i in 0...segs {
            verts.append(SCNVector3(archX[i], halfH, archZ[i]))
            norms.append(SCNVector3(0, 1, 0))
        }
        for i in 0..<segs {
            indices.append(contentsOf: [topCenterIdx, topCenterIdx + UInt32(i + 1), topCenterIdx + UInt32(i + 2)])
        }

        let vSrc = SCNGeometrySource(vertices: verts)
        let nSrc = SCNGeometrySource(normals: norms)
        let elem = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [vSrc, nSrc], elements: [elem])
    }

    /// Costruisce un capitello ricurvo in seta che abbraccia fedelmente la volta del dorso (mai un cubo piatto).
    private func makeCurvedHeadbandGeometry(
        leftFoot: Double,
        rightFoot: Double,
        gutterZ: Double,
        thickness: Double
    ) -> SCNGeometry {
        let segs = 14
        var verts: [SCNVector3] = []
        var norms: [SCNVector3] = []
        var indices: [UInt32] = []

        let halfT = Float(thickness * 0.5)
        let bandThick = Float(min(max(gutterZ * 0.14, 0.008), 0.018))
        for i in 0...segs {
            let t = 0.12 + 0.76 * (Double(i) / Double(segs))
            let x = Float(-leftFoot + t * (leftFoot + rightFoot))
            let bell = sin(t * Double.pi)
            let zOuter = Float(max(gutterZ * pow(bell, 0.78), 0.004))
            let zInner = max(zOuter - bandThick, 0.0)

            verts.append(SCNVector3(x, -halfT, zInner))
            norms.append(SCNVector3(0, -1, 0.2))
            verts.append(SCNVector3(x, -halfT, zOuter))
            norms.append(SCNVector3(0, -1, 0.2))
            verts.append(SCNVector3(x, halfT, zInner))
            norms.append(SCNVector3(0, 1, 0.2))
            verts.append(SCNVector3(x, halfT, zOuter))
            norms.append(SCNVector3(0, 1, 0.2))
        }

        for i in 0..<segs {
            let a = UInt32(i * 4)
            let b = UInt32((i + 1) * 4)
            // Faccia -Y (visibile dal lettore sul fondo del libro)
            indices.append(contentsOf: [a, b, b + 1, a, b + 1, a + 1])
            // Faccia +Y (visibile in alto)
            indices.append(contentsOf: [a + 2, b + 3, b + 2, a + 2, a + 3, b + 3])
        }

        let vSrc = SCNGeometrySource(vertices: verts)
        let nSrc = SCNGeometrySource(normals: norms)
        let elem = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [vSrc, nSrc], elements: [elem])
    }

    private func rebuildBookFrameGeometry() {
        updateBoardAndSpineLayout()
        rebuildArticulatedFrontCover()
        updateStackBlocks()
        updateStaticPageMeshes()
    }

    /// Aggiornamento leggerissimo di piatti arrotondati, risguardi incollati, dorso curvo, arco cavo e capitelli.
    private func updateBoardAndSpineLayout() {
        let block = cachedBlockShape ?? physics.solveOpenBlock(
            pageWidth: pageWidth,
            leftStackHeight: leftStackHeight,
            rightStackHeight: rightStackHeight
        )
        cachedBlockShape = block

        // Esatte proporzioni Folio (`openbook.js`: ov = 0.36 cm, jb = 0.30 cm, cloth turn-in = 0.28 cm)
        let cm = pageHeight / 22.6
        let coverOverhang = 0.36 * cm
        let jointGap = 0.28 * cm
        let clothTurnIn = 0.26 * cm
        let footL = block.footLeft
        let footR = block.footRight
        let leftInnerX = -(footL + jointGap)
        let leftOuterX = -(max(block.outerBottomLeftX, footL + pageWidth) + coverOverhang)
        let rightInnerX = footR + jointGap
        let rightOuterX = max(block.outerBottomRightX, footR + pageWidth) + coverOverhang

        let leftBoardW = max(abs(leftOuterX - leftInnerX), pageWidth * 0.85)
        let rightBoardW = max(abs(rightOuterX - rightInnerX), pageWidth * 0.85)
        let coverH = pageHeight + coverOverhang * 2.0
        let coverDepth: Double = coverBoardDepth

        // Riprende il vero colore della rilegatura del volume dalla libreria + micro-grana tela
        let colorIndex = state?.libraryEntries.first(where: { $0.id == state?.currentDocumentKey })?.coverColorIndex ?? 0
        let style = LibraryTextureBuilder.style(for: colorIndex)
        let palette = LibraryTextureBuilder.bindingColors(for: style)

        let clothMat = SCNMaterial()
        clothMat.lightingModel = .lambert
        clothMat.diffuse.contents = platformColor(
            r: min(palette.base.0 * 1.15, 0.56),
            g: min(palette.base.1 * 1.15, 0.45),
            b: min(palette.base.2 * 1.15, 0.38),
            a: 1.0
        )
        clothMat.normal.contents = ScriptoriumMaterials.coverPaperNormalMap
        clothMat.normal.intensity = 0.22

        // Piatto sinistro arrotondato (bordo smussato come tela ripiegata su cartone!)
        let leftBox = SCNBox(width: leftBoardW, height: coverH, length: coverDepth, chamferRadius: min(coverDepth * 0.44, 0.011))
        leftBox.materials = [clothMat]
        coverBoardNode.geometry = leftBox
        coverBoardNode.position = SCNVector3((leftInnerX + leftOuterX) * 0.5, 0, -coverDepth * 0.5 - 0.001)
        coverBoardNode.castsShadow = false

        // Piatto destro arrotondato
        let rightBox = SCNBox(width: rightBoardW, height: coverH, length: coverDepth, chamferRadius: min(coverDepth * 0.44, 0.011))
        rightBox.materials = [clothMat]
        rightCoverBoardNode.geometry = rightBox
        rightCoverBoardNode.position = SCNVector3((rightInnerX + rightOuterX) * 0.5, 0, -coverDepth * 0.5 - 0.001)
        rightCoverBoardNode.castsShadow = false

        // Risguardi interni in carta avorio incollati sopra i piatti (lasciano visibile il sottile risvolto in tela!)
        let endpaperMat = SCNMaterial()
        endpaperMat.lightingModel = .lambert
        let pt = state?.paperSettings.resolvedTintRGB ?? (0.94, 0.91, 0.85)
        endpaperMat.diffuse.contents = platformColor(r: pt.0 * 0.96, g: pt.1 * 0.95, b: pt.2 * 0.93, a: 1.0)
        let endH = max(coverH - clothTurnIn * 2.0, pageHeight * 0.95)
        let leftEndW = max(leftBoardW - clothTurnIn * 1.6, pageWidth * 0.8)
        let rightEndW = max(rightBoardW - clothTurnIn * 1.6, pageWidth * 0.8)
        let leftEndGeo = SCNPlane(width: leftEndW, height: endH)
        leftEndGeo.materials = [endpaperMat]
        leftEndpaperNode.geometry = leftEndGeo
        leftEndpaperNode.position = SCNVector3((leftInnerX + leftOuterX) * 0.5 + clothTurnIn * 0.2, 0, 0.0005)
        leftEndpaperNode.castsShadow = false

        let rightEndGeo = SCNPlane(width: rightEndW, height: endH)
        rightEndGeo.materials = [endpaperMat]
        rightEndpaperNode.geometry = rightEndGeo
        rightEndpaperNode.position = SCNVector3((rightInnerX + rightOuterX) * 0.5 - clothTurnIn * 0.2, 0, 0.0005)
        rightEndpaperNode.castsShadow = false

        // Dorso inferiore in tela che unisce morbidamente i due piatti sotto il vuoto curvo centrale
        let spineSpan = max(abs(rightInnerX - leftInnerX) + 0.06, jointGap * 3.0)
        let spineBox = SCNBox(width: spineSpan, height: coverH * 0.996, length: coverDepth * 0.62, chamferRadius: 0.005)
        let spineMat = SCNMaterial()
        spineMat.lightingModel = .lambert
        spineMat.diffuse.contents = platformColor(
            r: min(palette.base.0 * 0.94, 0.45),
            g: min(palette.base.1 * 0.94, 0.37),
            b: min(palette.base.2 * 0.94, 0.30),
            a: 1.0
        )
        spineBox.materials = [spineMat]
        spineTrimNode.geometry = spineBox
        spineTrimNode.position = SCNVector3((leftInnerX + rightInnerX) * 0.5, 0, -coverDepth * 0.68)

        // Vera volta cava scura sotto la cucitura ad arco delle pagine (zero blocchi rettangolari!)
        let archFootL = max(footL, 0.032)
        let archFootR = max(footR, 0.032)
        let zg = block.gutterZ
        let hollowGeo = makeCurvedSpineHollowGeometry(leftFoot: archFootL, rightFoot: archFootR, gutterZ: zg, height: pageHeight * 0.996)
        let hollowMat = SCNMaterial()
        hollowMat.lightingModel = .constant
        hollowMat.diffuse.contents = platformColor(r: 0.04, g: 0.028, b: 0.020, a: 1.0)
        hollowMat.isDoubleSided = true
        hollowGeo.materials = [hollowMat]
        spineHollowNode.geometry = hollowGeo
        spineHollowNode.position = SCNVector3(0, 0, 0)
        spineHollowNode.castsShadow = false

        // Ombra ambientale direzionale sotto il libro (si sposta in modo coerente con la luce della stanza!)
        let totalSpanW = abs(rightOuterX - leftOuterX)
        let centerShiftX = (rightOuterX + leftOuterX) * 0.5
        let activeLight = state?.ambientLight ?? .daylight
        let thicknessBoost = min(max((leftStackHeight + rightStackHeight) * 0.45, 0.03), 0.22)
        let shadowShiftX: Double = {
            switch activeLight {
            case .daylight: return 0.08 + thicknessBoost * 0.45
            case .oilLamp: return -(0.10 + thicknessBoost * 0.55)
            case .sunnyWindow: return 0.14 + thicknessBoost * 0.70
            case .fireside: return 0.12 + thicknessBoost * 0.65
            }
        }()
        let shadowShiftY: Double = (activeLight == .fireside) ? -0.03 : -0.07

        let shadowPlane = SCNPlane(width: totalSpanW + 0.96, height: coverH + 0.84)
        let shadowMat = SCNMaterial()
        shadowMat.lightingModel = .constant
        shadowMat.diffuse.contents = contactShadowTexture ?? platformColor(r: 0.0, g: 0.0, b: 0.0, a: 0.44)
        shadowMat.writesToDepthBuffer = false
        shadowPlane.materials = [shadowMat]
        deskShadowNode.geometry = shadowPlane
        deskShadowNode.position = SCNVector3(centerShiftX + shadowShiftX, shadowShiftY, -coverDepth - 0.006)
        deskShadowNode.castsShadow = false

        // Capitello curvo in seta che segue esattamente la volta dell'arco del dorso
        let bandGeo = makeCurvedHeadbandGeometry(leftFoot: archFootL, rightFoot: archFootR, gutterZ: zg, thickness: 0.014)
        let bandMat = SCNMaterial()
        bandMat.lightingModel = .lambert
        bandMat.diffuse.contents = platformColor(r: 0.64, g: 0.46, b: 0.30, a: 1.0)
        bandMat.isDoubleSided = true
        bandGeo.materials = [bandMat]
        topHeadbandNode.geometry = bandGeo
        topHeadbandNode.position = SCNVector3(0, pageHeight * 0.5 - 0.005, 0)
        topHeadbandNode.castsShadow = false
        bottomHeadbandNode.geometry = bandGeo
        bottomHeadbandNode.position = SCNVector3(0, -pageHeight * 0.5 + 0.005, 0)
        bottomHeadbandNode.castsShadow = false
    }

    private func rebuildArticulatedFrontCover() {
        let boardW = pageWidth + 0.14
        let boardH = pageHeight + 0.16
        let boardDepth = 0.042

        let coverTitle = state?.documentTitle ?? "Scriptorium"
        let colorIndex = state?.libraryEntries.first(where: { $0.id == state?.currentDocumentKey })?.coverColorIndex ?? 0
        let style = LibraryTextureBuilder.style(for: colorIndex)
        let palette = LibraryTextureBuilder.bindingColors(for: style)

        let outerMat = SCNMaterial()
        // Usa sempre la copertina reale (pagina 1 del PDF) in `.lambert` nitido e fedele alla stampa,
        // già pre-caricata dalla libreria per apertura istantanea a zero lag.
        let coverKey = state?.currentDocumentKey ?? state?.documentTitle ?? "current"
        if let firstPage = state?.pdfDocument?.page(at: 0),
           let realCover = BookPageTextureBuilder.cachedRealCover(forKey: coverKey, page: firstPage) {
            outerMat.lightingModel = .lambert
            outerMat.diffuse.contents = realCover
            outerMat.diffuse.minificationFilter = .linear
            outerMat.diffuse.magnificationFilter = .linear
            outerMat.normal.contents = ScriptoriumMaterials.coverPaperNormalMap
            outerMat.normal.intensity = 0.26
        } else if let maps = ScriptoriumMaterials.makeFrontCoverPBRMaps(title: coverTitle, style: style) {
            outerMat.lightingModel = .physicallyBased
            outerMat.diffuse.contents = maps.albedo
            outerMat.normal.contents = maps.normal
            outerMat.normal.intensity = 0.28
            outerMat.roughness.contents = maps.roughness
            outerMat.metalness.contents = maps.metalness
        } else {
            outerMat.lightingModel = .lambert
            outerMat.diffuse.contents = BookPageTextureBuilder.makeFrontCoverTexture(title: coverTitle, style: style)
                ?? platformColor(r: palette.base.0, g: palette.base.1, b: palette.base.2, a: 1.0)
        }

        let innerEndpaperMat = SCNMaterial()
        innerEndpaperMat.lightingModel = .lambert
        innerEndpaperMat.diffuse.contents = platformColor(r: 0.90, g: 0.85, b: 0.74, a: 1.0)

        let edgeMat = SCNMaterial()
        edgeMat.lightingModel = .physicallyBased
        edgeMat.diffuse.contents = platformColor(r: palette.edge.0, g: palette.edge.1, b: palette.edge.2, a: 1.0)
        edgeMat.normal.contents = ScriptoriumMaterials.leatherNormalMap
        edgeMat.normal.intensity = 0.65
        edgeMat.roughness.contents = 0.62
        edgeMat.metalness.contents = 0.0

        // Materiale [0] = +Z (risguardo interno quando aperta), materiale [2] = -Z (copertina esterna frontale quando chiusa a +π!)
        let geo = SCNBox(width: boardW, height: boardH, length: boardDepth, chamferRadius: 0.010)
        geo.materials = [innerEndpaperMat, edgeMat, outerMat, edgeMat, edgeMat, edgeMat]
        frontCoverBoardNode.geometry = geo
        frontCoverBoardNode.position = SCNVector3(-boardW * 0.5, 0, 0)
        // L'ombra morbida ambientale sul piano è fornita da `deskShadowNode`:
        // evitare il shadow map 1024x1024 sulla copertina rotante elimina gli scatti durante l'apertura!
        frontCoverBoardNode.castsShadow = false
    }

    private func updateStackBlocks() {
        let edgeMat = SCNMaterial()
        edgeMat.lightingModel = .lambert
        if let edgeTexture {
            edgeMat.diffuse.contents = edgeTexture
            let tint = state?.paperSettings.resolvedTintRGB ?? (0.945, 0.935, 0.905)
            edgeMat.multiply.contents = platformColor(r: tint.0 * 0.98, g: tint.1 * 0.97, b: tint.2 * 0.95, a: 1.0)
        } else {
            let tint = state?.paperSettings.resolvedTintRGB ?? (0.87, 0.82, 0.72)
            edgeMat.diffuse.contents = platformColor(r: tint.0, g: tint.1, b: tint.2, a: 1.0)
        }
        edgeMat.isDoubleSided = true

        let block = cachedBlockShape ?? physics.solveOpenBlock(
            pageWidth: pageWidth,
            leftStackHeight: leftStackHeight,
            rightStackHeight: rightStackHeight
        )
        cachedBlockShape = block

        let leftData = physics.restingBlockSkirts(side: -1.0, pageWidth: pageWidth, pageHeight: pageHeight, block: block)
        let rightData = physics.restingBlockSkirts(side: 1.0, pageWidth: pageWidth, pageHeight: pageHeight, block: block)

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
        let block = cachedBlockShape ?? physics.solveOpenBlock(
            pageWidth: pageWidth,
            leftStackHeight: leftStackHeight,
            rightStackHeight: rightStackHeight
        )
        cachedBlockShape = block

        let leftGeoData = physics.restingGeometry(side: -1.0, pageWidth: pageWidth, pageHeight: pageHeight, block: block)
        let rightGeoData = physics.restingGeometry(side: 1.0, pageWidth: pageWidth, pageHeight: pageHeight, block: block)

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

    func setActive(_ active: Bool) {
        guard let scnView else { return }
        if scnView.isPlaying != active {
            scnView.isPlaying = active
            scnView.rendersContinuously = active
        }
    }

    func syncWithState(force: Bool = false) {
        guard let state else { return }
        setActive(state.hasDocument && !state.isLibraryPresented)

        let surfaceOrLightChanged = (force || lastDeskSurface != state.deskSurface || lastAmbientLight != state.ambientLight || lastIsLampLit != state.isLampLit)
        if surfaceOrLightChanged {
            lastDeskSurface = state.deskSurface
            lastAmbientLight = state.ambientLight
            lastIsLampLit = state.isLampLit
            applyAmbientLighting(
                preset: state.ambientLight,
                surface: state.deskSurface,
                isLampLit: state.isLampLit,
                animated: !force
            )
            pushBridgeStateFlags()
            if !force && state.hasDocument {
                updateBoardAndSpineLayout()
            }
        }

        let currentPaperHash = state.paperSettings.appearanceHash
        let paperChanged = (force || lastPaperHash != currentPaperHash)
        if paperChanged {
            lastPaperHash = currentPaperHash
            physics = LeafMeshPhysics(profile: state.paperSettings.physicsProfile)
            if state.hasDocument && !force {
                clearTextureCache()
                updateStackThicknesses(from: state)
                rebuildBookFrameGeometry()
                refreshRestingTextures(forSpread: state.currentSpreadIndex)
                scheduleNeighborPrefetch(around: state.currentSpreadIndex)
            }
        }

        let isAnnotating = state.selectedTool != .none
        if force || lastIsAnnotating != isAnnotating {
            lastIsAnnotating = isAnnotating
            targetTiltY = isAnnotating ? 0.0 : baseCameraTiltY
            if isAnnotating && openingSequence != nil {
                finishOpeningImmediately()
            }
            pushBridgeStateFlags()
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
            lastSyncedSpreadIndex = state.currentSpreadIndex
            lastSyncedAnnotationsHash = annotationsHash(for: state, spread: state.currentSpreadIndex)

            targetZoom = 1.0
            targetPanX = 0.0
            targetPanY = 0.0
            targetBookScale = 1.0
            targetBookOffsetX = 0.0
            targetTiltY = state.selectedTool != .none ? 0.0 : baseCameraTiltY

            if shouldAnimateOpen {
                // Parte SUBITO con la copertina reale già in cache (0 ms!) e placeholder carta sulle pagine interne,
                // rasterizzando le pagine PDF al 100% FUORI dal Main Thread mentre la copertina si solleva!
                let spreadToLoad = state.currentSpreadIndex
                let docKeySnapshot = state.currentDocumentKey ?? state.documentTitle
                let leftIdx = spreadToLoad * 2
                let rightIdx = leftIdx + 1
                let paperTint = state.paperSettings.resolvedTintRGB
                let placeholder = platformColor(r: paperTint.0, g: paperTint.1, b: paperTint.2, a: 1.0)

                if let hitR = cachedTextureIfPresent(pageIndex: rightIdx, side: .right) {
                    rightPageMat.diffuse.contents = hitR
                } else {
                    rightPageMat.diffuse.contents = placeholder
                }
                if let hitL = cachedTextureIfPresent(pageIndex: leftIdx, side: .left) {
                    leftPageMat.diffuse.contents = hitL
                } else {
                    leftPageMat.diffuse.contents = placeholder
                }

                startOpeningSequence(hasSavedSpread: spreadToLoad > 0)
                if let docURL = state.currentDocumentURL {
                    loadOpeningPagesOffMain(
                        url: docURL,
                        docKey: docKeySnapshot,
                        spread: spreadToLoad,
                        paper: state.paperSettings
                    )
                } else {
                    // Fallback per documenti in memoria (es. test automatici)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                        guard let self, self.state?.currentDocumentKey == docKeySnapshot else { return }
                        self.rightPageMat.diffuse.contents = self.cachedTexture(pageIndex: rightIdx, side: .right)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                        guard let self, self.state?.currentDocumentKey == docKeySnapshot else { return }
                        self.leftPageMat.diffuse.contents = self.cachedTexture(pageIndex: leftIdx, side: .left)
                        self.scheduleNeighborPrefetch(around: spreadToLoad)
                    }
                }
            } else {
                refreshRestingTextures(forSpread: state.currentSpreadIndex)
                scheduleNeighborPrefetch(around: state.currentSpreadIndex)
                openingSequence = nil
                frontCoverPivot.isHidden = true
                leftStackNode.isHidden = false
                leftStaticPageNode.isHidden = false
                coverBoardNode.isHidden = false
                leftEndpaperNode.isHidden = false
                spineTrimNode.isHidden = false
                deskShadowNode.isHidden = false
                currentZoom = targetZoom
                currentTiltY = targetTiltY
                currentBookScale = targetBookScale
                currentBookOffsetX = 0.0
                applyCameraTransform()
                syncFullBridge(opening: false)
            }
            emitProjectedPageRectsDeferred()
        } else if activeTurn == nil && openingSequence == nil {
            let currentHash = annotationsHash(for: state, spread: state.currentSpreadIndex)
            if lastSyncedSpreadIndex != state.currentSpreadIndex || lastSyncedAnnotationsHash != currentHash {
                if lastSyncedAnnotationsHash != currentHash {
                    invalidateCachedTextures(forSpread: state.currentSpreadIndex)
                }
                updateStackThicknesses(from: state)
                updateBoardAndSpineLayout()
                updateStackBlocks()
                updateStaticPageMeshes()
                refreshRestingTextures(forSpread: state.currentSpreadIndex)
                lastSyncedSpreadIndex = state.currentSpreadIndex
                lastSyncedAnnotationsHash = currentHash
                pushBridgeStateFlags()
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
            startTime: nil,
            duration: 1.15,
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
        syncFullBridge(opening: true)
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

        // Il blocco sinistro e il piatto sinistro compaiono appena la copertina supera la verticale
        let leftRevealed = coverAngle < (Double.pi * 0.54)
        leftStackNode.isHidden = !leftRevealed
        leftStaticPageNode.isHidden = !leftRevealed
        coverBoardNode.isHidden = !leftRevealed
        leftEndpaperNode.isHidden = !leftRevealed
        spineTrimNode.isHidden = !leftRevealed
        spineHollowNode.isHidden = !leftRevealed
        deskShadowNode.isHidden = !leftRevealed

        // Centra il tomo chiuso sul sottomano e lo fa scorrere al centro dello spread mentre si apre
        currentBookOffsetX = -pageWidth * 0.5 * (1.0 - eased)
        targetBookOffsetX = 0.0
        currentBookScale = 0.88 + 0.12 * eased
        currentTiltY = -1.42 + (targetTiltY - (-1.42)) * eased
        currentZoom = 0.86 + (1.0 - 0.86) * eased
    }

    private func updateStackThicknesses(from state: ReaderState) {
        // Formula fisica reale (da book3d.js di Folio): 1 cm = 2.0 / 22.6 = 0.0885 unità scena
        let calRel = state.paperSettings.caliperMm / 0.164
        let tpCm = min(max(0.55 + Double(state.pageCount) * 0.0082 * calRel, 0.70), 5.60)
        let totalHeight = tpCm * (pageHeight / 22.6)
        let minSide = 0.010
        let usable = max(totalHeight - minSide * 2.0, 0.025)
        leftStackHeight = minSide + usable * state.readRatio
        rightStackHeight = minSide + usable * state.remainingRatio
        // Spessore cartone copertina realistico (≈ 2 mm)
        coverBoardDepth = min(max(0.018 + totalHeight * 0.025, 0.018), 0.032)
        // Risolve e mette in cache l'intera sezione multistrato BlockShape una sola volta!
        cachedBlockShape = physics.solveOpenBlock(
            pageWidth: pageWidth,
            leftStackHeight: leftStackHeight,
            rightStackHeight: rightStackHeight
        )
    }

    /// Configura luci direzionali, colore, ombre ambientali e superficie della stanza per il preset attivo.
    private func applyAmbientLighting(
        preset: AmbientLightPreset,
        surface: DeskSurface,
        isLampLit: Bool,
        animated: Bool
    ) {
        let effective: AmbientLightPreset = isLampLit ? preset : .fireside
        let bg = surface.edgeRGB
        let dim = (effective == .fireside) ? 0.72 : 1.0
        scene.background.contents = platformColor(r: bg.0 * dim, g: bg.1 * dim, b: bg.2 * dim, a: 1.0)
        scnView?.backgroundColor = platformColor(r: bg.0 * dim, g: bg.1 * dim, b: bg.2 * dim, a: 1.0)
        deskPlaneNode.geometry?.firstMaterial?.diffuse.contents =
            BookPageTextureBuilder.surfaceTexture(for: surface, light: effective)
            ?? platformColor(r: bg.0 * dim, g: bg.1 * dim, b: bg.2 * dim, a: 1.0)

        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.42 : 0.0

        switch effective {
        case .daylight:
            baseKeyLightIntensity = 720
            lampLightNode.light?.color = platformColor(r: 1.0, g: 0.97, b: 0.93, a: 1.0)
            lampLightNode.light?.intensity = baseKeyLightIntensity
            lampLightNode.light?.shadowColor = platformColor(r: 0.07, g: 0.055, b: 0.04, a: 0.32)
            lampLightNode.position = SCNVector3(-2.6, 1.65, 4.7)
            lampLightNode.look(at: SCNVector3(0.05, 0, 0.08))
            ambientLightNode.light?.color = platformColor(r: 0.96, g: 0.95, b: 0.93, a: 1.0)
            ambientLightNode.light?.intensity = 310
            fillLightNode.light?.color = platformColor(r: 0.97, g: 0.96, b: 0.94, a: 1.0)
            fillLightNode.light?.intensity = 155
            scene.lightingEnvironment.intensity = 0.14

        case .oilLamp:
            baseKeyLightIntensity = 760
            lampLightNode.light?.color = platformColor(r: 1.0, g: 0.87, b: 0.67, a: 1.0)
            lampLightNode.light?.intensity = baseKeyLightIntensity
            lampLightNode.light?.shadowColor = platformColor(r: 0.08, g: 0.045, b: 0.02, a: 0.42)
            lampLightNode.position = SCNVector3(2.7, 1.55, 4.4)
            lampLightNode.look(at: SCNVector3(-0.10, 0, 0.08))
            ambientLightNode.light?.color = platformColor(r: 0.96, g: 0.89, b: 0.78, a: 1.0)
            ambientLightNode.light?.intensity = 250
            fillLightNode.light?.color = platformColor(r: 0.95, g: 0.86, b: 0.72, a: 1.0)
            fillLightNode.light?.intensity = 115
            scene.lightingEnvironment.intensity = 0.12

        case .sunnyWindow:
            baseKeyLightIntensity = 810
            lampLightNode.light?.color = platformColor(r: 1.0, g: 0.92, b: 0.78, a: 1.0)
            lampLightNode.light?.intensity = baseKeyLightIntensity
            lampLightNode.light?.shadowColor = platformColor(r: 0.09, g: 0.06, b: 0.035, a: 0.40)
            lampLightNode.position = SCNVector3(-3.3, 1.9, 4.1)
            lampLightNode.look(at: SCNVector3(0.15, -0.05, 0.08))
            ambientLightNode.light?.color = platformColor(r: 0.95, g: 0.92, b: 0.87, a: 1.0)
            ambientLightNode.light?.intensity = 270
            fillLightNode.light?.color = platformColor(r: 0.92, g: 0.91, b: 0.93, a: 1.0)
            fillLightNode.light?.intensity = 135
            scene.lightingEnvironment.intensity = 0.15

        case .fireside:
            baseKeyLightIntensity = 610
            lampLightNode.light?.color = platformColor(r: 1.0, g: 0.80, b: 0.56, a: 1.0)
            lampLightNode.light?.intensity = baseKeyLightIntensity
            lampLightNode.light?.shadowColor = platformColor(r: 0.05, g: 0.025, b: 0.015, a: 0.50)
            lampLightNode.position = SCNVector3(-3.0, 0.75, 4.1)
            lampLightNode.look(at: SCNVector3(0.08, 0, 0.08))
            ambientLightNode.light?.color = platformColor(r: 0.88, g: 0.79, b: 0.68, a: 1.0)
            ambientLightNode.light?.intensity = 195
            fillLightNode.light?.color = platformColor(r: 0.85, g: 0.76, b: 0.66, a: 1.0)
            fillLightNode.light?.intensity = 90
            scene.lightingEnvironment.intensity = 0.08
        }

        SCNTransaction.commit()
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
        activeRenderGeneration = pdfWorker.resetGeneration()
        textureCache.removeAll()
        textureLRU.removeAll()
    }

    private func textureCacheKey(pageIndex: Int?, side: BookPageSide) -> TextureCacheKey? {
        guard let state, let doc = state.pdfDocument else { return nil }
        let docKey = state.currentDocumentKey ?? state.documentTitle
        let validIndex = (pageIndex != nil && pageIndex! >= 0 && pageIndex! < doc.pageCount) ? pageIndex! : -1
        let strokes = validIndex >= 0 ? state.strokes(for: validIndex) : []
        return TextureCacheKey(
            docKey: docKey,
            pageIndex: validIndex,
            side: side,
            strokeHash: strokeHash(strokes)
        )
    }

    private func cachedTextureIfPresent(pageIndex: Int?, side: BookPageSide) -> CGImage? {
        guard let key = textureCacheKey(pageIndex: pageIndex, side: side),
              let hit = textureCache[key] else {
            return nil
        }
        if let idx = textureLRU.firstIndex(of: key) {
            textureLRU.remove(at: idx)
            textureLRU.append(key)
        }
        return hit
    }

    private func hasCachedTexture(pageIndex: Int?, side: BookPageSide) -> Bool {
        guard let key = textureCacheKey(pageIndex: pageIndex, side: side) else { return false }
        return textureCache[key] != nil
    }

    private func loadOpeningPagesOffMain(
        url: URL,
        docKey: String,
        spread: Int,
        paper: PaperSettings
    ) {
        guard let state, let doc = state.pdfDocument else { return }
        let gen = pdfWorker.resetGeneration()
        activeRenderGeneration = gen
        let pageCount = doc.pageCount
        let scale = displayScale

        // Ordine di priorità: pagina destra (visibile subito), sinistra (scoperta al 54%), poi spread precedente per il flick a 72%
        var targets: [(Int, BookPageSide, Bool)] = [
            (spread * 2 + 1, .right, true),
            (spread * 2, .left, true)
        ]
        if spread > 0 {
            targets.append(((spread - 1) * 2, .left, false))
            targets.append(((spread - 1) * 2 + 1, .right, false))
        }
        if (spread + 1) * 2 < pageCount {
            targets.append(((spread + 1) * 2, .left, false))
            targets.append(((spread + 1) * 2 + 1, .right, false))
        }

        for (rawIdx, side, applyImmediately) in targets {
            let validIdx = (rawIdx >= 0 && rawIdx < pageCount) ? rawIdx : -1
            let strokes = validIdx >= 0 ? state.strokes(for: validIdx) : []
            let key = TextureCacheKey(docKey: docKey, pageIndex: validIdx, side: side, strokeHash: strokeHash(strokes))
            if textureCache[key] != nil { continue }

            pdfWorker.renderAsync(
                url: url,
                generation: gen,
                pageIndex: validIdx,
                side: side,
                strokes: strokes,
                scale: scale,
                maxDimension: 1536,
                paper: paper
            ) { [weak self] image in
                guard let image else { return }
                DispatchQueue.main.async {
                    guard let self,
                          self.activeRenderGeneration == gen,
                          self.state?.currentDocumentKey == docKey else { return }
                    self.storeInCache(image, for: key)
                    if applyImmediately && self.state?.currentSpreadIndex == spread && self.activeTurn == nil {
                        SCNTransaction.begin()
                        SCNTransaction.disableActions = true
                        if side == .right {
                            self.rightPageMat.diffuse.contents = image
                        } else {
                            self.leftPageMat.diffuse.contents = image
                        }
                        SCNTransaction.commit()
                    }
                }
            }
        }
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
        guard let state, let doc = state.pdfDocument else { return nil }
        let docKey = state.currentDocumentKey ?? state.documentTitle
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
            maxDimension: 1536,
            paper: state.paperSettings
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

        let paperSnapshot = state.paperSettings
        if let docURL = state.currentDocumentURL {
            // Prefetch 100% fuori dal Main Thread tramite PDFTextureWorker
            let gen = activeRenderGeneration
            for (idx, side) in targets {
                guard idx >= -1 && idx < pageCount else { continue }
                let strokes = idx >= 0 ? state.strokes(for: idx) : []
                let key = TextureCacheKey(docKey: docKey, pageIndex: idx, side: side, strokeHash: strokeHash(strokes))
                if textureCache[key] != nil { continue }
                pdfWorker.renderAsync(
                    url: docURL,
                    generation: gen,
                    pageIndex: idx,
                    side: side,
                    strokes: strokes,
                    scale: scale,
                    maxDimension: 1536,
                    paper: paperSnapshot
                ) { [weak self] image in
                    guard let image else { return }
                    DispatchQueue.main.async {
                        guard let self,
                              self.activeRenderGeneration == gen,
                              self.state?.currentDocumentKey == docKey else { return }
                        self.storeInCache(image, for: key)
                    }
                }
            }
            return
        }

        // Fallback in memoria (es. unit test senza file URL)
        let jobs: [(TextureCacheKey, PDFPage?, [AnnotationStroke], Bool)] = targets.compactMap { idx, side in
            guard idx >= -1 && idx < pageCount else { return nil }
            let strokes = idx >= 0 ? state.strokes(for: idx) : []
            let key = TextureCacheKey(docKey: docKey, pageIndex: idx, side: side, strokeHash: strokeHash(strokes))
            if textureCache[key] != nil { return nil }
            return (key, idx >= 0 ? doc.page(at: idx) : nil, strokes, idx < 0)
        }

        guard !jobs.isEmpty else { return }
        prefetchTask = Task { @MainActor [weak self] in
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
                    maxDimension: 1536,
                    paper: paperSnapshot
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

        let prof = physics.profile
        beginTurnSession(
            direction: direction,
            fromSpread: fromSpread,
            toSpread: toSpread,
            pivotV: 0.22,
            curlAngle: direction == .forward ? -0.30 : 0.30,
            cone: 0.68,
            startProgress: direction == .forward ? 0.0 : 1.0,
            mode: .auto
        )

        activeTurn?.elapsed = 0.0
        activeTurn?.targetProgress = direction == .forward ? 1.0 : 0.0
        activeTurn?.duration = 0.86 * min(max(1.0 + 0.12 * (prof.airy - 1.0), 0.90), 1.18)
    }

    private func beginTurnSession(
        direction: PageTurnDirection,
        fromSpread: Int,
        toSpread: Int,
        pivotV: Double,
        curlAngle: Double,
        cone: Double,
        startProgress: Double,
        mode: ActiveTurn.Mode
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
            curlAmount: 0.0,
            curlPower: 0.88,
            curlSpan: 2.08,
            curlAngle: curlAngle,
            pivotU: 0.62,
            pivotV: pivotV,
            cone: cone
        )
        turningLeafRoot.isHidden = false
        updateTurningLeafGeometry(parameters: initialParams)

        let tip = LeafTipState(bend: 0, lastAngle: Double.pi * startProgress)
        activeTurn = ActiveTurn(
            direction: direction,
            fromSpread: fromSpread,
            toSpread: toSpread,
            mode: mode,
            parameters: initialParams,
            elapsed: 0.0,
            duration: 0.84,
            targetProgress: startProgress,
            progressVelocity: 0.0,
            dragDist: 0.0,
            lastDragX: dragStartPoint.x,
            tip: tip,
            isPaused: false
        )
        pushBridgeTurnFlag(true)
    }

    /// Aggiorna direttamente i vertici e le normali nei buffer Metal condivisi — **zero riallocazioni** per frame!
    private func updateTurningLeafGeometry(parameters: LeafTurnParameters) {
        let geoData = physics.computeGeometry(
            parameters: parameters,
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            rightStackHeight: rightStackHeight,
            leftStackHeight: leftStackHeight,
            cachedBlock: cachedBlockShape,
            includeFlightClearance: true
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
        let didCommit = (session.direction == .forward && session.targetProgress > 0.5)
            || (session.direction == .backward && session.targetProgress < 0.5)

        // Transazione atomica senza animazioni implicite: aggiorna PRIMA le texture/mesh delle pile
        // (riutilizzando subito le texture già in GPU del foglio in volo!) e SOLO DOPO nasconde il foglio:
        // elimina al 100% il flash di 1 frame e lo scatto all'atterraggio!
        SCNTransaction.begin()
        SCNTransaction.disableActions = true

        if didCommit {
            if session.direction == .forward {
                leftPageMat.diffuse.contents = turningBackMat.diffuse.contents
            } else {
                rightPageMat.diffuse.contents = turningFrontMat.diffuse.contents
            }
            state.commitTurn(to: session.toSpread, direction: session.direction)
        } else {
            if session.direction == .forward {
                rightPageMat.diffuse.contents = turningFrontMat.diffuse.contents
            } else {
                leftPageMat.diffuse.contents = turningBackMat.diffuse.contents
            }
        }

        updateStackThicknesses(from: state)
        updateBoardAndSpineLayout()
        updateStackBlocks()
        updateStaticPageMeshes()
        turningLeafRoot.isHidden = true

        SCNTransaction.commit()

        lastSyncedSpreadIndex = state.currentSpreadIndex
        lastSyncedAnnotationsHash = annotationsHash(for: state, spread: state.currentSpreadIndex)
        pushBridgeTurnFlag(false)
        scheduleNeighborPrefetch(around: state.currentSpreadIndex)
    }

    private func finishOpeningImmediately() {
        openingSequence = nil
        frontCoverPivot.isHidden = true
        leftStackNode.isHidden = false
        leftStaticPageNode.isHidden = false
        coverBoardNode.isHidden = false
        leftEndpaperNode.isHidden = false
        spineTrimNode.isHidden = false
        spineHollowNode.isHidden = false
        deskShadowNode.isHidden = false
        currentBookOffsetX = 0.0
        targetBookOffsetX = 0.0
        currentBookScale = 1.0
        currentTiltY = targetTiltY
        currentZoom = targetZoom
        applyCameraTransform()
        syncFullBridge(opening: false)
    }

    // MARK: - Pointer / Touch Interaction

    func handleDragBegan(at point: CGPoint, viewSize: CGSize) {
        guard let state, state.hasDocument, state.selectedTool == .none else { return }
        if openingSequence != nil { finishOpeningImmediately() }

        // Afferrabile sia mentre è in volo sia se è stato fermato a mezz'aria da un tocco
        if var existing = activeTurn {
            existing.mode = .drag
            existing.isPaused = false
            existing.targetProgress = existing.parameters.progress
            existing.lastDragX = point.x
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
            guard abs(dx) > 5 else { return }
            let direction: PageTurnDirection = dx < 0 ? .forward : .backward
            let fromSpread = state.currentSpreadIndex
            guard let toSpread = state.targetSpreadIndex(for: direction, from: fromSpread) else { return }

            #if os(macOS)
            let normY = min(max(Double(dragStartPoint.y / max(viewSize.height, 1)), 0.0), 1.0)
            #else
            let normY = 1.0 - min(max(Double(dragStartPoint.y / max(viewSize.height, 1)), 0.0), 1.0)
            #endif
            let cornerBias = (normY - 0.5) * 2.0
            let angle = cornerBias * 0.42
            let cone = abs(cornerBias) > 0.30 ? 1.18 : 0.42

            beginTurnSession(
                direction: direction,
                fromSpread: fromSpread,
                toSpread: toSpread,
                pivotV: normY,
                curlAngle: angle,
                cone: cone,
                startProgress: direction == .forward ? 0.0 : 1.0,
                mode: .drag
            )
            activeTurn?.lastDragX = point.x
            dragStartPoint = point
        } else if var paused = activeTurn, paused.mode != .drag {
            paused.mode = .drag
            paused.isPaused = false
            paused.targetProgress = paused.parameters.progress
            paused.lastDragX = point.x
            activeTurn = paused
            dragStartPoint = point
        }

        guard var session = activeTurn, session.mode == .drag else { return }
        let stepDx = point.x - session.lastDragX
        session.lastDragX = point.x
        session.dragDist += Double(abs(stepDx))
        let deltaT = Double(-stepDx / dragSpanPixels)
        session.targetProgress = min(max(session.targetProgress + deltaT, 0.0), 1.0)
        activeTurn = session
    }

    func handleDragEnded(velocityX: CGFloat, viewSize: CGSize) {
        guard var session = activeTurn, session.mode == .drag else { return }

        let p = session.parameters.progress
        let shouldFinish: Bool
        if session.direction == .forward {
            shouldFinish = (p >= 0.30 || velocityX < -360)
            session.targetProgress = shouldFinish ? 1.0 : 0.0
        } else {
            shouldFinish = (p <= 0.70 || velocityX > 360)
            session.targetProgress = shouldFinish ? 0.0 : 1.0
        }

        session.mode = .settle
        session.isPaused = false
        session.tip.settleTime = 0.0
        activeTurn = session
    }

    func handleTap(at point: CGPoint, viewSize: CGSize) {
        guard let state, state.hasDocument, state.selectedTool == .none else { return }
        if openingSequence != nil {
            finishOpeningImmediately()
            return
        }
        // Se il foglio era già in volo/fermato, lascia riprendere o completare in modo fluido
        if var existing = activeTurn {
            if existing.mode == .auto && !existing.isPaused {
                existing.isPaused = true
                activeTurn = existing
                return
            }
            if existing.mode == .drag {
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
        pushBridgeCameraTargets()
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
        renderBridge.withLock { $0.isPanningCamera = true }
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
        renderBridge.withLock { $0.isPanningCamera = false }
    }

    func panCamera(deltaX: CGFloat, deltaY: CGFloat, viewSize: CGSize) {
        guard viewSize.width > 0, viewSize.height > 0 else { return }
        let zoomSnapshot = renderBridge.withLock { $0.currentZoom }
        let worldScale = (2.9 / max(zoomSnapshot, 0.7)) / Double(min(viewSize.width, viewSize.height))
        targetPanX -= Double(deltaX) * worldScale
        targetPanY -= Double(deltaY) * worldScale
        clampTargetPan()
        pushBridgeCameraTargets()
    }

    private func clampTargetPan() {
        let excess = max(targetZoom - 1.0, 0.0)
        let maxPanX = pageWidth * 0.92 * (excess / max(targetZoom, 1.0)) + 0.06 * excess
        let maxPanY = pageHeight * 0.56 * (excess / max(targetZoom, 1.0)) + 0.05 * excess
        targetPanX = min(max(targetPanX, -maxPanX), maxPanX)
        targetPanY = min(max(targetPanY, -maxPanY), maxPanY)
    }

    private func stepCameraSmoothing(dt: Double) {
        let factor = 1.0 - exp(-dt * 14.0)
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
        }
    }

    private func applyCameraTransform() {
        let z = baseCameraZ / max(currentZoom, 0.65)
        let xOffset = currentPanX + (lastIsAnnotating ? 0.0 : baseCameraX / max(currentZoom, 0.8))
        let yTilt = currentTiltY / max(currentZoom * 0.92, 0.92)
        cameraNode.position = SCNVector3(xOffset, currentPanY + yTilt, z)
        cameraNode.look(at: SCNVector3(currentPanX, currentPanY + 0.04, 0.08))
        let s = Float(currentBookScale)
        bookRoot.scale = SCNVector3(s, s, s)
        bookRoot.position = SCNVector3(Float(currentBookOffsetX), 0, 0)
    }

    private func syncFullBridge(opening: Bool) {
        let stateSnap = state
        let hasFlame = (stateSnap?.ambientLight.hasLivingFlame == true) || (stateSnap?.isLampLit == false)
        let flameAmp: Double = ((stateSnap?.ambientLight == .fireside) || (stateSnap?.isLampLit == false)) ? 0.055 : 0.032
        let needsOverlay = ((stateSnap?.selectedTool ?? .none) != .none) || (stateSnap?.isCurrentSpreadBookmarked == true)
        renderBridge.withLock { b in
            b.baseCameraZ = baseCameraZ
            b.baseCameraX = baseCameraX
            b.isAnnotating = lastIsAnnotating
            b.currentZoom = currentZoom
            b.targetZoom = targetZoom
            b.currentPanX = currentPanX
            b.targetPanX = targetPanX
            b.currentPanY = currentPanY
            b.targetPanY = targetPanY
            b.currentTiltY = currentTiltY
            b.targetTiltY = targetTiltY
            b.currentBookScale = currentBookScale
            b.targetBookScale = targetBookScale
            b.currentBookOffsetX = currentBookOffsetX
            b.targetBookOffsetX = targetBookOffsetX
            b.hasFlame = hasFlame
            b.flameAmp = flameAmp
            b.baseKeyLightIntensity = baseKeyLightIntensity
            b.needsOverlayRects = needsOverlay
            b.openingActive = opening
            if opening, let seq = openingSequence {
                b.openingStartTime = seq.startTime
                b.openingDuration = seq.duration
                b.openingShouldFlick = seq.shouldFlickLastLeaf
                b.openingDidTriggerFlick = seq.didTriggerFlick
                b.openingRightStackHeight = rightStackHeight
                b.openingPageWidth = pageWidth
            }
            b.hasActiveTurn = (activeTurn != nil)
        }
    }

    private func pushBridgeCameraTargets() {
        renderBridge.withLock { b in
            b.targetZoom = targetZoom
            b.targetPanX = targetPanX
            b.targetPanY = targetPanY
            b.targetTiltY = targetTiltY
            b.targetBookScale = targetBookScale
            b.targetBookOffsetX = targetBookOffsetX
            b.isAnnotating = lastIsAnnotating
        }
    }

    private func pushBridgeStateFlags() {
        let stateSnap = state
        let hasFlame = (stateSnap?.ambientLight.hasLivingFlame == true) || (stateSnap?.isLampLit == false)
        let flameAmp: Double = ((stateSnap?.ambientLight == .fireside) || (stateSnap?.isLampLit == false)) ? 0.055 : 0.032
        let needsOverlay = ((stateSnap?.selectedTool ?? .none) != .none) || (stateSnap?.isCurrentSpreadBookmarked == true)
        renderBridge.withLock { b in
            b.targetTiltY = targetTiltY
            b.isAnnotating = lastIsAnnotating
            b.hasFlame = hasFlame
            b.flameAmp = flameAmp
            b.baseKeyLightIntensity = baseKeyLightIntensity
            b.needsOverlayRects = needsOverlay
            b.hasActiveTurn = (activeTurn != nil)
        }
    }

    private func pushBridgeTurnFlag(_ active: Bool) {
        renderBridge.withLock { $0.hasActiveTurn = active }
    }

    // MARK: - SCNSceneRendererDelegate (Zero Main-Thread SCNTransaction Deadlock)

    nonisolated func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        // Camera smoothing, apertura copertina e fiamma girano DIRETTAMENTE sul render thread:
        // ZERO DispatchQueue.main.async e ZERO SCNTransaction.commit() -> MAI più rotellina (__psynch_rw_wrlock)!
        let events = renderBridge.stepOnRenderThread()
        guard events.triggerOpeningFlick || events.finishedOpening || events.stepActiveTurn || events.emitOverlayRects else {
            return
        }

        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isRenderTickInFlight else { return }
            self.isRenderTickInFlight = true
            defer { self.isRenderTickInFlight = false }

            if events.triggerOpeningFlick, let state = self.state, state.currentSpreadIndex > 0 {
                let saved = state.currentSpreadIndex
                let prev = saved - 1
                let flickReady = self.hasCachedTexture(pageIndex: prev * 2, side: .left)
                    && self.hasCachedTexture(pageIndex: saved * 2 + 1, side: .right)
                    && self.hasCachedTexture(pageIndex: prev * 2 + 1, side: .right)
                    && self.hasCachedTexture(pageIndex: saved * 2, side: .left)
                if flickReady {
                    self.beginTurnSession(
                        direction: .forward,
                        fromSpread: prev,
                        toSpread: saved,
                        pivotV: 0.24,
                        curlAngle: -0.24,
                        cone: 0.90,
                        startProgress: 0.0,
                        mode: .auto
                    )
                    self.activeTurn?.elapsed = 0.0
                    self.activeTurn?.targetProgress = 1.0
                    self.activeTurn?.duration = 0.62
                    self.pushBridgeTurnFlag(true)
                }
            }

            if events.finishedOpening {
                self.openingSequence = nil
                self.currentBookOffsetX = 0.0
                self.currentBookScale = 1.0
                self.currentTiltY = self.targetTiltY
                self.currentZoom = self.targetZoom
            }

            if events.stepActiveTurn {
                // Aggiorna i buffer Metal del foglio in volo SENZA SCNTransaction.commit() (zero lock rw_wrlock!)
                self.stepAnimation(at: events.now, dt: events.dt)
                self.pushBridgeTurnFlag(self.activeTurn != nil)
            }

            if events.emitOverlayRects {
                self.emitProjectedPageRects()
            }
        }
    }

    /// Lieve respiro organico della fiamma per Lampada a olio e Sera/Camino (0 allocazioni).
    private func stepLivingFlame(at time: TimeInterval) {
        guard let state, (state.ambientLight.hasLivingFlame || !state.isLampLit) else { return }
        let amp: Double = (state.ambientLight == .fireside || !state.isLampLit) ? 0.055 : 0.032
        let breath = 1.0 + amp * sin(time * 3.1) + (amp * 0.55) * sin(time * 7.4 + 1.2)
        lampLightNode.light?.intensity = baseKeyLightIntensity * CGFloat(breath)
    }

    private func stepOpeningSequence(at time: TimeInterval) {
        guard var seq = openingSequence else { return }
        if seq.startTime == nil {
            // Ancora la partenza al primo frame effettivamente disegnato dopo il mount
            seq.startTime = time
            openingSequence = seq
        }
        let elapsed = max(0.0, time - (seq.startTime ?? time))
        let rawT = min(elapsed / max(seq.duration, 0.1), 1.0)
        seq.progress = rawT
        applyOpeningPose(progress: rawT)
        applyCameraTransform()

        // Se si riapre un volume alla pagina salvata, fa cadere un foglio soffice SOLO se tutte le 4 texture
        // sono già pronte in cache (mai rasterizzazione sincrona sul Main Thread a metà apertura!)
        if seq.shouldFlickLastLeaf && !seq.didTriggerFlick && rawT >= 0.72,
           let state, state.currentSpreadIndex > 0 {
            let saved = state.currentSpreadIndex
            let prev = saved - 1
            let flickReady = hasCachedTexture(pageIndex: prev * 2, side: .left)
                && hasCachedTexture(pageIndex: saved * 2 + 1, side: .right)
                && hasCachedTexture(pageIndex: prev * 2 + 1, side: .right)
                && hasCachedTexture(pageIndex: saved * 2, side: .left)
            if flickReady {
                seq.didTriggerFlick = true
                openingSequence = seq
                beginTurnSession(
                    direction: .forward,
                    fromSpread: prev,
                    toSpread: saved,
                    pivotV: 0.24,
                    curlAngle: -0.24,
                    cone: 0.90,
                    startProgress: 0.0,
                    mode: .auto
                )
                activeTurn?.elapsed = 0.0
                activeTurn?.targetProgress = 1.0
                activeTurn?.duration = 0.62
            } else {
                seq.didTriggerFlick = true
                openingSequence = seq
            }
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

    /// Smooth critical-damped interpolation (identico al feel burroso di Folio).
    private func smoothDamp(_ current: Double, target: Double, velocity: inout Double, smoothTime: Double, dt: Double) -> Double {
        let omega = 2.0 / max(smoothTime, 0.0001)
        let x = omega * dt
        let expFactor = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
        let change = current - target
        let temp = (velocity + omega * change) * dt
        velocity = (velocity - omega * temp) * expFactor
        var output = target + (change + temp) * expFactor
        if (target - current > 0.0) == (output > target) {
            output = target
            velocity = (output - target) / max(dt, 0.0001)
        }
        return output
    }

    /// Dinamica elastica del bordo libero (molla smorzata + inerzia + resistenza aria + micro-flutter carta sottile).
    private func stepLeafTip(_ tip: inout LeafTipState, progress: Double, heldBend: Double?, isDragging: Bool, dt: Double, clock: TimeInterval) {
        let angle = Double.pi * progress
        let w = (angle - tip.lastAngle) / max(dt, 0.001)
        tip.angularAccel += ((w - tip.angularVelocity) / max(dt, 0.001) - tip.angularAccel) * 0.55
        tip.lastAngle = angle
        tip.angularVelocity = w

        if let held = heldBend {
            let b = isDragging ? tip.bend + (held - tip.bend) * (1.0 - exp(-dt / 0.045)) : held
            tip.velocity = (b - tip.bend) / max(dt, 0.001)
            tip.bend = b
            tip.flutter = 0.0
            return
        }

        let phys = physics.profile
        let w0 = 18.5 * phys.ring
        let zeta = 0.27
        let most = 0.56 * min(max(pow(phys.sag, 0.5), 0.65), 1.6)
        let pushRaw = 0.011 * pow(phys.sag, 0.5) * tip.angularAccel + 0.046 * pow(phys.airy, 0.6) * w
        let push = most * tanh(pushRaw / most)
        let droop = 0.135 * phys.sag

        // Sottile tremolio dell'orlo libero quando il foglio fine taglia l'aria
        let airyExcess = max(0.0, phys.airy - 0.8)
        let speedRatio = min(1.0, abs(w) / 5.5)
        tip.flutter = phys.flutterAmount * airyExcess * speedRatio
            * (sin(56.0 * clock + tip.phase) + 0.55 * sin(86.0 * clock + 1.7 * tip.phase))

        let K = w0 * w0
        let C = 2.0 * zeta * w0
        let steps = max(1, Int(ceil(dt / (1.0 / 240.0))))
        let h = dt / Double(steps)
        let restitution = 0.22

        for _ in 0..<steps {
            tip.velocity += (-K * tip.bend - C * tip.velocity - K * push - K * droop * cos(angle)) * h
            tip.bend += tip.velocity * h
            // Le pile fermano il bordo libero con un lieve e soffice rimbalzo
            if angle + tip.bend < 0.0 {
                tip.bend = -angle
                if tip.velocity < 0.0 { tip.velocity = -restitution * tip.velocity }
            } else if angle + tip.bend > Double.pi {
                tip.bend = Double.pi - angle
                if tip.velocity > 0.0 { tip.velocity = -restitution * tip.velocity }
            }
        }
    }

    private func stepAnimation(at time: TimeInterval, dt: Double) {
        guard var session = activeTurn, !session.isPaused else { return }
        let prof = physics.profile
        let dirSign: Double = (session.direction == .forward) ? 1.0 : -1.0
        var heldBend: Double? = nil
        var reachedGoal = false

        switch session.mode {
        case .auto:
            session.elapsed += dt
            let tau = min(max(session.elapsed / max(session.duration, 0.1), 0.0), 1.0)
            // Easing sinusoidale morbido: partenza vellutata, attraversamento leggero, posa soffice
            let eased = 0.5 * (1.0 - cos(Double.pi * tau))
            session.parameters.progress = session.direction == .forward ? eased : (1.0 - eased)

            // Prima la mano solleva dolcemente l'angolo (curva a S fluida senza pieghe strette), poi il foglio leggero scivola e si distende
            let leadBend = dirSign * 0.52 * pow(prof.flex, 0.78) * sin(2.0 * Double.pi * tau) * (1.0 - 0.38 * tau)
            let curlEnv = pow(sin(Double.pi * min(1.0, tau * 1.42)), 0.84) * pow(max(1.0 - tau, 0.0), 0.68)
            session.parameters.curlAmount = prof.curlBase * prof.flex * curlEnv
            if tau < 0.42 {
                heldBend = leadBend
            }
            reachedGoal = (tau >= 1.0)

        case .drag:
            session.parameters.progress = smoothDamp(
                session.parameters.progress,
                target: session.targetProgress,
                velocity: &session.progressVelocity,
                smoothTime: 0.068,
                dt: dt
            )
            let reach = min(max(session.dragDist / 110.0, 0.0), 1.0)
            let smoothReach = reach * reach * (3.0 - 2.0 * reach)
            let apex = 0.35 + 0.65 * (1.0 - abs(2.0 * session.parameters.progress - 1.0))
            session.parameters.curlAmount = 2.45 * pow(prof.flex, 0.65) * smoothReach * apex
            heldBend = dirSign * 0.34 * sin(Double.pi * session.parameters.progress)

        case .settle:
            let smoothT = 0.135 * min(max(pow(prof.airy, 0.25), 0.82), 1.24)
            session.parameters.progress = smoothDamp(
                session.parameters.progress,
                target: session.targetProgress,
                velocity: &session.progressVelocity,
                smoothTime: smoothT,
                dt: dt
            )
            session.parameters.curlAmount *= exp(-dt * 7.5)
            reachedGoal = abs(session.parameters.progress - session.targetProgress) < 0.002 && session.parameters.curlAmount < 0.025
            if reachedGoal {
                session.parameters.progress = session.targetProgress
            }
        }

        stepLeafTip(
            &session.tip,
            progress: session.parameters.progress,
            heldBend: heldBend,
            isDragging: session.mode == .drag,
            dt: dt,
            clock: time
        )
        session.parameters.bend = session.tip.bend + session.tip.flutter
        activeTurn = session

        updateTurningLeafGeometry(parameters: session.parameters)

        if reachedGoal {
            session.tip.settleTime += dt
            // Smorza dolcemente l'ultimo residuo di `bend` verso 0 per un atterraggio 100% invisibile (zero scatti!)
            session.tip.bend *= exp(-dt * 18.0)
            let tipCalm = abs(session.tip.bend) < 0.005 && abs(session.tip.velocity) < 0.25
            if tipCalm || session.tip.settleTime > 0.26 {
                completeTurnImmediately(session)
            } else {
                activeTurn = session
            }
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

    func debugAdvanceTurn(dt: Double) {
        stepAnimation(at: CACurrentMediaTime(), dt: dt)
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
