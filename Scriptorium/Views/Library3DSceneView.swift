//
//  Library3DSceneView.swift
//  Scriptorium
//

import CoreGraphics
import CoreText
import Foundation
import QuartzCore
import SceneKit
import SwiftUI

#if os(macOS)
import AppKit
#elseif os(iOS) || os(visionOS)
import UIKit
#endif

// MARK: - Authentic Antique Bookbinding Textures

enum AntiqueBindingStyle: Int, CaseIterable {
    case vellum       // Pergamena avorio invecchiata con tassello scuro
    case honeyCalf    // Vitello miele/cognac con tassello cremisi e fregi oro
    case darkWalnut   // Cuoio scuro noce/mogano usurato con dorature
    case mutedOlive   // Marocchino oliva/ardesia antico molto desaturato
}

enum LibraryTextureBuilder {
    /// Palette autentiche rinascimentali: mai colori saturi giocattolo.
    static func bindingColors(for style: AntiqueBindingStyle) -> (
        base: (CGFloat, CGFloat, CGFloat),
        edge: (CGFloat, CGFloat, CGFloat),
        label: (CGFloat, CGFloat, CGFloat),
        ink: (CGFloat, CGFloat, CGFloat)
    ) {
        switch style {
        case .vellum:
            return (
                base: (0.80, 0.72, 0.56),
                edge: (0.50, 0.41, 0.30),
                label: (0.28, 0.12, 0.09),
                ink: (0.89, 0.76, 0.46)
            )
        case .honeyCalf:
            return (
                base: (0.58, 0.37, 0.21),
                edge: (0.31, 0.18, 0.10),
                label: (0.42, 0.12, 0.11),
                ink: (0.93, 0.81, 0.52)
            )
        case .darkWalnut:
            return (
                base: (0.28, 0.175, 0.115),
                edge: (0.12, 0.072, 0.046),
                label: (0.16, 0.09, 0.065),
                ink: (0.88, 0.74, 0.44)
            )
        case .mutedOlive:
            return (
                base: (0.23, 0.25, 0.20),
                edge: (0.10, 0.11, 0.085),
                label: (0.36, 0.12, 0.11),
                ink: (0.88, 0.76, 0.46)
            )
        }
    }

    static func style(for colorIndex: Int) -> AntiqueBindingStyle {
        let all = AntiqueBindingStyle.allCases
        return all[abs(colorIndex) % all.count]
    }

    /// Genera una texture di dorso antico (pergamena o cuoio consumato)
    /// con macchie del tempo, fregi dorati, tassello orizzontale e titolo serif.
    static func makeSpineTexture(
        title: String,
        shelfmark: String,
        style: AntiqueBindingStyle,
        seedValue: UInt64,
        isCurrent: Bool
    ) -> CGImage? {
        let w = 280
        let h = 1024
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

        var rng = SeededGenerator(seed: seedValue)
        let colors = bindingColors(for: style)
        let toneJitter = CGFloat(rng.nextRange(-0.04...0.04))

        func clampC(_ v: CGFloat) -> CGFloat { min(max(v + toneJitter, 0.02), 0.96) }

        let baseC = CGColor(red: clampC(colors.base.0), green: clampC(colors.base.1), blue: clampC(colors.base.2), alpha: 1)
        let midC = CGColor(red: clampC(colors.base.0 * 1.07), green: clampC(colors.base.1 * 1.06), blue: clampC(colors.base.2 * 1.04), alpha: 1)
        let edgeC = CGColor(red: clampC(colors.edge.0), green: clampC(colors.edge.1), blue: clampC(colors.edge.2), alpha: 1)

        if let grad = CGGradient(colorsSpace: cs, colors: [edgeC, baseC, midC, baseC, edgeC] as CFArray, locations: [0.0, 0.22, 0.46, 0.78, 1.0]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: w, y: 0), options: [])
        }

        // Invecchiamento naturale verticale (polvere in alto, usura in basso)
        let wearColors = [
            CGColor(red: 0.08, green: 0.05, blue: 0.03, alpha: 0.34),
            CGColor(red: 0.08, green: 0.05, blue: 0.03, alpha: 0.0),
            CGColor(red: 0.08, green: 0.05, blue: 0.03, alpha: 0.0),
            CGColor(red: 0.08, green: 0.05, blue: 0.03, alpha: 0.28)
        ] as CFArray
        if let vGrad = CGGradient(colorsSpace: cs, colors: wearColors, locations: [0.0, 0.14, 0.84, 1.0]) {
            ctx.drawLinearGradient(vGrad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: h), options: [])
        }

        // Macchie organiche (foxing) e grana del cuoio
        for _ in 0..<46 {
            let bx = CGFloat(rng.nextUnit()) * CGFloat(w)
            let by = CGFloat(rng.nextUnit()) * CGFloat(h)
            let rx = CGFloat(rng.nextRange(8...42))
            let ry = CGFloat(rng.nextRange(8...48))
            let isDark = rng.nextUnit() > 0.30
            let alpha = CGFloat(rng.nextRange(0.018...0.055))
            ctx.setFillColor(
                isDark
                    ? CGColor(red: 0.16, green: 0.10, blue: 0.05, alpha: alpha)
                    : CGColor(red: 0.90, green: 0.84, blue: 0.72, alpha: alpha * 0.75)
            )
            ctx.fillEllipse(in: CGRect(x: bx - rx * 0.5, y: by - ry * 0.5, width: rx, height: ry))
        }

        for _ in 0..<1100 {
            let x = CGFloat(rng.nextUnit()) * CGFloat(w)
            let y = CGFloat(rng.nextUnit()) * CGFloat(h)
            let r = CGFloat(rng.nextRange(0.7...2.6))
            let dark = rng.nextUnit() > 0.35
            ctx.setFillColor(
                dark
                    ? CGColor(red: 0.07, green: 0.04, blue: 0.02, alpha: rng.nextRange(0.04...0.13))
                    : CGColor(red: 0.92, green: 0.85, blue: 0.70, alpha: rng.nextRange(0.02...0.06))
            )
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
        }

        for _ in 0..<34 {
            let x = CGFloat(rng.nextUnit()) * CGFloat(w)
            let y = CGFloat(rng.nextUnit()) * CGFloat(h)
            let len = CGFloat(rng.nextRange(12...46))
            ctx.setStrokeColor(CGColor(red: 0.86, green: 0.76, blue: 0.60, alpha: rng.nextRange(0.04...0.09)))
            ctx.setLineWidth(CGFloat(rng.nextRange(0.6...1.3)))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addLine(to: CGPoint(x: x + CGFloat(rng.nextRange(-10...10)), y: y + len))
            ctx.strokePath()
        }

        let gold = CGColor(red: colors.ink.0, green: colors.ink.1, blue: colors.ink.2, alpha: isCurrent ? 0.98 : 0.92)
        let goldSoft = CGColor(red: colors.ink.0 * 0.85, green: colors.ink.1 * 0.82, blue: colors.ink.2 * 0.75, alpha: 0.68)
        let bandYs: [CGFloat] = [148, 344, 540, 736, 902]

        for by in bandYs {
            ctx.setFillColor(CGColor(red: 0.04, green: 0.02, blue: 0.01, alpha: 0.38))
            ctx.fill(CGRect(x: 0, y: by - 14, width: CGFloat(w), height: 28))
            ctx.setFillColor(goldSoft)
            ctx.fill(CGRect(x: 10, y: by - 17, width: CGFloat(w - 20), height: 2.5))
            ctx.fill(CGRect(x: 10, y: by + 15, width: CGFloat(w - 20), height: 2.5))
        }

        for panelY in [CGFloat(246), 442] {
            drawToolingOrnament(centerY: panelY, width: CGFloat(w), context: ctx, color: goldSoft, style: style)
        }

        ctx.setFillColor(goldSoft)
        ctx.fill(CGRect(x: 14, y: 40, width: CGFloat(w - 28), height: 3))
        ctx.fill(CGRect(x: 14, y: 52, width: CGFloat(w - 28), height: 2))

        drawCenteredText(
            shelfmark,
            in: CGRect(x: 24, y: 72, width: CGFloat(w - 48), height: 54),
            context: ctx,
            fontName: "Georgia",
            fontSize: 30,
            color: style == .vellum
                ? CGColor(red: 0.24, green: 0.17, blue: 0.11, alpha: 0.78)
                : goldSoft
        )

        // Tassello in pelle scura/cremisi con titolo su più righe
        let labelRect = CGRect(x: 16, y: 576, width: CGFloat(w - 32), height: 140)
        ctx.setFillColor(
            CGColor(
                red: colors.label.0,
                green: colors.label.1,
                blue: colors.label.2,
                alpha: 0.96
            )
        )
        ctx.fill(labelRect)

        ctx.setStrokeColor(gold)
        ctx.setLineWidth(3.0)
        ctx.stroke(labelRect.insetBy(dx: 5, dy: 5))
        ctx.setStrokeColor(goldSoft)
        ctx.setLineWidth(1.5)
        ctx.stroke(labelRect.insetBy(dx: 11, dy: 11))

        let lines = wrapTitleLines(title.uppercased(), maxCharsPerLine: 13, maxLines: 3)
        let fontSize: CGFloat = lines.count >= 3 ? 23 : (lines.count == 2 ? 26 : 30)
        let lineHeight = fontSize * 1.18
        let totalTextH = CGFloat(lines.count) * lineHeight
        let startY = labelRect.midY + totalTextH * 0.5 - lineHeight * 0.85

        for (idx, lineText) in lines.enumerated() {
            let y = startY - CGFloat(idx) * lineHeight
            drawCenteredText(
                lineText,
                in: CGRect(x: labelRect.minX + 14, y: y, width: labelRect.width - 28, height: lineHeight),
                context: ctx,
                fontName: "Georgia",
                fontSize: fontSize,
                color: gold
            )
        }

        if isCurrent {
            ctx.setStrokeColor(CGColor(red: 0.96, green: 0.82, blue: 0.48, alpha: 0.65))
            ctx.setLineWidth(5)
            ctx.stroke(CGRect(x: 6, y: 12, width: CGFloat(w - 12), height: CGFloat(h - 24)))
        }

        return ctx.makeImage()
    }

    /// Targhetta incisa in ottone anticato applicata sul bordo frontale di ogni mensola.
    static func makeBrassPlaqueTexture(title: String, count: Int) -> CGImage? {
        let w = 640
        let h = 104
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

        // Ottone spazzolato caldo con leggera patina sui bordi
        let brassColors = [
            CGColor(red: 0.38, green: 0.27, blue: 0.14, alpha: 1.0),
            CGColor(red: 0.66, green: 0.50, blue: 0.26, alpha: 1.0),
            CGColor(red: 0.74, green: 0.57, blue: 0.30, alpha: 1.0),
            CGColor(red: 0.58, green: 0.43, blue: 0.21, alpha: 1.0),
            CGColor(red: 0.34, green: 0.24, blue: 0.12, alpha: 1.0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: brassColors, locations: [0.0, 0.22, 0.5, 0.78, 1.0]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: w, y: 0), options: [])
        }

        // Spazzolatura orizzontale sottile
        var rng = SeededGenerator(seed: UInt64(abs(title.hashValue) &+ 77))
        for _ in 0..<90 {
            let y = CGFloat(rng.nextUnit()) * CGFloat(h)
            let dark = rng.nextUnit() > 0.45
            ctx.setStrokeColor(
                dark
                    ? CGColor(red: 0.18, green: 0.12, blue: 0.05, alpha: 0.08)
                    : CGColor(red: 0.96, green: 0.85, blue: 0.56, alpha: 0.07)
            )
            ctx.setLineWidth(1.0)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: CGFloat(w), y: y))
            ctx.strokePath()
        }

        // Filetto inciso perimetrale
        let border = CGRect(x: 6, y: 6, width: w - 12, height: h - 12)
        ctx.setStrokeColor(CGColor(red: 0.20, green: 0.13, blue: 0.06, alpha: 0.72))
        ctx.setLineWidth(2.4)
        ctx.stroke(border)

        // Quattro ribattini d'ottone agli angoli
        let rivetPositions: [CGPoint] = [
            CGPoint(x: 22, y: 22), CGPoint(x: w - 22, y: 22),
            CGPoint(x: 22, y: h - 22), CGPoint(x: w - 22, y: h - 22)
        ]
        for pt in rivetPositions {
            ctx.setFillColor(CGColor(red: 0.22, green: 0.15, blue: 0.06, alpha: 0.85))
            ctx.fillEllipse(in: CGRect(x: pt.x - 5.5, y: pt.y - 5.5, width: 11, height: 11))
            ctx.setFillColor(CGColor(red: 0.86, green: 0.70, blue: 0.38, alpha: 0.70))
            ctx.fillEllipse(in: CGRect(x: pt.x - 3.0, y: pt.y - 2.0, width: 5, height: 5))
        }

        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let upperTitle = (trimmed.isEmpty ? "SCAFFALE" : trimmed).uppercased()
        let displayTitle = upperTitle.count > 26 ? String(upperTitle.prefix(25)) + "…" : upperTitle
        let subtitle = count == 0 ? "VUOTO" : (count == 1 ? "1 VOLUME" : "\(count) VOLUMI")

        // Ombra leggera incisa + testo scuro
        let inkDark = CGColor(red: 0.13, green: 0.08, blue: 0.03, alpha: 0.92)
        let inkLight = CGColor(red: 0.95, green: 0.82, blue: 0.50, alpha: 0.35)

        drawCenteredText(
            displayTitle,
            in: CGRect(x: 42, y: 40, width: CGFloat(w - 84), height: 42),
            context: ctx,
            fontName: "Georgia",
            fontSize: displayTitle.count > 18 ? 24 : 28,
            color: inkLight
        )
        drawCenteredText(
            displayTitle,
            in: CGRect(x: 42, y: 42, width: CGFloat(w - 84), height: 42),
            context: ctx,
            fontName: "Georgia",
            fontSize: displayTitle.count > 18 ? 24 : 28,
            color: inkDark
        )
        drawCenteredText(
            subtitle,
            in: CGRect(x: 42, y: 12, width: CGFloat(w - 84), height: 26),
            context: ctx,
            fontName: "Georgia-Italic",
            fontSize: 16,
            color: CGColor(red: 0.22, green: 0.14, blue: 0.06, alpha: 0.82)
        )

        return ctx.makeImage()
    }

    static let sharedWalnutTexture: CGImage? = makeWalnutTexture()
    static let sharedBackPanelTexture: CGImage? = makeBackPanelTexture()

    /// Texture in legno di noce scuro a pannelli verticali per lo schienale incassato.
    static func makeBackPanelTexture(width: Int = 512, height: Int = 512) -> CGImage? {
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

        ctx.setFillColor(CGColor(red: 0.120, green: 0.080, blue: 0.052, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        var rng = SeededGenerator(seed: 0x3A91_4F2D)
        let plankCount = 5
        let plankW = CGFloat(width) / CGFloat(plankCount)
        for p in 0..<plankCount {
            let x0 = CGFloat(p) * plankW
            let shade = CGFloat(rng.nextRange(-0.008...0.008))
            ctx.setFillColor(CGColor(red: 0.120 + shade, green: 0.080 + shade * 0.7, blue: 0.052 + shade * 0.5, alpha: 1.0))
            ctx.fill(CGRect(x: x0, y: 0, width: plankW, height: CGFloat(height)))

            // Fuga verticale morbida tra le pannellature larghe in noce
            ctx.setFillColor(CGColor(red: 0.03, green: 0.018, blue: 0.012, alpha: 0.34))
            ctx.fill(CGRect(x: x0, y: 0, width: 1.8, height: CGFloat(height)))
            ctx.setFillColor(CGColor(red: 0.24, green: 0.16, blue: 0.10, alpha: 0.10))
            ctx.fill(CGRect(x: x0 + 1.8, y: 0, width: 1.2, height: CGFloat(height)))
        }

        for i in 0..<96 {
            let x = CGFloat(i) / 96.0 * CGFloat(width)
            let dark = rng.nextUnit() > 0.32
            let alpha = rng.nextRange(0.04...0.12)
            ctx.setStrokeColor(
                dark
                    ? CGColor(red: 0.04, green: 0.022, blue: 0.012, alpha: alpha)
                    : CGColor(red: 0.28, green: 0.18, blue: 0.11, alpha: alpha * 0.65)
            )
            ctx.setLineWidth(CGFloat(rng.nextRange(0.7...2.2)))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addCurve(
                to: CGPoint(x: x + CGFloat(rng.nextRange(-4...4)), y: CGFloat(height)),
                control1: CGPoint(x: x + CGFloat(rng.nextRange(-7...7)), y: CGFloat(height) * 0.33),
                control2: CGPoint(x: x + CGFloat(rng.nextRange(-7...7)), y: CGFloat(height) * 0.66)
            )
            ctx.strokePath()
        }

        return ctx.makeImage()
    }

    /// Texture in legno di noce antico con tavole e venature per mensole e spalle.
    static func makeWalnutTexture(width: Int = 512, height: Int = 256) -> CGImage? {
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

        ctx.setFillColor(CGColor(red: 0.28, green: 0.175, blue: 0.105, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        var rng = SeededGenerator(seed: 0x8F41_22AB)
        for i in 0..<72 {
            let y = CGFloat(i) / 72.0 * CGFloat(height)
            let dark = rng.nextUnit() > 0.28
            let alpha = rng.nextRange(0.06...0.20)
            ctx.setStrokeColor(
                dark
                    ? CGColor(red: 0.08, green: 0.04, blue: 0.02, alpha: alpha)
                    : CGColor(red: 0.56, green: 0.37, blue: 0.22, alpha: alpha * 0.55)
            )
            ctx.setLineWidth(CGFloat(rng.nextRange(0.8...3.6)))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addCurve(
                to: CGPoint(x: CGFloat(width), y: y + CGFloat(rng.nextRange(-5...5))),
                control1: CGPoint(x: CGFloat(width) * 0.33, y: y + CGFloat(rng.nextRange(-8...8))),
                control2: CGPoint(x: CGFloat(width) * 0.66, y: y + CGFloat(rng.nextRange(-8...8)))
            )
            ctx.strokePath()
        }

        return ctx.makeImage()
    }

    private static func drawToolingOrnament(
        centerY: CGFloat,
        width: CGFloat,
        context ctx: CGContext,
        color: CGColor,
        style: AntiqueBindingStyle
    ) {
        if style == .vellum { return }
        ctx.saveGState()
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineWidth(2.0)

        let box = CGRect(x: 34, y: centerY - 56, width: width - 68, height: 112)
        ctx.stroke(box)
        ctx.stroke(box.insetBy(dx: 8, dy: 8))

        let cx = width * 0.5
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx, y: centerY + 26))
        ctx.addLine(to: CGPoint(x: cx + 22, y: centerY))
        ctx.addLine(to: CGPoint(x: cx, y: centerY - 26))
        ctx.addLine(to: CGPoint(x: cx - 22, y: centerY))
        ctx.closePath()
        ctx.strokePath()

        ctx.fillEllipse(in: CGRect(x: cx - 6, y: centerY - 6, width: 12, height: 12))
        ctx.restoreGState()
    }

    private static func wrapTitleLines(_ text: String, maxCharsPerLine: Int, maxLines: Int) -> [String] {
        let words = text.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return ["LIBER"] }

        var lines: [String] = []
        var current = ""

        for word in words {
            if current.isEmpty {
                current = word.count > maxCharsPerLine ? String(word.prefix(maxCharsPerLine - 1)) + "…" : word
            } else if current.count + 1 + word.count <= maxCharsPerLine {
                current += " " + word
            } else {
                lines.append(current)
                if lines.count == maxLines - 1 {
                    current = word.count > maxCharsPerLine ? String(word.prefix(maxCharsPerLine - 1)) + "…" : word
                    break
                }
                current = word.count > maxCharsPerLine ? String(word.prefix(maxCharsPerLine - 1)) + "…" : word
            }
        }
        if !current.isEmpty && lines.count < maxLines {
            lines.append(current)
        }
        return lines
    }

    private static func drawCenteredText(
        _ string: String,
        in rect: CGRect,
        context: CGContext,
        fontName: String,
        fontSize: CGFloat,
        color: CGColor
    ) {
        let font = CTFontCreateWithName(fontName as CFString, fontSize, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(rawValue: kCTFontAttributeName as String): font,
            NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String): color
        ]
        let attrStr = NSAttributedString(string: string, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
        let drawX = rect.midX - bounds.width * 0.5
        let drawY = rect.midY - bounds.height * 0.34
        context.textPosition = CGPoint(x: drawX, y: drawY)
        CTLineDraw(line, context)
    }
}

// MARK: - Lock-Protected Render Thread Bridge (Zero Main-Thread SCNTransaction Deadlock)

private final class LibraryRenderBridge: @unchecked Sendable {
    private let lock = NSLock()
    var baseCameraPos = SIMD3<Double>(-0.22, 0.96, 10.6)
    var lookTargetYOffset: Double = 0.86
    var targetParallax = SIMD2<Double>(0, 0)
    var currentParallax = SIMD2<Double>(0, 0)
    var targetScrollY: Double = 0.0
    var currentScrollY: Double = 0.0
    var isLampLit: Bool = true
    nonisolated(unsafe) var cameraNode: SCNNode?
    nonisolated(unsafe) var keyLightNode: SCNNode?

    func setTargets(parallax: SIMD2<Double>? = nil, scrollY: Double? = nil, lampLit: Bool? = nil) {
        lock.lock()
        if let parallax { targetParallax = parallax }
        if let scrollY { targetScrollY = scrollY }
        if let lampLit { isLampLit = lampLit }
        lock.unlock()
    }

    func stepOnRenderThread(at time: TimeInterval) {
        lock.lock()
        let dp = targetParallax - currentParallax
        let ds = targetScrollY - currentScrollY
        let cameraMoved = abs(dp.x) > 0.0004 || abs(dp.y) > 0.0004 || abs(ds) > 0.0004
        if cameraMoved {
            currentParallax += dp * 0.10
            currentScrollY += ds * 0.14
        }
        let camPos = baseCameraPos
        let lookY = lookTargetYOffset
        let curP = currentParallax
        let curS = currentScrollY
        let lit = isLampLit
        let camNode = cameraNode
        let keyNode = keyLightNode
        lock.unlock()

        // Mutazioni dirette sul render thread SceneKit: zero DispatchQueue.main.async e zero __psynch_rw_wrlock!
        if cameraMoved, let camNode, let keyNode {
            camNode.position = SCNVector3(
                camPos.x + curP.x,
                camPos.y + curP.y + curS,
                camPos.z
            )
            camNode.look(
                at: SCNVector3(
                    curP.x * 0.25,
                    lookY + curP.y * 0.18 + curS,
                    0.0
                )
            )
            keyNode.position = SCNVector3(4.2, 3.2 + curS, 6.2)
            keyNode.look(at: SCNVector3(-0.2, 0.7 + curS, 0.0))
        }

        if lit, let keyNode {
            let flicker = 0.97 + 0.02 * sin(time * 5.6) + 0.01 * sin(time * 11.4 + 0.8)
            keyNode.light?.intensity = CGFloat(460.0 * flicker)
        }
    }
}

// MARK: - Eye-Level POV Real-Only 3D Library Controller

@MainActor
final class Library3DSceneController: NSObject, SCNSceneRendererDelegate {
    let scene = SCNScene()
    private let renderBridge = LibraryRenderBridge()

    private weak var scnView: SCNView?
    private let shelvesRoot = SCNNode()
    private let architectureContainer = SCNNode()
    private let booksContainer = SCNNode()
    private let cameraNode = SCNNode()
    private let keyLightNode = SCNNode()
    private let rakingLightNode = SCNNode()
    private let ambientLightNode = SCNNode()

    private let walnutTex = LibraryTextureBuilder.sharedWalnutTexture
    private let backPanelTex = LibraryTextureBuilder.sharedBackPanelTexture
    private let pageEdgeTex = BookPageTextureBuilder.sharedEdgeTexture

    private struct ShelfBookItem {
        let entry: LibraryEntry
        let shelfID: String
        let nodeName: String
        let node: SCNNode
        let thickness: Double
        let coverWidth: Double
        let height: Double
        let floorY: Double
        var restingZ: Float
    }

    private var itemsByNodeName: [String: ShelfBookItem] = [:]
    private var itemsByShelfID: [String: [ShelfBookItem]] = [:]
    private var focusedEntryIDByShelf: [String: String] = [:]
    private var hoveredNodeName: String?
    private var lastSignature: String = ""
    private var lastIsLampLit: Bool = true
    private var isLampLit: Bool = true

    // Ottica fotografica teleobiettivo (FOV 19°, stile 100mm da studio come Folio): zero distorsione da "cubo 3D"!
    private var baseCameraPos = SIMD3<Double>(-0.22, 0.96, 10.6)
    private var lookTargetYOffset: Double = 0.86
    private var targetParallax = SIMD2<Double>(0, 0)
    private var currentParallax = SIMD2<Double>(0, 0)

    // Scroll verticale morbido quando esistono 2 o più scaffali
    private var shelfCount: Int = 1
    private var targetScrollY: Double = 0.0
    private var currentScrollY: Double = 0.0

    var fileURLProvider: ((LibraryEntry) -> URL)?
    var onHoverEntry: ((LibraryEntry?) -> Void)?
    var onSelectBook: ((LibraryEntry) -> Void)?
    var onToggleLamp: (() -> Void)?

    // Geometria architettonica dello scaffale in noce (mensola profonda per accogliere il libro frontale)
    private let shelfSpanWidth: Double = 18.0
    private let shelfDepth: Double = 1.65
    private let shelfThickness: Double = 0.16
    private let rowSpacing: Double = 2.38

    override init() {
        super.init()
        setupScene()
        renderBridge.cameraNode = cameraNode
        renderBridge.keyLightNode = keyLightNode
        renderBridge.setTargets(parallax: targetParallax, scrollY: targetScrollY, lampLit: isLampLit)
    }

    func attach(to view: SCNView) {
        self.scnView = view
        view.scene = scene
        view.pointOfView = cameraNode
        view.delegate = self
        view.rendersContinuously = true
        view.preferredFramesPerSecond = 60
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false
        view.isPlaying = true
        view.backgroundColor = platformColor(r: 0.09, g: 0.068, b: 0.052, a: 1.0)
    }

    func pauseForTransition() {
        scnView?.isPlaying = false
        scnView?.rendersContinuously = false
    }

    func sync(
        shelves: [LibraryShelf],
        entries: [LibraryEntry],
        currentDocumentKey: String?,
        isLampLit: Bool
    ) {
        self.isLampLit = isLampLit

        if lastIsLampLit != isLampLit {
            lastIsLampLit = isLampLit
            updateLighting(animated: true)
        }

        let effectiveShelves = shelves.isEmpty ? [LibraryShelf.defaultShelf] : shelves
        let shelfSig = effectiveShelves.map { "\($0.id)|\($0.name)" }.joined(separator: ",")
        let entrySig = entries.map {
            "\($0.id)|\($0.shelfID)|\($0.title)|\($0.pageCount)|\($0.coverColorIndex)|\($0.bookmarks.count)|\(currentDocumentKey == $0.id)"
        }.joined(separator: ";")
        let signature = "\(shelfSig)#\(entrySig)"

        if signature != lastSignature {
            lastSignature = signature
            shelfCount = effectiveShelves.count
            clampScrollTarget()
            rebuildLibrary(shelves: effectiveShelves, entries: entries, currentDocumentKey: currentDocumentKey)
        }
    }

    // MARK: - Scene Setup

    private func setupScene() {
        scene.background.contents = platformColor(r: 0.09, g: 0.068, b: 0.052, a: 1.0)
        scene.lightingEnvironment.contents = ScriptoriumMaterials.environmentMap
        scene.lightingEnvironment.intensity = isLampLit ? 0.22 : 0.09
        scene.rootNode.addChildNode(shelvesRoot)
        shelvesRoot.addChildNode(architectureContainer)
        shelvesRoot.addChildNode(booksContainer)

        let camera = SCNCamera()
        camera.fieldOfView = 19
        camera.zNear = 0.5
        camera.zFar = 45
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.exposureOffset = -0.02
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(baseCameraPos.x, baseCameraPos.y, baseCameraPos.z)
        cameraNode.look(at: SCNVector3(0.0, lookTargetYOffset, 0.0))
        scene.rootNode.addChildNode(cameraNode)

        // Luce calda morbida da destra-alto (stile lampada a olio da studio, proietta ombre naturali a sinistra!)
        let keyLight = SCNLight()
        keyLight.type = .spot
        keyLight.color = platformColor(r: 1.0, g: 0.91, b: 0.76, a: 1.0)
        keyLight.intensity = 460
        keyLight.spotInnerAngle = 44
        keyLight.spotOuterAngle = 98
        keyLight.castsShadow = true
        keyLight.shadowMode = .forward
        keyLight.shadowMapSize = CGSize(width: 1024, height: 1024)
        keyLight.shadowRadius = 4.2
        keyLight.shadowColor = platformColor(r: 0.04, g: 0.025, b: 0.015, a: 0.46)
        keyLightNode.light = keyLight
        keyLightNode.position = SCNVector3(4.2, 3.2, 6.2)
        keyLightNode.look(at: SCNVector3(-0.2, 0.7, 0.0))
        scene.rootNode.addChildNode(keyLightNode)

        // Riempimento morbido da sinistra (luce finestra soffusa dello scriptorium)
        let raking = SCNLight()
        raking.type = .directional
        raking.color = platformColor(r: 0.96, g: 0.90, b: 0.80, a: 1.0)
        raking.intensity = 120
        rakingLightNode.light = raking
        rakingLightNode.position = SCNVector3(-4.5, 2.0, 4.0)
        rakingLightNode.look(at: SCNVector3(0, 0.6, 0))
        scene.rootNode.addChildNode(rakingLightNode)

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = platformColor(r: 0.92, g: 0.85, b: 0.74, a: 1.0)
        ambient.intensity = 105
        ambientLightNode.light = ambient
        scene.rootNode.addChildNode(ambientLightNode)

        updateLighting(animated: false)
    }

    // MARK: - Build Real Shelves Only

    private func rebuildLibrary(
        shelves: [LibraryShelf],
        entries: [LibraryEntry],
        currentDocumentKey: String?
    ) {
        architectureContainer.childNodes.forEach { $0.removeFromParentNode() }
        booksContainer.childNodes.forEach { $0.removeFromParentNode() }
        itemsByNodeName.removeAll()
        itemsByShelfID.removeAll()
        hoveredNodeName = nil

        let woodMat = SCNMaterial()
        woodMat.lightingModel = .physicallyBased
        woodMat.diffuse.contents = walnutTex ?? platformColor(r: 0.28, g: 0.175, b: 0.105, a: 1.0)
        woodMat.normal.contents = ScriptoriumMaterials.walnutNormalMap
        woodMat.normal.intensity = 0.32
        woodMat.roughness.contents = ScriptoriumMaterials.walnutRoughnessMap
        woodMat.metalness.contents = 0.0
        woodMat.normal.wrapS = .repeat; woodMat.normal.wrapT = .repeat
        woodMat.roughness.wrapS = .repeat; woodMat.roughness.wrapT = .repeat

        let backMat = SCNMaterial()
        backMat.lightingModel = .physicallyBased
        backMat.diffuse.contents = backPanelTex ?? platformColor(r: 0.12, g: 0.085, b: 0.06, a: 1.0)
        backMat.diffuse.wrapS = .repeat
        backMat.diffuse.wrapT = .repeat
        backMat.diffuse.contentsTransform = SCNMatrix4MakeScale(4.5, 2.5, 1.0)
        backMat.normal.contents = ScriptoriumMaterials.walnutNormalMap
        backMat.normal.intensity = 0.22
        backMat.normal.wrapS = .repeat; backMat.normal.wrapT = .repeat
        backMat.roughness.contents = 0.88
        backMat.metalness.contents = 0.0

        let validShelfIDs = Set(shelves.map(\.id))

        // Fondo continuo in noce caldo dietro tutti gli scaffali reali
        let totalBackHeight = max(14.0, Double(shelves.count + 2) * rowSpacing)
        let backCenterY = -Double(max(0, shelves.count - 1)) * rowSpacing * 0.5
        let backGeo = SCNBox(width: shelfSpanWidth, height: totalBackHeight, length: 0.08, chamferRadius: 0)
        backGeo.materials = [backMat]
        let backNode = SCNNode(geometry: backGeo)
        backNode.position = SCNVector3(0, backCenterY, -shelfDepth * 0.54)
        architectureContainer.addChildNode(backNode)

        // Mensola superiore di chiusura solo quando ci sono 2+ scaffali (con 1 scaffale lascia aria pulita da studio!)
        if shelves.count > 1 {
            let topPlankGeo = SCNBox(width: shelfSpanWidth, height: shelfThickness, length: shelfDepth, chamferRadius: 0.022)
            topPlankGeo.materials = [woodMat]
            let topPlank = SCNNode(geometry: topPlankGeo)
            topPlank.position = SCNVector3(0, rowSpacing, 0.0)
            topPlank.castsShadow = true
            architectureContainer.addChildNode(topPlank)
        }

        for (shelfIndex, shelf) in shelves.enumerated() {
            let plankY = -Double(shelfIndex) * rowSpacing
            let floorY = plankY + shelfThickness * 0.5

            // Mensola in noce massello con bordo smussato morbido
            let plankGeo = SCNBox(
                width: shelfSpanWidth,
                height: shelfThickness,
                length: shelfDepth,
                chamferRadius: 0.022
            )
            plankGeo.materials = [woodMat]
            let plank = SCNNode(geometry: plankGeo)
            plank.position = SCNVector3(0, plankY, 0.0)
            plank.castsShadow = true
            architectureContainer.addChildNode(plank)

            let shelfEntries = entries.filter { entry in
                if entry.shelfID == shelf.id { return true }
                return shelf.id == LibraryShelf.defaultID && !validShelfIDs.contains(entry.shelfID)
            }

            addBrassPlaque(title: shelf.name, bookCount: shelfEntries.count, plankY: plankY)
            guard !shelfEntries.isEmpty else { continue }

            // Determina il libro frontale (face-out) per questo scaffale
            if let existingFocus = focusedEntryIDByShelf[shelf.id],
               shelfEntries.contains(where: { $0.id == existingFocus }) {
                // mantiene il focus scelto dall'utente
            } else if let cur = currentDocumentKey, shelfEntries.contains(where: { $0.id == cur }) {
                focusedEntryIDByShelf[shelf.id] = cur
            } else {
                focusedEntryIDByShelf[shelf.id] = shelfEntries.first?.id
            }

            var shelfItems: [ShelfBookItem] = []
            for (idx, entry) in shelfEntries.enumerated() {
                let hash = entry.id.utf8.reduce(0) { $0 &+ Int($1) }
                let thickness = 0.22 + min(max(Double(entry.pageCount) / 480.0, 0.0), 1.0) * 0.16
                let bookHeight = 1.68 + Double(abs(hash) % 10) * 0.012
                let coverInfo = fileURLProvider.flatMap { BookPageTextureBuilder.cachedRealCoverInfo(forKey: entry.id, fileURL: $0(entry)) }
                let coverAspect = coverInfo?.aspect ?? 0.68
                let coverWidth = bookHeight * coverAspect

                let isCurrent = (entry.id == currentDocumentKey)
                let nodeName = "book_\(entry.id)"
                let bStyle = LibraryTextureBuilder.style(for: entry.coverColorIndex)

                let node = buildBookNode(
                    name: nodeName,
                    entry: entry,
                    shelfmark: romanNumeral(for: idx + 1),
                    style: bStyle,
                    thickness: thickness,
                    height: bookHeight,
                    coverWidth: coverWidth,
                    realCover: coverInfo?.image,
                    isCurrent: isCurrent,
                    hasRibbon: isCurrent || !entry.bookmarks.isEmpty,
                    seed: UInt64(abs(hash) &+ 99)
                )
                booksContainer.addChildNode(node)

                let item = ShelfBookItem(
                    entry: entry,
                    shelfID: shelf.id,
                    nodeName: nodeName,
                    node: node,
                    thickness: thickness,
                    coverWidth: coverWidth,
                    height: bookHeight,
                    floorY: floorY,
                    restingZ: 0.0
                )
                shelfItems.append(item)
            }

            itemsByShelfID[shelf.id] = shelfItems
            layoutShelf(shelfID: shelf.id, animated: false)
        }

        // Mostra nella targhetta inferiore il volume attualmente frontale sullo scaffale principale (asincrono per non mutare @State durante updateNSView)
        if let firstShelf = shelves.first,
           let focusedID = focusedEntryIDByShelf[firstShelf.id],
           let focusedItem = itemsByShelfID[firstShelf.id]?.first(where: { $0.entry.id == focusedID }) {
            let entryToReport = focusedItem.entry
            DispatchQueue.main.async { [weak self] in
                self?.onHoverEntry?(entryToReport)
            }
        }
    }

    /// Dispongo i volumi sulla mensola come su `proclus381/folio`:
    /// il libro selezionato sta **di faccia (`yaw = -π/2`)** leggermente avanzato con la sua vera copertina PDF,
    /// mentre i compagni gli stanno accanto di dorso (`yaw = 0`), scorrendo fluidamente quando cambi selezione!
    private func layoutShelf(shelfID: String, animated: Bool) {
        guard var items = itemsByShelfID[shelfID], !items.isEmpty else { return }
        let focusedID = focusedEntryIDByShelf[shelfID] ?? items[0].entry.id
        let spineGap = 0.028
        let faceGap = 0.08

        var widths: [Double] = []
        for item in items {
            let isFace = (item.entry.id == focusedID)
            widths.append(isFace ? item.coverWidth : item.thickness)
        }

        var totalWidth = widths.reduce(0, +)
        for i in 0..<(items.count - 1) {
            let eitherFace = (items[i].entry.id == focusedID) || (items[i + 1].entry.id == focusedID)
            totalWidth += eitherFace ? faceGap : spineGap
        }

        var cursorX = -totalWidth * 0.5

        if animated {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.42
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        }

        for i in 0..<items.count {
            let isFace = (items[i].entry.id == focusedID)
            let slotW = widths[i]
            let xCenter = cursorX + slotW * 0.5
            let restZ: Float = isFace ? 0.34 : -0.06
            let yaw: Float = isFace ? -Float.pi * 0.5 : 0.0

            items[i].restingZ = restZ
            items[i].node.position = SCNVector3(xCenter, items[i].floorY + items[i].height * 0.5, Double(restZ))
            items[i].node.eulerAngles = SCNVector3(0, yaw, 0)
            itemsByNodeName[items[i].nodeName] = items[i]

            if i < items.count - 1 {
                let nextFace = (items[i + 1].entry.id == focusedID)
                cursorX += slotW + ((isFace || nextFace) ? faceGap : spineGap)
            }
        }

        if animated {
            SCNTransaction.commit()
        }
        itemsByShelfID[shelfID] = items
    }

    private func addBrassPlaque(title: String, bookCount: Int, plankY: Double) {
        let plaqueMat = SCNMaterial()
        if let maps = ScriptoriumMaterials.makeBrassPlaquePBRMaps(title: title, count: bookCount) {
            plaqueMat.lightingModel = .physicallyBased
            plaqueMat.diffuse.contents = maps.albedo
            plaqueMat.normal.contents = maps.normal
            plaqueMat.normal.intensity = 0.85
            plaqueMat.roughness.contents = maps.roughness
            plaqueMat.metalness.contents = maps.metalness
        } else {
            plaqueMat.lightingModel = .blinn
            plaqueMat.diffuse.contents = LibraryTextureBuilder.makeBrassPlaqueTexture(title: title, count: bookCount)
        }

        let edgeMat = SCNMaterial()
        edgeMat.lightingModel = .physicallyBased
        edgeMat.diffuse.contents = platformColor(r: 0.42, g: 0.30, b: 0.14, a: 1.0)
        edgeMat.roughness.contents = 0.38
        edgeMat.metalness.contents = 0.85

        let geo = SCNBox(width: 0.90, height: 0.132, length: 0.018, chamferRadius: 0.005)
        geo.materials = [plaqueMat, edgeMat, edgeMat, edgeMat, edgeMat, edgeMat]

        let plaque = SCNNode(geometry: geo)
        plaque.position = SCNVector3(0, plankY, shelfDepth * 0.5 + 0.009)
        architectureContainer.addChildNode(plaque)
    }

    private func buildBookNode(
        name: String,
        entry: LibraryEntry,
        shelfmark: String,
        style: AntiqueBindingStyle,
        thickness: Double,
        height: Double,
        coverWidth: Double,
        realCover: CGImage?,
        isCurrent: Bool,
        hasRibbon: Bool,
        seed: UInt64
    ) -> SCNNode {
        let palette = LibraryTextureBuilder.bindingColors(for: style)

        let sideMat = SCNMaterial()
        sideMat.lightingModel = .physicallyBased
        sideMat.diffuse.contents = platformColor(r: palette.edge.0, g: palette.edge.1, b: palette.edge.2, a: 1.0)
        sideMat.normal.contents = ScriptoriumMaterials.leatherNormalMap
        sideMat.normal.intensity = style == .vellum ? 0.14 : 0.22
        sideMat.roughness.contents = style == .vellum ? 0.84 : 0.72
        sideMat.metalness.contents = 0.0

        let spineMat = SCNMaterial()
        if let maps = ScriptoriumMaterials.makeSpinePBRMaps(
            title: entry.title,
            shelfmark: shelfmark,
            style: style,
            seedValue: seed,
            isCurrent: isCurrent
        ) {
            spineMat.lightingModel = .physicallyBased
            spineMat.diffuse.contents = maps.albedo
            spineMat.normal.contents = maps.normal
            spineMat.normal.intensity = 0.28
            spineMat.roughness.contents = maps.roughness
            spineMat.metalness.contents = maps.metalness
        } else {
            spineMat.lightingModel = .lambert
            spineMat.diffuse.contents = sideMat.diffuse.contents
        }

        let edgeMat = SCNMaterial()
        edgeMat.lightingModel = .lambert
        edgeMat.diffuse.contents = pageEdgeTex ?? platformColor(r: 0.84, g: 0.78, b: 0.67, a: 1.0)

        // Materiale [3] = piatto anteriore (+X): vera copertina PDF stampata fedele, o rilegatura antica di fallback!
        let frontCoverMat = SCNMaterial()
        if let realCover {
            frontCoverMat.lightingModel = .lambert
            frontCoverMat.diffuse.contents = realCover
            frontCoverMat.diffuse.minificationFilter = .linear
            frontCoverMat.diffuse.magnificationFilter = .linear
            frontCoverMat.normal.contents = ScriptoriumMaterials.coverPaperNormalMap
            frontCoverMat.normal.intensity = 0.28
        } else if let maps = ScriptoriumMaterials.makeFrontCoverPBRMaps(title: entry.title, style: style) {
            frontCoverMat.lightingModel = .physicallyBased
            frontCoverMat.diffuse.contents = maps.albedo
            frontCoverMat.normal.contents = maps.normal
            frontCoverMat.normal.intensity = 0.26
            frontCoverMat.roughness.contents = maps.roughness
            frontCoverMat.metalness.contents = maps.metalness
        } else {
            frontCoverMat.lightingModel = .lambert
            frontCoverMat.diffuse.contents = sideMat.diffuse.contents
        }

        let geo = ScriptoriumMaterials.makeCurvedShelfBookGeometry(
            width: thickness,
            height: height,
            depth: coverWidth
        )
        geo.materials = [spineMat, sideMat, edgeMat, frontCoverMat]

        let node = SCNNode(geometry: geo)
        node.name = name
        node.castsShadow = true

        if hasRibbon {
            let ribMat = SCNMaterial()
            ribMat.lightingModel = .lambert
            ribMat.diffuse.contents = platformColor(r: 0.58, g: 0.10, b: 0.12, a: 1.0)
            let ribGeo = SCNBox(width: min(0.036, thickness * 0.20), height: 0.12, length: 0.008, chamferRadius: 0.002)
            ribGeo.materials = [ribMat]
            let ribNode = SCNNode(geometry: ribGeo)
            ribNode.name = name
            ribNode.position = SCNVector3(0, height * 0.5 + 0.02, coverWidth * 0.40)
            node.addChildNode(ribNode)
        }

        return node
    }

    private func updateLighting(animated: Bool) {
        renderBridge.setTargets(lampLit: isLampLit)
        if animated {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.35
        }
        scene.lightingEnvironment.intensity = isLampLit ? 0.22 : 0.09
        keyLightNode.light?.intensity = isLampLit ? 460 : 150
        rakingLightNode.light?.intensity = isLampLit ? 120 : 50
        ambientLightNode.light?.intensity = isLampLit ? 105 : 48
        if animated {
            SCNTransaction.commit()
        }
    }

    // MARK: - Vertical Scroll (Multiple Folder Shelves)

    private var minScrollY: Double {
        -Double(max(0, shelfCount - 1)) * rowSpacing
    }

    private func clampScrollTarget() {
        targetScrollY = min(max(targetScrollY, minScrollY), 0.0)
        renderBridge.setTargets(scrollY: targetScrollY)
    }

    func handleScroll(deltaY: Double) {
        guard shelfCount > 1 else { return }
        targetScrollY -= deltaY * 0.015
        clampScrollTarget()
    }

    // MARK: - Hover, Click (Focus Face-Out → Open) & Parallax

    func handleHover(at point: CGPoint, viewSize: CGSize) {
        if viewSize.width > 0, viewSize.height > 0 {
            let nx = Double(point.x / viewSize.width) - 0.5
            let ny = Double(point.y / viewSize.height) - 0.5
            targetParallax = SIMD2<Double>(nx * 0.42, ny * 0.16)
            renderBridge.setTargets(parallax: targetParallax)
        }

        guard let view = scnView else { return }
        let hits = view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
        let hitName = hits.first.flatMap { hit -> String? in
            if let name = hit.node.name, itemsByNodeName[name] != nil { return name }
            if let pName = hit.node.parent?.name, itemsByNodeName[pName] != nil { return pName }
            return nil
        }

        if hitName != hoveredNodeName {
            if let prev = hoveredNodeName, let prevItem = itemsByNodeName[prev] {
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.22
                let p = prevItem.node.position
                prevItem.node.position = SCNVector3(Double(p.x), Double(p.y), Double(prevItem.restingZ))
                SCNTransaction.commit()
            }

            hoveredNodeName = hitName
            if let next = hitName, let nextItem = itemsByNodeName[next] {
                let isAlreadyFaceOut = (focusedEntryIDByShelf[nextItem.shelfID] == nextItem.entry.id)
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.22
                // Un dorso sporge leggermente al passaggio del puntatore; il libro già frontale resta elegante e saldo
                let p = nextItem.node.position
                let nextZ = Double(nextItem.restingZ + (isAlreadyFaceOut ? 0.05 : 0.16))
                nextItem.node.position = SCNVector3(Double(p.x), Double(p.y), nextZ)
                SCNTransaction.commit()
                onHoverEntry?(nextItem.entry)
            } else {
                onHoverEntry?(nil)
            }
        }
    }

    func handleExit() {
        targetParallax = SIMD2<Double>(0, 0)
        renderBridge.setTargets(parallax: targetParallax)
        if let prev = hoveredNodeName, let prevItem = itemsByNodeName[prev] {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.22
            let p = prevItem.node.position
            prevItem.node.position = SCNVector3(Double(p.x), Double(p.y), Double(prevItem.restingZ))
            SCNTransaction.commit()
        }
        hoveredNodeName = nil
        onHoverEntry?(nil)
    }

    func handleClick(at point: CGPoint, clickCount: Int = 1) {
        guard let view = scnView else { return }
        let hits = view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
        guard let first = hits.first else { return }

        let hitName = (first.node.name.flatMap { itemsByNodeName[$0] != nil ? $0 : nil })
            ?? (first.node.parent?.name.flatMap { itemsByNodeName[$0] != nil ? $0 : nil })
        guard let hitName, let item = itemsByNodeName[hitName] else { return }

        let isFocused = (focusedEntryIDByShelf[item.shelfID] == item.entry.id)
        if isFocused || clickCount >= 2 {
            // Mette in pausa questo SCNView prima di passare al leggio -> 0 conflitto GPU, apertura istantanea!
            pauseForTransition()
            onSelectBook?(item.entry)
        } else {
            // Ruota dolcemente il dorso cliccato di faccia per mostrarne la copertina reale
            focusedEntryIDByShelf[item.shelfID] = item.entry.id
            hoveredNodeName = nil
            layoutShelf(shelfID: item.shelfID, animated: true)
            onHoverEntry?(item.entry)
        }
    }

    // MARK: - Living Camera & Subtle Flame Flicker

    nonisolated func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        renderBridge.stepOnRenderThread(at: time)
    }

    private func romanNumeral(for value: Int) -> String {
        let numerals: [(Int, String)] = [(10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")]
        var remaining = max(1, value)
        var out = ""
        for (n, s) in numerals {
            while remaining >= n {
                out += s
                remaining -= n
            }
        }
        return out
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

// MARK: - Multiplatform Representable

#if os(macOS)
final class InteractiveLibrarySCNView: SCNView {
    weak var controller: Library3DSceneController?
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        self.tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        controller?.handleHover(at: convert(event.locationInWindow, from: nil), viewSize: bounds.size)
    }

    override func mouseExited(with event: NSEvent) {
        controller?.handleExit()
    }

    override func mouseDown(with event: NSEvent) {
        controller?.handleClick(at: convert(event.locationInWindow, from: nil), clickCount: event.clickCount)
    }

    override func scrollWheel(with event: NSEvent) {
        controller?.handleScroll(deltaY: Double(event.scrollingDeltaY))
    }
}

struct Library3DSceneView: NSViewRepresentable {
    let shelves: [LibraryShelf]
    let entries: [LibraryEntry]
    let currentDocumentKey: String?
    let isLampLit: Bool
    var fileURLProvider: ((LibraryEntry) -> URL)?
    var onHoverEntry: ((LibraryEntry?) -> Void)?
    var onSelectBook: ((LibraryEntry) -> Void)?
    var onToggleLamp: (() -> Void)?

    func makeCoordinator() -> Library3DSceneController {
        Library3DSceneController()
    }

    func makeNSView(context: Context) -> InteractiveLibrarySCNView {
        let view = InteractiveLibrarySCNView()
        view.controller = context.coordinator
        context.coordinator.fileURLProvider = fileURLProvider
        context.coordinator.onHoverEntry = onHoverEntry
        context.coordinator.onSelectBook = onSelectBook
        context.coordinator.onToggleLamp = onToggleLamp
        context.coordinator.attach(to: view)
        context.coordinator.sync(
            shelves: shelves,
            entries: entries,
            currentDocumentKey: currentDocumentKey,
            isLampLit: isLampLit
        )
        return view
    }

    func updateNSView(_ nsView: InteractiveLibrarySCNView, context: Context) {
        context.coordinator.fileURLProvider = fileURLProvider
        context.coordinator.onHoverEntry = onHoverEntry
        context.coordinator.onSelectBook = onSelectBook
        context.coordinator.onToggleLamp = onToggleLamp
        context.coordinator.sync(
            shelves: shelves,
            entries: entries,
            currentDocumentKey: currentDocumentKey,
            isLampLit: isLampLit
        )
    }

    static func dismantleNSView(_ nsView: InteractiveLibrarySCNView, coordinator: Library3DSceneController) {
        coordinator.pauseForTransition()
        nsView.delegate = nil
        nsView.controller = nil
        nsView.scene = nil
    }
}
#else
struct Library3DSceneView: UIViewRepresentable {
    let shelves: [LibraryShelf]
    let entries: [LibraryEntry]
    let currentDocumentKey: String?
    let isLampLit: Bool
    var fileURLProvider: ((LibraryEntry) -> URL)?
    var onHoverEntry: ((LibraryEntry?) -> Void)?
    var onSelectBook: ((LibraryEntry) -> Void)?
    var onToggleLamp: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        context.coordinator.controller.fileURLProvider = fileURLProvider
        context.coordinator.controller.onHoverEntry = onHoverEntry
        context.coordinator.controller.onSelectBook = onSelectBook
        context.coordinator.controller.onToggleLamp = onToggleLamp
        context.coordinator.controller.attach(to: view)
        context.coordinator.controller.sync(
            shelves: shelves,
            entries: entries,
            currentDocumentKey: currentDocumentKey,
            isLampLit: isLampLit
        )

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(tap)

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.controller.fileURLProvider = fileURLProvider
        context.coordinator.controller.onHoverEntry = onHoverEntry
        context.coordinator.controller.onSelectBook = onSelectBook
        context.coordinator.controller.onToggleLamp = onToggleLamp
        context.coordinator.controller.sync(
            shelves: shelves,
            entries: entries,
            currentDocumentKey: currentDocumentKey,
            isLampLit: isLampLit
        )
    }

    static func dismantleUIView(_ uiView: SCNView, coordinator: Coordinator) {
        coordinator.controller.pauseForTransition()
        uiView.delegate = nil
        uiView.scene = nil
    }

    @MainActor
    final class Coordinator: NSObject {
        let controller = Library3DSceneController()

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view else { return }
            controller.handleClick(at: gesture.location(in: view))
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let delta = gesture.translation(in: view)
            controller.handleScroll(deltaY: Double(-delta.y) * 2.2)
            gesture.setTranslation(.zero, in: view)
        }
    }
}
#endif
