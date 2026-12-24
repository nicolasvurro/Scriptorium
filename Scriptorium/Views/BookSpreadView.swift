//
//  BookSpreadView.swift
//  Scriptorium
//

import PDFKit
import SwiftUI

/// Vista skeuomorfica del libro fisico aperto sulla scrivania.
struct BookSpreadView: View {
    @Bindable var state: ReaderState

    /// Spessore massimo (in punti) del blocco pagine laterale.
    private let maxStackThickness: CGFloat = 18
    private let minStackThickness: CGFloat = 3
    private let coverOverhangHorizontal: CGFloat = 12
    private let coverOverhangVertical: CGFloat = 10

    var body: some View {
        GeometryReader { geometry in
            let showSpread = shouldShowSpread(for: geometry.size)
            let layout = computeLayout(in: geometry.size, showSpread: showSpread)

            ZStack {
                bookAssembly(layout: layout, showSpread: showSpread)
                    .frame(width: layout.totalWidth, height: layout.totalHeight)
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

    // MARK: - Layout

    private struct BookLayout {
        let pageSize: CGSize
        let leftStackWidth: CGFloat
        let rightStackWidth: CGFloat
        let pagesBlockWidth: CGFloat
        let pagesBlockHeight: CGFloat
        let totalWidth: CGFloat
        let totalHeight: CGFloat
    }

    private func shouldShowSpread(for size: CGSize) -> Bool {
        #if os(macOS)
        return true
        #else
        return size.width > size.height
        #endif
    }

    private func referencePageAspectRatio() -> CGFloat {
        guard let page = state.leftPage ?? state.rightPage else {
            return 0.70 // Proporzione classica di un libro stampato
        }
        let size = PDFPageRenderer.displaySize(for: page)
        guard size.width > 0, size.height > 0 else { return 0.70 }
        return size.width / size.height
    }

    private func computeLayout(in containerSize: CGSize, showSpread: Bool) -> BookLayout {
        let leftStack = stackWidth(for: state.readRatio, compact: !showSpread)
        let rightStack = stackWidth(for: state.remainingRatio, compact: !showSpread)

        let reservedHorizontal = leftStack + rightStack + (coverOverhangHorizontal * 2) + 8
        let reservedVertical = (coverOverhangVertical * 2) + 8

        let availableWidth = max(containerSize.width - reservedHorizontal, 160)
        let availableHeight = max(containerSize.height - reservedVertical, 200)

        let aspectRatio = referencePageAspectRatio()
        let pageCountFactor: CGFloat = showSpread ? 2.0 : 1.0

        let maxPageWidthByWidth = availableWidth / pageCountFactor
        let maxPageWidthByHeight = availableHeight * aspectRatio

        let pageWidth = min(maxPageWidthByWidth, maxPageWidthByHeight)
        let pageHeight = pageWidth / aspectRatio

        let pagesBlockWidth = pageWidth * pageCountFactor
        let totalWidth = pagesBlockWidth + leftStack + rightStack + (coverOverhangHorizontal * 2)
        let totalHeight = pageHeight + (coverOverhangVertical * 2)

        return BookLayout(
            pageSize: CGSize(width: pageWidth, height: pageHeight),
            leftStackWidth: leftStack,
            rightStackWidth: rightStack,
            pagesBlockWidth: pagesBlockWidth,
            pagesBlockHeight: pageHeight,
            totalWidth: totalWidth,
            totalHeight: totalHeight
        )
    }

    private func stackWidth(for ratio: Double, compact: Bool) -> CGFloat {
        let effectiveMax = compact ? maxStackThickness * 0.65 : maxStackThickness
        let effectiveMin = compact ? 2.0 : minStackThickness
        let clamped = min(max(CGFloat(ratio), 0), 1)
        return effectiveMin + (effectiveMax - effectiveMin) * clamped
    }

    // MARK: - Book Assembly

    @ViewBuilder
    private func bookAssembly(layout: BookLayout, showSpread: Bool) -> some View {
        ZStack {
            // Copertina rigida scura leggermente sporgente sotto le pagine
            HardcoverBackground(showSpread: showSpread)
                .frame(width: layout.totalWidth, height: layout.totalHeight)
                .shadow(color: Color.black.opacity(0.42), radius: 26, x: 0, y: 18)
                .shadow(color: Color.black.opacity(0.24), radius: 6, x: 0, y: 4)

            // Blocco pagine (spessori laterali + fogli + patina calda + piega centrale)
            HStack(spacing: 0) {
                PageEdgeStackView(side: .left, thickness: layout.leftStackWidth)
                    .frame(width: layout.leftStackWidth, height: layout.pagesBlockHeight)

                pagesSurface(layout: layout, showSpread: showSpread)
                    .frame(width: layout.pagesBlockWidth, height: layout.pagesBlockHeight)

                PageEdgeStackView(side: .right, thickness: layout.rightStackWidth)
                    .frame(width: layout.rightStackWidth, height: layout.pagesBlockHeight)
            }
            .shadow(color: Color.black.opacity(0.32), radius: 6, x: 0, y: 3)
            .overlay(alignment: .topTrailing) {
                if state.isCurrentSpreadBookmarked {
                    BookmarkRibbonView()
                        .offset(x: -(layout.rightStackWidth + 32), y: -6)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: state.currentSpreadIndex)
        .animation(.easeInOut(duration: 0.2), value: state.isCurrentSpreadBookmarked)
    }

    @ViewBuilder
    private func pagesSurface(layout: BookLayout, showSpread: Bool) -> some View {
        ZStack {
            // Base carta neutra bianca su cui si applicano contenuto PDF e tinta multiply
            Color.white

            if state.hasDocument {
                if showSpread {
                    HStack(spacing: 0) {
                        pageSlot(page: state.leftPage, pageIndex: state.leftPageIndex, size: layout.pageSize)
                        pageSlot(page: state.rightPage, pageIndex: state.rightPageIndex, size: layout.pageSize)
                    }
                } else {
                    pageSlot(page: state.leftPage, pageIndex: state.leftPageIndex, size: layout.pageSize)
                }
            } else {
                emptyBookSpread(layout: layout, showSpread: showSpread)
            }

            // Effetto carta calda/ingiallita con blendMode(.multiply)
            WarmPaperOverlay()
                .allowsHitTesting(false)

            // Ombra morbida nella piega centrale (gutter) oppure lungo il dorso in modalità singola
            if showSpread {
                GutterShadowOverlay()
                    .allowsHitTesting(false)
            } else {
                SinglePageBindingShadow()
                    .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .stroke(Color.black.opacity(0.10), lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private func pageSlot(page: PDFPage?, pageIndex: Int?, size: CGSize) -> some View {
        ZStack {
            Color.white

            if let page {
                let fittedSize = fittedPageSize(for: page, inside: size)
                ZStack {
                    PDFPageImageView(page: page, targetSize: fittedSize)
                        .frame(width: fittedSize.width, height: fittedSize.height)
                        .id(pageIndex ?? -1)

                    if let pageIndex {
                        AnnotationCanvasView(
                            state: state,
                            pageIndex: pageIndex,
                            pageSize: fittedSize
                        )
                        .id(pageIndex)
                    }
                }
                .frame(width: fittedSize.width, height: fittedSize.height)
            } else {
                // Foglio di chiusura leggermente più calmo quando lo spread è dispari
                Color(red: 0.99, green: 0.985, blue: 0.97)
                    .overlay(
                        VStack(spacing: 8) {
                            Image(systemName: "book.closed")
                                .font(.title2)
                                .foregroundStyle(Color.brown.opacity(0.25))
                            Text("Fine del libro")
                                .font(.caption.italic())
                                .foregroundStyle(Color.brown.opacity(0.35))
                        }
                    )
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func fittedPageSize(for page: PDFPage, inside containerSize: CGSize) -> CGSize {
        let natural = PDFPageRenderer.displaySize(for: page)
        guard natural.width > 0, natural.height > 0,
              containerSize.width > 0, containerSize.height > 0 else {
            return containerSize
        }
        let scale = min(containerSize.width / natural.width, containerSize.height / natural.height)
        return CGSize(width: natural.width * scale, height: natural.height * scale)
    }

    @ViewBuilder
    private func emptyBookSpread(layout: BookLayout, showSpread: Bool) -> some View {
        let placeholderContent = VStack(spacing: 14) {
            Image(systemName: "book.pages")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(Color(red: 0.42, green: 0.34, blue: 0.27).opacity(0.55))

            Text("Scriptorium")
                .font(.system(size: 24, weight: .medium, design: .serif))
                .foregroundStyle(Color(red: 0.24, green: 0.19, blue: 0.15).opacity(0.85))

            Text("Apri un file PDF dalla barra superiore\nper iniziare la lettura.")
                .font(.system(size: 13, design: .serif))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(red: 0.36, green: 0.29, blue: 0.23).opacity(0.65))
        }
        .padding(24)

        if showSpread {
            HStack(spacing: 0) {
                VStack(spacing: 10) {
                    Text("EX LIBRIS")
                        .font(.system(size: 11, weight: .semibold, design: .serif))
                        .tracking(3)
                        .foregroundStyle(Color(red: 0.42, green: 0.34, blue: 0.27).opacity(0.45))
                    Rectangle()
                        .fill(Color(red: 0.42, green: 0.34, blue: 0.27).opacity(0.18))
                        .frame(width: 56, height: 0.75)
                }
                .frame(width: layout.pageSize.width, height: layout.pageSize.height)

                placeholderContent
                    .frame(width: layout.pageSize.width, height: layout.pageSize.height)
            }
        } else {
            placeholderContent
                .frame(width: layout.pageSize.width, height: layout.pageSize.height)
        }
    }
}

// MARK: - Subcomponents

private enum PageEdgeSide {
    case left
    case right
}

/// Copertina rigida scura in stile tela/pelle rilegata, leggermente sporgente sotto le pagine.
private struct HardcoverBackground: View {
    let showSpread: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.20, green: 0.155, blue: 0.13),
                            Color(red: 0.145, green: 0.11, blue: 0.092),
                            Color(red: 0.18, green: 0.14, blue: 0.115)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // Rilievo sottile del dorso centrale
            if showSpread {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.44),
                        .init(color: .black.opacity(0.32), location: 0.485),
                        .init(color: .white.opacity(0.05), location: 0.50),
                        .init(color: .black.opacity(0.32), location: 0.515),
                        .init(color: .clear, location: 0.56)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            // Bordo interno lucido come rilegatura rigida
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.14),
                            Color.black.opacity(0.35)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )

            // Leggera cornice interna incisa
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.white.opacity(0.045), lineWidth: 0.75)
                .padding(4)
        }
    }
}

/// Blocco di pagine laterali simulato con righe verticali sottili.
private struct PageEdgeStackView: View {
    let side: PageEdgeSide
    let thickness: CGFloat

    var body: some View {
        ZStack {
            // Base avorio del taglio pagine
            LinearGradient(
                colors: side == .left
                    ? [
                        Color(red: 0.80, green: 0.76, blue: 0.68),
                        Color(red: 0.91, green: 0.87, blue: 0.79),
                        Color(red: 0.95, green: 0.92, blue: 0.85)
                    ]
                    : [
                        Color(red: 0.95, green: 0.92, blue: 0.85),
                        Color(red: 0.91, green: 0.87, blue: 0.79),
                        Color(red: 0.80, green: 0.76, blue: 0.68)
                    ],
                startPoint: .leading,
                endPoint: .trailing
            )

            // Righe verticali sottili per simulare i singoli fogli impilati
            Canvas { context, size in
                let step: CGFloat = 1.65
                var x: CGFloat = 0.8
                var index = 0
                while x < size.width {
                    let isDarker = (index % 2 == 0)
                    let opacity = isDarker ? 0.22 : 0.09
                    let color = Color(red: 0.38, green: 0.31, blue: 0.22).opacity(opacity)

                    var path = Path()
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(path, with: .color(color), lineWidth: 0.55)

                    x += step
                    index += 1
                }
            }

            // Ombra leggera verso la copertina superiore/inferiore
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.16), location: 0.0),
                    .init(color: .clear, location: 0.05),
                    .init(color: .clear, location: 0.95),
                    .init(color: .black.opacity(0.18), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(width: thickness)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: side == .left ? 2 : 0,
                bottomLeadingRadius: side == .left ? 2 : 0,
                bottomTrailingRadius: side == .right ? 2 : 0,
                topTrailingRadius: side == .right ? 2 : 0
            )
        )
    }
}

/// Overlay carta calda/ingiallita applicato sopra le pagine con `.blendMode(.multiply)`.
private struct WarmPaperOverlay: View {
    var body: some View {
        ZStack {
            // Tinta calda di base
            Color(red: 0.985, green: 0.955, blue: 0.885)

            // Vignettatura ambrata molto morbida lungo i bordi esterni
            RadialGradient(
                colors: [
                    Color.white.opacity(0.15),
                    Color(red: 0.94, green: 0.88, blue: 0.77).opacity(0.32)
                ],
                center: .center,
                startRadius: 80,
                endRadius: 560
            )
        }
        .blendMode(.multiply)
    }
}

/// Ombra morbida nella piega centrale (gutter) tra le due pagine dello spread.
private struct GutterShadowOverlay: View {
    var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.36),
                    .init(color: .white.opacity(0.12), location: 0.43),
                    .init(color: .black.opacity(0.05), location: 0.465),
                    .init(color: .black.opacity(0.14), location: 0.488),
                    .init(color: .black.opacity(0.30), location: 0.50),
                    .init(color: .black.opacity(0.14), location: 0.512),
                    .init(color: .black.opacity(0.05), location: 0.535),
                    .init(color: .white.opacity(0.12), location: 0.57),
                    .init(color: .clear, location: 0.64)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            // Linea finissima di cucitura nel centro
            Rectangle()
                .fill(Color.black.opacity(0.22))
                .frame(width: 0.8)
        }
    }
}

/// Leggera ombra sul lato sinistro per la visualizzazione a pagina singola.
private struct SinglePageBindingShadow: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.18), location: 0.0),
                .init(color: .black.opacity(0.06), location: 0.04),
                .init(color: .white.opacity(0.08), location: 0.08),
                .init(color: .clear, location: 0.14)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}

/// Piccola fettuccia segnalibro in seta bordeaux che spunta dal bordo superiore.
private struct BookmarkRibbonView: View {
    var body: some View {
        BookmarkRibbonShape()
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: 0.64, green: 0.14, blue: 0.17),
                        Color(red: 0.48, green: 0.09, blue: 0.12)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: 16, height: 42)
            .shadow(color: Color.black.opacity(0.28), radius: 3, x: 0, y: 2)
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
