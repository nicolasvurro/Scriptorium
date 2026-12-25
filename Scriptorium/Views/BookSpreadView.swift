//
//  BookSpreadView.swift
//  Scriptorium
//

import PDFKit
import SwiftUI

/// Vista principale del codice aperto sullo scrittoio dello Scriptorium.
/// Quando un PDF è aperto renderizza il motore 3D nativo SceneKit (`Book3DSceneView`)
/// con la fisica di curvatura `LeafMeshPhysics` e ombre reali della lampada a olio.
struct BookSpreadView: View {
    @Bindable var state: ReaderState
    var onOpenPDF: (() -> Void)?
    var onOpenLibrary: (() -> Void)?

    @State private var projectedLeftRect: CGRect = .zero
    @State private var projectedRightRect: CGRect = .zero

    var body: some View {
        GeometryReader { geometry in
            let showSpread = shouldShowSpread(for: geometry.size)

            ZStack {
                // Pre-montato in modo permanente (in pausa finché la libreria è aperta -> 0% GPU a riposo, 0 ms al clic!)
                ZStack(alignment: .topLeading) {
                    Book3DSceneView(state: state) { leftRect, rightRect in
                        projectedLeftRect = leftRect
                        projectedRightRect = rightRect
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .allowsHitTesting(state.hasDocument && !state.isLibraryPresented && state.selectedTool == .none)

                    // Overlay annotazioni 2D allineato via `projectPoint` quando uno strumento è attivo
                    if state.hasDocument && !state.isLibraryPresented && state.selectedTool != .none {
                        if let leftIndex = state.leftPageIndex,
                           projectedLeftRect.width > 10,
                           projectedLeftRect.height > 10 {
                            AnnotationCanvasView(
                                state: state,
                                pageIndex: leftIndex,
                                pageSize: projectedLeftRect.size
                            )
                            .id(leftIndex)
                            .position(x: projectedLeftRect.midX, y: projectedLeftRect.midY)
                        }

                        if let rightIndex = state.rightPageIndex,
                           projectedRightRect.width > 10,
                           projectedRightRect.height > 10 {
                            AnnotationCanvasView(
                                state: state,
                                pageIndex: rightIndex,
                                pageSize: projectedRightRect.size
                            )
                            .id(rightIndex)
                            .position(x: projectedRightRect.midX, y: projectedRightRect.midY)
                        }
                    }

                    // Fettuccia segnalibro bordeaux che spunta dal bordo superiore del codice
                    if state.hasDocument && state.isCurrentSpreadBookmarked && projectedRightRect.width > 20 {
                        BookmarkRibbonView()
                            .position(
                                x: projectedRightRect.maxX - 38,
                                y: max(projectedRightRect.minY + 12, 16)
                            )
                            .transition(.move(edge: .top).combined(with: .opacity))
                            .allowsHitTesting(false)
                    }
                }
                .opacity(state.hasDocument ? 1 : 0)
                .allowsHitTesting(state.hasDocument && !state.isLibraryPresented)
                .animation(.easeInOut(duration: 0.22), value: state.isCurrentSpreadBookmarked)

                if !state.hasDocument {
                    emptyCodexView(in: geometry.size, showSpread: showSpread)
                        .padding(.horizontal, 30)
                        .padding(.top, 78)
                        .padding(.bottom, 86)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                state.updateTwoPageMode(showSpread)
            }
            .onChange(of: showSpread) { _, newValue in
                state.updateTwoPageMode(newValue)
            }
        }
    }

    private func shouldShowSpread(for size: CGSize) -> Bool {
        #if os(macOS)
        return true
        #else
        return size.width > size.height
        #endif
    }

    // MARK: - Empty Codex Spread (Ex Libris)

    @ViewBuilder
    private func emptyCodexView(in containerSize: CGSize, showSpread: Bool) -> some View {
        let aspectRatio: CGFloat = 0.70
        let factor: CGFloat = showSpread ? 2.0 : 1.0
        let availableW = max(containerSize.width - 64, 160)
        let availableH = max(containerSize.height - 40, 200)
        let pageW = min(availableW / factor, availableH * aspectRatio)
        let pageH = pageW / aspectRatio
        let totalW = pageW * factor + 28
        let totalH = pageH + 24

        ZStack {
            // Copertina rigida scura in cuoio con angoli in ottone
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.20, green: 0.14, blue: 0.115),
                            Color(red: 0.125, green: 0.085, blue: 0.07),
                            Color(red: 0.175, green: 0.12, blue: 0.095)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: totalW, height: totalH)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(ScriptoriumPalette.antiqueGold.opacity(0.24), lineWidth: 0.75)
                        .padding(4.5)
                )
                .shadow(color: Color.black.opacity(0.62), radius: 32, x: 0, y: 22)

            // Pagine in pergamena con Ex Libris
            ZStack {
                ScriptoriumPalette.parchmentLight

                if showSpread {
                    HStack(spacing: 0) {
                        exLibrisLeftPage
                            .frame(width: pageW, height: pageH)
                        exLibrisRightPage
                            .frame(width: pageW, height: pageH)
                    }
                } else {
                    exLibrisRightPage
                        .frame(width: pageW, height: pageH)
                }

                // Patina pergamena calda
                RadialGradient(
                    colors: [
                        Color.white.opacity(0.14),
                        ScriptoriumPalette.parchmentWarm.opacity(0.38)
                    ],
                    center: .center,
                    startRadius: 70,
                    endRadius: 560
                )
                .blendMode(.multiply)
                .allowsHitTesting(false)

                if showSpread {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.36),
                            .init(color: .black.opacity(0.10), location: 0.48),
                            .init(color: .black.opacity(0.34), location: 0.50),
                            .init(color: .black.opacity(0.10), location: 0.52),
                            .init(color: .clear, location: 0.64)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .allowsHitTesting(false)
                }
            }
            .frame(width: pageW * factor, height: pageH)
            .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
        }
    }

    private var exLibrisLeftPage: some View {
        VStack(spacing: 12) {
            Text("EX LIBRIS")
                .font(.system(size: 11.5, weight: .semibold, design: .serif))
                .tracking(3.6)
                .foregroundStyle(ScriptoriumPalette.parchmentInkMuted.opacity(0.62))

            ScriptoriumOrnamentRule(width: 72, color: ScriptoriumPalette.antiqueGold.opacity(0.5))

            Text("Nulla dies sine linea")
                .font(.system(size: 11.5, design: .serif).italic())
                .foregroundStyle(ScriptoriumPalette.parchmentInkMuted.opacity(0.48))
        }
    }

    private var exLibrisRightPage: some View {
        VStack(spacing: 16) {
            ScriptoriumOrnamentRule(width: 84, color: ScriptoriumPalette.antiqueGold.opacity(0.65))

            Text("Scriptorium")
                .font(.system(size: 28, weight: .medium, design: .serif))
                .foregroundStyle(ScriptoriumPalette.parchmentInk)

            Text("Apri un volume in PDF sullo scrittoio\nper iniziare la lettura e le glosse.")
                .font(.system(size: 13, design: .serif))
                .multilineTextAlignment(.center)
                .foregroundStyle(ScriptoriumPalette.parchmentInkMuted.opacity(0.82))

            ScriptoriumOrnamentRule(width: 58, color: ScriptoriumPalette.antiqueGold.opacity(0.42))

            VStack(spacing: 10) {
                if let onOpenPDF {
                    Button(action: onOpenPDF) {
                        HStack(spacing: 7) {
                            Image(systemName: "folder")
                                .font(.system(size: 12.5, weight: .medium))
                            Text("Apri un PDF")
                                .font(.system(size: 13, weight: .medium, design: .serif))
                        }
                        .foregroundStyle(ScriptoriumPalette.parchmentLight)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [ScriptoriumPalette.waxCrimson, ScriptoriumPalette.waxDeep],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(ScriptoriumPalette.antiqueGold.opacity(0.45), lineWidth: 0.7)
                        )
                        .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                    }
                    .buttonStyle(.plain)
                }

                if let onOpenLibrary {
                    Button(action: onOpenLibrary) {
                        HStack(spacing: 6) {
                            Image(systemName: "books.vertical")
                                .font(.system(size: 12, weight: .medium))
                            Text(
                                state.libraryEntries.isEmpty
                                    ? "Apri la libreria"
                                    : "Apri la libreria (\(state.libraryEntries.count))"
                            )
                            .font(.system(size: 12.5, weight: .medium, design: .serif))
                        }
                        .foregroundStyle(ScriptoriumPalette.parchmentInk)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .strokeBorder(ScriptoriumPalette.parchmentInkMuted.opacity(0.35), lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 4)
        }
        .padding(24)
    }
}

/// Fettuccia segnalibro in seta bordeaux con sottile impuntura dorata.
private struct BookmarkRibbonView: View {
    var body: some View {
        BookmarkRibbonShape()
            .fill(
                LinearGradient(
                    colors: [
                        ScriptoriumPalette.waxCrimson,
                        ScriptoriumPalette.waxDeep
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .overlay(
                BookmarkRibbonShape()
                    .stroke(ScriptoriumPalette.antiqueGold.opacity(0.45), lineWidth: 0.6)
                    .padding(.horizontal, 2)
            )
            .frame(width: 17, height: 46)
            .shadow(color: Color.black.opacity(0.36), radius: 4, x: 0, y: 3)
    }
}

private struct BookmarkRibbonShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 9))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
