//
//  ReaderState.swift
//  Scriptorium
//

import Foundation
import Observation
import PDFKit
import SwiftUI

/// Direzione dello sfoglio per l'animazione fisica della pagina.
enum PageTurnDirection: Sendable {
    case forward
    case backward
}

/// Strumenti di annotazione disponibili nella toolbar inferiore.
enum AnnotationTool: String, CaseIterable, Identifiable, Sendable {
    case none
    case pen
    case pencil
    case highlighterYellow
    case highlighterPink
    case eraser

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none:
            return "Lettura"
        case .pen:
            return "Penna"
        case .pencil:
            return "Matita"
        case .highlighterYellow:
            return "Evidenziatore giallo"
        case .highlighterPink:
            return "Evidenziatore rosa"
        case .eraser:
            return "Gomma"
        }
    }

    var systemImage: String {
        switch self {
        case .none:
            return "hand.point.up.left"
        case .pen:
            return "pencil.tip"
        case .pencil:
            return "pencil"
        case .highlighterYellow:
            return "highlighter"
        case .highlighterPink:
            return "highlighter"
        case .eraser:
            return "eraser"
        }
    }

    var tintColor: Color {
        switch self {
        case .none:
            return .primary
        case .pen:
            return Color(red: 0.16, green: 0.24, blue: 0.42)
        case .pencil:
            return Color(red: 0.34, green: 0.33, blue: 0.31)
        case .highlighterYellow:
            return Color(red: 0.96, green: 0.80, blue: 0.18)
        case .highlighterPink:
            return Color(red: 0.94, green: 0.47, blue: 0.63)
        case .eraser:
            return Color(red: 0.72, green: 0.40, blue: 0.38)
        }
    }
}

/// Stato reattivo principale del lettore PDF.
@Observable
final class ReaderState {
    var pdfDocument: PDFDocument?
    var documentTitle: String = "Nessun documento"
    var currentSpreadIndex: Int = 0
    var bookmarks: Set<Int> = []
    /// Tempo trascorso nella sessione di lettura corrente, espresso in minuti.
    var readingMinutes: Int = 0
    var selectedTool: AnnotationTool = .none

    /// Annotazioni vettoriali salvate in memoria, indicizzate per numero di pagina (0-based).
    var annotationsByPage: [Int: [AnnotationStroke]] = [:]

    /// Volumi e scaffali reali custoditi nello Scriptorium (l'app si apre direttamente qui).
    var libraryShelves: [LibraryShelf] = [LibraryShelf.defaultShelf]
    var libraryEntries: [LibraryEntry] = []
    var isLibraryPresented: Bool = true
    /// Controlla la lampada a olio sullo scrittoio e nello scaffale.
    var isLampLit: Bool = true
    /// Tipo di carta, grammatura (spessore/flessibilità), grana, tonalità ed età.
    var paperSettings: PaperSettings = PaperSettings.load()
    /// Superficie minimalista opaca sotto il libro (bianco caldo o marrone scuro).
    var deskSurface: DeskSurface = DeskSurface.load()
    /// Luce ambientale e ombre atmosferiche della stanza (Finestra, Lampada, Tramonto, Sera).
    var ambientLight: AmbientLightPreset = AmbientLightPreset.load()
    /// Stato apertura pannello impostazioni carta/superficie (mantiene visibili le barre).
    var isSettingsPresented: Bool = false

    /// Incrementato quando un libro viene aperto dalla libreria o da file per avviare l'animazione 3D di apertura copertina.
    private(set) var openAnimationID: Int = 0

    /// Livello di zoom corrente nella scena 3D di lettura (`1.0` = vista intera, fino a `2.6`).
    var zoomLevel: Double = 1.0
    private(set) var requestedZoomLevel: Double = 1.0
    private(set) var zoomRequestID: Int = 0

    /// Informazioni sull'ultimo sfoglio per guidare l'animazione 3D in `BookSpreadView`.
    private(set) var lastTurnDirection: PageTurnDirection = .forward
    private(set) var turnAnimationID: Int = 0
    /// Richieste esplicite di sfoglio (toolbar / tastiera) intercettate da `BookSpreadView`
    /// così la pagina può animarsi fisicamente prima di confermare `currentSpreadIndex`.
    private(set) var requestedTurnDirection: PageTurnDirection = .forward
    private(set) var turnRequestID: Int = 0

    /// Chiave stabile e URL locale del documento corrente per la persistenza e il rendering PDF in background.
    private(set) var currentDocumentKey: String?
    private(set) var currentDocumentURL: URL?
    private let annotationStore: AnnotationStore
    private let libraryStore: LibraryStore

    /// Cronologia undo/redo per le annotazioni.
    private var undoStack: [AnnotationUndoAction] = []
    private var redoStack: [AnnotationUndoAction] = []

    /// Sincronizzato con il layout effettivo di `BookSpreadView`.
    var isTwoPageMode: Bool = true

    init(
        annotationStore: AnnotationStore = AnnotationStore(),
        libraryStore: LibraryStore = LibraryStore()
    ) {
        self.annotationStore = annotationStore
        self.libraryStore = libraryStore
        let catalog = libraryStore.loadCatalog()
        self.libraryShelves = catalog.shelves
        self.libraryEntries = catalog.entries
    }

    /// Numero totale di pagine nel documento corrente.
    var pageCount: Int {
        pdfDocument?.pageCount ?? 0
    }

    var hasDocument: Bool {
        pdfDocument != nil && pageCount > 0
    }

    /// Indice massimo consentito per `currentSpreadIndex` in base alla modalità pagina singola/doppia.
    var maxSpreadIndex: Int {
        guard pageCount > 0 else { return 0 }
        return isTwoPageMode ? (pageCount - 1) / 2 : pageCount - 1
    }

    /// Indice 0-based della pagina sinistra (o dell'unica pagina in modalità singola).
    var leftPageIndex: Int? {
        guard hasDocument else { return nil }
        let index = isTwoPageMode ? currentSpreadIndex * 2 : currentSpreadIndex
        return index < pageCount ? index : nil
    }

    /// Indice 0-based della pagina destra (solo in modalità affiancata).
    var rightPageIndex: Int? {
        guard hasDocument, isTwoPageMode else { return nil }
        let index = currentSpreadIndex * 2 + 1
        return index < pageCount ? index : nil
    }

    /// Intervallo 0-based delle pagine visibili nello spread corrente.
    var visiblePageIndices: [Int] {
        [leftPageIndex, rightPageIndex].compactMap { $0 }
    }

    /// Oggetto `PDFPage` per la pagina sinistra (o singola).
    var leftPage: PDFPage? {
        guard let index = leftPageIndex else { return nil }
        return pdfDocument?.page(at: index)
    }

    /// Oggetto `PDFPage` per la pagina destra.
    var rightPage: PDFPage? {
        guard let index = rightPageIndex else { return nil }
        return pdfDocument?.page(at: index)
    }

    /// Etichetta formattata per la barra inferiore (es. "12 – 13" oppure "12").
    var pageIndicatorText: String {
        guard let left = leftPageIndex else { return "–" }
        if let right = rightPageIndex {
            return "\(left + 1) – \(right + 1)"
        }
        return "\(left + 1)"
    }

    /// Testo formattato del timer di lettura (es. "0'").
    var readingTimerText: String {
        "\(readingMinutes)'"
    }

    /// Rapporto (0...1) delle pagine già lette rispetto al totale.
    var readRatio: Double {
        guard pageCount > 1, let left = leftPageIndex else { return 0.5 }
        return min(max(Double(left) / Double(pageCount - 1), 0.0), 1.0)
    }

    /// Rapporto (0...1) delle pagine rimanenti rispetto al totale.
    var remainingRatio: Double {
        guard pageCount > 1 else { return 0.5 }
        let lastVisible = rightPageIndex ?? leftPageIndex ?? 0
        return min(max(Double(pageCount - 1 - lastVisible) / Double(pageCount - 1), 0.0), 1.0)
    }

    var canGoBackward: Bool {
        hasDocument && currentSpreadIndex > 0
    }

    var canGoForward: Bool {
        hasDocument && currentSpreadIndex < maxSpreadIndex
    }

    var isCurrentSpreadBookmarked: Bool {
        visiblePageIndices.contains { bookmarks.contains($0) }
    }

    func goToPrevious() {
        guard canGoBackward else { return }
        lastTurnDirection = .backward
        turnAnimationID += 1
        currentSpreadIndex -= 1
        persistReadingProgress()
    }

    func goToNext() {
        guard canGoForward else { return }
        lastTurnDirection = .forward
        turnAnimationID += 1
        currentSpreadIndex += 1
        persistReadingProgress()
    }

    /// Restituisce l'indice di spread di destinazione (se esiste) per la direzione richiesta.
    func targetSpreadIndex(for direction: PageTurnDirection, from spreadIndex: Int? = nil) -> Int? {
        guard hasDocument else { return nil }
        let base = spreadIndex ?? currentSpreadIndex
        let candidate = direction == .forward ? base + 1 : base - 1
        guard candidate >= 0, candidate <= maxSpreadIndex else { return nil }
        return candidate
    }

    /// Richiede uno sfoglio animato fisico (intercettato da `BookSpreadView`).
    func requestPageTurn(_ direction: PageTurnDirection) {
        guard targetSpreadIndex(for: direction) != nil else { return }
        requestedTurnDirection = direction
        turnRequestID += 1
    }

    /// Conferma uno sfoglio completato (interattivo o animato) aggiornando posizione e libreria.
    func commitTurn(to newSpreadIndex: Int, direction: PageTurnDirection) {
        let clamped = min(max(newSpreadIndex, 0), maxSpreadIndex)
        guard clamped != currentSpreadIndex else { return }
        lastTurnDirection = direction
        currentSpreadIndex = clamped
        persistReadingProgress()
    }

    func toggleBookmark() {
        guard !visiblePageIndices.isEmpty else { return }
        if isCurrentSpreadBookmarked {
            for index in visiblePageIndices {
                bookmarks.remove(index)
            }
        } else if let primaryIndex = leftPageIndex {
            bookmarks.insert(primaryIndex)
        }
        persistReadingProgress()
    }

    /// Aggiorna la modalità doppia/singola preservando la pagina corrente.
    func updateTwoPageMode(_ twoPage: Bool) {
        guard isTwoPageMode != twoPage else { return }
        let anchorPage = leftPageIndex ?? 0
        isTwoPageMode = twoPage
        if hasDocument {
            currentSpreadIndex = twoPage ? anchorPage / 2 : anchorPage
            clampSpreadIndex()
        } else {
            currentSpreadIndex = 0
        }
    }

    /// Carica un documento PDF da URL gestendo correttamente i permessi security-scoped.
    func loadDocument(from url: URL) throws {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        guard let document = PDFDocument(url: url), document.pageCount > 0 else {
            throw ReaderError.unreadablePDF
        }

        let title = url.deletingPathExtension().lastPathComponent
        loadDocument(
            document,
            title: title.isEmpty ? "Documento PDF" : title,
            sourceURL: url,
            registerInLibrary: true
        )
    }

    /// Apre un volume già custodito nello scaffale locale dello Scriptorium.
    func openLibraryEntry(_ entry: LibraryEntry) throws {
        let url = libraryStore.fileURL(for: entry)
        guard let document = PDFDocument(url: url), document.pageCount > 0 else {
            throw ReaderError.unreadablePDF
        }
        loadDocument(
            document,
            title: entry.title,
            sourceURL: url,
            registerInLibrary: true,
            existingDocumentKey: entry.id,
            deferLibraryPersist: true
        )
        isLibraryPresented = false
    }

    func setDeskSurface(_ surface: DeskSurface) {
        deskSurface = surface
        surface.save()
    }

    func setAmbientLight(_ preset: AmbientLightPreset) {
        ambientLight = preset
        isLampLit = (preset != .fireside)
        preset.save()
    }

    func selectPaperType(_ type: PaperType) {
        paperSettings.selectType(type)
        paperSettings.save()
    }

    func updatePaperSettings(_ mutate: (inout PaperSettings) -> Void) {
        mutate(&paperSettings)
        paperSettings.save()
    }

    func resetPaperSettings() {
        paperSettings.resetToTypeDefaults()
        paperSettings.save()
    }

    func removeLibraryEntry(_ entry: LibraryEntry) {
        try? libraryStore.removeEntry(id: entry.id)
        refreshLibraryState()
    }

    func importFolderAsShelf(from folderURL: URL) throws {
        _ = try libraryStore.importFolder(at: folderURL)
        refreshLibraryState()
    }

    func removeShelf(_ shelf: LibraryShelf) {
        try? libraryStore.removeShelf(id: shelf.id)
        refreshLibraryState()
    }

    private func refreshLibraryState() {
        let catalog = libraryStore.loadCatalog()
        libraryShelves = catalog.shelves
        libraryEntries = catalog.entries
    }

    /// URL locale della copia PDF salvata nello scaffale per renderizzarne la copertina reale.
    func libraryFileURL(for entry: LibraryEntry) -> URL {
        libraryStore.fileURL(for: entry)
    }

    /// Imposta un `PDFDocument` già aperto, azzera la sessione e ripristina segnalibri/posizione/annotazioni.
    func loadDocument(
        _ document: PDFDocument,
        title: String,
        sourceURL: URL? = nil,
        registerInLibrary: Bool = false,
        existingDocumentKey: String? = nil,
        deferLibraryPersist: Bool = false
    ) {
        let key = existingDocumentKey ?? AnnotationStore.documentKey(for: document, title: title, sourceURL: sourceURL)

        var restoredSpread = 0
        var restoredBookmarks: Set<Int> = []

        if registerInLibrary {
            if deferLibraryPersist, let existing = libraryEntries.first(where: { $0.id == key }) {
                // Ripristino istantaneo dalla memoria: nessun I/O sincrono su disco durante il clic di apertura!
                restoredSpread = existing.lastSpreadIndex
                restoredBookmarks = Set(existing.bookmarks)
                let docRef = document
                let urlRef = sourceURL
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                    guard let self else { return }
                    _ = try? self.libraryStore.upsertBook(
                        documentKey: key,
                        title: title,
                        document: docRef,
                        sourceURL: urlRef
                    )
                    self.refreshLibraryState()
                }
            } else if let entry = try? libraryStore.upsertBook(
                documentKey: key,
                title: title,
                document: document,
                sourceURL: sourceURL
            ) {
                restoredSpread = entry.lastSpreadIndex
                restoredBookmarks = Set(entry.bookmarks)
                refreshLibraryState()
            }
        }

        pdfDocument = document
        documentTitle = title
        currentDocumentKey = key
        currentDocumentURL = sourceURL
        currentSpreadIndex = restoredSpread
        clampSpreadIndex()
        bookmarks = restoredBookmarks
        annotationsByPage = annotationStore.load(documentKey: key)
        undoStack.removeAll()
        redoStack.removeAll()
        readingMinutes = 0
        selectedTool = .none
        zoomLevel = 1.0
        requestedZoomLevel = 1.0
        openAnimationID += 1
        isLibraryPresented = false
    }

    // MARK: - Zoom Camera

    static let minZoomLevel: Double = 1.0
    static let maxZoomLevel: Double = 2.6

    func zoomIn() {
        requestZoom(min(requestedZoomLevel + 0.35, Self.maxZoomLevel))
    }

    func zoomOut() {
        requestZoom(max(requestedZoomLevel - 0.35, Self.minZoomLevel))
    }

    func resetZoom() {
        requestZoom(Self.minZoomLevel)
    }

    func requestZoom(_ level: Double) {
        let clamped = min(max(level, Self.minZoomLevel), Self.maxZoomLevel)
        requestedZoomLevel = clamped
        zoomLevel = clamped
        zoomRequestID += 1
    }

    /// Mantiene sincronizzato lo stato con gesti diretti sulla camera (pinch, rotella, doppio clic) senza rilanciare una richiesta.
    func syncZoomLevelFromCamera(_ level: Double) {
        let clamped = min(max(level, Self.minZoomLevel), Self.maxZoomLevel)
        requestedZoomLevel = clamped
        if abs(zoomLevel - clamped) > 0.005 {
            zoomLevel = clamped
        }
    }

    // MARK: - Annotazioni e Undo/Redo

    var canUndoAnnotation: Bool {
        !undoStack.isEmpty
    }

    var canRedoAnnotation: Bool {
        !redoStack.isEmpty
    }

    var hasAnnotations: Bool {
        annotationsByPage.values.contains { !$0.isEmpty }
    }

    func strokes(for pageIndex: Int) -> [AnnotationStroke] {
        annotationsByPage[pageIndex] ?? []
    }

    func addStroke(_ stroke: AnnotationStroke, on pageIndex: Int) {
        guard !stroke.points.isEmpty else { return }
        annotationsByPage[pageIndex, default: []].append(stroke)
        undoStack.append(.addStroke(pageIndex: pageIndex, stroke: stroke))
        redoStack.removeAll()
        persistAnnotations()
    }

    /// Rimuove i tratti toccati dalla gomma durante un trascinamento.
    /// Restituisce `true` se almeno un tratto è stato rimosso.
    @discardableResult
    func eraseStrokes(
        near normalizedPoint: NormalizedPoint,
        on pageIndex: Int,
        radius: Double = 0.022
    ) -> Bool {
        guard let pageStrokes = annotationsByPage[pageIndex], !pageStrokes.isEmpty else {
            return false
        }

        let kept = pageStrokes.filter { !$0.hits(point: normalizedPoint, radius: radius) }
        guard kept.count != pageStrokes.count else {
            return false
        }

        annotationsByPage[pageIndex] = kept.isEmpty ? nil : kept
        return true
    }

    /// Registra nella cronologia undo una cancellazione completata preservando l'ordine esatto dei tratti.
    func commitEraseSnapshot(on pageIndex: Int, before: [AnnotationStroke]) {
        let after = annotationsByPage[pageIndex] ?? []
        guard before != after else { return }
        undoStack.append(.replacePageStrokes(pageIndex: pageIndex, before: before, after: after))
        redoStack.removeAll()
        persistAnnotations()
    }

    func undoAnnotation() {
        guard let action = undoStack.popLast() else { return }

        switch action {
        case let .addStroke(pageIndex, stroke):
            if var pageStrokes = annotationsByPage[pageIndex] {
                pageStrokes.removeAll { $0.id == stroke.id }
                annotationsByPage[pageIndex] = pageStrokes.isEmpty ? nil : pageStrokes
            }
        case let .replacePageStrokes(pageIndex, before, _):
            annotationsByPage[pageIndex] = before.isEmpty ? nil : before
        }

        redoStack.append(action)
        persistAnnotations()
    }

    func redoAnnotation() {
        guard let action = redoStack.popLast() else { return }

        switch action {
        case let .addStroke(pageIndex, stroke):
            annotationsByPage[pageIndex, default: []].append(stroke)
        case let .replacePageStrokes(pageIndex, _, after):
            annotationsByPage[pageIndex] = after.isEmpty ? nil : after
        }

        undoStack.append(action)
        persistAnnotations()
    }

    /// Genera una copia del PDF corrente con i tratti incorporati come `PDFAnnotation` di tipo `.ink`.
    func exportAnnotatedPDF() throws -> Data {
        guard let pdfDocument else {
            throw AnnotationExportError.noDocument
        }
        return try PDFAnnotationExporter.exportData(
            document: pdfDocument,
            annotationsByPage: annotationsByPage
        )
    }

    private func persistAnnotations() {
        guard let currentDocumentKey else { return }
        try? annotationStore.save(annotationsByPage, for: currentDocumentKey)
    }

    private func persistReadingProgress() {
        guard let currentDocumentKey else { return }
        try? libraryStore.updateProgress(
            documentKey: currentDocumentKey,
            spreadIndex: currentSpreadIndex,
            bookmarks: bookmarks
        )
        refreshLibraryState()
    }

    /// Avanza il timer di lettura di 1 minuto quando il documento è aperto.
    func tickReadingMinute() {
        guard hasDocument else { return }
        readingMinutes += 1
    }

    private func clampSpreadIndex() {
        currentSpreadIndex = min(max(currentSpreadIndex, 0), maxSpreadIndex)
    }
}

enum ReaderError: LocalizedError {
    case unreadablePDF

    var errorDescription: String? {
        switch self {
        case .unreadablePDF:
            return "Impossibile aprire il file PDF selezionato."
        }
    }
}
