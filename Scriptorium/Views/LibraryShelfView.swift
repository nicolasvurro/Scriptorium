//
//  LibraryShelfView.swift
//  Scriptorium
//

import SwiftUI

/// Biblioteca 3D dello Scriptorium: vero mobile libreria in noce massello (`Library3DSceneView`)
/// con dorsi in cuoio/oro, fermalibro in ottone, lampada a olio accesa e barra controlli minimale.
struct LibraryShelfView: View {
    @Bindable var state: ReaderState
    var onSelectBook: (LibraryEntry) -> Void
    var onAddPDF: () -> Void
    var onImportFolder: () -> Void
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
        ZStack {
            // Ambiente caldo dello studio dietro al mobile libreria 3D
            BookcaseRoomBackdrop(isLit: state.isLampLit)
                .ignoresSafeArea()

            // Vero mobile libreria 3D con solo gli scaffali e i volumi reali
            Library3DSceneView(
                shelves: state.libraryShelves,
                entries: displayedEntries,
                currentDocumentKey: state.currentDocumentKey,
                isLampLit: state.isLampLit,
                fileURLProvider: { entry in
                    state.libraryFileURL(for: entry)
                },
                onHoverEntry: { entry in
                    hoveredEntry = entry
                },
                onSelectBook: { entry in
                    onSelectBook(entry)
                },
                onToggleLamp: {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        state.isLampLit.toggle()
                    }
                }
            )
            .ignoresSafeArea()

            // Invito elegante al centro se non ci sono ancora volumi sullo scaffale
            if displayedEntries.isEmpty {
                if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    HStack(spacing: 12) {
                        Button(action: onAddPDF) {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.badge.plus")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(ScriptoriumPalette.brassHighlight)
                                Text("Aggiungi PDF…")
                                    .font(.system(size: 13.5, weight: .medium, design: .serif))
                                    .foregroundStyle(Color(red: 0.96, green: 0.91, blue: 0.82))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .scriptoriumPillStyle()
                        }
                        .buttonStyle(.plain)

                        Button(action: onImportFolder) {
                            HStack(spacing: 8) {
                                Image(systemName: "folder.badge.plus")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(ScriptoriumPalette.brassHighlight)
                                Text("Importa cartella…")
                                    .font(.system(size: 13.5, weight: .medium, design: .serif))
                                    .foregroundStyle(Color(red: 0.96, green: 0.91, blue: 0.82))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .scriptoriumPillStyle()
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Text("Nessun volume trovato")
                        .font(.system(size: 13.5, weight: .medium, design: .serif))
                        .foregroundStyle(Color(red: 0.96, green: 0.91, blue: 0.82))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .scriptoriumPillStyle()
                }
            }

            // Controlli periferici (barra superiore + targhetta inferiore del dorso puntato)
            VStack(spacing: 0) {
                shelfHeader
                    .padding(.horizontal, 28)
                    .padding(.top, 18)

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
                    .padding(.top, 12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                Spacer()

                bookInfoPlate
                    .padding(.bottom, 22)
            }
        }
    }

    // MARK: - Header

    private var shelfHeader: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Biblioteca dello Scriptorium")
                    .font(.system(size: 22, weight: .regular, design: .serif))
                    .foregroundStyle(Color(red: 0.97, green: 0.92, blue: 0.82))
                    .shadow(color: .black.opacity(0.5), radius: 4, y: 1)

                Text(shelfSubtitle)
                    .font(.system(size: 12, design: .serif).italic())
                    .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.86))
                    .shadow(color: .black.opacity(0.5), radius: 4, y: 1)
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
                        .font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .help("Cerca tra i volumi")

                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        sortByTitle.toggle()
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 14))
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
                        .font(.system(size: 15))
                        .foregroundStyle(
                            state.isLampLit
                                ? ScriptoriumPalette.brassHighlight
                                : Color(red: 0.86, green: 0.80, blue: 0.72).opacity(0.60)
                        )
                }
                .buttonStyle(.plain)
                .help(state.isLampLit ? "Spegni la lampada a olio" : "Accendi la lampada a olio")

                Menu {
                    Button {
                        onAddPDF()
                    } label: {
                        Label("Aggiungi PDF…", systemImage: "doc.badge.plus")
                    }

                    Button {
                        onImportFolder()
                    } label: {
                        Label("Importa cartella come scaffale…", systemImage: "folder.badge.plus")
                    }

                    let customShelves = state.libraryShelves.filter { $0.id != LibraryShelf.defaultID }
                    if !customShelves.isEmpty {
                        Divider()
                        Menu("Rimuovi scaffale") {
                            ForEach(customShelves) { shelf in
                                Button(role: .destructive) {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        if let hovered = hoveredEntry, hovered.shelfID == shelf.id {
                                            hoveredEntry = nil
                                        }
                                        state.removeShelf(shelf)
                                    }
                                } label: {
                                    Label(shelf.name, systemImage: "trash")
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16))
                        .foregroundStyle(Color(red: 0.96, green: 0.92, blue: 0.84))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Aggiungi un PDF o importa una cartella come nuovo scaffale")

                Button {
                    withAnimation(.easeInOut(duration: 0.28)) {
                        state.isLibraryPresented = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14.5))
                }
                .buttonStyle(.plain)
                .help("Torna al leggio")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .scriptoriumPillStyle()
        }
    }

    private var shelfSubtitle: String {
        let bookCount = state.libraryEntries.count
        let shelfCount = state.libraryShelves.count
        let shelfText = shelfCount == 1 ? "1 scaffale" : "\(shelfCount) scaffali"

        if bookCount == 0 {
            return "\(shelfText) · pronto ad accogliere il primo volume"
        } else if bookCount == 1 {
            return "\(shelfText) · 1 volume rilegato"
        } else {
            return "\(shelfText) · \(bookCount) volumi rilegati"
        }
    }

    // MARK: - Brass Info Plate

    private var bookInfoPlate: some View {
        let focusEntry = hoveredEntry ?? state.libraryEntries.first(where: { $0.id == state.currentDocumentKey })
        let focusShelfName = focusEntry.flatMap { entry in
            state.libraryShelves.first(where: { $0.id == entry.shelfID })?.name
        }

        return Group {
            if let entry = focusEntry {
                HStack(spacing: 12) {
                    Image(systemName: "book.closed")
                        .font(.system(size: 13))
                        .foregroundStyle(ScriptoriumPalette.brassHighlight)

                    Text(entry.title)
                        .font(.system(size: 13.5, weight: .medium, design: .serif))
                        .foregroundStyle(Color(red: 0.97, green: 0.92, blue: 0.82))
                        .lineLimit(1)

                    if let focusShelfName, state.libraryShelves.count > 1 {
                        Text("·")
                            .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.5))
                        Text(focusShelfName)
                            .font(.system(size: 11.5, design: .serif))
                            .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.78))
                            .lineLimit(1)
                    }

                    Rectangle()
                        .fill(ScriptoriumPalette.antiqueGold.opacity(0.32))
                        .frame(width: 0.8, height: 14)

                    Text("\(entry.pageCount) pag.")
                        .font(.system(size: 12, design: .serif))
                        .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.88))

                    Text("·")
                        .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.5))

                    Text("\(Int((entry.progressFraction * 100).rounded()))% letto")
                        .font(.system(size: 12, design: .serif).italic())
                        .foregroundStyle(Color(red: 0.92, green: 0.86, blue: 0.74).opacity(0.82))

                    Rectangle()
                        .fill(ScriptoriumPalette.antiqueGold.opacity(0.32))
                        .frame(width: 0.8, height: 14)

                    Button(role: .destructive) {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            if hoveredEntry?.id == entry.id { hoveredEntry = nil }
                            state.removeLibraryEntry(entry)
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(red: 0.88, green: 0.45, blue: 0.42).opacity(0.88))
                    }
                    .buttonStyle(.plain)
                    .help("Rimuovi questo volume dalla libreria")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .scriptoriumPillStyle()
            } else {
                Text(
                    state.libraryShelves.count > 1
                        ? "Scorri in verticale tra gli scaffali · clicca un dorso per girarlo, clicca la copertina per aprirlo"
                        : "Clicca un dorso per portarlo di faccia · clicca la copertina frontale per aprire il volume"
                )
                    .font(.system(size: 12, design: .serif).italic())
                    .foregroundStyle(Color(red: 0.92, green: 0.86, blue: 0.74).opacity(0.68))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: focusEntry?.id)
    }
}

private struct BookcaseRoomBackdrop: View {
    let isLit: Bool

    var body: some View {
        ZStack {
            LinearGradient(
                colors: isLit
                    ? [
                        Color(red: 0.17, green: 0.13, blue: 0.10),
                        Color(red: 0.25, green: 0.19, blue: 0.14),
                        Color(red: 0.13, green: 0.095, blue: 0.072)
                    ]
                    : [
                        Color(red: 0.08, green: 0.068, blue: 0.058),
                        Color(red: 0.11, green: 0.092, blue: 0.078),
                        Color(red: 0.06, green: 0.05, blue: 0.044)
                    ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [
                    Color(red: 1.0, green: 0.82, blue: 0.50).opacity(isLit ? 0.34 : 0.05),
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
                    Color.black.opacity(isLit ? 0.45 : 0.68)
                ],
                center: .center,
                startRadius: 280,
                endRadius: 980
            )
        }
    }
}
