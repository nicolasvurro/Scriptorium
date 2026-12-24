//
//  LibraryShelfView.swift
//  Scriptorium
//

import SwiftUI

/// Vera e propria libreria in legno di noce antico dove i volumi poggiano dritti per dorso.
/// Selezionando un dorso il libro viene estratto e aperto fisicamente sullo scrittoio.
struct LibraryShelfView: View {
    @Bindable var state: ReaderState
    var onSelectBook: (LibraryEntry) -> Void
    var onAddPDF: () -> Void
    var onError: (String) -> Void

    @State private var hoveredEntry: LibraryEntry?
    @State private var searchText: String = ""
    @State private var isSearchVisible: Bool = false
    @State private var sortByTitle: Bool = false

    private var displayedEntries: [LibraryEntry] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = trimmed.isEmpty
            ? state.libraryEntries
            : state.libraryEntries.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }

        if sortByTitle {
            return filtered.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
        return filtered.sorted { $0.lastOpenedAt > $1.lastOpenedAt }
    }

    var body: some View {
        GeometryReader { geometry in
            let isLit = state.isLampLit
            let maxBooksPerRow = max(Int((geometry.size.width - 260) / 56), 5)
            let rows = chunkedRows(displayedEntries, maxPerRow: maxBooksPerRow)

            ZStack {
                // Fondo parete dello scriptorium in legno scuro / pietra calda
                BookcaseRoomBackdrop(isLit: isLit)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // Barra superiore minimale in stile scriptorium
                    shelfHeader
                        .padding(.horizontal, 28)
                        .padding(.top, 18)
                        .padding(.bottom, 10)

                    if isSearchVisible {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 13))
                                .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.82))
                            TextField("Cerca un volume sullo scaffale...", text: $searchText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 14, design: .serif))
                                .foregroundStyle(Color(red: 0.96, green: 0.91, blue: 0.82))
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Color.white.opacity(0.55))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .frame(maxWidth: 380)
                        .scriptoriumPillStyle()
                        .padding(.bottom, 8)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    Spacer(minLength: 10)

                    // Mobile libreria incassato in noce massello con lampada a olio laterale
                    HStack(alignment: .bottom, spacing: 24) {
                        bookcaseCabinet(rows: rows, isLit: isLit, availableWidth: geometry.size.width)
                            .frame(maxWidth: min(geometry.size.width - 240, 860))

                        // Lampada a olio in ottone e vetro posata sul ripiano accanto alla libreria
                        if geometry.size.width >= 680 {
                            OilLampView(isLit: isLit) {
                                withAnimation(.easeInOut(duration: 0.35)) {
                                    state.isLampLit.toggle()
                                }
                            }
                            .scaleEffect(min(max(geometry.size.height / 760, 0.72), 1.02), anchor: .bottom)
                            .padding(.bottom, 6)
                            .help(isLit ? "Spegni la lampada a olio" : "Accendi la lampada a olio")
                        }
                    }
                    .padding(.horizontal, 28)

                    // Targhetta in ottone con i dettagli del volume puntato
                    bookInfoPlate
                        .padding(.top, 18)
                        .padding(.bottom, 22)
                }
            }
        }
    }

    // MARK: - Header

    private var shelfHeader: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Biblioteca dello Scriptorium")
                    .font(.system(size: 23, weight: .regular, design: .serif))
                    .foregroundStyle(Color(red: 0.97, green: 0.92, blue: 0.82))

                Text(shelfSubtitle)
                    .font(.system(size: 12, design: .serif).italic())
                    .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.78))
            }

            Spacer()

            HStack(spacing: 16) {
                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        isSearchVisible.toggle()
                        if !isSearchVisible { searchText = "" }
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15.5))
                }
                .buttonStyle(.plain)
                .help("Cerca tra i volumi")

                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        sortByTitle.toggle()
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 14.5))
                        .foregroundStyle(sortByTitle ? ScriptoriumPalette.brassHighlight : Color(red: 0.96, green: 0.92, blue: 0.84))
                }
                .buttonStyle(.plain)
                .help(sortByTitle ? "Ordina per apertura recente" : "Ordina per titolo")

                Button {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        state.isLampLit.toggle()
                    }
                } label: {
                    Image(systemName: state.isLampLit ? "lamp.desk.fill" : "lamp.desk")
                        .font(.system(size: 15.5))
                        .foregroundStyle(
                            state.isLampLit
                                ? ScriptoriumPalette.brassHighlight
                                : Color(red: 0.86, green: 0.80, blue: 0.72).opacity(0.60)
                        )
                }
                .buttonStyle(.plain)
                .help(state.isLampLit ? "Spegni la lampada a olio" : "Accendi la lampada a olio")

                Button(action: onAddPDF) {
                    Image(systemName: "plus")
                        .font(.system(size: 16.5))
                }
                .buttonStyle(.plain)
                .help("Aggiungi un volume PDF allo scaffale")

                Button {
                    withAnimation(.easeInOut(duration: 0.28)) {
                        state.isLibraryPresented = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .help("Torna al leggio")
            }
            .foregroundStyle(Color(red: 0.96, green: 0.92, blue: 0.84).opacity(0.92))
        }
    }

    private var shelfSubtitle: String {
        let count = state.libraryEntries.count
        if count == 0 {
            return "Gli scaffali attendono il primo volume"
        } else if count == 1 {
            return "1 volume rilegato · fai click sul dorso per aprirlo"
        } else {
            return "\(count) volumi rilegati · fai click sul dorso per aprirlo"
        }
    }

    // MARK: - Wooden Bookcase Cabinet

    private func bookcaseCabinet(rows: [[LibraryEntry]], isLit: Bool, availableWidth: CGFloat) -> some View {
        let visibleRowCount = max(rows.count, 2)

        return VStack(spacing: 0) {
            // Cornice superiore modanata della libreria
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.36, green: 0.24, blue: 0.15),
                            Color(red: 0.22, green: 0.145, blue: 0.095),
                            Color(red: 0.13, green: 0.085, blue: 0.055)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 18)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(ScriptoriumPalette.antiqueGold.opacity(0.18))
                        .frame(height: 0.9)
                }
                .shadow(color: .black.opacity(0.55), radius: 8, y: 6)

            // Ripiani interni con boiserie verticale sul fondo e fianchi in noce
            HStack(spacing: 0) {
                cabinetSideStile

                VStack(spacing: 0) {
                    ForEach(0..<visibleRowCount, id: \.self) { rowIndex in
                        let rowBooks = rowIndex < rows.count ? rows[rowIndex] : []
                        shelfBay(
                            books: rowBooks,
                            rowIndex: rowIndex,
                            isFirstRow: rowIndex == 0,
                            isLit: isLit
                        )
                    }
                }
                .background {
                    // Pannellatura verticale scura sul fondo della libreria
                    WoodGrainCanvas(seed: 0x3A4B_5C6D_7E8F, plankCount: 6)
                        .opacity(0.52)
                        .background(Color(red: 0.085, green: 0.055, blue: 0.036))
                }

                cabinetSideStile
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color(red: 0.42, green: 0.29, blue: 0.18).opacity(0.45), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.65), radius: 28, x: -8, y: 18)
    }

    private var cabinetSideStile: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: 0.28, green: 0.19, blue: 0.12),
                        Color(red: 0.17, green: 0.11, blue: 0.07),
                        Color(red: 0.24, green: 0.16, blue: 0.10)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: 18)
    }

    private func shelfBay(
        books: [LibraryEntry],
        rowIndex: Int,
        isFirstRow: Bool,
        isLit: Bool
    ) -> some View {
        let bayHeight: CGFloat = 212

        return VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                // Ombra morbida sotto il ripiano superiore
                VStack {
                    LinearGradient(
                        colors: [Color.black.opacity(0.62), Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 36)
                    Spacer()
                }

                // Riflesso caldo dalla lampada sul lato destro del vano
                if isLit {
                    LinearGradient(
                        colors: [
                            Color.clear,
                            Color(red: 0.99, green: 0.84, blue: 0.54).opacity(0.14)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                }

                if books.isEmpty && isFirstRow {
                    // Invito discreto sul ripiano quando la libreria è vuota
                    Button(action: onAddPDF) {
                        HStack(spacing: 12) {
                            Image(systemName: "book.badge.plus")
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(ScriptoriumPalette.brassHighlight.opacity(0.82))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Riponi il primo volume")
                                    .font(.system(size: 14, weight: .medium, design: .serif))
                                    .foregroundStyle(Color(red: 0.95, green: 0.90, blue: 0.80))
                                Text("Seleziona un file PDF per rilegarlo sullo scaffale")
                                    .font(.system(size: 11.5, design: .serif).italic())
                                    .foregroundStyle(Color(red: 0.85, green: 0.78, blue: 0.66).opacity(0.68))
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(
                                    ScriptoriumPalette.antiqueGold.opacity(0.36),
                                    style: StrokeStyle(lineWidth: 1, dash: [5, 5])
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 26)
                    .padding(.bottom, 34)
                } else {
                    // Fila reale di volumi affiancati per dorso
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(Array(books.enumerated()), id: \.element.id) { index, entry in
                            let globalIndex = rowIndex * 10 + index + 1
                            BookSpineOnShelf(
                                entry: entry,
                                shelfmark: romanNumeral(for: globalIndex),
                                isCurrent: state.currentDocumentKey == entry.id,
                                isHovered: hoveredEntry?.id == entry.id,
                                isTilted: index == books.count - 1 && books.count > 1 && books.count < 8,
                                onHover: { hovering in
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                                        if hovering {
                                            hoveredEntry = entry
                                        } else if hoveredEntry?.id == entry.id {
                                            hoveredEntry = nil
                                        }
                                    }
                                },
                                onOpen: {
                                    onSelectBook(entry)
                                },
                                onRemove: {
                                    withAnimation(.easeInOut(duration: 0.22)) {
                                        if hoveredEntry?.id == entry.id { hoveredEntry = nil }
                                        state.removeLibraryEntry(entry)
                                    }
                                }
                            )
                        }

                        if !books.isEmpty {
                            // Fermalibro in ottone anticato alla fine della fila
                            BrassBookendView()
                                .padding(.leading, 4)
                        }

                        Spacer(minLength: 8)
                    }
                    .padding(.horizontal, 22)
                }
            }
            .frame(height: bayHeight)

            // Mensola orizzontale spessa in noce massello con bisello illuminato
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.39, green: 0.27, blue: 0.17),
                            Color(red: 0.26, green: 0.175, blue: 0.11),
                            Color(red: 0.15, green: 0.095, blue: 0.062)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 16)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Color(red: 1.0, green: 0.89, blue: 0.68).opacity(isLit ? 0.22 : 0.08))
                        .frame(height: 1.0)
                }
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color.black.opacity(0.55))
                        .frame(height: 2.0)
                }
        }
    }

    // MARK: - Brass Info Plate

    private var bookInfoPlate: some View {
        let focusEntry = hoveredEntry ?? state.libraryEntries.first(where: { $0.id == state.currentDocumentKey })

        return Group {
            if let entry = focusEntry {
                HStack(spacing: 14) {
                    Image(systemName: "book.closed")
                        .font(.system(size: 13))
                        .foregroundStyle(ScriptoriumPalette.brassHighlight)

                    Text(entry.title)
                        .font(.system(size: 13.5, weight: .medium, design: .serif))
                        .foregroundStyle(Color(red: 0.97, green: 0.92, blue: 0.82))
                        .lineLimit(1)

                    Rectangle()
                        .fill(ScriptoriumPalette.antiqueGold.opacity(0.32))
                        .frame(width: 0.8, height: 14)

                    Text("\(entry.pageCount) pagine")
                        .font(.system(size: 12, design: .serif))
                        .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.88))

                    Text("·")
                        .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.5))

                    Text("\(Int((entry.progressFraction * 100).rounded()))% letto")
                        .font(.system(size: 12, design: .serif).italic())
                        .foregroundStyle(Color(red: 0.92, green: 0.86, blue: 0.74).opacity(0.82))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .scriptoriumPillStyle()
            } else {
                Text("Avvicina il puntatore a un dorso per leggerne il titolo")
                    .font(.system(size: 12, design: .serif).italic())
                    .foregroundStyle(Color(red: 0.88, green: 0.80, blue: 0.68).opacity(0.52))
                    .padding(.vertical, 8)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: focusEntry?.id)
    }

    // MARK: - Helpers

    private func chunkedRows(_ items: [LibraryEntry], maxPerRow: Int) -> [[LibraryEntry]] {
        guard !items.isEmpty else { return [] }
        var result: [[LibraryEntry]] = []
        var idx = 0
        while idx < items.count {
            let end = min(idx + maxPerRow, items.count)
            result.append(Array(items[idx..<end]))
            idx = end
        }
        return result
    }

    private func romanNumeral(for value: Int) -> String {
        let numerals: [(Int, String)] = [
            (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")
        ]
        var remaining = max(1, value)
        var result = ""
        for (number, symbol) in numerals {
            while remaining >= number {
                result += symbol
                remaining -= number
            }
        }
        return result
    }
}

// MARK: - Book Spine on Shelf

private struct BookSpineOnShelf: View {
    let entry: LibraryEntry
    let shelfmark: String
    let isCurrent: Bool
    let isHovered: Bool
    let isTilted: Bool
    let onHover: (Bool) -> Void
    let onOpen: () -> Void
    let onRemove: () -> Void

    private var leather: (top: Color, bottom: Color) {
        let palette = ScriptoriumPalette.leatherCovers
        return palette[entry.coverColorIndex % palette.count]
    }

    /// Spessore realistico del dorso derivato dal numero di pagine.
    private var spineWidth: CGFloat {
        let normalized = min(max(CGFloat(entry.pageCount) / 420.0, 0.0), 1.0)
        return 34 + normalized * 24
    }

    /// Altezza leggermente variata in modo deterministico come libri antichi veri.
    private var spineHeight: CGFloat {
        let hash = entry.id.utf8.reduce(0) { $0 &+ Int($1) }
        return 162 + CGFloat(abs(hash) % 28)
    }

    var body: some View {
        Button(action: onOpen) {
            ZStack {
                // Ombra di contatto verticale con il libro accanto
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.black.opacity(0.68), location: 0.0),
                                .init(color: leather.top, location: 0.24),
                                .init(color: leather.bottom, location: 0.72),
                                .init(color: Color.black.opacity(0.72), location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: spineWidth, height: spineHeight)

                // Riflesso cilindrico verticale sulla pelle arrotondata del dorso
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.14),
                                .init(color: Color.white.opacity(isHovered ? 0.18 : 0.10), location: 0.34),
                                .init(color: .clear, location: 0.60)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: spineWidth, height: spineHeight)

                // Nervi orizzontali in rilievo e filetti dorati
                VStack(spacing: 0) {
                    spineBand.padding(.top, 14)
                    spineBand.padding(.top, 4)
                    Spacer()
                    // Segnatura in numeri romani in basso sul dorso
                    Text(shelfmark)
                        .font(.system(size: 8.5, weight: .semibold, design: .serif))
                        .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.72))
                        .padding(.bottom, 6)
                    spineBand
                    spineBand.padding(.top, 4).padding(.bottom, 12)
                }
                .frame(width: spineWidth, height: spineHeight)

                // Titolo verticale in foglia d'oro lungo il dorso
                Text(entry.title)
                    .font(.system(size: spineWidth > 44 ? 11.5 : 10, weight: .medium, design: .serif))
                    .foregroundStyle(
                        isCurrent || isHovered
                            ? ScriptoriumPalette.brassHighlight
                            : ScriptoriumPalette.antiqueGold.opacity(0.86)
                    )
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: max(spineHeight - 74, 72))
                    .rotationEffect(.degrees(90))
                    .frame(width: spineWidth - 8, height: max(spineHeight - 74, 72))
                    .offset(y: -4)

                // Sottile segnalibro bordeaux che spunta dal taglio superiore
                if isCurrent || !entry.bookmarks.isEmpty {
                    VStack {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [ScriptoriumPalette.waxCrimson, ScriptoriumPalette.waxDeep],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 6, height: 12)
                            .offset(y: -6)
                        Spacer()
                    }
                    .frame(height: spineHeight)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(
                        isCurrent || isHovered
                            ? ScriptoriumPalette.brassHighlight.opacity(0.58)
                            : Color.black.opacity(0.32),
                        lineWidth: isCurrent || isHovered ? 1.0 : 0.6
                    )
            )
            .shadow(color: .black.opacity(isHovered ? 0.68 : 0.45), radius: isHovered ? 14 : 6, x: -3, y: isHovered ? 8 : 3)
            .rotationEffect(.degrees(isTilted && !isHovered ? -5.5 : 0), anchor: .bottomLeading)
            .offset(y: isHovered ? -14 : 0)
            .scaleEffect(isHovered ? 1.04 : 1.0, anchor: .bottom)
        }
        .buttonStyle(.plain)
        .onHover(perform: onHover)
        .help("\(entry.title) · Click per estrarre e aprire")
        .contextMenu {
            Button("Apri sul leggio", action: onOpen)
            Divider()
            Button("Rimuovi dalla libreria", role: .destructive, action: onRemove)
        }
    }

    private var spineBand: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        ScriptoriumPalette.brassShadow.opacity(0.8),
                        ScriptoriumPalette.brassHighlight.opacity(0.65),
                        ScriptoriumPalette.brassShadow.opacity(0.75)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: spineWidth - 4, height: 2.0)
    }
}

private struct BrassBookendView: View {
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // Base piatta che si infila sul ripiano
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [ScriptoriumPalette.brassHighlight, ScriptoriumPalette.brassShadow],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 22, height: 5)

            // Lastra verticale sagomata in ottone anticato
            Path { path in
                path.move(to: CGPoint(x: 0, y: 84))
                path.addLine(to: CGPoint(x: 0, y: 12))
                path.addQuadCurve(to: CGPoint(x: 16, y: 84), control: CGPoint(x: 14, y: 20))
                path.closeSubpath()
            }
            .fill(
                LinearGradient(
                    colors: [
                        ScriptoriumPalette.brassHighlight.opacity(0.86),
                        ScriptoriumPalette.antiqueGold.opacity(0.72),
                        ScriptoriumPalette.brassShadow.opacity(0.85)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: 18, height: 84)
        }
        .shadow(color: .black.opacity(0.55), radius: 5, x: -2, y: 2)
    }
}

private struct BookcaseRoomBackdrop: View {
    let isLit: Bool

    var body: some View {
        ZStack {
            LinearGradient(
                colors: isLit
                    ? [
                        Color(red: 0.21, green: 0.165, blue: 0.135),
                        Color(red: 0.30, green: 0.24, blue: 0.19),
                        Color(red: 0.16, green: 0.12, blue: 0.095)
                    ]
                    : [
                        Color(red: 0.10, green: 0.085, blue: 0.075),
                        Color(red: 0.13, green: 0.11, blue: 0.095),
                        Color(red: 0.08, green: 0.068, blue: 0.06)
                    ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Luce calda radiale irradiata dalla lampada a destra verso gli scaffali
            RadialGradient(
                colors: [
                    Color(red: 1.0, green: 0.84, blue: 0.54).opacity(isLit ? 0.34 : 0.06),
                    Color(red: 0.86, green: 0.64, blue: 0.36).opacity(isLit ? 0.14 : 0.02),
                    Color.clear
                ],
                center: UnitPoint(x: 0.84, y: 0.56),
                startRadius: 24,
                endRadius: 720
            )
            .animation(.easeInOut(duration: 0.35), value: isLit)

            RadialGradient(
                colors: [
                    Color.clear,
                    Color.black.opacity(isLit ? 0.42 : 0.62)
                ],
                center: .center,
                startRadius: 260,
                endRadius: 960
            )
        }
    }
}
