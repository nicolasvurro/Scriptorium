//
//  AnnotationPersistence.swift
//  Scriptorium
//

import CoreGraphics
import CryptoKit
import Foundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
import AppKit
#elseif os(iOS) || os(visionOS)
import UIKit
#endif

// MARK: - Persistent Payload

/// Formato JSON salvato automaticamente per ogni documento PDF.
struct StoredAnnotationsPayload: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let updatedAt: Date
    let annotationsByPage: [String: [AnnotationStroke]]

    init(
        schemaVersion: Int = 1,
        updatedAt: Date = Date(),
        annotationsByPage: [Int: [AnnotationStroke]]
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.annotationsByPage = Dictionary(
            uniqueKeysWithValues: annotationsByPage
                .filter { !$0.value.isEmpty }
                .map { (String($0.key), $0.value) }
        )
    }

    func decodedAnnotationsByPage() -> [Int: [AnnotationStroke]] {
        var result: [Int: [AnnotationStroke]] = [:]
        for (key, strokes) in annotationsByPage {
            guard let pageIndex = Int(key), !strokes.isEmpty else { continue }
            result[pageIndex] = strokes
        }
        return result
    }
}

// MARK: - Local Sidecar Store

/// Salva e ricarica automaticamente le annotazioni in `Application Support/Scriptorium/Annotations`.
struct AnnotationStore: Sendable {
    let directoryURL: URL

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
                .appendingPathComponent("Annotations", isDirectory: true)
        }
    }

    /// Genera una chiave deterministica e compatta per identificare lo stesso PDF tra sessioni diverse.
    static func documentKey(for document: PDFDocument, title: String, sourceURL: URL? = nil) -> String {
        var components: [String] = [
            "pages:\(document.pageCount)",
            "title:\(title)"
        ]

        if let firstPage = document.page(at: 0) {
            let bounds = firstPage.bounds(for: .cropBox)
            components.append("size:\(Int(bounds.width.rounded()))x\(Int(bounds.height.rounded()))")
            let textPrefix = String((firstPage.string ?? "").prefix(512))
            if !textPrefix.isEmpty {
                components.append("text:\(textPrefix)")
            }
        }

        if let sourceURL,
           let values = try? sourceURL.resourceValues(forKeys: [.fileSizeKey]),
           let fileSize = values.fileSize {
            components.append("bytes:\(fileSize)")
        }

        let input = components.joined(separator: "|")
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    func fileURL(for documentKey: String) -> URL {
        directoryURL.appendingPathComponent("\(documentKey).json", isDirectory: false)
    }

    func load(documentKey: String) -> [Int: [AnnotationStroke]] {
        let url = fileURL(for: documentKey)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return [:]
        }

        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let payload = try decoder.decode(StoredAnnotationsPayload.self, from: data)
            return payload.decodedAnnotationsByPage()
        } catch {
            return [:]
        }
    }

    func save(_ annotationsByPage: [Int: [AnnotationStroke]], for documentKey: String) throws {
        let url = fileURL(for: documentKey)
        let hasAnyStrokes = annotationsByPage.values.contains { !$0.isEmpty }

        if !hasAnyStrokes {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            return
        }

        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )

        let payload = StoredAnnotationsPayload(annotationsByPage: annotationsByPage)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(payload)
        try data.write(to: url, options: .atomic)
    }
}

// MARK: - PDF Annotation Exporter

/// Esporta una copia del PDF incorporando i tratti come vere `PDFAnnotation` di tipo `.ink`.
enum PDFAnnotationExporter {
    static func exportData(
        document: PDFDocument,
        annotationsByPage: [Int: [AnnotationStroke]]
    ) throws -> Data {
        guard let originalData = document.dataRepresentation(),
              let copy = PDFDocument(data: originalData) else {
            throw AnnotationExportError.unableToCopyDocument
        }

        for (pageIndex, strokes) in annotationsByPage where !strokes.isEmpty {
            guard let page = copy.page(at: pageIndex) else { continue }
            for stroke in strokes where !stroke.points.isEmpty {
                if let annotation = makeInkAnnotation(for: stroke, on: page) {
                    page.addAnnotation(annotation)
                }
            }
        }

        guard let exportedData = copy.dataRepresentation() else {
            throw AnnotationExportError.unableToEncodePDF
        }
        return exportedData
    }

    /// Converte un punto normalizzato (origine in alto a sinistra) nello spazio nativo della `PDFPage`.
    static func pdfPoint(from normalized: NormalizedPoint, on page: PDFPage) -> CGPoint {
        let displaySize = PDFPageRenderer.displaySize(for: page, box: .cropBox)
        let displayPoint = CGPoint(
            x: normalized.x * displaySize.width,
            y: (1.0 - normalized.y) * displaySize.height
        )
        let inverseTransform = page.transform(for: .cropBox).inverted()
        return displayPoint.applying(inverseTransform)
    }

    private static func makeInkAnnotation(for stroke: AnnotationStroke, on page: PDFPage) -> PDFAnnotation? {
        let displaySize = PDFPageRenderer.displaySize(for: page, box: .cropBox)
        let lineWidth = stroke.tool.lineWidth(for: displaySize)
        let pdfPoints = stroke.points.map { pdfPoint(from: $0, on: page) }
        guard let first = pdfPoints.first else { return nil }

        let minX = (pdfPoints.map(\.x).min() ?? first.x) - lineWidth
        let maxX = (pdfPoints.map(\.x).max() ?? first.x) + lineWidth
        let minY = (pdfPoints.map(\.y).min() ?? first.y) - lineWidth
        let maxY = (pdfPoints.map(\.y).max() ?? first.y) + lineWidth

        let bounds = CGRect(
            x: minX,
            y: minY,
            width: max(maxX - minX, lineWidth * 2),
            height: max(maxY - minY, lineWidth * 2)
        )

        let annotation = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        let border = PDFBorder()
        border.lineWidth = lineWidth
        annotation.border = border

        // Le coordinate del percorso ink in PDFKit sono relative a `bounds.origin`.
        let localPoints = pdfPoints.map {
            CGPoint(x: $0.x - bounds.origin.x, y: $0.y - bounds.origin.y)
        }

        #if os(macOS)
        let path = NSBezierPath()
        path.lineCapStyle = stroke.tool.isHighlighter ? .butt : .round
        path.lineJoinStyle = .round
        path.lineWidth = lineWidth
        appendSmoothCurve(points: localPoints, to: path)
        annotation.color = platformColor(for: stroke.tool)
        annotation.add(path)
        #else
        let path = UIBezierPath()
        path.lineCapStyle = stroke.tool.isHighlighter ? .butt : .round
        path.lineJoinStyle = .round
        path.lineWidth = lineWidth
        appendSmoothCurve(points: localPoints, to: path)
        annotation.color = platformColor(for: stroke.tool)
        annotation.add(path)
        #endif

        return annotation
    }

    #if os(macOS)
    private static func appendSmoothCurve(points: [CGPoint], to path: NSBezierPath) {
        guard let first = points.first else { return }
        path.move(to: first)

        guard points.count > 1 else {
            path.line(to: CGPoint(x: first.x + 0.1, y: first.y + 0.1))
            return
        }

        if points.count == 2 {
            path.line(to: points[1])
            return
        }

        var previous = first
        for index in 1..<(points.count - 1) {
            let control = points[index]
            let next = points[index + 1]
            let mid = CGPoint(x: (control.x + next.x) * 0.5, y: (control.y + next.y) * 0.5)
            let cp1 = CGPoint(
                x: previous.x + (2.0 / 3.0) * (control.x - previous.x),
                y: previous.y + (2.0 / 3.0) * (control.y - previous.y)
            )
            let cp2 = CGPoint(
                x: mid.x + (2.0 / 3.0) * (control.x - mid.x),
                y: mid.y + (2.0 / 3.0) * (control.y - mid.y)
            )
            path.curve(to: mid, controlPoint1: cp1, controlPoint2: cp2)
            previous = mid
        }

        if let last = points.last {
            path.line(to: last)
        }
    }

    private static func platformColor(for tool: StrokeTool) -> NSColor {
        let base = NSColor(tool.strokeColor)
        return base.withAlphaComponent(tool.opacity)
    }
    #else
    private static func appendSmoothCurve(points: [CGPoint], to path: UIBezierPath) {
        guard let first = points.first else { return }
        path.move(to: first)

        guard points.count > 1 else {
            path.addLine(to: CGPoint(x: first.x + 0.1, y: first.y + 0.1))
            return
        }

        if points.count == 2 {
            path.addLine(to: points[1])
            return
        }

        for index in 1..<(points.count - 1) {
            let current = points[index]
            let next = points[index + 1]
            let mid = CGPoint(x: (current.x + next.x) * 0.5, y: (current.y + next.y) * 0.5)
            path.addQuadCurve(to: mid, controlPoint: current)
        }

        if let last = points.last {
            path.addLine(to: last)
        }
    }

    private static func platformColor(for tool: StrokeTool) -> UIColor {
        UIColor(tool.strokeColor).withAlphaComponent(tool.opacity)
    }
    #endif
}

enum AnnotationExportError: LocalizedError {
    case noDocument
    case unableToCopyDocument
    case unableToEncodePDF

    var errorDescription: String? {
        switch self {
        case .noDocument:
            return "Nessun documento PDF aperto da esportare."
        case .unableToCopyDocument:
            return "Impossibile preparare una copia del documento PDF."
        case .unableToEncodePDF:
            return "Impossibile codificare il PDF annotato."
        }
    }
}

/// Wrapper `FileDocument` per salvare il PDF annotato tramite `.fileExporter`.
struct ExportedPDFFile: FileDocument {
    static var readableContentTypes: [UTType] { [] }
    static var writableContentTypes: [UTType] { [.pdf] }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw AnnotationExportError.unableToEncodePDF
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
