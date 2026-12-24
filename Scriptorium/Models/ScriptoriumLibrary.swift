//
//  ScriptoriumLibrary.swift
//  Scriptorium
//

import Foundation
import PDFKit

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

    var progressFraction: Double {
        guard pageCount > 1 else { return 0 }
        // In modalità spread standard l'ultima pagina visibile avanza di due alla volta
        let estimatedPage = min(lastSpreadIndex * 2 + 1, pageCount - 1)
        return min(max(Double(estimatedPage) / Double(pageCount - 1), 0.0), 1.0)
    }
}

/// Archivio locale dei volumi recenti (copie PDF + metadati in `Application Support/Scriptorium/Library`).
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

    func loadEntries() -> [LibraryEntry] {
        guard FileManager.default.fileExists(atPath: metadataURL.path) else {
            return []
        }

        do {
            let data = try Data(contentsOf: metadataURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let entries = try decoder.decode([LibraryEntry].self, from: data)
            return entries.sorted { $0.lastOpenedAt > $1.lastOpenedAt }
        } catch {
            return []
        }
    }

    func saveEntries(_ entries: [LibraryEntry]) throws {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(entries)
        try data.write(to: metadataURL, options: .atomic)
    }

    /// Aggiunge o aggiorna un volume nello scaffale conservando una copia locale leggibile nella sandbox.
    @discardableResult
    func upsertBook(
        documentKey: String,
        title: String,
        document: PDFDocument,
        sourceURL: URL?
    ) throws -> LibraryEntry {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )

        var entries = loadEntries()
        let fileName = "\(documentKey).pdf"
        let destinationURL = directoryURL.appendingPathComponent(fileName, isDirectory: false)

        if !FileManager.default.fileExists(atPath: destinationURL.path) {
            if let sourceURL, sourceURL.standardizedFileURL != destinationURL.standardizedFileURL {
                try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
            } else if let data = document.dataRepresentation() {
                try data.write(to: destinationURL, options: .atomic)
            }
        }

        if let index = entries.firstIndex(where: { $0.id == documentKey }) {
            entries[index].title = title
            entries[index].pageCount = document.pageCount
            entries[index].lastOpenedAt = Date()
            entries[index].storedFileName = fileName
            let updated = entries[index]
            try saveEntries(entries.sorted { $0.lastOpenedAt > $1.lastOpenedAt })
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
            storedFileName: fileName
        )
        entries.insert(newEntry, at: 0)
        try saveEntries(entries)
        return newEntry
    }

    /// Aggiorna posizione di lettura e segnalibri del volume aperto.
    func updateProgress(documentKey: String, spreadIndex: Int, bookmarks: Set<Int>) throws {
        var entries = loadEntries()
        guard let index = entries.firstIndex(where: { $0.id == documentKey }) else { return }

        entries[index].lastSpreadIndex = spreadIndex
        entries[index].bookmarks = bookmarks.sorted()
        entries[index].lastOpenedAt = Date()
        try saveEntries(entries.sorted { $0.lastOpenedAt > $1.lastOpenedAt })
    }

    func removeEntry(id: String) throws {
        var entries = loadEntries()
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        let removed = entries.remove(at: index)

        let pdfURL = fileURL(for: removed)
        if FileManager.default.fileExists(atPath: pdfURL.path) {
            try? FileManager.default.removeItem(at: pdfURL)
        }
        try saveEntries(entries)
    }

    private static func coverIndex(for key: String) -> Int {
        let sum = key.utf8.reduce(0) { $0 &+ Int($1) }
        return abs(sum) % 6
    }
}
