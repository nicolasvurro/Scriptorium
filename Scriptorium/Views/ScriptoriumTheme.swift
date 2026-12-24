//
//  ScriptoriumTheme.swift
//  Scriptorium
//

import CoreGraphics
import SwiftUI

/// Palette cromatica ispirata a uno scriptorium monastico: legno di noce, pergamena, ottone e ceralacca.
enum ScriptoriumPalette {
    // Legno di noce / quercia antica
    static let deskLight = Color(red: 0.34, green: 0.24, blue: 0.16)
    static let deskMid = Color(red: 0.24, green: 0.165, blue: 0.11)
    static let deskDark = Color(red: 0.145, green: 0.095, blue: 0.065)
    static let deskDeepShadow = Color(red: 0.08, green: 0.05, blue: 0.032)

    // Ottone anticato / foglia d'oro
    static let antiqueGold = Color(red: 0.80, green: 0.64, blue: 0.34)
    static let brassHighlight = Color(red: 0.92, green: 0.79, blue: 0.50)
    static let brassShadow = Color(red: 0.48, green: 0.35, blue: 0.16)

    // Pergamena / inchiostro
    static let parchmentLight = Color(red: 0.985, green: 0.955, blue: 0.885)
    static let parchmentWarm = Color(red: 0.94, green: 0.88, blue: 0.76)
    static let parchmentInk = Color(red: 0.22, green: 0.16, blue: 0.11)
    static let parchmentInkMuted = Color(red: 0.40, green: 0.31, blue: 0.23)

    // Seta bordeaux / ceralacca
    static let waxCrimson = Color(red: 0.64, green: 0.14, blue: 0.17)
    static let waxDeep = Color(red: 0.42, green: 0.075, blue: 0.10)

    // Sottomano in pelle scura
    static let blotterCenter = Color(red: 0.18, green: 0.135, blue: 0.105)
    static let blotterEdge = Color(red: 0.125, green: 0.09, blue: 0.068)

    // Tonalità cuoio per i volumi sullo scaffale
    static let leatherCovers: [(top: Color, bottom: Color)] = [
        (Color(red: 0.36, green: 0.13, blue: 0.13), Color(red: 0.21, green: 0.07, blue: 0.075)), // Bordeaux
        (Color(red: 0.16, green: 0.27, blue: 0.20), Color(red: 0.09, green: 0.16, blue: 0.12)),  // Verde bosco
        (Color(red: 0.16, green: 0.20, blue: 0.30), Color(red: 0.09, green: 0.11, blue: 0.18)),  // Blu notte
        (Color(red: 0.33, green: 0.22, blue: 0.13), Color(red: 0.19, green: 0.12, blue: 0.07)),  // Cuoio espresso
        (Color(red: 0.42, green: 0.28, blue: 0.14), Color(red: 0.26, green: 0.16, blue: 0.08)),  // Ocra anticata
        (Color(red: 0.27, green: 0.17, blue: 0.24), Color(red: 0.16, green: 0.09, blue: 0.14))   // Prugna scuro
    ]
}

// MARK: - Deterministic Generator

/// Generatore pseudocasuale deterministico per venature del legno e grana della pergamena stabili tra i redraw.
struct SeededGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func nextUnit() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double((state >> 33) & 0x7FFF_FFFF) / Double(0x7FFF_FFFF)
    }

    mutating func nextRange(_ range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * nextUnit()
    }
}

// MARK: - Scriptorium Desk Background

/// Scrivania in noce antico con tavole, venature procedurali, luce della lampada a olio e chiaroscuro.
struct ScriptoriumDeskBackground: View {
    var isLampLit: Bool = true

    var body: some View {
        ZStack {
            // Base calda in legno scuro
            LinearGradient(
                colors: [
                    ScriptoriumPalette.deskLight,
                    ScriptoriumPalette.deskMid,
                    ScriptoriumPalette.deskDark
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Tavole orizzontali e venature organiche disegnate proceduralmente
            WoodGrainCanvas()
                .allowsHitTesting(false)

            // Sottomano centrale in pelle scura opaca con sottile cucitura dorata
            DeskBlotterOverlay()
                .allowsHitTesting(false)

            // Alone caldo della lampada a olio / candela proveniente dall'alto a destra
            RadialGradient(
                colors: [
                    Color(red: 0.99, green: 0.84, blue: 0.54).opacity(isLampLit ? 0.32 : 0.08),
                    Color(red: 0.92, green: 0.70, blue: 0.36).opacity(isLampLit ? 0.14 : 0.03),
                    Color.clear
                ],
                center: UnitPoint(x: 0.78, y: 0.24),
                startRadius: 30,
                endRadius: 780
            )
            .allowsHitTesting(false)
            .animation(.easeInOut(duration: 0.35), value: isLampLit)

            // Riflesso caldo morbido proprio sul piano centrale dove poggia il codice
            RadialGradient(
                colors: [
                    Color(red: 0.98, green: 0.90, blue: 0.74).opacity(isLampLit ? 0.14 : 0.05),
                    Color.clear
                ],
                center: UnitPoint(x: 0.50, y: 0.48),
                startRadius: 60,
                endRadius: 540
            )
            .allowsHitTesting(false)
            .animation(.easeInOut(duration: 0.35), value: isLampLit)

            // Vignettatura chiaroscuro profonda lungo i margini
            RadialGradient(
                colors: [
                    Color.clear,
                    ScriptoriumPalette.deskDeepShadow.opacity(isLampLit ? 0.40 : 0.54),
                    ScriptoriumPalette.deskDeepShadow.opacity(isLampLit ? 0.74 : 0.86)
                ],
                center: .center,
                startRadius: 220,
                endRadius: 960
            )
            .allowsHitTesting(false)
        }
    }
}

/// Texture procedurale di tavole di noce e venature fini.
struct WoodGrainCanvas: View {
    var seed: UInt64 = 0x5C71_8091_A2B3
    var plankCount: Int = 5

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            var rng = SeededGenerator(seed: seed)
            let plankHeight = size.height / CGFloat(max(plankCount, 1))

            for plank in 0..<plankCount {
                let yTop = CGFloat(plank) * plankHeight
                let plankRect = CGRect(x: 0, y: yTop, width: size.width, height: plankHeight)

                // Leggera variazione tonale tra una tavola e l'altra
                let toneShift = rng.nextRange(-0.045...0.05)
                if toneShift >= 0 {
                    context.fill(
                        Path(plankRect),
                        with: .color(Color(red: 0.85, green: 0.68, blue: 0.46).opacity(toneShift))
                    )
                } else {
                    context.fill(
                        Path(plankRect),
                        with: .color(Color.black.opacity(-toneShift * 2.1))
                    )
                }

                // Venature longitudinali ondulate
                let fiberCount = 16
                for fiber in 0..<fiberCount {
                    let baseY = yTop + (CGFloat(fiber) + 0.5) * (plankHeight / CGFloat(fiberCount))
                    let amplitude = rng.nextRange(2.0...9.5)
                    let frequency = rng.nextRange(0.8...2.2)
                    let phase = rng.nextRange(0...(Double.pi * 2))
                    let isDark = rng.nextUnit() > 0.25
                    let opacity = rng.nextRange(0.035...0.115)
                    let lineWidth = rng.nextRange(0.6...2.2)

                    var path = Path()
                    let steps = 28
                    for step in 0...steps {
                        let t = Double(step) / Double(steps)
                        let x = CGFloat(t) * size.width
                        let wave = sin(t * Double.pi * 2 * frequency + phase) * amplitude
                        let y = min(max(baseY + CGFloat(wave), yTop), yTop + plankHeight)
                        if step == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }

                    let color = isDark
                        ? Color(red: 0.08, green: 0.045, blue: 0.025).opacity(opacity)
                        : Color(red: 0.72, green: 0.54, blue: 0.34).opacity(opacity * 0.55)
                    context.stroke(path, with: .color(color), lineWidth: lineWidth)
                }

                // Giuntura tra due tavole consecutive con bisello chiaro/scuro
                if plank > 0 {
                    var seam = Path()
                    seam.move(to: CGPoint(x: 0, y: yTop))
                    seam.addLine(to: CGPoint(x: size.width, y: yTop))
                    context.stroke(seam, with: .color(Color.black.opacity(0.42)), lineWidth: 1.4)

                    var highlight = Path()
                    highlight.move(to: CGPoint(x: 0, y: yTop + 1.4))
                    highlight.addLine(to: CGPoint(x: size.width, y: yTop + 1.4))
                    context.stroke(highlight, with: .color(Color.white.opacity(0.055)), lineWidth: 0.75)
                }
            }
        }
    }
}

/// Discreto sottomano da scrittoio in cuoio scuro con sottile bordura dorata impunturata.
private struct DeskBlotterOverlay: View {
    var body: some View {
        GeometryReader { geometry in
            let insetX = min(geometry.size.width * 0.03, 28)
            let insetY = min(geometry.size.height * 0.04, 24)
            let rect = CGRect(
                x: insetX,
                y: insetY,
                width: max(geometry.size.width - insetX * 2, 100),
                height: max(geometry.size.height - insetY * 2, 100)
            )

            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [
                                ScriptoriumPalette.blotterCenter.opacity(0.44),
                                ScriptoriumPalette.blotterEdge.opacity(0.62)
                            ],
                            center: .center,
                            startRadius: 40,
                            endRadius: max(rect.width, rect.height) * 0.6
                        )
                    )
                    .frame(width: rect.width, height: rect.height)
                    .shadow(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 6)

                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        ScriptoriumPalette.antiqueGold.opacity(0.18),
                        style: StrokeStyle(lineWidth: 0.9, dash: [5, 4])
                    )
                    .frame(width: max(rect.width - 18, 40), height: max(rect.height - 18, 40))

                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.75)
                    .frame(width: rect.width, height: rect.height)
            }
            .position(x: geometry.size.width * 0.5, y: geometry.size.height * 0.5)
        }
    }
}

// MARK: - Shared Scriptorium Chrome

/// Cornice pillola con vetro satinato scuro caldo e bordo sottile in ottone anticato.
struct ScriptoriumPillModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    Capsule().fill(Color(red: 0.14, green: 0.10, blue: 0.075).opacity(0.54))
                }
            }
            .overlay(
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                ScriptoriumPalette.brassHighlight.opacity(0.45),
                                ScriptoriumPalette.antiqueGold.opacity(0.18),
                                ScriptoriumPalette.brassShadow.opacity(0.30)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.85
                    )
            )
            .shadow(color: Color.black.opacity(0.38), radius: 16, x: 0, y: 8)
            .shadow(color: Color.black.opacity(0.18), radius: 3, x: 0, y: 1)
            .foregroundStyle(Color(red: 0.96, green: 0.92, blue: 0.84))
            .environment(\.colorScheme, .dark)
    }
}

extension View {
    func scriptoriumPillStyle() -> some View {
        modifier(ScriptoriumPillModifier())
    }
}

/// Decorazione ornamentale dorata sottile con rombo centrale, tipica dei codici antichi.
struct ScriptoriumOrnamentRule: View {
    var width: CGFloat = 120
    var color: Color = ScriptoriumPalette.antiqueGold.opacity(0.55)

    var body: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [.clear, color],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.8)

            Rectangle()
                .fill(color)
                .frame(width: 5, height: 5)
                .rotationEffect(.degrees(45))

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [color, .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.8)
        }
        .frame(width: width)
    }
}
