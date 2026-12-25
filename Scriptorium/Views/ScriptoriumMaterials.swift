//
//  ScriptoriumMaterials.swift
//  Scriptorium
//

import CoreGraphics
import CoreText
import Foundation
import SceneKit
import simd

#if os(macOS)
import AppKit
#elseif os(iOS) || os(visionOS)
import UIKit
#endif

/// Collezione leggera di mappe PBR (environment map dello Scriptorium, normal/roughness/metalness)
/// e geometrie organiche a dorso curvo Bézier con nervi scolpiti e French grooves.
/// Tutte le risorse base sono generate una sola volta a bassa risoluzione e condivise per 60/120fps.
@MainActor
enum ScriptoriumMaterials {

    // MARK: - Shared Cached Base Maps

    /// Mappa ambientale equirettangolare calda (256×128) usata da `scene.lightingEnvironment`
    /// così pelle, ottone e foglia d'oro riflettono una stanza coerente invece del vuoto nero.
    static let environmentMap: CGImage? = makeEnvironmentMap()

    /// Grana micro-rilievo pelle condivisa (256×256 tileable) — calcolata UNA sola volta per normal, roughness e rilievo dorsi.
    private static let leatherGrainField: [Float] = makePebbleHeightField(size: 256, seed: 0x6A31_9B2E)
    static let leatherNormalMap: CGImage? = normalMapFromHeightField(leatherGrainField, width: 256, height: 256, strength: 0.62, tileable: true)
    static let leatherRoughnessMap: CGImage? = makeLeatherRoughnessMap(from: leatherGrainField, size: 256)

    /// Venatura legno di noce condivisa (256×256 tileable).
    static let walnutNormalMap: CGImage? = makeWalnutNormalMap(size: 256)
    static let walnutRoughnessMap: CGImage? = makeWalnutRoughnessMap(size: 256)

    /// Micro-grana tela/carta + solco di cerniera (French groove) a sinistra per le copertine PDF reali.
    static let coverPaperNormalMap: CGImage? = makeCoverPaperNormalMap(width: 256, height: 384)

    private static var spineMapsCache: [String: PBRMaps] = [:]

    /// Pre-riscalda le texture condivise in modo cooperativo subito dopo il lancio dell'app (0 ms al clic).
    static func warmUp() {
        _ = environmentMap
        _ = leatherNormalMap
        _ = leatherRoughnessMap
        _ = walnutNormalMap
        _ = walnutRoughnessMap
        _ = coverPaperNormalMap
        _ = BookPageTextureBuilder.sharedEdgeTexture
        _ = BookPageTextureBuilder.sharedDeskTexture
        _ = BookPageTextureBuilder.sharedBlotterTexture
        _ = BookPageTextureBuilder.sharedContactShadowTexture
        _ = BookPageTextureBuilder.paperGrainOverlay(for: PaperSettings.load())
    }

    // MARK: - PBR Stamp Maps Bundle

    struct PBRMaps {
        let albedo: CGImage
        let normal: CGImage
        let roughness: CGImage
        let metalness: CGImage
    }

    // MARK: - Environment Map (Studio Scriptorium)

    private static func makeEnvironmentMap(width: Int = 256, height: Int = 128) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)

        // Direzione finestra ambrata in alto a sinistra e bagliore lampada calda a destra
        let windowDir = simd_normalize(SIMD3<Float>(-0.62, 0.48, 0.62))
        let lampDir = simd_normalize(SIMD3<Float>(0.58, 0.22, 0.78))

        for y in 0..<height {
            let v = (Float(y) + 0.5) / Float(height) // 0 top, 1 bottom
            let theta = v * Float.pi
            let sinT = sin(theta)
            let cosT = cos(theta)

            for x in 0..<width {
                let u = (Float(x) + 0.5) / Float(width)
                let phi = (u - 0.5) * Float.pi * 2.0
                let dir = SIMD3<Float>(sinT * sin(phi), cosT, sinT * cos(phi))

                // Cupola calda soffitto vs pavimento in noce scuro
                let up = smoothstep(-0.22, 0.45, dir.y)
                var col = simd_mix(
                    SIMD3<Float>(0.10, 0.068, 0.046),
                    SIMD3<Float>(0.52, 0.42, 0.30),
                    SIMD3<Float>(repeating: up)
                )

                // Finestra ad arco/riquadri morbida in alto a sinistra
                let wDot = simd_dot(dir, windowDir)
                if wDot > 0.2 {
                    let windowGlow = pow(max(wDot, 0.0), 10.0)
                    col += SIMD3<Float>(1.05, 0.90, 0.66) * windowGlow * 1.15
                }

                // Riflesso caldo della lampada a olio a destra
                let lDot = simd_dot(dir, lampDir)
                if lDot > 0.2 {
                    let lampGlow = pow(max(lDot, 0.0), 16.0)
                    col += SIMD3<Float>(1.10, 0.82, 0.44) * lampGlow * 0.95
                }

                // Fascia orizzontale morbida di rimbalzo per far brillare i dorsi in oro
                let band = exp(-pow((dir.y - 0.08) * 3.8, 2.0)) * max(dir.z, 0.0)
                col += SIMD3<Float>(0.42, 0.33, 0.22) * band * 0.55

                let idx = (y * width + x) * 4
                bytes[idx] = toByte(col.x)
                bytes[idx + 1] = toByte(col.y)
                bytes[idx + 2] = toByte(col.z)
                bytes[idx + 3] = 255
            }
        }

        return makeRGBAImage(bytes: &bytes, width: width, height: height)
    }

    private static func makeCoverPaperNormalMap(width: Int, height: Int) -> CGImage? {
        var field = [Float](repeating: 0.5, count: width * height)
        var rng = SeededGenerator(seed: 0xC07E_51A2)
        for y in 0..<height {
            let v = Float(y) / Float(max(height - 1, 1))
            let topBotBevel = min(smoothstep(0.0, 0.014, v), smoothstep(0.0, 0.014, 1.0 - v))
            for x in 0..<width {
                let u = Float(x) / Float(max(width - 1, 1))
                let edgeBevel = min(topBotBevel, min(smoothstep(0.0, 0.016, u), smoothstep(0.0, 0.016, 1.0 - u)))

                // Trama tela/carta finissima per tattilità fotografica sulla copertina stampata
                let weave = sin(Float(x) * 1.45) * 0.014 + sin(Float(y) * 1.45) * 0.014
                let grain = Float(rng.nextRange(-0.018...0.018))

                // Solco di cerniera (French groove) vicino al dorso sinistro (u ≈ 0.056)
                let grooveDist = (u - 0.056) / 0.011
                let groove = -0.34 * exp(-grooveDist * grooveDist)

                field[y * width + x] = 0.5 + weave + grain + groove + (edgeBevel - 1.0) * 0.18
            }
        }
        return normalMapFromHeightField(field, width: width, height: height, strength: 1.45, tileable: false)
    }

    // MARK: - Tileable Base Heightfields & Maps

    private static func makePebbleHeightField(size: Int, seed: UInt64) -> [Float] {
        var field = [Float](repeating: 0.5, count: size * size)
        var rng = SeededGenerator(seed: seed)

        // Grana cella morbida (simulazione pelle capretta / vitello)
        let grid = 32
        var centersX = [Float](repeating: 0, count: grid * grid)
        var centersY = [Float](repeating: 0, count: grid * grid)
        for j in 0..<grid {
            for i in 0..<grid {
                let idx = j * grid + i
                centersX[idx] = Float(i) + Float(rng.nextRange(0.18...0.82))
                centersY[idx] = Float(j) + Float(rng.nextRange(0.18...0.82))
            }
        }

        let inv = Float(grid) / Float(size)
        for y in 0..<size {
            let gy = Float(y) * inv
            let cy = Int(floor(gy))
            for x in 0..<size {
                let gx = Float(x) * inv
                let cx = Int(floor(gx))
                var minD = Float(9.0)
                var secondD = Float(9.0)

                for oy in -1...1 {
                    let ny = (cy + oy + grid) % grid
                    for ox in -1...1 {
                        let nx = (cx + ox + grid) % grid
                        let cIdx = ny * grid + nx
                        var dx = centersX[cIdx] - gx
                        var dy = centersY[cIdx] - gy
                        if dx > Float(grid) * 0.5 { dx -= Float(grid) }
                        if dx < -Float(grid) * 0.5 { dx += Float(grid) }
                        if dy > Float(grid) * 0.5 { dy -= Float(grid) }
                        if dy < -Float(grid) * 0.5 { dy += Float(grid) }
                        let d = sqrt(dx * dx + dy * dy)
                        if d < minD {
                            secondD = minD
                            minD = d
                        } else if d < secondD {
                            secondD = d
                        }
                    }
                }

                // Rilievo organico del poro + micro-variazione fine
                let edge = min(max((secondD - minD) * 1.45, 0.0), 1.0)
                let micro = Float(rng.nextRange(-0.045...0.045))
                field[y * size + x] = min(max(0.28 + 0.62 * sqrt(edge) + micro, 0.0), 1.0)
            }
        }
        return field
    }

    private static func makeLeatherRoughnessMap(from field: [Float], size: Int) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: size * size * 4)
        for i in 0..<(size * size) {
            // Pelle anticata satinata-opaca: pori (0.86), rilievi morbidi (0.64)
            let rough = 0.86 - field[i] * 0.22
            let b = toByte(rough)
            bytes[i * 4] = b
            bytes[i * 4 + 1] = b
            bytes[i * 4 + 2] = b
            bytes[i * 4 + 3] = 255
        }
        return makeRGBAImage(bytes: &bytes, width: size, height: size)
    }

    private static func makeWalnutNormalMap(size: Int) -> CGImage? {
        var field = [Float](repeating: 0.5, count: size * size)
        var rng = SeededGenerator(seed: 0x8F11_33C7)
        for y in 0..<size {
            let fy = Float(y) / Float(size)
            let rowNoise = Float(rng.nextRange(-0.04...0.04))
            for x in 0..<size {
                let fx = Float(x) / Float(size)
                let wave = sin(fy * Float.pi * 18.0 + sin(fx * Float.pi * 2.0) * 1.4) * 0.16
                let fine = sin(fy * Float.pi * 64.0 + cos(fx * Float.pi * 4.0) * 0.7) * 0.08
                field[y * size + x] = min(max(0.5 + wave + fine + rowNoise, 0.0), 1.0)
            }
        }
        return normalMapFromHeightField(field, width: size, height: size, strength: 0.58, tileable: true)
    }

    private static func makeWalnutRoughnessMap(size: Int) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: size * size * 4)
        var rng = SeededGenerator(seed: 0x9E21_44D8)
        for y in 0..<size {
            let fy = Float(y) / Float(size)
            let band = sin(fy * Float.pi * 18.0) * 0.08
            for x in 0..<size {
                let jitter = Float(rng.nextRange(-0.03...0.03))
                let rough = min(max(0.58 + band + jitter, 0.42), 0.78)
                let b = toByte(rough)
                let idx = (y * size + x) * 4
                bytes[idx] = b
                bytes[idx + 1] = b
                bytes[idx + 2] = b
                bytes[idx + 3] = 255
            }
        }
        return makeRGBAImage(bytes: &bytes, width: size, height: size)
    }

    // MARK: - 3-Coat Stamped Spine Maps (Albedo + Normal Deboss + Roughness + Metalness)

    static func makeSpinePBRMaps(
        title: String,
        shelfmark: String,
        style: AntiqueBindingStyle,
        seedValue: UInt64,
        isCurrent: Bool
    ) -> PBRMaps? {
        let cacheKey = "\(title)|\(shelfmark)|\(style.rawValue)|\(seedValue)|\(isCurrent)"
        if let hit = spineMapsCache[cacheKey] { return hit }
        let w = 256
        let h = 896
        let count = w * h

        guard let foilCtx = makeGrayContext(width: w, height: h),
              let blindCtx = makeGrayContext(width: w, height: h),
              let labelCtx = makeGrayContext(width: w, height: h) else {
            return nil
        }

        let colors = LibraryTextureBuilder.bindingColors(for: style)
        var rng = SeededGenerator(seed: seedValue)

        // 1. Tassello in pelle scura/cremisi
        let labelRect = CGRect(x: 20, y: 506, width: CGFloat(w - 40), height: 122)
        labelCtx.setFillColor(gray: 1.0, alpha: 1.0)
        labelCtx.fill(labelRect)

        // 2. Impressioni a secco (doppi filetti lungo i nervi e cornice pannelli)
        let bandYs: [CGFloat] = [128, 298, 468, 646, 790]
        blindCtx.setStrokeColor(gray: 1.0, alpha: 1.0)
        foilCtx.setStrokeColor(gray: 1.0, alpha: 1.0)
        for by in bandYs {
            blindCtx.setLineWidth(4.0)
            blindCtx.strokeLineSegments(between: [
                CGPoint(x: 10, y: by - 16), CGPoint(x: CGFloat(w - 10), y: by - 16),
                CGPoint(x: 10, y: by + 16), CGPoint(x: CGFloat(w - 10), y: by + 16)
            ])
            foilCtx.setLineWidth(2.4)
            foilCtx.strokeLineSegments(between: [
                CGPoint(x: 14, y: by - 16), CGPoint(x: CGFloat(w - 14), y: by - 16),
                CGPoint(x: 14, y: by + 16), CGPoint(x: CGFloat(w - 14), y: by + 16)
            ])
        }

        // Doppio filetto dorato intorno al tassello
        blindCtx.setLineWidth(5.5)
        blindCtx.stroke(labelRect.insetBy(dx: 4, dy: 4))
        foilCtx.setLineWidth(3.0)
        foilCtx.stroke(labelRect.insetBy(dx: 5, dy: 5))
        foilCtx.setLineWidth(1.5)
        foilCtx.stroke(labelRect.insetBy(dx: 10, dy: 10))

        // Fregi losanga impressi tra i nervi inferiori
        if style != .vellum {
            for panelY in [CGFloat(214), 384] {
                let box = CGRect(x: 34, y: panelY - 46, width: CGFloat(w - 68), height: 92)
                blindCtx.setLineWidth(4.0)
                blindCtx.stroke(box)
                foilCtx.setLineWidth(2.0)
                foilCtx.stroke(box)
                foilCtx.stroke(box.insetBy(dx: 8, dy: 8))

                let cx = CGFloat(w) * 0.5
                foilCtx.beginPath()
                foilCtx.move(to: CGPoint(x: cx, y: panelY + 22))
                foilCtx.addLine(to: CGPoint(x: cx + 18, y: panelY))
                foilCtx.addLine(to: CGPoint(x: cx, y: panelY - 22))
                foilCtx.addLine(to: CGPoint(x: cx - 18, y: panelY))
                foilCtx.closePath()
                foilCtx.strokePath()
                foilCtx.setFillColor(gray: 1.0, alpha: 1.0)
                foilCtx.fillEllipse(in: CGRect(x: cx - 5, y: panelY - 5, width: 10, height: 10))
            }
        }

        // Titolo in foglia d'oro su più righe nel tassello
        let lines = wrapLines(title.uppercased(), maxChars: 12, maxLines: 3)
        let fontSize: CGFloat = lines.count >= 3 ? 21 : (lines.count == 2 ? 24 : 28)
        let lineH = fontSize * 1.18
        let startY = labelRect.midY + CGFloat(lines.count) * lineH * 0.5 - lineH * 0.85
        for (i, line) in lines.enumerated() {
            let y = startY - CGFloat(i) * lineH
            drawCenteredGrayText(line, in: CGRect(x: labelRect.minX + 12, y: y, width: labelRect.width - 24, height: lineH), ctx: foilCtx, fontName: "Georgia", size: fontSize)
            drawCenteredGrayText(line, in: CGRect(x: labelRect.minX + 12, y: y, width: labelRect.width - 24, height: lineH), ctx: blindCtx, fontName: "Georgia", size: fontSize)
        }

        // Segnatura antica in basso
        drawCenteredGrayText(shelfmark, in: CGRect(x: 20, y: 64, width: CGFloat(w - 40), height: 48), ctx: foilCtx, fontName: "Georgia", size: 26)
        drawCenteredGrayText(shelfmark, in: CGRect(x: 20, y: 64, width: CGFloat(w - 40), height: 48), ctx: blindCtx, fontName: "Georgia", size: 26)

        if isCurrent {
            foilCtx.setLineWidth(4.5)
            foilCtx.stroke(CGRect(x: 8, y: 12, width: CGFloat(w - 16), height: CGFloat(h - 24)))
        }

        guard let foilData = foilCtx.data?.assumingMemoryBound(to: UInt8.self),
              let blindData = blindCtx.data?.assumingMemoryBound(to: UInt8.self),
              let labelData = labelCtx.data?.assumingMemoryBound(to: UInt8.self) else {
            return nil
        }

        let toneJitter = Float(rng.nextRange(-0.04...0.04))
        let baseRGB = SIMD3<Float>(Float(colors.base.0), Float(colors.base.1), Float(colors.base.2)) + SIMD3<Float>(repeating: toneJitter)
        let edgeRGB = SIMD3<Float>(Float(colors.edge.0), Float(colors.edge.1), Float(colors.edge.2)) + SIMD3<Float>(repeating: toneJitter)
        let labelRGB = SIMD3<Float>(Float(colors.label.0), Float(colors.label.1), Float(colors.label.2))
        let goldRGB = SIMD3<Float>(Float(colors.ink.0), Float(colors.ink.1), Float(colors.ink.2))
        let isVellum = (style == .vellum)

        var albedoBytes = [UInt8](repeating: 255, count: count * 4)
        var roughBytes = [UInt8](repeating: 255, count: count * 4)
        var metalBytes = [UInt8](repeating: 255, count: count * 4)
        var heightField = [Float](repeating: 0.5, count: count)

        for y in 0..<h {
            let v = Float(y) / Float(h)
            // Polvere in alto e leggera usura sul piede del dorso
            let wear = 1.0 - 0.24 * exp(-pow(v / 0.11, 2.0)) - 0.18 * exp(-pow((1.0 - v) / 0.10, 2.0))
            let gy = y & 255
            for x in 0..<w {
                let idx = y * w + x
                let u = Float(x) / Float(w)
                let gx = x & 255
                let grain = leatherGrainField[gy * 256 + gx]

                // Ombra naturale nei canali laterali (French grooves)
                let edgeFactor = pow(abs(u - 0.5) * 2.0, 2.2)
                var col = simd_mix(baseRGB, edgeRGB, SIMD3<Float>(repeating: edgeFactor)) * wear
                // Fine variazione organica della pelle / pergamena
                col *= (0.88 + grain * (isVellum ? 0.14 : 0.24))

                let f = Float(foilData[idx]) / 255.0
                let b = Float(blindData[idx]) / 255.0
                let l = Float(labelData[idx]) / 255.0

                // Applica tassello in pelle
                if l > 0.01 {
                    let lblCol = labelRGB * (0.90 + grain * 0.16)
                    col = simd_mix(col, lblCol, SIMD3<Float>(repeating: l))
                }
                // Scurisce leggermente l'incisione a secco
                col *= (1.0 - b * 0.18 * (1.0 - f))
                // Applica foglia d'oro brillante
                col = simd_mix(col, goldRGB, SIMD3<Float>(repeating: f))

                // Altezza: il punzone a secco e il foil schiacciano la grana della pelle (rilievo morbido, mai squamoso)
                let press = max(f, b * 0.9)
                let grainScale: Float = isVellum ? 0.14 : 0.28
                let baseH = 0.5 + (grain - 0.5) * grainScale * (1.0 - press * 0.85)
                heightField[idx] = baseH - b * 0.26 - f * 0.08 + l * 0.04

                let baseRough: Float = isVellum ? (0.84 - grain * 0.08) : (0.76 - grain * 0.16)
                let lblRough: Float = 0.56
                let foilRough: Float = 0.22
                var rough = baseRough * (1.0 - l) + lblRough * l
                rough = rough * (1.0 - f) + foilRough * f
                let metal = f * 0.94

                let p = idx * 4
                albedoBytes[p] = toByte(col.x)
                albedoBytes[p + 1] = toByte(col.y)
                albedoBytes[p + 2] = toByte(col.z)
                albedoBytes[p + 3] = 255

                let rb = toByte(rough)
                roughBytes[p] = rb; roughBytes[p + 1] = rb; roughBytes[p + 2] = rb; roughBytes[p + 3] = 255

                let mb = toByte(metal)
                metalBytes[p] = mb; metalBytes[p + 1] = mb; metalBytes[p + 2] = mb; metalBytes[p + 3] = 255
            }
        }

        guard let albedo = makeRGBAImage(bytes: &albedoBytes, width: w, height: h),
              let normal = normalMapFromHeightField(heightField, width: w, height: h, strength: 1.05, tileable: false),
              let roughness = makeRGBAImage(bytes: &roughBytes, width: w, height: h),
              let metalness = makeRGBAImage(bytes: &metalBytes, width: w, height: h) else {
            return nil
        }

        let result = PBRMaps(albedo: albedo, normal: normal, roughness: roughness, metalness: metalness)
        if spineMapsCache.count > 48 { spineMapsCache.removeAll() }
        spineMapsCache[cacheKey] = result
        return result
    }

    // MARK: - 3-Coat Stamped Front Cover Maps (Articulated Opening Cover)

    static func makeFrontCoverPBRMaps(title: String, style: AntiqueBindingStyle) -> PBRMaps? {
        let w = 512
        let h = 720
        let count = w * h

        guard let foilCtx = makeGrayContext(width: w, height: h),
              let blindCtx = makeGrayContext(width: w, height: h),
              let labelCtx = makeGrayContext(width: w, height: h) else {
            return nil
        }

        let colors = LibraryTextureBuilder.bindingColors(for: style)
        let frame = CGRect(x: 36, y: 36, width: w - 72, height: h - 72)

        blindCtx.setStrokeColor(gray: 1.0, alpha: 1.0)
        foilCtx.setStrokeColor(gray: 1.0, alpha: 1.0)
        blindCtx.setLineWidth(7.0)
        blindCtx.stroke(frame)
        blindCtx.setLineWidth(3.5)
        blindCtx.stroke(frame.insetBy(dx: 14, dy: 14))

        foilCtx.setLineWidth(3.4)
        foilCtx.stroke(frame)
        foilCtx.setLineWidth(1.8)
        foilCtx.stroke(frame.insetBy(dx: 14, dy: 14))

        // Cartiglio centrale
        let cartouche = CGRect(x: 70, y: 356, width: w - 140, height: 172)
        labelCtx.setFillColor(gray: 1.0, alpha: 1.0)
        labelCtx.fill(cartouche)
        blindCtx.setLineWidth(6.0)
        blindCtx.stroke(cartouche.insetBy(dx: 6, dy: 6))
        foilCtx.setLineWidth(2.6)
        foilCtx.stroke(cartouche.insetBy(dx: 6, dy: 6))

        let lines = wrapLines(title.uppercased(), maxChars: 16, maxLines: 3)
        let fontSize: CGFloat = lines.count >= 3 ? 24 : (lines.count == 2 ? 29 : 34)
        let lineH = fontSize * 1.24
        let startY = cartouche.midY + CGFloat(lines.count) * lineH * 0.5 - lineH * 0.85
        for (i, line) in lines.enumerated() {
            let y = startY - CGFloat(i) * lineH
            drawCenteredGrayText(line, in: CGRect(x: cartouche.minX + 14, y: y, width: cartouche.width - 28, height: lineH), ctx: foilCtx, fontName: "Georgia", size: fontSize)
            drawCenteredGrayText(line, in: CGRect(x: cartouche.minX + 14, y: y, width: cartouche.width - 28, height: lineH), ctx: blindCtx, fontName: "Georgia", size: fontSize)
        }

        // Rosone / losanga centrale in foglia d'oro
        let cx = CGFloat(w) * 0.5
        let cy: CGFloat = 236
        foilCtx.setLineWidth(2.4)
        foilCtx.strokeEllipse(in: CGRect(x: cx - 44, y: cy - 44, width: 88, height: 88))
        blindCtx.setLineWidth(4.0)
        blindCtx.strokeEllipse(in: CGRect(x: cx - 44, y: cy - 44, width: 88, height: 88))
        foilCtx.beginPath()
        foilCtx.move(to: CGPoint(x: cx, y: cy + 30))
        foilCtx.addLine(to: CGPoint(x: cx + 30, y: cy))
        foilCtx.addLine(to: CGPoint(x: cx, y: cy - 30))
        foilCtx.addLine(to: CGPoint(x: cx - 30, y: cy))
        foilCtx.closePath()
        foilCtx.strokePath()

        guard let foilData = foilCtx.data?.assumingMemoryBound(to: UInt8.self),
              let blindData = blindCtx.data?.assumingMemoryBound(to: UInt8.self),
              let labelData = labelCtx.data?.assumingMemoryBound(to: UInt8.self) else {
            return nil
        }

        let baseRGB = SIMD3<Float>(Float(colors.base.0), Float(colors.base.1), Float(colors.base.2))
        let edgeRGB = SIMD3<Float>(Float(colors.edge.0), Float(colors.edge.1), Float(colors.edge.2))
        let labelRGB = SIMD3<Float>(Float(colors.label.0), Float(colors.label.1), Float(colors.label.2))
        let goldRGB = SIMD3<Float>(Float(colors.ink.0), Float(colors.ink.1), Float(colors.ink.2))
        let isVellum = (style == .vellum)

        var albedoBytes = [UInt8](repeating: 255, count: count * 4)
        var roughBytes = [UInt8](repeating: 255, count: count * 4)
        var metalBytes = [UInt8](repeating: 255, count: count * 4)
        var heightField = [Float](repeating: 0.5, count: count)

        for y in 0..<h {
            let vy = Float(y) / Float(h) - 0.5
            let gy = y & 255
            for x in 0..<w {
                let idx = y * w + x
                let vx = Float(x) / Float(w) - 0.5
                let gx = x & 255
                let grain = leatherGrainField[gy * 256 + gx]
                let vig = min(1.0, hypot(vx * 1.45, vy * 1.45))

                var col = simd_mix(baseRGB, edgeRGB, SIMD3<Float>(repeating: vig * 0.65))
                col *= (0.88 + grain * (isVellum ? 0.14 : 0.22))

                let f = Float(foilData[idx]) / 255.0
                let b = Float(blindData[idx]) / 255.0
                let l = Float(labelData[idx]) / 255.0

                if l > 0.01 {
                    col = simd_mix(col, labelRGB * (0.92 + grain * 0.14), SIMD3<Float>(repeating: l))
                }
                col *= (1.0 - b * 0.18 * (1.0 - f))
                col = simd_mix(col, goldRGB, SIMD3<Float>(repeating: f))

                let press = max(f, b * 0.9)
                let grainScale: Float = isVellum ? 0.14 : 0.26
                heightField[idx] = 0.5 + (grain - 0.5) * grainScale * (1.0 - press * 0.85) - b * 0.24 - f * 0.08 + l * 0.04

                let baseRough: Float = isVellum ? (0.84 - grain * 0.08) : (0.74 - grain * 0.14)
                let rough = (baseRough * (1.0 - l) + 0.54 * l) * (1.0 - f) + 0.22 * f
                let metal = f * 0.94

                let p = idx * 4
                albedoBytes[p] = toByte(col.x); albedoBytes[p + 1] = toByte(col.y); albedoBytes[p + 2] = toByte(col.z); albedoBytes[p + 3] = 255
                let rb = toByte(rough)
                roughBytes[p] = rb; roughBytes[p + 1] = rb; roughBytes[p + 2] = rb; roughBytes[p + 3] = 255
                let mb = toByte(metal)
                metalBytes[p] = mb; metalBytes[p + 1] = mb; metalBytes[p + 2] = mb; metalBytes[p + 3] = 255
            }
        }

        guard let albedo = makeRGBAImage(bytes: &albedoBytes, width: w, height: h),
              let normal = normalMapFromHeightField(heightField, width: w, height: h, strength: 0.95, tileable: false),
              let roughness = makeRGBAImage(bytes: &roughBytes, width: w, height: h),
              let metalness = makeRGBAImage(bytes: &metalBytes, width: w, height: h) else {
            return nil
        }

        return PBRMaps(albedo: albedo, normal: normal, roughness: roughness, metalness: metalness)
    }

    // MARK: - Engraved Brass Plaque PBR Maps

    static func makeBrassPlaquePBRMaps(title: String, count: Int) -> PBRMaps? {
        let w = 512
        let h = 84
        let total = w * h
        guard let engraveCtx = makeGrayContext(width: w, height: h) else { return nil }

        engraveCtx.setStrokeColor(gray: 1.0, alpha: 1.0)
        engraveCtx.setLineWidth(2.6)
        engraveCtx.stroke(CGRect(x: 6, y: 6, width: w - 12, height: h - 12))

        // Ribattini angolari
        let rivets: [CGPoint] = [
            CGPoint(x: 18, y: 18), CGPoint(x: w - 18, y: 18),
            CGPoint(x: 18, y: h - 18), CGPoint(x: w - 18, y: h - 18)
        ]
        engraveCtx.setFillColor(gray: 0.7, alpha: 1.0)
        for pt in rivets {
            engraveCtx.fillEllipse(in: CGRect(x: pt.x - 4.5, y: pt.y - 4.5, width: 9, height: 9))
        }

        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = (trimmed.isEmpty ? "SCAFFALE" : trimmed).uppercased()
        let displayTitle = upper.count > 26 ? String(upper.prefix(25)) + "…" : upper
        let subtitle = count == 0 ? "VUOTO" : (count == 1 ? "1 VOLUME" : "\(count) VOLUMI")

        drawCenteredGrayText(displayTitle, in: CGRect(x: 34, y: 36, width: CGFloat(w - 68), height: 34), ctx: engraveCtx, fontName: "Georgia", size: displayTitle.count > 18 ? 19 : 23)
        drawCenteredGrayText(subtitle, in: CGRect(x: 34, y: 14, width: CGFloat(w - 68), height: 22), ctx: engraveCtx, fontName: "Georgia-Italic", size: 13)

        guard let eData = engraveCtx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }

        var rng = SeededGenerator(seed: UInt64(abs(title.hashValue) &+ 199))
        var albedoBytes = [UInt8](repeating: 255, count: total * 4)
        var roughBytes = [UInt8](repeating: 255, count: total * 4)
        var metalBytes = [UInt8](repeating: 255, count: total * 4)
        var heightField = [Float](repeating: 0.5, count: total)

        for y in 0..<h {
            let brush = Float(rng.nextRange(-0.04...0.04))
            for x in 0..<w {
                let idx = y * w + x
                let u = Float(x) / Float(w)
                let patina = 0.85 + 0.15 * sin(u * Float.pi)
                let e = Float(eData[idx]) / 255.0

                let brass = SIMD3<Float>(0.76, 0.59, 0.31) * (patina + brush)
                let ink = SIMD3<Float>(0.11, 0.07, 0.03)
                let col = simd_mix(brass, ink, SIMD3<Float>(repeating: e))

                heightField[idx] = 0.5 + brush * 0.6 - e * 0.35
                let rough = 0.34 * (1.0 - e) + 0.78 * e
                let metal = 0.88 * (1.0 - e)

                let p = idx * 4
                albedoBytes[p] = toByte(col.x); albedoBytes[p + 1] = toByte(col.y); albedoBytes[p + 2] = toByte(col.z); albedoBytes[p + 3] = 255
                let rb = toByte(rough)
                roughBytes[p] = rb; roughBytes[p + 1] = rb; roughBytes[p + 2] = rb; roughBytes[p + 3] = 255
                let mb = toByte(metal)
                metalBytes[p] = mb; metalBytes[p + 1] = mb; metalBytes[p + 2] = mb; metalBytes[p + 3] = 255
            }
        }

        guard let albedo = makeRGBAImage(bytes: &albedoBytes, width: w, height: h),
              let normal = normalMapFromHeightField(heightField, width: w, height: h, strength: 2.2, tileable: false),
              let roughness = makeRGBAImage(bytes: &roughBytes, width: w, height: h),
              let metalness = makeRGBAImage(bytes: &metalBytes, width: w, height: h) else {
            return nil
        }
        return PBRMaps(albedo: albedo, normal: normal, roughness: roughness, metalness: metalness)
    }

    // MARK: - Organic Curved-Spine Book Geometry (No Boxy Primitives!)

    /// Costruisce un intero volume rilegato come singola mesh leggera a dorso curvo Bézier
    /// con **5 nervi arrotondati scolpiti**, **French grooves** laterali e **pagine leggermente incassate**.
    /// Restituisce `SCNGeometry` con 4 materiali: `[spineMat, boardMat, pageEdgeMat, frontCoverMat]`.
    static func makeCurvedShelfBookGeometry(
        width: Double,
        height: Double,
        depth: Double
    ) -> SCNGeometry {
        let halfW = width * 0.5
        let halfH = height * 0.5
        let halfD = depth * 0.5
        let uSegs = 16
        let vSegs = 40

        // 5 nervi reali in posizione corrispondente alla texture della stampa (`bandYs`)
        let ribCenters: [Double] = [128.0/896.0, 298.0/896.0, 468.0/896.0, 646.0/896.0, 790.0/896.0]
        let ribHeight = min(0.022, width * 0.085)
        let bulgeDepth = min(0.045, width * 0.16)

        func spineZ(u: Double, v: Double) -> Double {
            // Profilo curvo Bézier del dorso (u = 0 sinistra, 1 destra)
            let arch = sin(u * Double.pi)
            var z = halfD + pow(arch, 0.78) * bulgeDepth

            // French grooves reali incavati lungo le cerniere tra piatti e dorso
            let gL = exp(-pow((u - 0.08) / 0.042, 2.0))
            let gR = exp(-pow((u - 0.92) / 0.042, 2.0))
            z -= (gL + gR) * min(0.016, width * 0.055)

            // 5 nervi arrotondati fusi organicamente nella curva del dorso
            let ribEdgeFade = smoothstepD(0.04, 0.16, u) * smoothstepD(0.04, 0.16, 1.0 - u)
            var rib = 0.0
            for rc in ribCenters {
                rib += exp(-pow((v - rc) / 0.014, 2.0))
            }
            z += rib * ribHeight * ribEdgeFade
            return z
        }

        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var texCoords: [SIMD2<Float>] = []
        var spineIndices: [UInt32] = []
        var boardIndices: [UInt32] = []
        var edgeIndices: [UInt32] = []
        var frontCoverIndices: [UInt32] = []

        // 1. Griglia dorso curvo scolpito
        let rows = vSegs + 1
        let cols = uSegs + 1
        for j in 0..<rows {
            let v = Double(j) / Double(vSegs) // 0 bottom, 1 top
            let y = (v - 0.5) * height
            for i in 0..<cols {
                let u = Double(i) / Double(uSegs)
                let x = (u - 0.5) * width
                let z = spineZ(u: u, v: v)
                positions.append(SIMD3<Float>(Float(x), Float(y), Float(z)))
                normals.append(SIMD3<Float>(0, 0, 1))
                // Flip V per Metal/CoreGraphics: bordo alto della texture a +Y
                texCoords.append(SIMD2<Float>(Float(u), Float(1.0 - v)))
            }
        }

        // Calcola normali morbide sui vertici del dorso curvo e dei nervi scolpiti
        for j in 0..<rows {
            let j0 = max(0, j - 1)
            let j1 = min(vSegs, j + 1)
            for i in 0..<cols {
                let i0 = max(0, i - 1)
                let i1 = min(uSegs, i + 1)
                let dx = positions[j * cols + i1] - positions[j * cols + i0]
                let dy = positions[j1 * cols + i] - positions[j0 * cols + i]
                let n = simd_cross(dx, dy)
                let len = simd_length(n)
                normals[j * cols + i] = len > 1e-6 ? (n / len) : SIMD3<Float>(0, 0, 1)
            }
        }

        for j in 0..<vSegs {
            for i in 0..<uSegs {
                let a = UInt32(j * cols + i)
                let b = a + 1
                let c = a + UInt32(cols)
                let d = c + 1
                spineIndices.append(contentsOf: [a, b, d, a, d, c])
            }
        }

        func addQuad(
            _ p0: SIMD3<Float>, _ p1: SIMD3<Float>, _ p2: SIMD3<Float>, _ p3: SIMD3<Float>,
            normal: SIMD3<Float>,
            uvs: [SIMD2<Float>] = [SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)],
            into target: inout [UInt32]
        ) {
            let base = UInt32(positions.count)
            positions.append(contentsOf: [p0, p1, p2, p3])
            normals.append(contentsOf: [normal, normal, normal, normal])
            texCoords.append(contentsOf: uvs)
            target.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        }

        let fw = Float(halfW)
        let fh = Float(halfH)
        let fd = Float(halfD)
        let boardThick = Float(min(0.024, width * 0.11))
        let overhangY = Float(min(0.026, height * 0.016))
        let overhangZ = Float(min(0.028, depth * 0.026))

        // 2. Piatto posteriore (-X) in pelle
        addQuad(
            SIMD3(-fw, -fh, -fd), SIMD3(-fw, -fh, fd), SIMD3(-fw, fh, fd), SIMD3(-fw, fh, -fd),
            normal: SIMD3(-1, 0, 0), into: &boardIndices
        )

        // 3. Piatto anteriore (+X) dedicato alla COPERTINA REALE DEL PDF (UV orientate per `eulerAngles.y = -π/2`)
        addQuad(
            SIMD3(fw, -fh, fd), SIMD3(fw, -fh, -fd), SIMD3(fw, fh, -fd), SIMD3(fw, fh, fd),
            normal: SIMD3(1, 0, 0),
            uvs: [SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)],
            into: &frontCoverIndices
        )

        // 4. Taglio anteriore (fore-edge, -Z) del blocco pagine incassato tra i due piatti sporgenti
        let pageY = fh - overhangY
        let foreZ = -fd + overhangZ
        addQuad(
            SIMD3(fw - boardThick, -pageY, foreZ),
            SIMD3(-fw + boardThick, -pageY, foreZ),
            SIMD3(-fw + boardThick, pageY, foreZ),
            SIMD3(fw - boardThick, pageY, foreZ),
            normal: SIMD3(0, 0, -1), into: &edgeIndices
        )

        // Bordi sporgenti dei due piatti sul taglio anteriore (-Z) e in testa (+Y)
        addQuad(
            SIMD3(fw, -fh, -fd), SIMD3(fw - boardThick, -fh, -fd), SIMD3(fw - boardThick, fh, -fd), SIMD3(fw, fh, -fd),
            normal: SIMD3(0, 0, -1), into: &boardIndices
        )
        addQuad(
            SIMD3(-fw + boardThick, -fh, -fd), SIMD3(-fw, -fh, -fd), SIMD3(-fw, fh, -fd), SIMD3(-fw + boardThick, fh, -fd),
            normal: SIMD3(0, 0, -1), into: &boardIndices
        )
        addQuad(
            SIMD3(-fw, fh, -fd), SIMD3(-fw + boardThick, fh, -fd), SIMD3(-fw + boardThick, fh, fd), SIMD3(-fw, fh, fd),
            normal: SIMD3(0, 1, 0), into: &boardIndices
        )
        addQuad(
            SIMD3(fw - boardThick, fh, -fd), SIMD3(fw, fh, -fd), SIMD3(fw, fh, fd), SIMD3(fw - boardThick, fh, fd),
            normal: SIMD3(0, 1, 0), into: &boardIndices
        )

        // Testata fogli superiore leggermente incassata rispetto ai piatti
        addQuad(
            SIMD3(-fw + boardThick, pageY, fd - 0.015),
            SIMD3(fw - boardThick, pageY, fd - 0.015),
            SIMD3(fw - boardThick, pageY, foreZ),
            SIMD3(-fw + boardThick, pageY, foreZ),
            normal: SIMD3(0, 1, 0), into: &edgeIndices
        )
        // Base inferiore
        addQuad(
            SIMD3(-fw, -fh, fd), SIMD3(fw, -fh, fd), SIMD3(fw, -fh, -fd), SIMD3(-fw, -fh, -fd),
            normal: SIMD3(0, -1, 0), into: &boardIndices
        )

        let posSrc = SCNGeometrySource(vertices: positions.map { SCNVector3($0.x, $0.y, $0.z) })
        let normSrc = SCNGeometrySource(normals: normals.map { SCNVector3($0.x, $0.y, $0.z) })
        let uvSrc = SCNGeometrySource(textureCoordinates: texCoords.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })

        let spineElem = SCNGeometryElement(indices: spineIndices, primitiveType: .triangles)
        let boardElem = SCNGeometryElement(indices: boardIndices, primitiveType: .triangles)
        let edgeElem = SCNGeometryElement(indices: edgeIndices, primitiveType: .triangles)
        let frontCoverElem = SCNGeometryElement(indices: frontCoverIndices, primitiveType: .triangles)

        return SCNGeometry(sources: [posSrc, normSrc, uvSrc], elements: [spineElem, boardElem, edgeElem, frontCoverElem])
    }

    // MARK: - Low-Level Fast Image & Normal Helpers

    private static func normalMapFromHeightField(
        _ field: [Float],
        width: Int,
        height: Int,
        strength: Float,
        tileable: Bool
    ) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)

        func sample(_ x: Int, _ y: Int) -> Float {
            let sx = tileable ? ((x + width) % width) : min(max(x, 0), width - 1)
            let sy = tileable ? ((y + height) % height) : min(max(y, 0), height - 1)
            return field[sy * width + sx]
        }

        for y in 0..<height {
            for x in 0..<width {
                let dx = (sample(x + 1, y) - sample(x - 1, y)) * strength
                let dy = (sample(x, y + 1) - sample(x, y - 1)) * strength
                let n = simd_normalize(SIMD3<Float>(-dx, dy, 1.0))
                let idx = (y * width + x) * 4
                bytes[idx] = toByte(n.x * 0.5 + 0.5)
                bytes[idx + 1] = toByte(n.y * 0.5 + 0.5)
                bytes[idx + 2] = toByte(n.z * 0.5 + 0.5)
                bytes[idx + 3] = 255
            }
        }
        return makeRGBAImage(bytes: &bytes, width: width, height: height)
    }

    private static func makeGrayContext(width: Int, height: Int) -> CGContext? {
        let cs = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }
        ctx.setFillColor(gray: 0.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx
    }

    private static func makeRGBAImage(bytes: inout [UInt8], width: Int, height: Int) -> CGImage? {
        let cs = CGColorSpaceCreateDeviceRGB()
        return bytes.withUnsafeMutableBytes { raw in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(
                    data: ptr,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return nil
            }
            return ctx.makeImage()
        }
    }

    private static func wrapLines(_ text: String, maxChars: Int, maxLines: Int) -> [String] {
        let words = text.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return ["LIBER"] }
        var lines: [String] = []
        var cur = ""
        for word in words {
            if cur.isEmpty {
                cur = word.count > maxChars ? String(word.prefix(maxChars - 1)) + "…" : word
            } else if cur.count + 1 + word.count <= maxChars {
                cur += " " + word
            } else {
                lines.append(cur)
                if lines.count == maxLines - 1 {
                    cur = word.count > maxChars ? String(word.prefix(maxChars - 1)) + "…" : word
                    break
                }
                cur = word.count > maxChars ? String(word.prefix(maxChars - 1)) + "…" : word
            }
        }
        if !cur.isEmpty && lines.count < maxLines { lines.append(cur) }
        return lines
    }

    private static func drawCenteredGrayText(
        _ string: String,
        in rect: CGRect,
        ctx: CGContext,
        fontName: String,
        size: CGFloat
    ) {
        let font = CTFontCreateWithName(fontName as CFString, size, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(rawValue: kCTFontAttributeName as String): font,
            NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String): CGColor(gray: 1.0, alpha: 1.0)
        ]
        let attrStr = NSAttributedString(string: string, attributes: attrs)
        let ctLine = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(ctLine, .useOpticalBounds)
        ctx.textPosition = CGPoint(x: rect.midX - bounds.width * 0.5, y: rect.midY - bounds.height * 0.34)
        CTLineDraw(ctLine, ctx)
    }

    private static func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        let t = min(max((x - edge0) / (edge1 - edge0), 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    private static func smoothstepD(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let t = min(max((x - edge0) / (edge1 - edge0), 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    private static func toByte(_ value: Float) -> UInt8 {
        UInt8(min(max(Int((value * 255.0).rounded()), 0), 255))
    }
}
