//
//  OilLampView.swift
//  Scriptorium
//

import SwiftUI

/// Lampada a olio in ottone e vetro soffiato disegnata proceduralmente con fiamma viva.
struct OilLampView: View {
    let isLit: Bool
    var onToggle: (() -> Void)?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !isLit)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let flicker = isLit
                ? (0.94 + 0.04 * sin(t * 7.2) + 0.025 * sin(t * 13.7 + 1.1))
                : 0.0
            let sway = isLit ? sin(t * 3.8) * 1.4 : 0.0

            ZStack {
                // Alone di luce morbido diffuso intorno al camino in vetro
                if isLit {
                    RadialGradient(
                        colors: [
                            Color(red: 1.0, green: 0.84, blue: 0.50).opacity(0.42 * flicker),
                            Color(red: 0.96, green: 0.68, blue: 0.30).opacity(0.18 * flicker),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.48),
                        startRadius: 12,
                        endRadius: 210
                    )
                    .frame(width: 420, height: 420)
                    .blendMode(.screen)
                    .allowsHitTesting(false)
                }

                VStack(spacing: 0) {
                    glassChimney(flicker: flicker, sway: sway)
                    burnerGallery(isLit: isLit, flicker: flicker)
                    oilReservoir(isLit: isLit, flicker: flicker)
                    brassBase(isLit: isLit, flicker: flicker)
                }
                .frame(width: 176, height: 340)
                // Riflesso caldo sul piano d'appoggio sotto la base in ottone
                .background(alignment: .bottom) {
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.black.opacity(0.48),
                                    Color.black.opacity(0.16),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 14,
                                endRadius: 96
                            )
                        )
                        .frame(width: 196, height: 32)
                        .offset(y: 12)
                }
            }
            .frame(width: 210, height: 360)
            .contentShape(Rectangle())
            .onTapGesture {
                onToggle?()
            }
        }
    }

    // MARK: - Parts

    private func glassChimney(flicker: Double, sway: Double) -> some View {
        ZStack {
            // Forma sinuosa del camino in vetro soffiato
            ChimneyGlassShape()
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(isLit ? 0.16 : 0.10), location: 0.0),
                            .init(color: Color(red: 0.92, green: 0.88, blue: 0.80).opacity(isLit ? 0.05 : 0.04), location: 0.28),
                            .init(color: Color.clear, location: 0.56),
                            .init(color: Color.white.opacity(isLit ? 0.10 : 0.06), location: 0.82),
                            .init(color: Color.white.opacity(isLit ? 0.22 : 0.13), location: 1.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )

            // Fiamma viva dentro il vetro
            if isLit {
                ZStack {
                    // Bagliore ambra esterno
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.72, blue: 0.26).opacity(0.75 * flicker),
                                    Color(red: 0.95, green: 0.45, blue: 0.12).opacity(0.22 * flicker),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 4,
                                endRadius: 46
                            )
                        )
                        .frame(width: 92, height: 112)
                        .offset(x: sway * 0.4, y: 26)

                    // Lingua esterna arancio-oro
                    FlameShape()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.96, blue: 0.78),
                                    Color(red: 1.0, green: 0.78, blue: 0.34),
                                    Color(red: 0.90, green: 0.46, blue: 0.12).opacity(0.85)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 28, height: 58)
                        .scaleEffect(x: 0.96 + 0.06 * flicker, y: 0.92 + 0.10 * flicker, anchor: .bottom)
                        .offset(x: sway, y: 36)
                        .shadow(color: Color(red: 1.0, green: 0.72, blue: 0.25).opacity(0.85 * flicker), radius: 14)

                    // Cuore bianco-caldo
                    FlameShape()
                        .fill(Color(red: 1.0, green: 0.98, blue: 0.90).opacity(0.92))
                        .frame(width: 14, height: 32)
                        .offset(x: sway * 0.6, y: 46)
                }
            } else {
                // Stoppino spento sottile
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(red: 0.16, green: 0.13, blue: 0.10))
                    .frame(width: 10, height: 14)
                    .offset(y: 62)
            }

            // Riflesso verticale lucido sinistro del vetro
            ChimneyGlassShape()
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isLit ? 0.36 : 0.20),
                            Color.black.opacity(0.24),
                            Color.white.opacity(isLit ? 0.26 : 0.14)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1.2
                )

            // Bordo superiore circolare del vetro
            Ellipse()
                .strokeBorder(Color.white.opacity(isLit ? 0.34 : 0.18), lineWidth: 1.0)
                .frame(width: 56, height: 8)
                .offset(y: -73)

            // Riflesso laterale sinistro curvo
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isLit ? 0.26 : 0.12),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 6, height: 96)
                .offset(x: -24, y: 8)
                .rotationEffect(.degrees(6))
        }
        .frame(width: 112, height: 152)
    }

    private func burnerGallery(isLit: Bool, flicker: Double) -> some View {
        ZStack {
            // Rebbi metallici del porta-camino
            HStack(spacing: 5.5) {
                ForEach(0..<8, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(
                            LinearGradient(
                                colors: [
                                    ScriptoriumPalette.brassHighlight.opacity(isLit ? 0.85 : 0.45),
                                    ScriptoriumPalette.brassShadow.opacity(0.85)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 2.2, height: 16)
                }
            }
            .offset(y: -8)

            // Ghiera principale in ottone brunito
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            ScriptoriumPalette.brassShadow,
                            ScriptoriumPalette.brassHighlight.opacity(isLit ? 0.88 : 0.50),
                            ScriptoriumPalette.antiqueGold.opacity(isLit ? 0.80 : 0.45),
                            Color(red: 0.24, green: 0.16, blue: 0.08)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 72, height: 22)
                .shadow(color: .black.opacity(0.45), radius: 4, y: 2)

            // Rotella laterale di regolazione dello stoppino
            HStack(spacing: 0) {
                Rectangle()
                    .fill(ScriptoriumPalette.antiqueGold.opacity(0.75))
                    .frame(width: 20, height: 2.5)
                RoundedRectangle(cornerRadius: 2)
                    .fill(
                        LinearGradient(
                            colors: [ScriptoriumPalette.brassHighlight, ScriptoriumPalette.brassShadow],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 5, height: 11)
            }
            .offset(x: 46, y: -1)

            // Bagliore riflesso sulla ghiera superiore
            if isLit {
                Ellipse()
                    .fill(Color(red: 1.0, green: 0.80, blue: 0.42).opacity(0.32 * flicker))
                    .frame(width: 60, height: 10)
                    .offset(y: -8)
            }
        }
        .frame(width: 132, height: 26)
        .offset(y: -2)
    }

    private func oilReservoir(isLit: Bool, flicker: Double) -> some View {
        ZStack {
            // Ampolla in vetro bombata
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(isLit ? 0.16 : 0.08),
                            Color(red: 0.34, green: 0.25, blue: 0.17).opacity(0.28),
                            Color(red: 0.12, green: 0.08, blue: 0.05).opacity(0.55)
                        ],
                        center: UnitPoint(x: 0.38, y: 0.30),
                        startRadius: 8,
                        endRadius: 68
                    )
                )
                .frame(width: 120, height: 74)

            // Stoppino immerso nell'olio ambrato
            Path { path in
                path.move(to: CGPoint(x: 60, y: 8))
                path.addQuadCurve(to: CGPoint(x: 52, y: 62), control: CGPoint(x: 66, y: 36))
            }
            .stroke(Color(red: 0.24, green: 0.16, blue: 0.09).opacity(0.85), lineWidth: 5)
            .frame(width: 120, height: 74)

            // Livello olio ambrato caldo
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.56, green: 0.34, blue: 0.14).opacity(isLit ? 0.72 : 0.48),
                            Color(red: 0.26, green: 0.14, blue: 0.06).opacity(0.88)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 118, height: 68)
                .mask(
                    Rectangle()
                        .frame(width: 124, height: 42)
                        .offset(y: 16)
                )

            // Riflesso menisco sulla superficie dell'olio
            Ellipse()
                .strokeBorder(
                    Color(red: 1.0, green: 0.85, blue: 0.54).opacity(isLit ? 0.38 * flicker : 0.14),
                    lineWidth: 1.1
                )
                .frame(width: 112, height: 14)
                .offset(y: -3)

            // Bordo esterno del vetro con riflessi
            Ellipse()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isLit ? 0.38 : 0.20),
                            Color.black.opacity(0.40),
                            Color.white.opacity(isLit ? 0.22 : 0.10)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.1
                )
                .frame(width: 120, height: 74)
        }
        .frame(width: 120, height: 72)
        .offset(y: -4)
    }

    private func brassBase(isLit: Bool, flicker: Double) -> some View {
        ZStack(alignment: .top) {
            // Collo conico in ottone tornito
            LampBaseShape()
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color(red: 0.16, green: 0.11, blue: 0.06), location: 0.0),
                            .init(color: ScriptoriumPalette.brassShadow, location: 0.28),
                            .init(color: ScriptoriumPalette.brassHighlight.opacity(isLit ? 0.86 : 0.45), location: 0.52),
                            .init(color: Color(red: 0.26, green: 0.18, blue: 0.09), location: 0.80),
                            .init(color: Color(red: 0.10, green: 0.07, blue: 0.04), location: 1.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 142, height: 68)

            // Riflesso caldo della fiamma sul bordo dell'ottone
            if isLit {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(red: 1.0, green: 0.82, blue: 0.45).opacity(0.20 * flicker))
                    .frame(width: 96, height: 8)
                    .offset(y: 44)
            }
        }
        .frame(width: 142, height: 68)
        .offset(y: -6)
    }
}

// MARK: - Shapes

private struct ChimneyGlassShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: w * 0.25, y: 0))
        path.addCurve(
            to: CGPoint(x: w * 0.16, y: h * 0.62),
            control1: CGPoint(x: w * 0.26, y: h * 0.26),
            control2: CGPoint(x: w * 0.08, y: h * 0.46)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.26, y: h),
            control1: CGPoint(x: w * 0.20, y: h * 0.80),
            control2: CGPoint(x: w * 0.22, y: h * 0.94)
        )
        path.addLine(to: CGPoint(x: w * 0.74, y: h))
        path.addCurve(
            to: CGPoint(x: w * 0.84, y: h * 0.62),
            control1: CGPoint(x: w * 0.78, y: h * 0.94),
            control2: CGPoint(x: w * 0.80, y: h * 0.80)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.75, y: 0),
            control1: CGPoint(x: w * 0.92, y: h * 0.46),
            control2: CGPoint(x: w * 0.74, y: h * 0.26)
        )
        path.closeSubpath()
        return path
    }
}

private struct FlameShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: w * 0.5, y: 0))
        path.addCurve(
            to: CGPoint(x: w * 0.10, y: h * 0.68),
            control1: CGPoint(x: w * 0.30, y: h * 0.26),
            control2: CGPoint(x: w * 0.02, y: h * 0.52)
        )
        path.addQuadCurve(
            to: CGPoint(x: w * 0.5, y: h),
            control: CGPoint(x: w * 0.22, y: h * 0.98)
        )
        path.addQuadCurve(
            to: CGPoint(x: w * 0.90, y: h * 0.68),
            control: CGPoint(x: w * 0.78, y: h * 0.98)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.5, y: 0),
            control1: CGPoint(x: w * 0.98, y: h * 0.52),
            control2: CGPoint(x: w * 0.70, y: h * 0.26)
        )
        path.closeSubpath()
        return path
    }
}

private struct LampBaseShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: w * 0.30, y: 0))
        path.addCurve(
            to: CGPoint(x: w * 0.12, y: h * 0.74),
            control1: CGPoint(x: w * 0.30, y: h * 0.34),
            control2: CGPoint(x: w * 0.20, y: h * 0.62)
        )
        path.addLine(to: CGPoint(x: 0, y: h * 0.86))
        path.addLine(to: CGPoint(x: w * 0.04, y: h))
        path.addLine(to: CGPoint(x: w * 0.96, y: h))
        path.addLine(to: CGPoint(x: w, y: h * 0.86))
        path.addLine(to: CGPoint(x: w * 0.88, y: h * 0.74))
        path.addCurve(
            to: CGPoint(x: w * 0.70, y: 0),
            control1: CGPoint(x: w * 0.80, y: h * 0.62),
            control2: CGPoint(x: w * 0.70, y: h * 0.34)
        )
        path.closeSubpath()
        return path
    }
}
