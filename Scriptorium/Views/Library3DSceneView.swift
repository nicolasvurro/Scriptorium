//
//  Library3DSceneView.swift
//  Scriptorium
//

import CoreGraphics
import CoreText
import Foundation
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

        ctx.setFillColor(CGColor(red: 0.125, green: 0.082, blue: 0.052, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        var rng = SeededGenerator(seed: 0x3A91_4F2D)
        let plankCount = 8
        let plankW = CGFloat(width) / CGFloat(plankCount)
        for p in 0..<plankCount {
            let x0 = CGFloat(p) * plankW
            let shade = CGFloat(rng.nextRange(-0.014...0.014))
            ctx.setFillColor(CGColor(red: 0.125 + shade, green: 0.082 + shade * 0.7, blue: 0.052 + shade * 0.5, alpha: 1.0))
            ctx.fill(CGRect(x: x0, y: 0, width: plankW, height: CGFloat(height)))

            // Fuga verticale sottile tra le doghe in noce
            ctx.setFillColor(CGColor(red: 0.03, green: 0.018, blue: 0.012, alpha: 0.70))
            ctx.fill(CGRect(x: x0, y: 0, width: 2.5, height: CGFloat(height)))
            ctx.setFillColor(CGColor(red: 0.24, green: 0.16, blue: 0.10, alpha: 0.25))
            ctx.fill(CGRect(x: x0 + 2.5, y: 0, width: 1.5, height: CGFloat(height)))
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

// MARK: - Eye-Level POV Real-Only 3D Library Controller

@MainActor
final class Library3DSceneController: NSObject, SCNSceneRendererDelegate {
    let scene = SCNScene()

    private weak var scnView: SCNView?
    private let shelvesRoot = SCNNode()
    private let architectureContainer = SCNNode()
    private let booksContainer = SCNNode()
    private let cameraNode = SCNNode()
    private let keyLightNode = SCNNode()
    private let rakingLightNode = SCNNode()
    private let ambientLightNode = SCNNode()

    private let walnutTex = LibraryTextureBuilder.makeWalnutTexture()
    private let backPanelTex = LibraryTextureBuilder.makeBackPanelTexture()
    private let pageEdgeTex = BookPageTextureBuilder.makePageEdgeTexture()

    private var entriesByNodeName: [String: LibraryEntry] = [:]
    private var restingZByNodeName: [String: Float] = [:]
    private var hoveredNodeName: String?
    private var lastSignature: String = ""
    private var lastIsLampLit: Bool = true
    private var isLampLit: Bool = true

    // Camera POV: leggermente angolata per scolpire nervi e rilievi in noce massello
    private var baseCameraPos = SIMD3<Double>(-0.56, 0.88, 5.25)
    private var lookTargetYOffset: Double = 0.68
    private var targetParallax = SIMD2<Double>(0, 0)
    private var currentParallax = SIMD2<Double>(0, 0)

    // Scroll verticale morbido quando esistono 2 o più scaffali
    private var shelfCount: Int = 1
    private var targetScrollY: Double = 0.0
    private var currentScrollY: Double = 0.0

    var onHoverEntry: ((LibraryEntry?) -> Void)?
    var onSelectBook: ((LibraryEntry) -> Void)?
    var onToggleLamp: (() -> Void)?

    // Geometria architettonica dello scaffale in noce
    private let shelfSpanWidth: Double = 14.0
    private let shelfDepth: Double = 1.05
    private let shelfThickness: Double = 0.16
    private let rowSpacing: Double = 2.18
    private let maxContentWidth: Double = 5.6

    override init() {
        super.init()
        setupScene()
    }

    func attach(to view: SCNView) {
        self.scnView = view
        view.scene = scene
        view.pointOfView = cameraNode
        view.delegate = self
        view.rendersContinuously = true
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false
        view.isPlaying = true
        view.backgroundColor = platformColor(r: 0.075, g: 0.05, b: 0.035, a: 1.0)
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
        scene.background.contents = platformColor(r: 0.072, g: 0.048, b: 0.034, a: 1.0)
        scene.rootNode.addChildNode(shelvesRoot)
        shelvesRoot.addChildNode(architectureContainer)
        shelvesRoot.addChildNode(booksContainer)

        let camera = SCNCamera()
        camera.fieldOfView = 36
        camera.zNear = 0.2
        camera.zFar = 32
        camera.wantsHDR = false
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(baseCameraPos.x, baseCameraPos.y, baseCameraPos.z)
        cameraNode.look(at: SCNVector3(0.0, lookTargetYOffset, 0.0))
        scene.rootNode.addChildNode(cameraNode)

        // Luce calda principale da sinistra-alto (effetto finestra / lampada dello scriptorium)
        let keyLight = SCNLight()
        keyLight.type = .spot
        keyLight.color = platformColor(r: 1.0, g: 0.90, b: 0.72, a: 1.0)
        keyLight.intensity = 960
        keyLight.spotInnerAngle = 52
        keyLight.spotOuterAngle = 114
        keyLight.castsShadow = true
        keyLight.shadowMapSize = CGSize(width: 2048, height: 2048)
        keyLight.shadowRadius = 4.5
        keyLight.shadowColor = platformColor(r: 0.04, g: 0.02, b: 0.01, a: 0.56)
        keyLightNode.light = keyLight
        keyLightNode.position = SCNVector3(-3.6, 3.0, 4.4)
        keyLightNode.look(at: SCNVector3(0.15, 0.5, 0.0))
        scene.rootNode.addChildNode(keyLightNode)

        // Luce radente calda da destra per scolpire nervi e bordi della targhetta d'ottone
        let raking = SCNLight()
        raking.type = .directional
        raking.color = platformColor(r: 0.98, g: 0.86, b: 0.66, a: 1.0)
        raking.intensity = 220
        rakingLightNode.light = raking
        rakingLightNode.position = SCNVector3(4.2, 1.2, 2.8)
        rakingLightNode.look(at: SCNVector3(0, 0.4, 0))
        scene.rootNode.addChildNode(rakingLightNode)

        // Luce ambiente calda per ombre profonde ma leggibili sullo sfondo vuoto
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = platformColor(r: 0.90, g: 0.82, b: 0.70, a: 1.0)
        ambient.intensity = 320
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
        entriesByNodeName.removeAll()
        restingZByNodeName.removeAll()
        hoveredNodeName = nil

        let woodMat = SCNMaterial()
        woodMat.lightingModel = .lambert
        woodMat.diffuse.contents = walnutTex ?? platformColor(r: 0.28, g: 0.175, b: 0.105, a: 1.0)

        let woodDarkMat = SCNMaterial()
        woodDarkMat.lightingModel = .lambert
        woodDarkMat.diffuse.contents = walnutTex ?? platformColor(r: 0.18, g: 0.11, b: 0.065, a: 1.0)
        woodDarkMat.multiply.contents = platformColor(r: 0.68, g: 0.62, b: 0.56, a: 1.0)

        let backMat = SCNMaterial()
        backMat.lightingModel = .lambert
        backMat.diffuse.contents = backPanelTex ?? platformColor(r: 0.10, g: 0.065, b: 0.042, a: 1.0)
        backMat.diffuse.wrapS = .repeat
        backMat.diffuse.wrapT = .repeat
        backMat.diffuse.contentsTransform = SCNMatrix4MakeScale(4.0, 2.5, 1.0)

        let validShelfIDs = Set(shelves.map(\.id))

        // Fondo continuo in noce scurissimo dietro tutti gli scaffali reali
        let totalBackHeight = max(12.0, Double(shelves.count + 2) * rowSpacing)
        let backCenterY = -Double(max(0, shelves.count - 1)) * rowSpacing * 0.5
        let backGeo = SCNBox(width: shelfSpanWidth, height: totalBackHeight, length: 0.08, chamferRadius: 0)
        backGeo.materials = [backMat]
        let backNode = SCNNode(geometry: backGeo)
        backNode.position = SCNVector3(0, backCenterY, -shelfDepth * 0.62)
        architectureContainer.addChildNode(backNode)

        // Spalle laterali in noce massello che inquadrano la campata reale dello Scriptorium
        let sideColumnX = 3.25
        let pilasterGeo = SCNBox(width: 0.36, height: totalBackHeight, length: shelfDepth + 0.28, chamferRadius: 0.025)
        pilasterGeo.materials = [woodDarkMat]
        for side in [-1.0, 1.0] {
            let pilaster = SCNNode(geometry: pilasterGeo)
            pilaster.position = SCNVector3(side * sideColumnX, backCenterY, 0.04)
            pilaster.castsShadow = true
            architectureContainer.addChildNode(pilaster)
        }

        // Cornice / mensola superiore di chiusura sopra lo scaffale 0
        let topPlankGeo = SCNBox(
            width: shelfSpanWidth,
            height: shelfThickness * 1.15,
            length: shelfDepth + 0.22,
            chamferRadius: 0.02
        )
        topPlankGeo.materials = [woodMat]
        let topPlank = SCNNode(geometry: topPlankGeo)
        topPlank.position = SCNVector3(0, rowSpacing, 0.04)
        topPlank.castsShadow = true
        architectureContainer.addChildNode(topPlank)

        // Costruisce una singola mensola reale per ciascuno `LibraryShelf`
        let brassMetalMat = SCNMaterial()
        brassMetalMat.lightingModel = .blinn
        brassMetalMat.diffuse.contents = platformColor(r: 0.50, g: 0.37, b: 0.19, a: 1.0)
        brassMetalMat.specular.contents = platformColor(r: 0.90, g: 0.76, b: 0.44, a: 1.0)
        brassMetalMat.shininess = 0.32

        for (shelfIndex, shelf) in shelves.enumerated() {
            let plankY = -Double(shelfIndex) * rowSpacing
            let floorY = plankY + shelfThickness * 0.5

            // Mensola in noce massello
            let plankGeo = SCNBox(
                width: shelfSpanWidth,
                height: shelfThickness,
                length: shelfDepth + 0.18,
                chamferRadius: 0.018
            )
            plankGeo.materials = [woodMat]
            let plank = SCNNode(geometry: plankGeo)
            plank.position = SCNVector3(0, plankY, 0.02)
            plank.castsShadow = true
            architectureContainer.addChildNode(plank)

            // Raccoglie SOLO i volumi reali associati a questo scaffale
            let shelfEntries = entries.filter { entry in
                if entry.shelfID == shelf.id { return true }
                return shelf.id == LibraryShelf.defaultID && !validShelfIDs.contains(entry.shelfID)
            }

            // Targhetta in ottone anticato sul bordo frontale della mensola
            addBrassPlaque(
                title: shelf.name,
                bookCount: shelfEntries.count,
                plankY: plankY
            )

            // Se lo scaffale è vuoto resta pulito e vuoto (nessun libro finto)
            guard !shelfEntries.isEmpty else { continue }

            // Calcola spessori reali; se la cartella ha molti PDF li compatta delicatamente nella campata
            let rawWidths = shelfEntries.map { 0.26 + min(max(Double($0.pageCount) / 460.0, 0.0), 1.0) * 0.22 }
            let spacing = 0.024
            let rawTotal = rawWidths.reduce(0, +) + Double(max(0, shelfEntries.count - 1)) * spacing
            let widthScale = rawTotal > maxContentWidth ? (maxContentWidth / rawTotal) : 1.0

            let scaledWidths = rawWidths.map { max(0.11, $0 * widthScale) }
            let scaledSpacing = spacing * widthScale
            let totalWidth = scaledWidths.reduce(0, +) + Double(max(0, shelfEntries.count - 1)) * scaledSpacing

            // Centra con eleganza i volumi sulla mensola e aggiunge due discreti fermalibri in bronzo
            let startX = -totalWidth * 0.5
            var cursorX = startX

            for (idx, entry) in shelfEntries.enumerated() {
                let thickness = scaledWidths[idx]
                let hash = entry.id.utf8.reduce(0) { $0 &+ Int($1) }
                let bookHeight = 1.56 + Double(abs(hash) % 16) * 0.012
                let isCurrent = (entry.id == currentDocumentKey)
                let nodeName = "book_\(entry.id)"
                let bStyle = LibraryTextureBuilder.style(for: entry.coverColorIndex)

                let node = addBookVolume(
                    name: nodeName,
                    title: entry.title,
                    shelfmark: romanNumeral(for: idx + 1),
                    style: bStyle,
                    width: thickness,
                    height: bookHeight,
                    floorY: floorY,
                    xCenter: cursorX + thickness * 0.5,
                    zOffset: 0.04 + Double(abs(hash) % 3) * 0.012,
                    isCurrent: isCurrent,
                    hasRibbon: isCurrent || !entry.bookmarks.isEmpty,
                    seed: UInt64(abs(hash) &+ 99)
                )
                entriesByNodeName[nodeName] = entry
                restingZByNodeName[nodeName] = Float(node.position.z)
                cursorX += thickness + scaledSpacing
            }

            // Fermalibri in bronzo anticato ai due lati dei volumi reali
            let leftEndX = startX - 0.055
            let rightEndX = cursorX - scaledSpacing + 0.055
            addBookend(atX: leftEndX, floorY: floorY, facing: 1.0, material: brassMetalMat)
            addBookend(atX: rightEndX, floorY: floorY, facing: -1.0, material: brassMetalMat)
        }
    }

    private func addBrassPlaque(title: String, bookCount: Int, plankY: Double) {
        guard let tex = LibraryTextureBuilder.makeBrassPlaqueTexture(title: title, count: bookCount) else { return }

        let plaqueMat = SCNMaterial()
        plaqueMat.lightingModel = .blinn
        plaqueMat.diffuse.contents = tex
        plaqueMat.specular.contents = platformColor(r: 0.85, g: 0.72, b: 0.44, a: 1.0)
        plaqueMat.shininess = 0.25

        let edgeMat = SCNMaterial()
        edgeMat.lightingModel = .blinn
        edgeMat.diffuse.contents = platformColor(r: 0.34, g: 0.24, b: 0.12, a: 1.0)

        let geo = SCNBox(width: 0.90, height: 0.144, length: 0.022, chamferRadius: 0.006)
        geo.materials = [plaqueMat, edgeMat, edgeMat, edgeMat, edgeMat, edgeMat]

        let plaque = SCNNode(geometry: geo)
        // Incassata pulitamente entro lo spessore frontale della mensola in noce
        plaque.position = SCNVector3(0, plankY, (shelfDepth + 0.18) * 0.5 + 0.011)
        architectureContainer.addChildNode(plaque)
    }

    private func addBookend(atX x: Double, floorY: Double, facing: Double, material: SCNMaterial) {
        let holder = SCNNode()
        holder.position = SCNVector3(x, floorY, 0.02)

        // Solido fermalibro a zoccolo in bronzo anticato
        let uprightGeo = SCNBox(width: 0.05, height: 0.54, length: 0.48, chamferRadius: 0.008)
        uprightGeo.materials = [material]
        let upright = SCNNode(geometry: uprightGeo)
        upright.position = SCNVector3(-facing * 0.01, 0.27, 0)
        upright.castsShadow = true
        holder.addChildNode(upright)

        // Gradino di base massiccio e compatto
        let baseGeo = SCNBox(width: 0.115, height: 0.055, length: 0.50, chamferRadius: 0.008)
        baseGeo.materials = [material]
        let base = SCNNode(geometry: baseGeo)
        base.position = SCNVector3(-facing * 0.042, 0.0275, 0)
        base.castsShadow = true
        holder.addChildNode(base)

        booksContainer.addChildNode(holder)
    }

    @discardableResult
    private func addBookVolume(
        name: String,
        title: String,
        shelfmark: String,
        style: AntiqueBindingStyle,
        width: Double,
        height: Double,
        floorY: Double,
        xCenter: Double,
        zOffset: Double,
        isCurrent: Bool,
        hasRibbon: Bool,
        seed: UInt64
    ) -> SCNNode {
        let bookDepth: Double = 0.72
        let spineImg = LibraryTextureBuilder.makeSpineTexture(
            title: title,
            shelfmark: shelfmark,
            style: style,
            seedValue: seed,
            isCurrent: isCurrent
        )
        let palette = LibraryTextureBuilder.bindingColors(for: style)

        let sideMat = SCNMaterial()
        sideMat.lightingModel = .lambert
        sideMat.diffuse.contents = platformColor(r: palette.edge.0, g: palette.edge.1, b: palette.edge.2, a: 1.0)

        let spineMat = SCNMaterial()
        spineMat.lightingModel = .lambert
        spineMat.diffuse.contents = spineImg ?? sideMat.diffuse.contents

        let topMat = SCNMaterial()
        topMat.lightingModel = .lambert
        topMat.diffuse.contents = pageEdgeTex ?? platformColor(r: 0.80, g: 0.74, b: 0.62, a: 1.0)

        let geo = SCNBox(
            width: width,
            height: height,
            length: bookDepth,
            chamferRadius: min(width * 0.14, 0.036)
        )
        geo.materials = [spineMat, sideMat, sideMat, sideMat, topMat, sideMat]

        let node = SCNNode(geometry: geo)
        node.name = name
        node.position = SCNVector3(xCenter, floorY + height * 0.5, zOffset)
        node.castsShadow = true

        // 5 nervi orizzontali 3D in rilievo sul dorso
        let bandMat = SCNMaterial()
        bandMat.lightingModel = .lambert
        bandMat.diffuse.contents = platformColor(
            r: palette.edge.0 * 0.92,
            g: palette.edge.1 * 0.90,
            b: palette.edge.2 * 0.88,
            a: 1.0
        )
        let bandFractions: [Double] = [-0.36, -0.17, 0.02, 0.21, 0.38]
        let bandGeo = SCNBox(width: width * 0.94, height: 0.028, length: 0.022, chamferRadius: 0.008)
        bandGeo.materials = [bandMat]
        for frac in bandFractions {
            let rib = SCNNode(geometry: bandGeo)
            rib.name = name
            rib.position = SCNVector3(0, height * frac, bookDepth * 0.5 + 0.003)
            node.addChildNode(rib)
        }

        // Nastrino segnalibro cremisi
        if hasRibbon {
            let ribMat = SCNMaterial()
            ribMat.lightingModel = .lambert
            ribMat.diffuse.contents = platformColor(r: 0.62, g: 0.11, b: 0.13, a: 1.0)
            let ribGeo = SCNBox(width: min(0.04, width * 0.22), height: 0.14, length: 0.008, chamferRadius: 0.002)
            ribGeo.materials = [ribMat]
            let ribNode = SCNNode(geometry: ribGeo)
            ribNode.name = name
            ribNode.position = SCNVector3(0, height * 0.5 + 0.03, bookDepth * 0.44)
            node.addChildNode(ribNode)
        }

        booksContainer.addChildNode(node)
        return node
    }

    private func updateLighting(animated: Bool) {
        if animated {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.35
        }
        keyLightNode.light?.intensity = isLampLit ? 960 : 340
        rakingLightNode.light?.intensity = isLampLit ? 220 : 120
        ambientLightNode.light?.intensity = isLampLit ? 320 : 195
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
    }

    func handleScroll(deltaY: Double) {
        guard shelfCount > 1 else { return }
        targetScrollY -= deltaY * 0.015
        clampScrollTarget()
    }

    // MARK: - Hover, Click & Parallax

    func handleHover(at point: CGPoint, viewSize: CGSize) {
        if viewSize.width > 0, viewSize.height > 0 {
            let nx = Double(point.x / viewSize.width) - 0.5
            let ny = Double(point.y / viewSize.height) - 0.5
            targetParallax = SIMD2<Double>(nx * 0.50, ny * 0.20)
        }

        guard let view = scnView else { return }
        let hits = view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
        let hitName = hits.first.flatMap { hit -> String? in
            if let name = hit.node.name, entriesByNodeName[name] != nil { return name }
            if let pName = hit.node.parent?.name, entriesByNodeName[pName] != nil { return pName }
            return nil
        }

        if hitName != hoveredNodeName {
            if let prev = hoveredNodeName,
               let prevNode = booksContainer.childNode(withName: prev, recursively: false),
               let restZ = restingZByNodeName[prev] {
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.24
                prevNode.position.z = CGFloat(restZ)
                SCNTransaction.commit()
            }

            hoveredNodeName = hitName
            if let next = hitName,
               let nextNode = booksContainer.childNode(withName: next, recursively: false),
               let restZ = restingZByNodeName[next] {
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.24
                nextNode.position.z = CGFloat(restZ + 0.30)
                SCNTransaction.commit()
                onHoverEntry?(entriesByNodeName[next])
            } else {
                onHoverEntry?(nil)
            }
        }
    }

    func handleExit() {
        targetParallax = SIMD2<Double>(0, 0)
        if let prev = hoveredNodeName,
           let prevNode = booksContainer.childNode(withName: prev, recursively: false),
           let restZ = restingZByNodeName[prev] {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.24
            prevNode.position.z = CGFloat(restZ)
            SCNTransaction.commit()
        }
        hoveredNodeName = nil
        onHoverEntry?(nil)
    }

    func handleClick(at point: CGPoint) {
        guard let view = scnView else { return }
        let hits = view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
        guard let first = hits.first else { return }

        if let name = first.node.name, let entry = entriesByNodeName[name] {
            onSelectBook?(entry)
        } else if let pName = first.node.parent?.name, let entry = entriesByNodeName[pName] {
            onSelectBook?(entry)
        }
    }

    // MARK: - Living Camera & Subtle Flame Flicker

    nonisolated func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.currentParallax += (self.targetParallax - self.currentParallax) * 0.08
            self.currentScrollY += (self.targetScrollY - self.currentScrollY) * 0.12

            self.cameraNode.position = SCNVector3(
                self.baseCameraPos.x + self.currentParallax.x,
                self.baseCameraPos.y + self.currentParallax.y + self.currentScrollY,
                self.baseCameraPos.z
            )
            self.cameraNode.look(
                at: SCNVector3(
                    self.currentParallax.x * 0.30,
                    self.lookTargetYOffset + self.currentParallax.y * 0.22 + self.currentScrollY,
                    0.0
                )
            )
            self.keyLightNode.position = SCNVector3(-3.6, 3.0 + self.currentScrollY, 4.4)
            self.keyLightNode.look(at: SCNVector3(0.15, 0.5 + self.currentScrollY, 0.0))

            if self.isLampLit {
                let flicker = 0.96 + 0.025 * sin(time * 6.2) + 0.015 * sin(time * 12.1 + 0.9)
                self.keyLightNode.light?.intensity = CGFloat(960.0 * flicker)
            }
        }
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
        controller?.handleClick(at: convert(event.locationInWindow, from: nil))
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
    var onHoverEntry: ((LibraryEntry?) -> Void)?
    var onSelectBook: ((LibraryEntry) -> Void)?
    var onToggleLamp: (() -> Void)?

    func makeCoordinator() -> Library3DSceneController {
        Library3DSceneController()
    }

    func makeNSView(context: Context) -> InteractiveLibrarySCNView {
        let view = InteractiveLibrarySCNView()
        view.controller = context.coordinator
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
}
#else
struct Library3DSceneView: UIViewRepresentable {
    let shelves: [LibraryShelf]
    let entries: [LibraryEntry]
    let currentDocumentKey: String?
    let isLampLit: Bool
    var onHoverEntry: ((LibraryEntry?) -> Void)?
    var onSelectBook: ((LibraryEntry) -> Void)?
    var onToggleLamp: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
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
