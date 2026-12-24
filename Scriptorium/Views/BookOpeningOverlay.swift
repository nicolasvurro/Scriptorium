//
//  BookOpeningOverlay.swift
//  Scriptorium
//

import PDFKit
import SwiftUI

/// Dati necessari per animare l'apertura fisica di un volume dalla libreria al leggio.
struct BookOpeningRequest: Identifiable, Equatable {
    let id = UUID()
    let entry: LibraryEntry
    let pdfURL: URL
    let targetSpreadIndex: Int

    static func == (lhs: BookOpeningRequest, rhs: BookOpeningRequest) -> Bool {
        lhs.id == rhs.id
    }
}

/// Animazione cinematografica di un libro chiuso che si posa sullo scrittoio e apre realmente la copertina.
struct BookOpeningOverlay: View {
    let request: BookOpeningRequest
    let isLampLit: Bool
    let onComplete: () -> Void

    @Environment(\.displayScale) private var displayScale

    @State private var phaseProgress: Double = 0.0
    @State private var coverSnapshot: Image?
    @State private var leftPageSnapshot: Image?
    @State private var rightPageSnapshot: Image?
    @State private var pageAspectRatio: CGFloat = 0.70

    var body: some View {
        GeometryReader { geometry in
            let isTwoPage = shouldShowSpread(for: geometry.size)
            let layout = computeBookLayout(in: geometry.size, showSpread: isTwoPage)

            ZStack {
                ScriptoriumDeskBackground(isLampLit: isLampLit)
                    .ignoresSafeArea()

                AnimatedOpeningBook(
                    entry: request.entry,
                    coverImage: coverSnapshot,
                    leftPageImage: leftPageSnapshot,
                    rightPageImage: rightPageSnapshot,
                    pageSize: layout.pageSize,
                    isTwoPage: isTwoPage,
                    progress: phaseProgress
                )
                .frame(width: layout.totalWidth, height: layout.totalHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                prepareSnapshots(in: geometry.size, showSpread: isTwoPage)
                startAnimation()
            }
        }
    }

    // MARK: - Sizing (allineato a BookSpreadView per un passaggio invisibile)

    private struct Layout {
        let pageSize: CGSize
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

    private func computeBookLayout(in containerSize: CGSize, showSpread: Bool) -> Layout {
        let paddedWidth = max(containerSize.width - 60, 220)
        let paddedHeight = max(containerSize.height - 164, 260)
        let availableW = max(paddedWidth - 60, 160)
        let availableH = max(paddedHeight - 32, 200)
        let factor: CGFloat = showSpread ? 2.0 : 1.0

        let pageWidth = min(availableW / factor, availableH * pageAspectRatio)
        let pageHeight = pageWidth / pageAspectRatio

        return Layout(
            pageSize: CGSize(width: pageWidth, height: pageHeight),
            totalWidth: pageWidth * factor + 48,
            totalHeight: pageHeight + 24
        )
    }

    private func prepareSnapshots(in containerSize: CGSize, showSpread: Bool) {
        guard let document = PDFDocument(url: request.pdfURL), document.pageCount > 0 else {
            return
        }

        if let firstPage = document.page(at: 0) {
            let natural = PDFPageRenderer.displaySize(for: firstPage)
            if natural.width > 0, natural.height > 0 {
                pageAspectRatio = natural.width / natural.height
            }
        }

        let layout = computeBookLayout(in: containerSize, showSpread: showSpread)
        if let coverPage = document.page(at: 0) {
            coverSnapshot = PDFPageRenderer.renderImage(
                for: coverPage,
                targetSize: layout.pageSize,
                scale: displayScale
            )
        }

        let leftIndex = showSpread ? request.targetSpreadIndex * 2 : request.targetSpreadIndex
        let rightIndex = leftIndex + 1

        if leftIndex >= 0, leftIndex < document.pageCount, let leftPage = document.page(at: leftIndex) {
            leftPageSnapshot = PDFPageRenderer.renderImage(
                for: leftPage,
                targetSize: layout.pageSize,
                scale: displayScale
            )
        }
        if showSpread, rightIndex >= 0, rightIndex < document.pageCount, let rightPage = document.page(at: rightIndex) {
            rightPageSnapshot = PDFPageRenderer.renderImage(
                for: rightPage,
                targetSize: layout.pageSize,
                scale: displayScale
            )
        }
    }

    private func startAnimation() {
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
            phaseProgress = 0
        }

        Task { @MainActor in
            await Task.yield()
            // Fase fluida: estrazione e posa (0...0.28) + apertura reale copertina (0.28...1.0)
            withAnimation(.timingCurve(0.22, 0.78, 0.24, 1.0, duration: 1.08)) {
                phaseProgress = 1.0
            }
            try? await Task.sleep(for: .milliseconds(1120))
            onComplete()
        }
    }
}

/// Corpo `Animatable` dell'apertura reale: prima si avvicina chiuso, poi il piatto anteriore
/// ruota attorno alla cerniera del dorso (`anchor: .leading` applicato PRIMA dell'offset).
private struct AnimatedOpeningBook: View, Animatable {
    let entry: LibraryEntry
    let coverImage: Image?
    let leftPageImage: Image?
    let rightPageImage: Image?
    let pageSize: CGSize
    let isTwoPage: Bool
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private var settleProgress: Double {
        min(max(progress / 0.28, 0.0), 1.0)
    }

    private var openProgress: Double {
        min(max((progress - 0.28) / 0.72, 0.0), 1.0)
    }

    private var leather: (top: Color, bottom: Color) {
        let palette = ScriptoriumPalette.leatherCovers
        return palette[entry.coverColorIndex % palette.count]
    }

    var body: some View {
        let easeSettle = 1.0 - pow(1.0 - settleProgress, 3.0)
        let scale = 0.68 + 0.32 * easeSettle
        let verticalLift = (1.0 - easeSettle) * 42.0
        let w = pageSize.width
        let h = pageSize.height

        // Mentre la copertina si apre da destra verso sinistra, l'intero volume si sposta
        // così lo spread aperto termina perfettamente centrato sullo scrittoio.
        let centerShift = isTwoPage ? (-w * 0.5 * (1.0 - openProgress)) : 0.0
        let coverAngle = isTwoPage ? (-180.0 * openProgress) : (-105.0 * openProgress)
        let isPastHalfway = openProgress >= 0.5
        let shadowIntensity = sin(openProgress * Double.pi)

        ZStack {
            // 1. Piatto posteriore e blocco pagine destro (rivelati mentre la copertina si solleva)
            ZStack {
                // Retro copertina rigida leggermente sporgente
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.20, green: 0.14, blue: 0.115),
                                Color(red: 0.125, green: 0.085, blue: 0.07)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(
                        width: isTwoPage ? (w * 2 + 32) : (w + 26),
                        height: h + 22
                    )
                    .opacity(openProgress > 0.02 ? min(1.0, openProgress * 2.2) : 0.0)
                    .shadow(color: Color.black.opacity(0.58), radius: 30, x: 0, y: 20)

                // Pagina destra (svelata sotto la copertina anteriore)
                pageContent(image: isTwoPage ? rightPageImage : leftPageImage, size: pageSize)
                    .overlay {
                        Color.black.opacity(0.28 * shadowIntensity)
                    }
                    .overlay(alignment: .trailing) {
                        // Taglio pagine destro del libro chiuso
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.94, green: 0.90, blue: 0.81),
                                        Color(red: 0.78, green: 0.72, blue: 0.61)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 8)
                            .offset(x: 8)
                    }
                    .offset(x: isTwoPage ? w * 0.5 : 0)

                // Pagina sinistra già distesa sotto il piatto che sta arrivando
                if isTwoPage && openProgress > 0.35 {
                    pageContent(image: leftPageImage, size: pageSize)
                        .opacity(min(1.0, (openProgress - 0.35) / 0.25))
                        .offset(x: -w * 0.5)
                }
            }

            // 2. Copertina anteriore incernierata sul dorso sinistro (rotation3DEffect PRIMA dell'offset!)
            ZStack {
                if isPastHalfway && isTwoPage {
                    // Interno della copertina / pagina sinistra pre-ribaltata per restare dritta a -180°
                    pageContent(image: leftPageImage, size: pageSize)
                        .scaleEffect(x: -1, y: 1)
                        .overlay {
                            LinearGradient(
                                colors: [Color.black.opacity(0.18 * shadowIntensity), .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                } else {
                    frontCoverFace(size: pageSize)
                        .overlay {
                            Color.black.opacity(0.22 * shadowIntensity)
                        }
                }
            }
            .frame(width: w, height: h)
            .shadow(color: Color.black.opacity(0.42 * shadowIntensity + 0.26), radius: 20, x: -4, y: 10)
            .rotation3DEffect(
                .degrees(coverAngle),
                axis: (x: 0, y: 1, z: 0),
                anchor: .leading,
                perspective: 0.34
            )
            // L'offset sposta il perno sinistro esattamente su x = 0 (piega centrale dello spread)
            .offset(x: isTwoPage ? w * 0.5 : 0)
            .opacity(isTwoPage ? 1.0 : (1.0 - max(0, (openProgress - 0.72) / 0.28)))
        }
        .offset(x: centerShift, y: verticalLift)
        .scaleEffect(scale)
    }

    private func frontCoverFace(size: CGSize) -> some View {
        ZStack {
            if let coverImage {
                coverImage
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .overlay {
                        Color(red: 0.90, green: 0.78, blue: 0.60, opacity: 0.40)
                            .blendMode(.multiply)
                    }
            } else {
                LinearGradient(
                    colors: [leather.top, leather.bottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay {
                    VStack(spacing: 14) {
                        ScriptoriumOrnamentRule(width: size.width * 0.45)
                        Text(entry.title)
                            .font(.system(size: 18, weight: .semibold, design: .serif))
                            .foregroundStyle(ScriptoriumPalette.brassHighlight)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 18)
                        ScriptoriumOrnamentRule(width: size.width * 0.35)
                    }
                }
            }

            // Cordonatura del dorso sinistro
            HStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.black.opacity(0.36), Color.white.opacity(0.08), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 14)
                Spacer()
            }

            // Fine filetto dorato perimetrale
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(ScriptoriumPalette.antiqueGold.opacity(0.38), lineWidth: 1.0)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func pageContent(image: Image?, size: CGSize) -> some View {
        ZStack {
            ScriptoriumPalette.parchmentLight
            if let image {
                image
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            }
            Color(red: 0.985, green: 0.955, blue: 0.885)
                .blendMode(.multiply)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}
