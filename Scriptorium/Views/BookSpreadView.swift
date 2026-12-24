//
//  BookSpreadView.swift
//  Scriptorium
//

import PDFKit
import SwiftUI

/// Vista skeuomorfica del codice fisico aperto sullo scrittoio dello Scriptorium,
/// con sfoglio 3D reale controllabile sia con trascinamento diretto che con tastiera/pulsanti.
struct BookSpreadView: View {
    @Bindable var state: ReaderState
    var onOpenPDF: (() -> Void)?
    var onOpenLibrary: (() -> Void)?

    @Environment(\.displayScale) private var displayScale

    /// Sessione di sfoglio attiva (interattiva o animata).
    @State private var activeTurn: PageTurnSession?
    @State private var turnProgress: Double = 0
    @State private var turnSlantBias: Double = 0.18 // -1 alto, 0 centro, +1 basso
    @State private var isDraggingTurn = false
    @State private var turnCompletionTask: Task<Void, Never>?

    /// Suggerimento visivo discreto al passaggio del puntatore sui bordi esterni.
    @State private var hoveredEdge: PageEdgeSide?

    private let maxStackThickness: CGFloat = 20
    private let minStackThickness: CGFloat = 3.5
    private let coverOverhangHorizontal: CGFloat = 14
    private let coverOverhangVertical: CGFloat = 12

    /// Durata calibrata di uno sfoglio completo avviato da pulsante/tastiera/click.
    private let animatedTurnDuration: Double = 0.78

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
                cancelTurnImmediately()
                state.updateTwoPageMode(newValue)
            }
            .onChange(of: state.turnRequestID) { _, _ in
                startAnimatedTurn(
                    direction: state.requestedTurnDirection,
                    pageSize: layout.pageSize,
                    showSpread: showSpread
                )
            }
            .onChange(of: state.currentDocumentKey) { _, _ in
                cancelTurnImmediately()
            }
            .onChange(of: state.selectedTool) { _, newTool in
                if newTool != .none {
                    hoveredEdge = nil
                }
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
            return 0.70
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
        let effectiveMin = compact ? 2.5 : minStackThickness
        let clamped = min(max(CGFloat(ratio), 0), 1)
        return effectiveMin + (effectiveMax - effectiveMin) * clamped
    }

    // MARK: - Turn Snapshot Engine

    private struct RenderedPageSnapshot {
        let image: Image?
        let fittedSize: CGSize
        let strokes: [AnnotationStroke]
        let isExplicitEndPage: Bool
    }

    private struct PageTurnSession {
        let direction: PageTurnDirection
        let fromSpreadIndex: Int
        let toSpreadIndex: Int
        let isTwoPage: Bool
        let pageSize: CGSize
        let oldLeft: RenderedPageSnapshot
        let oldRight: RenderedPageSnapshot?
        let newLeft: RenderedPageSnapshot
        let newRight: RenderedPageSnapshot?
    }

    private func makeSnapshot(for pageIndex: Int?, pageSize: CGSize) -> RenderedPageSnapshot {
        guard let pageIndex,
              let document = state.pdfDocument,
              pageIndex >= 0,
              pageIndex < document.pageCount,
              let page = document.page(at: pageIndex) else {
            return RenderedPageSnapshot(
                image: nil,
                fittedSize: pageSize,
                strokes: [],
                isExplicitEndPage: true
            )
        }

        let fitted = fittedPageSize(for: page, inside: pageSize)
        let image = PDFPageRenderer.renderImage(
            for: page,
            targetSize: fitted,
            scale: displayScale
        )
        return RenderedPageSnapshot(
            image: image,
            fittedSize: fitted,
            strokes: state.strokes(for: pageIndex),
            isExplicitEndPage: false
        )
    }

    private func makeTurnSession(
        direction: PageTurnDirection,
        fromSpread: Int,
        toSpread: Int,
        pageSize: CGSize,
        showSpread: Bool
    ) -> PageTurnSession {
        if showSpread {
            let oldLeftIndex = fromSpread * 2
            let oldRightIndex = oldLeftIndex + 1
            let newLeftIndex = toSpread * 2
            let newRightIndex = newLeftIndex + 1
            let pageCount = state.pageCount

            return PageTurnSession(
                direction: direction,
                fromSpreadIndex: fromSpread,
                toSpreadIndex: toSpread,
                isTwoPage: true,
                pageSize: pageSize,
                oldLeft: makeSnapshot(for: oldLeftIndex < pageCount ? oldLeftIndex : nil, pageSize: pageSize),
                oldRight: makeSnapshot(for: oldRightIndex < pageCount ? oldRightIndex : nil, pageSize: pageSize),
                newLeft: makeSnapshot(for: newLeftIndex < pageCount ? newLeftIndex : nil, pageSize: pageSize),
                newRight: makeSnapshot(for: newRightIndex < pageCount ? newRightIndex : nil, pageSize: pageSize)
            )
        } else {
            return PageTurnSession(
                direction: direction,
                fromSpreadIndex: fromSpread,
                toSpreadIndex: toSpread,
                isTwoPage: false,
                pageSize: pageSize,
                oldLeft: makeSnapshot(for: fromSpread, pageSize: pageSize),
                oldRight: nil,
                newLeft: makeSnapshot(for: toSpread, pageSize: pageSize),
                newRight: nil
            )
        }
    }

    private func startAnimatedTurn(
        direction: PageTurnDirection,
        pageSize: CGSize,
        showSpread: Bool
    ) {
        guard state.hasDocument else { return }

        // Se c'è già uno sfoglio in corso (es. pressioni rapide su → →),
        // completa subito quello precedente così la navigazione resta rapida e reattiva.
        if let existing = activeTurn {
            turnCompletionTask?.cancel()
            turnCompletionTask = nil
            state.commitTurn(to: existing.toSpreadIndex, direction: existing.direction)
            activeTurn = nil
            turnProgress = 0
            isDraggingTurn = false
        }

        let fromSpread = state.currentSpreadIndex
        guard let toSpread = state.targetSpreadIndex(for: direction, from: fromSpread) else {
            return
        }

        activeTurn = makeTurnSession(
            direction: direction,
            fromSpread: fromSpread,
            toSpread: toSpread,
            pageSize: pageSize,
            showSpread: showSpread
        )
        turnSlantBias = 0.22 // Solleva leggermente di più l'angolo inferiore come una mano reale
        var resetTransaction = Transaction()
        resetTransaction.disablesAnimations = true
        withTransaction(resetTransaction) {
            turnProgress = 0
        }

        // Lascia che SwiftUI fissi il fotogramma iniziale (0.0) prima di avviare la curva fluida
        let expectedToSpread = toSpread
        turnCompletionTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, activeTurn?.toSpreadIndex == expectedToSpread else { return }
            animateTurnToCompletion(duration: animatedTurnDuration)
        }
    }

    private func animateTurnToCompletion(duration: Double) {
        guard let session = activeTurn else { return }
        turnCompletionTask?.cancel()

        withAnimation(.timingCurve(0.25, 0.78, 0.25, 1.0, duration: duration)) {
            turnProgress = 1.0
        }

        turnCompletionTask = Task { @MainActor in
            let milliseconds = Int((duration * 1000).rounded()) + 20
            try? await Task.sleep(for: .milliseconds(milliseconds))
            guard !Task.isCancelled else { return }
            state.commitTurn(to: session.toSpreadIndex, direction: session.direction)
            activeTurn = nil
            turnProgress = 0
            isDraggingTurn = false
            turnCompletionTask = nil
        }
    }

    private func animateTurnCancel(duration: Double) {
        turnCompletionTask?.cancel()

        withAnimation(.timingCurve(0.28, 0.85, 0.32, 1.0, duration: duration)) {
            turnProgress = 0.0
        }

        turnCompletionTask = Task { @MainActor in
            let milliseconds = Int((duration * 1000).rounded()) + 20
            try? await Task.sleep(for: .milliseconds(milliseconds))
            guard !Task.isCancelled else { return }
            activeTurn = nil
            turnProgress = 0
            isDraggingTurn = false
            turnCompletionTask = nil
        }
    }

    private func cancelTurnImmediately() {
        turnCompletionTask?.cancel()
        turnCompletionTask = nil
        activeTurn = nil
        turnProgress = 0
        isDraggingTurn = false
    }

    // MARK: - Interactive Gesture Handling

    private var canControlPages: Bool {
        state.hasDocument && state.selectedTool == .none
    }

    private func interactiveTurnGesture(layout: BookLayout, showSpread: Bool) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { value in
                guard canControlPages else { return }
                let dx = value.translation.width
                let dy = value.translation.height

                // Prima di iniziare il trascinamento, ignora movimenti quasi verticali
                if activeTurn == nil {
                    guard abs(dx) > 6, abs(dx) >= abs(dy) * 0.85 else { return }
                    let direction: PageTurnDirection = dx < 0 ? .forward : .backward
                    let fromSpread = state.currentSpreadIndex
                    guard let toSpread = state.targetSpreadIndex(for: direction, from: fromSpread) else {
                        return
                    }
                    hoveredEdge = nil
                    isDraggingTurn = true
                    turnCompletionTask?.cancel()
                    turnCompletionTask = nil
                    let normalizedY = Double(value.startLocation.y / max(layout.pageSize.height, 1))
                    turnSlantBias = min(max((normalizedY - 0.5) * 1.4, -0.75), 0.75)
                    activeTurn = makeTurnSession(
                        direction: direction,
                        fromSpread: fromSpread,
                        toSpread: toSpread,
                        pageSize: layout.pageSize,
                        showSpread: showSpread
                    )
                    turnProgress = 0
                }

                guard isDraggingTurn, let session = activeTurn else { return }
                let dragSpan = max(layout.pageSize.width * (showSpread ? 1.55 : 1.05), 180)
                let rawProgress = session.direction == .forward ? (-dx / dragSpan) : (dx / dragSpan)
                turnProgress = min(max(Double(rawProgress), 0.0), 1.0)
            }
            .onEnded { value in
                guard isDraggingTurn, let session = activeTurn else { return }
                isDraggingTurn = false

                let dragSpan = max(layout.pageSize.width * (showSpread ? 1.55 : 1.05), 180)
                let predictedDX = value.predictedEndTranslation.width
                let predictedProgress = session.direction == .forward
                    ? (-predictedDX / dragSpan)
                    : (predictedDX / dragSpan)

                let shouldCommit = turnProgress >= 0.28 || predictedProgress >= 0.40
                if shouldCommit {
                    let remaining = max(1.0 - turnProgress, 0.0)
                    let duration = max(0.22, 0.62 * remaining)
                    animateTurnToCompletion(duration: duration)
                } else {
                    let duration = max(0.18, 0.48 * turnProgress)
                    animateTurnCancel(duration: duration)
                }
            }
    }

    // MARK: - Book Assembly

    @ViewBuilder
    private func bookAssembly(layout: BookLayout, showSpread: Bool) -> some View {
        ZStack {
            // Copertina rigida in cuoio scuro con angoli in ottone e capitelli bordeaux/oro
            HardcoverBackground(showSpread: showSpread)
                .frame(width: layout.totalWidth, height: layout.totalHeight)
                .shadow(color: Color.black.opacity(0.62), radius: 34, x: 0, y: 24)
                .shadow(color: Color.black.opacity(0.38), radius: 9, x: 0, y: 5)

            // Blocco pagine (spessori laterali + fogli + patina pergamena + piega + sfoglio 3D reale)
            HStack(spacing: 0) {
                PageEdgeStackView(side: .left, thickness: layout.leftStackWidth)
                    .frame(width: layout.leftStackWidth, height: layout.pagesBlockHeight)

                pagesSurface(layout: layout, showSpread: showSpread)
                    .frame(width: layout.pagesBlockWidth, height: layout.pagesBlockHeight)
                    .contentShape(Rectangle())
                    .gesture(interactiveTurnGesture(layout: layout, showSpread: showSpread), including: canControlPages ? .all : .none)
                    .onContinuousHover(coordinateSpace: .local) { phase in
                        guard canControlPages, activeTurn == nil else {
                            hoveredEdge = nil
                            return
                        }
                        switch phase {
                        case .active(let location):
                            let width = layout.pagesBlockWidth
                            let zone = max(min(width * 0.14, 72), 36)
                            if location.x >= width - zone && state.canGoForward {
                                hoveredEdge = .right
                            } else if location.x <= zone && state.canGoBackward {
                                hoveredEdge = .left
                            } else {
                                hoveredEdge = nil
                            }
                        case .ended:
                            hoveredEdge = nil
                        }
                    }

                PageEdgeStackView(side: .right, thickness: layout.rightStackWidth)
                    .frame(width: layout.rightStackWidth, height: layout.pagesBlockHeight)
            }
            .shadow(color: Color.black.opacity(0.42), radius: 8, x: 0, y: 4)
            .overlay(alignment: .topTrailing) {
                if state.isCurrentSpreadBookmarked {
                    BookmarkRibbonView()
                        .offset(x: -(layout.rightStackWidth + 32), y: -8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .animation(.easeInOut(duration: 0.24), value: state.readRatio)
        .animation(.easeInOut(duration: 0.24), value: state.remainingRatio)
        .animation(.easeInOut(duration: 0.22), value: state.isCurrentSpreadBookmarked)
    }

    @ViewBuilder
    private func pagesSurface(layout: BookLayout, showSpread: Bool) -> some View {
        ZStack {
            Color(red: 0.99, green: 0.975, blue: 0.945)

            if state.hasDocument {
                if let session = activeTurn {
                    // Durante lo sfoglio renderizziamo la piega cilindrica reale vincolata alla rilegatura
                    InteractiveTurningSpread(
                        session: session,
                        progress: turnProgress,
                        slantBias: turnSlantBias
                    )
                } else {
                    if showSpread {
                        HStack(spacing: 0) {
                            pageSlot(page: state.leftPage, pageIndex: state.leftPageIndex, size: layout.pageSize)
                            pageSlot(page: state.rightPage, pageIndex: state.rightPageIndex, size: layout.pageSize)
                        }
                    } else {
                        pageSlot(page: state.leftPage, pageIndex: state.leftPageIndex, size: layout.pageSize)
                    }

                    // Zone clickabili sui margini esterni per sfogliare con un singolo tocco/click
                    if canControlPages {
                        edgeTapTargets(layout: layout, showSpread: showSpread)
                    }

                    // Leggero rialzo del bordo quando il puntatore si avvicina per invitare al trascinamento
                    if let hoveredEdge, canControlPages {
                        EdgeHoverPeekOverlay(side: hoveredEdge, pageSize: layout.pageSize)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
            } else {
                emptyBookSpread(layout: layout, showSpread: showSpread)
            }

            // Patina pergamena calda con grana di carta straccia e blendMode(.multiply)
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
                .stroke(Color.black.opacity(0.14), lineWidth: 0.6)
        )
        .animation(.easeOut(duration: 0.16), value: hoveredEdge)
    }

    @ViewBuilder
    private func edgeTapTargets(layout: BookLayout, showSpread: Bool) -> some View {
        let edgeWidth = max(min(layout.pagesBlockWidth * 0.12, 64), 34)
        HStack(spacing: 0) {
            Color.clear
                .frame(width: edgeWidth, height: layout.pagesBlockHeight)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard state.canGoBackward else { return }
                    startAnimatedTurn(direction: .backward, pageSize: layout.pageSize, showSpread: showSpread)
                }

            Spacer(minLength: 0)

            Color.clear
                .frame(width: edgeWidth, height: layout.pagesBlockHeight)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard state.canGoForward else { return }
                    startAnimatedTurn(direction: .forward, pageSize: layout.pageSize, showSpread: showSpread)
                }
        }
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
                ExplicitEndPageView()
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
        let rightPage = VStack(spacing: 16) {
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

                if !state.libraryEntries.isEmpty, let onOpenLibrary {
                    Button(action: onOpenLibrary) {
                        HStack(spacing: 6) {
                            Image(systemName: "books.vertical")
                                .font(.system(size: 12, weight: .medium))
                            Text("Apri lo scaffale (\(state.libraryEntries.count))")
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

        if showSpread {
            HStack(spacing: 0) {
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
                .frame(width: layout.pageSize.width, height: layout.pageSize.height)

                rightPage
                    .frame(width: layout.pageSize.width, height: layout.pageSize.height)
            }
        } else {
            rightPage
                .frame(width: layout.pageSize.width, height: layout.pageSize.height)
        }
    }

    // MARK: - Animatable Real-Page Cylindrical Curl

    /// Piega cilindrica vincolata esattamente al dorso centrale (`x = W`):
    /// - nessuna pagina supera mai i confini della rilegatura `[0, 2W]`;
    /// - fronte e retro sono mostrati in scala 1:1, nitidi e mai specchiati;
    /// - ombreggiatura di piega e ombra proiettata seguono dinamicamente la curvatura del foglio.
    private struct InteractiveTurningSpread: View, Animatable {
        let session: PageTurnSession
        var progress: Double
        var slantBias: Double

        var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        private var p: Double {
            min(max(progress, 0.0), 1.0)
        }

        private var lift: Double {
            sin(p * Double.pi)
        }

        var body: some View {
            if session.isTwoPage {
                twoPageCylindricalCurl
            } else {
                singlePageCurl
            }
        }

        /// Clip trapezoidale morbido che inclina leggermente la piega verso l'angolo afferrato.
        private struct SlantedRegionShape: Shape {
            let leftTop: CGFloat
            let leftBottom: CGFloat
            let rightTop: CGFloat
            let rightBottom: CGFloat

            func path(in rect: CGRect) -> Path {
                var path = Path()
                path.move(to: CGPoint(x: leftTop, y: rect.minY))
                path.addLine(to: CGPoint(x: rightTop, y: rect.minY))
                path.addLine(to: CGPoint(x: rightBottom, y: rect.maxY))
                path.addLine(to: CGPoint(x: leftBottom, y: rect.maxY))
                path.closeSubpath()
                return path
            }
        }

        @ViewBuilder
        private var twoPageCylindricalCurl: some View {
            let w = session.pageSize.width
            let h = session.pageSize.height
            let totalW = w * 2
            let isForward = session.direction == .forward

            // Inclinazione organica dell'angolo durante il sollevamento (sempre vincolata dentro [0, 2W])
            let maxSlant = min(w * 0.075, 24) * CGFloat(lift)
            let slantOffset = CGFloat(slantBias) * maxSlant

            ZStack(alignment: .topLeading) {
                if isForward {
                    let foldX = w + w * CGFloat(1.0 - p)
                    let flapWidth = w * CGFloat(p)
                    let tipX = foldX - flapWidth
                    let foldTop = min(max(foldX + slantOffset * 0.5, w), totalW)
                    let foldBottom = min(max(foldX - slantOffset * 0.5, w), totalW)
                    let tipTop = min(max(foldTop - (totalW - foldTop), 0), foldTop)
                    let tipBottom = min(max(foldBottom - (totalW - foldBottom), 0), foldBottom)

                    // 1. Pila sinistra base (oldLeft) in [0, W]
                    SnapshotPageView(snapshot: session.oldLeft, containerSize: session.pageSize)
                        .frame(width: w, height: h)

                    // Ombra morbida su oldLeft quando il retro del foglio la copre
                    if tipX < w {
                        let shadowW = min(max(w - tipX, 0) + 28, w)
                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.24 * lift)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: shadowW, height: h)
                        .offset(x: max(0, w - shadowW))
                    }

                    // 2. Nuova pagina destra (newRight) svelata sotto il foglio in [W, 2W]
                    SnapshotPageView(
                        snapshot: session.newRight ?? session.oldLeft,
                        containerSize: session.pageSize
                    )
                    .frame(width: w, height: h)
                    .offset(x: w)

                    // Ombra proiettata sulla pagina destra sottostante a destra della piega
                    if p > 0.005 {
                        let shadowW = min(42 + 28 * CGFloat(lift), max(totalW - foldX, 0))
                        if shadowW > 0.5 {
                            LinearGradient(
                                colors: [
                                    Color.black.opacity(0.32 * lift),
                                    Color.black.opacity(0.11 * lift),
                                    .clear
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: shadowW, height: h)
                            .offset(x: foldX)
                        }
                    }

                    // 3. Fronte della pagina destra che si sfoglia (oldRight), tagliato in [W, foldX]
                    if foldX > w + 0.5 {
                        ZStack(alignment: .topLeading) {
                            SnapshotPageView(
                                snapshot: session.oldRight ?? session.oldLeft,
                                containerSize: session.pageSize
                            )
                            .frame(width: w, height: h)
                            .offset(x: w)

                            LinearGradient(
                                colors: [
                                    .clear,
                                    Color.black.opacity(0.05 * lift),
                                    Color.black.opacity(0.18 * lift)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: max(foldX - w, 1), height: h)
                            .offset(x: w)
                        }
                        .frame(width: totalW, height: h, alignment: .topLeading)
                        .clipShape(
                            SlantedRegionShape(
                                leftTop: w,
                                leftBottom: w,
                                rightTop: foldTop,
                                rightBottom: foldBottom
                            )
                        )
                    }

                    // 4. Ombra morbida a sinistra del bordo libero tipX
                    if flapWidth > 1 && tipX > 0 {
                        let shadowW = min(22 + 28 * CGFloat(lift), tipX)
                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.28 * lift)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: shadowW, height: h)
                        .offset(x: tipX - shadowW)
                    }

                    // 5. Retro della pagina (newLeft), agganciato esattamente a foldX verso tipX
                    if flapWidth > 0.5 {
                        ZStack(alignment: .topLeading) {
                            SnapshotPageView(snapshot: session.newLeft, containerSize: session.pageSize)
                                .frame(width: w, height: h)
                                .offset(x: tipX)

                            // Ombreggiatura cilindrica del foglio curvo (ombra al margine + luce alla cresta)
                            LinearGradient(
                                stops: [
                                    .init(color: Color.black.opacity(0.14 * lift), location: 0.0),
                                    .init(color: Color.white.opacity(0.26 * lift), location: 0.72),
                                    .init(color: Color.black.opacity(0.16 * lift), location: 0.96),
                                    .init(color: Color.black.opacity(0.30 * lift), location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: max(flapWidth, 1), height: h)
                            .offset(x: tipX)
                        }
                        .frame(width: totalW, height: h, alignment: .topLeading)
                        .clipShape(
                            SlantedRegionShape(
                                leftTop: tipTop,
                                leftBottom: tipBottom,
                                rightTop: foldTop,
                                rightBottom: foldBottom
                            )
                        )

                        // Sottile linea di piega fisica lungo il dorso mobile
                        Path { path in
                            path.move(to: CGPoint(x: foldTop, y: 0))
                            path.addLine(to: CGPoint(x: foldBottom, y: h))
                        }
                        .stroke(Color(red: 0.32, green: 0.24, blue: 0.16).opacity(0.26 * lift), lineWidth: 0.8)
                    }
                } else {
                    // Sfoglio all'indietro: speculare perfetto attorno al dorso centrale x = W
                    let foldX = w * CGFloat(p)
                    let flapWidth = w * CGFloat(p)
                    let tipX = foldX + flapWidth
                    let foldTop = min(max(foldX - slantOffset * 0.5, 0), w)
                    let foldBottom = min(max(foldX + slantOffset * 0.5, 0), w)
                    let tipTop = min(max(foldTop + foldTop, foldTop), totalW)
                    let tipBottom = min(max(foldBottom + foldBottom, foldBottom), totalW)

                    // 1. Pila destra base (oldRight) in [W, 2W]
                    SnapshotPageView(
                        snapshot: session.oldRight ?? session.oldLeft,
                        containerSize: session.pageSize
                    )
                    .frame(width: w, height: h)
                    .offset(x: w)

                    if tipX > w {
                        let shadowW = min(max(tipX - w, 0) + 28, w)
                        LinearGradient(
                            colors: [Color.black.opacity(0.24 * lift), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: shadowW, height: h)
                        .offset(x: w)
                    }

                    // 2. Nuova pagina sinistra (newLeft) svelata in [0, foldX]
                    SnapshotPageView(snapshot: session.newLeft, containerSize: session.pageSize)
                        .frame(width: w, height: h)

                    if p > 0.005 {
                        let shadowW = min(42 + 28 * CGFloat(lift), foldX)
                        if shadowW > 0.5 {
                            LinearGradient(
                                colors: [
                                    .clear,
                                    Color.black.opacity(0.11 * lift),
                                    Color.black.opacity(0.32 * lift)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: shadowW, height: h)
                            .offset(x: foldX - shadowW)
                        }
                    }

                    // 3. Fronte della pagina sinistra che si sfoglia (oldLeft), tagliato in [foldX, W]
                    if w - foldX > 0.5 {
                        ZStack(alignment: .topLeading) {
                            SnapshotPageView(snapshot: session.oldLeft, containerSize: session.pageSize)
                                .frame(width: w, height: h)

                            LinearGradient(
                                colors: [
                                    Color.black.opacity(0.18 * lift),
                                    Color.black.opacity(0.05 * lift),
                                    .clear
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: max(w - foldX, 1), height: h)
                            .offset(x: foldX)
                        }
                        .frame(width: totalW, height: h, alignment: .topLeading)
                        .clipShape(
                            SlantedRegionShape(
                                leftTop: foldTop,
                                leftBottom: foldBottom,
                                rightTop: w,
                                rightBottom: w
                            )
                        )
                    }

                    // 4. Ombra esterna proiettata a destra del bordo libero tipX
                    if flapWidth > 1 && tipX < totalW {
                        let shadowW = min(22 + 28 * CGFloat(lift), totalW - tipX)
                        LinearGradient(
                            colors: [Color.black.opacity(0.28 * lift), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: shadowW, height: h)
                        .offset(x: tipX)
                    }

                    // 5. Retro della pagina (newRight), agganciato a foldX verso destra fino a tipX
                    if flapWidth > 0.5 {
                        ZStack(alignment: .topLeading) {
                            SnapshotPageView(
                                snapshot: session.newRight ?? session.oldLeft,
                                containerSize: session.pageSize
                            )
                            .frame(width: w, height: h)
                            .offset(x: tipX - w)

                            LinearGradient(
                                stops: [
                                    .init(color: Color.black.opacity(0.30 * lift), location: 0.0),
                                    .init(color: Color.black.opacity(0.16 * lift), location: 0.04),
                                    .init(color: Color.white.opacity(0.26 * lift), location: 0.28),
                                    .init(color: Color.black.opacity(0.14 * lift), location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: max(flapWidth, 1), height: h)
                            .offset(x: foldX)
                        }
                        .frame(width: totalW, height: h, alignment: .topLeading)
                        .clipShape(
                            SlantedRegionShape(
                                leftTop: foldTop,
                                leftBottom: foldBottom,
                                rightTop: tipTop,
                                rightBottom: tipBottom
                            )
                        )

                        Path { path in
                            path.move(to: CGPoint(x: foldTop, y: 0))
                            path.addLine(to: CGPoint(x: foldBottom, y: h))
                        }
                        .stroke(Color(red: 0.32, green: 0.24, blue: 0.16).opacity(0.26 * lift), lineWidth: 0.8)
                    }
                }
            }
            .frame(width: totalW, height: h, alignment: .topLeading)
            .clipped()
        }

        @ViewBuilder
        private var singlePageCurl: some View {
            let w = session.pageSize.width
            let h = session.pageSize.height
            let isForward = session.direction == .forward
            let underlying = isForward ? session.newLeft : session.oldLeft
            let moving = isForward ? session.oldLeft : session.newLeft
            let visibleWidth = isForward ? w * CGFloat(1.0 - p) : w * CGFloat(p)
            let creaseWidth = min(max(w * 0.12 * CGFloat(lift), 0), 34)

            ZStack(alignment: .topLeading) {
                SnapshotPageView(snapshot: underlying, containerSize: session.pageSize)
                    .frame(width: w, height: h)

                if visibleWidth < w {
                    let shadowW = min(46 + 24 * CGFloat(lift), w - visibleWidth)
                    LinearGradient(
                        colors: [
                            Color.black.opacity(0.32 * lift),
                            Color.black.opacity(0.10 * lift),
                            .clear
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: shadowW, height: h)
                    .offset(x: visibleWidth)
                }

                if visibleWidth > 0.5 {
                    ZStack(alignment: .topLeading) {
                        SnapshotPageView(snapshot: moving, containerSize: session.pageSize)
                            .frame(width: w, height: h)

                        if creaseWidth > 1 {
                            LinearGradient(
                                colors: [
                                    .clear,
                                    Color.black.opacity(0.08 * lift),
                                    Color.white.opacity(0.28 * lift),
                                    Color.black.opacity(0.22 * lift)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: creaseWidth, height: h)
                            .offset(x: max(0, visibleWidth - creaseWidth))
                        }
                    }
                    .frame(width: w, height: h, alignment: .topLeading)
                    .clipShape(
                        SlantedRegionShape(
                            leftTop: 0,
                            leftBottom: 0,
                            rightTop: visibleWidth,
                            rightBottom: visibleWidth
                        )
                    )

                    Path { path in
                        path.move(to: CGPoint(x: visibleWidth, y: 0))
                        path.addLine(to: CGPoint(x: visibleWidth, y: h))
                    }
                    .stroke(Color(red: 0.34, green: 0.26, blue: 0.18).opacity(0.24 * lift), lineWidth: 0.75)
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .clipped()
        }
    }

    private struct SnapshotPageView: View {
        let snapshot: RenderedPageSnapshot
        let containerSize: CGSize

        var body: some View {
            ZStack {
                Color.white

                if snapshot.isExplicitEndPage {
                    ExplicitEndPageView()
                } else {
                    ZStack {
                        if let image = snapshot.image {
                            image
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                        }

                        if !snapshot.strokes.isEmpty {
                            staticAnnotations(strokes: snapshot.strokes)
                        }
                    }
                    .frame(width: snapshot.fittedSize.width, height: snapshot.fittedSize.height)
                }
            }
            .frame(width: containerSize.width, height: containerSize.height)
            .clipped()
        }

        private func staticAnnotations(strokes: [AnnotationStroke]) -> some View {
            ZStack {
                Canvas { context, size in
                    for stroke in strokes where stroke.tool.isHighlighter {
                        draw(stroke, in: &context, size: size)
                    }
                }
                .blendMode(.multiply)

                Canvas { context, size in
                    for stroke in strokes where !stroke.tool.isHighlighter {
                        draw(stroke, in: &context, size: size)
                    }
                }
            }
        }

        private func draw(_ stroke: AnnotationStroke, in context: inout GraphicsContext, size: CGSize) {
            let path = stroke.path(in: size)
            let style = StrokeStyle(
                lineWidth: stroke.tool.lineWidth(for: size),
                lineCap: stroke.tool.lineCap,
                lineJoin: .round
            )
            context.stroke(
                path,
                with: .color(stroke.tool.strokeColor.opacity(stroke.tool.opacity)),
                style: style
            )
        }
    }
}

// MARK: - Subcomponents

private enum PageEdgeSide {
    case left
    case right
}

private struct ExplicitEndPageView: View {
    var body: some View {
        Color(red: 0.99, green: 0.98, blue: 0.95)
            .overlay(
                VStack(spacing: 10) {
                    ScriptoriumOrnamentRule(width: 64, color: ScriptoriumPalette.antiqueGold.opacity(0.42))
                    Text("Explicit")
                        .font(.system(size: 16, weight: .regular, design: .serif).italic())
                        .foregroundStyle(ScriptoriumPalette.parchmentInkMuted.opacity(0.55))
                    Text("Fine del volume")
                        .font(.system(size: 11, design: .serif))
                        .foregroundStyle(ScriptoriumPalette.parchmentInkMuted.opacity(0.42))
                }
            )
    }
}

/// Leggera ombra/luce lungo il bordo esterno per segnalare la presa fisica sullo sfoglio.
private struct EdgeHoverPeekOverlay: View {
    let side: PageEdgeSide
    let pageSize: CGSize

    var body: some View {
        HStack(spacing: 0) {
            if side == .right { Spacer(minLength: 0) }

            LinearGradient(
                colors: side == .right
                    ? [.clear, Color.black.opacity(0.08), Color.white.opacity(0.28)]
                    : [Color.white.opacity(0.28), Color.black.opacity(0.08), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: min(pageSize.width * 0.10, 42), height: pageSize.height)
            .overlay(alignment: side == .right ? .trailing : .leading) {
                Image(systemName: side == .right ? "chevron.right" : "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ScriptoriumPalette.parchmentInkMuted.opacity(0.52))
                    .padding(.horizontal, 8)
            }

            if side == .left { Spacer(minLength: 0) }
        }
    }
}

/// Copertina rigida scura in cuoio rilegato con angoli in ottone e capitelli bordeaux/oro.
private struct HardcoverBackground: View {
    let showSpread: Bool

    var body: some View {
        ZStack {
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

            if showSpread {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.44),
                        .init(color: .black.opacity(0.38), location: 0.485),
                        .init(color: .white.opacity(0.06), location: 0.50),
                        .init(color: .black.opacity(0.38), location: 0.515),
                        .init(color: .clear, location: 0.56)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack {
                    HeadbandView()
                    Spacer()
                    HeadbandView()
                }
                .padding(.vertical, 3)
            }

            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.16),
                            Color.black.opacity(0.45)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.0
                )

            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(ScriptoriumPalette.antiqueGold.opacity(0.24), lineWidth: 0.75)
                .padding(4.5)

            BrassCornerMounts()
                .allowsHitTesting(false)
        }
    }
}

private struct HeadbandView: View {
    var body: some View {
        HStack(spacing: 1.5) {
            ForEach(0..<10, id: \.self) { index in
                Rectangle()
                    .fill(
                        index.isMultiple(of: 2)
                            ? ScriptoriumPalette.waxCrimson.opacity(0.85)
                            : ScriptoriumPalette.antiqueGold.opacity(0.80)
                    )
                    .frame(width: 2.5, height: 5)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 1.5))
        .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
    }
}

private struct BrassCornerMounts: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let leg: CGFloat = 20

            ZStack {
                corner(x: 0, y: 0, dx: leg, dy: leg)
                corner(x: w, y: 0, dx: -leg, dy: leg)
                corner(x: 0, y: h, dx: leg, dy: -leg)
                corner(x: w, y: h, dx: -leg, dy: -leg)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func corner(x: CGFloat, y: CGFloat, dx: CGFloat, dy: CGFloat) -> some View {
        Path { path in
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + dx, y: y))
            path.addLine(to: CGPoint(x: x, y: y + dy))
            path.closeSubpath()
        }
        .fill(
            LinearGradient(
                colors: [
                    ScriptoriumPalette.brassHighlight.opacity(0.62),
                    ScriptoriumPalette.antiqueGold.opacity(0.45),
                    ScriptoriumPalette.brassShadow.opacity(0.55)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }
}

/// Blocco di pagine laterali simulato con righe verticali sottili in avorio invecchiato.
private struct PageEdgeStackView: View {
    let side: PageEdgeSide
    let thickness: CGFloat

    var body: some View {
        ZStack {
            LinearGradient(
                colors: side == .left
                    ? [
                        Color(red: 0.76, green: 0.70, blue: 0.60),
                        Color(red: 0.89, green: 0.84, blue: 0.74),
                        Color(red: 0.94, green: 0.90, blue: 0.81)
                    ]
                    : [
                        Color(red: 0.94, green: 0.90, blue: 0.81),
                        Color(red: 0.89, green: 0.84, blue: 0.74),
                        Color(red: 0.76, green: 0.70, blue: 0.60)
                    ],
                startPoint: .leading,
                endPoint: .trailing
            )

            Canvas { context, size in
                let step: CGFloat = 1.6
                var x: CGFloat = 0.75
                var index = 0
                while x < size.width {
                    let isDarker = (index % 2 == 0)
                    let opacity = isDarker ? 0.25 : 0.10
                    let color = Color(red: 0.34, green: 0.27, blue: 0.18).opacity(opacity)

                    var path = Path()
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(path, with: .color(color), lineWidth: 0.55)

                    x += step
                    index += 1
                }
            }

            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.18), location: 0.0),
                    .init(color: .clear, location: 0.05),
                    .init(color: .clear, location: 0.95),
                    .init(color: .black.opacity(0.20), location: 1.0)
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

/// Overlay pergamena calda con leggerissima grana di carta straccia e `.blendMode(.multiply)`.
private struct WarmPaperOverlay: View {
    var body: some View {
        ZStack {
            ScriptoriumPalette.parchmentLight

            RadialGradient(
                colors: [
                    Color.white.opacity(0.14),
                    ScriptoriumPalette.parchmentWarm.opacity(0.38)
                ],
                center: .center,
                startRadius: 70,
                endRadius: 560
            )

            Canvas { context, size in
                guard size.width > 0, size.height > 0 else { return }
                var rng = SeededGenerator(seed: 0x0A11_CE42_BEEF)
                let speckCount = 420
                for _ in 0..<speckCount {
                    let x = CGFloat(rng.nextUnit()) * size.width
                    let y = CGFloat(rng.nextUnit()) * size.height
                    let radius = CGFloat(rng.nextRange(0.5...1.6))
                    let opacity = rng.nextRange(0.015...0.045)
                    let rect = CGRect(x: x, y: y, width: radius, height: radius)
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .color(Color(red: 0.44, green: 0.34, blue: 0.22).opacity(opacity))
                    )
                }
            }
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
                    .init(color: .clear, location: 0.35),
                    .init(color: .white.opacity(0.13), location: 0.43),
                    .init(color: .black.opacity(0.06), location: 0.465),
                    .init(color: .black.opacity(0.17), location: 0.488),
                    .init(color: .black.opacity(0.35), location: 0.50),
                    .init(color: .black.opacity(0.17), location: 0.512),
                    .init(color: .black.opacity(0.06), location: 0.535),
                    .init(color: .white.opacity(0.13), location: 0.57),
                    .init(color: .clear, location: 0.65)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            Rectangle()
                .fill(Color.black.opacity(0.26))
                .frame(width: 0.85)
        }
    }
}

/// Leggera ombra sul lato sinistro per la visualizzazione a pagina singola.
private struct SinglePageBindingShadow: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.22), location: 0.0),
                .init(color: .black.opacity(0.07), location: 0.04),
                .init(color: .white.opacity(0.09), location: 0.085),
                .init(color: .clear, location: 0.15)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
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
