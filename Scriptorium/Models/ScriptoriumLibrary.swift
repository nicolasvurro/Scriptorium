//
//  ScriptoriumLibrary.swift
//  Scriptorium
//

import Foundation
import PDFKit

/// Uno scaffale reale della libreria (corrisponde allo scaffale principale oppure a una cartella importata).
struct LibraryShelf: Identifiable, Codable, Equatable, Sendable {
    static let defaultID = "default"
    static let defaultName = "Scaffale principale"

    static var defaultShelf: LibraryShelf {
        LibraryShelf(id: defaultID, name: defaultName, createdAt: .distantPast)
    }

    let id: String
    var name: String
    var createdAt: Date
}

/// Rappresenta un volume PDF custodito nello scaffale locale dello Scriptorium.
struct LibraryEntry: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var title: String
    var pageCount: Int
    var lastOpenedAt: Date
    var lastSpreadIndex: Int
    var bookmarks: [Int]
    var coverColorIndex: Int
    var storedFileName: String
    var shelfID: String

    init(
        id: String,
        title: String,
        pageCount: Int,
        lastOpenedAt: Date,
        lastSpreadIndex: Int,
        bookmarks: [Int],
        coverColorIndex: Int,
        storedFileName: String,
        shelfID: String = LibraryShelf.defaultID
    ) {
        self.id = id
        self.title = title
        self.pageCount = pageCount
        self.lastOpenedAt = lastOpenedAt
        self.lastSpreadIndex = lastSpreadIndex
        self.bookmarks = bookmarks
        self.coverColorIndex = coverColorIndex
        self.storedFileName = storedFileName
        self.shelfID = shelfID
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, pageCount, lastOpenedAt, lastSpreadIndex, bookmarks, coverColorIndex, storedFileName, shelfID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        pageCount = try container.decode(Int.self, forKey: .pageCount)
        lastOpenedAt = try container.decode(Date.self, forKey: .lastOpenedAt)
        lastSpreadIndex = try container.decode(Int.self, forKey: .lastSpreadIndex)
        bookmarks = try container.decode([Int].self, forKey: .bookmarks)
        coverColorIndex = try container.decode(Int.self, forKey: .coverColorIndex)
        storedFileName = try container.decode(String.self, forKey: .storedFileName)
        shelfID = try container.decodeIfPresent(String.self, forKey: .shelfID) ?? LibraryShelf.defaultID
    }

    var progressFraction: Double {
        guard pageCount > 1 else { return 0 }
        let estimatedPage = min(lastSpreadIndex * 2 + 1, pageCount - 1)
        return min(max(Double(estimatedPage) / Double(pageCount - 1), 0.0), 1.0)
    }
}

/// Catalogo persistito: scaffali reali + volumi associati.
struct LibraryCatalog: Codable, Equatable, Sendable {
    var shelves: [LibraryShelf]
    var entries: [LibraryEntry]

    static var empty: LibraryCatalog {
        LibraryCatalog(shelves: [LibraryShelf.defaultShelf], entries: [])
    }

    mutating func ensureDefaultShelf() {
        if !shelves.contains(where: { $0.id == LibraryShelf.defaultID }) {
            shelves.insert(LibraryShelf.defaultShelf, at: 0)
        }
    }
}

/// Archivio locale dei volumi e degli scaffali (copie PDF + metadati in `Application Support/Scriptorium/Library`).
struct LibraryStore: Sendable {
    let directoryURL: URL
    private let metadataURL: URL

    init(directoryURL: URL? = nil) {
        if let directoryURL {
            self.directoryURL = directoryURL
        } else {
            let appSupport = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.temporaryDirectory
            self.directoryURL = appSupport
                .appendingPathComponent("Scriptorium", isDirectory: true)
                .appendingPathComponent("Library", isDirectory: true)
        }
        self.metadataURL = self.directoryURL.appendingPathComponent("library.json", isDirectory: false)
    }

    func fileURL(for entry: LibraryEntry) -> URL {
        directoryURL.appendingPathComponent(entry.storedFileName, isDirectory: false)
    }

    func loadCatalog() -> LibraryCatalog {
        guard FileManager.default.fileExists(atPath: metadataURL.path) else {
            return .empty
        }

        do {
            let data = try Data(contentsOf: metadataURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601

            // Nuovo formato con scaffali + volumi
            if var catalog = try? decoder.decode(LibraryCatalog.self, from: data) {
                catalog.ensureDefaultShelf()
                catalog.entries.sort { $0.lastOpenedAt > $1.lastOpenedAt }
                return catalog
            }

            // Retrocompatibilità con il vecchio formato `[LibraryEntry]`
            let legacyEntries = try decoder.decode([LibraryEntry].self, from: data)
            return LibraryCatalog(
                shelves: [LibraryShelf.defaultShelf],
                entries: legacyEntries.sorted { $0.lastOpenedAt > $1.lastOpenedAt }
            )
        } catch {
            return .empty
        }
    }

    func loadEntries() -> [LibraryEntry] {
        loadCatalog().entries
    }

    func saveCatalog(_ catalog: LibraryCatalog) throws {
        var normalized = catalog
        normalized.ensureDefaultShelf()

        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(normalized)
        try data.write(to: metadataURL, options: .atomic)
    }

    func saveEntries(_ entries: [LibraryEntry]) throws {
        var catalog = loadCatalog()
        catalog.entries = entries
        try saveCatalog(catalog)
    }

    /// Aggiunge o aggiorna un volume nello scaffale indicato conservando una copia locale leggibile nella sandbox.
    @discardableResult
    func upsertBook(
        documentKey: String,
        title: String,
        document: PDFDocument,
        sourceURL: URL?,
        shelfID: String? = nil
    ) throws -> LibraryEntry {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )

        var catalog = loadCatalog()
        let fileName = "\(documentKey).pdf"
        let destinationURL = directoryURL.appendingPathComponent(fileName, isDirectory: false)

        if !FileManager.default.fileExists(atPath: destinationURL.path) {
            if let sourceURL, sourceURL.standardizedFileURL != destinationURL.standardizedFileURL {
                try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
            } else if let data = document.dataRepresentation() {
                try data.write(to: destinationURL, options: .atomic)
            }
        }

        if let index = catalog.entries.firstIndex(where: { $0.id == documentKey }) {
            catalog.entries[index].title = title
            catalog.entries[index].pageCount = document.pageCount
            catalog.entries[index].lastOpenedAt = Date()
            catalog.entries[index].storedFileName = fileName
            if let shelfID {
                catalog.entries[index].shelfID = shelfID
            }
            let updated = catalog.entries[index]
            catalog.entries.sort { $0.lastOpenedAt > $1.lastOpenedAt }
            try saveCatalog(catalog)
            return updated
        }

        let newEntry = LibraryEntry(
            id: documentKey,
            title: title,
            pageCount: document.pageCount,
            lastOpenedAt: Date(),
            lastSpreadIndex: 0,
            bookmarks: [],
            coverColorIndex: Self.coverIndex(for: documentKey),
            storedFileName: fileName,
            shelfID: shelfID ?? LibraryShelf.defaultID
        )
        catalog.entries.insert(newEntry, at: 0)
        try saveCatalog(catalog)
        return newEntry
    }

    /// Crea (o riusa per nome) uno scaffale corrispondente a una cartella e importa tutti i PDF contenuti.
    @discardableResult
    func importFolder(at folderURL: URL) throws -> (shelf: LibraryShelf, importedCount: Int) {
        let didStartAccessing = folderURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }

        let folderName = folderURL.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let shelfName = folderName.isEmpty ? "Cartella importata" : folderName

        var catalog = loadCatalog()
        let shelf: LibraryShelf
        if let existing = catalog.shelves.first(where: { $0.name.caseInsensitiveCompare(shelfName) == .orderedSame }) {
            shelf = existing
        } else {
            shelf = LibraryShelf(id: UUID().uuidString, name: shelfName, createdAt: Date())
            catalog.shelves.append(shelf)
            try saveCatalog(catalog)
        }

        let contents = try FileManager.default.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )

        let pdfURLs = contents
            .filter { $0.pathExtension.lowercased() == "pdf" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        var importedCount = 0
        for url in pdfURLs {
            guard let document = PDFDocument(url: url), document.pageCount > 0 else { continue }
            let title = url.deletingPathExtension().lastPathComponent
            let key = AnnotationStore.documentKey(
                for: document,
                title: title.isEmpty ? "Documento PDF" : title,
                sourceURL: url
            )
            _ = try upsertBook(
                documentKey: key,
                title: title.isEmpty ? "Documento PDF" : title,
                document: document,
                sourceURL: url,
                shelfID: shelf.id
            )
            importedCount += 1
        }

        return (shelf: shelf, importedCount: importedCount)
    }

    /// Aggiorna posizione di lettura e segnalibri del volume aperto.
    func updateProgress(documentKey: String, spreadIndex: Int, bookmarks: Set<Int>) throws {
        var catalog = loadCatalog()
        guard let index = catalog.entries.firstIndex(where: { $0.id == documentKey }) else { return }

        catalog.entries[index].lastSpreadIndex = spreadIndex
        catalog.entries[index].bookmarks = bookmarks.sorted()
        catalog.entries[index].lastOpenedAt = Date()
        catalog.entries.sort { $0.lastOpenedAt > $1.lastOpenedAt }
        try saveCatalog(catalog)
    }

    func removeEntry(id: String) throws {
        var catalog = loadCatalog()
        guard let index = catalog.entries.firstIndex(where: { $0.id == id }) else { return }
        let removed = catalog.entries.remove(at: index)

        let pdfURL = fileURL(for: removed)
        if FileManager.default.fileExists(atPath: pdfURL.path) {
            try? FileManager.default.removeItem(at: pdfURL)
        }
        try saveCatalog(catalog)
    }

    func removeShelf(id: String) throws {
        guard id != LibraryShelf.defaultID else { return }
        var catalog = loadCatalog()
        let toRemove = catalog.entries.filter { $0.shelfID == id }
        for entry in toRemove {
            let pdfURL = fileURL(for: entry)
            if FileManager.default.fileExists(atPath: pdfURL.path) {
                try? FileManager.default.removeItem(at: pdfURL)
            }
        }
        catalog.entries.removeAll { $0.shelfID == id }
        catalog.shelves.removeAll { $0.id == id }
        try saveCatalog(catalog)
    }

    private static func coverIndex(for key: String) -> Int {
        let sum = key.utf8.reduce(0) { $0 &+ Int($1) }
        return abs(sum) % 4
    }
}
