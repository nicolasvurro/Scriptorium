//
//  ScriptoriumTests.swift
//  ScriptoriumTests
//
//  Created by Nicolas Vurro on 24/12/2026.
//

import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import Scriptorium

@MainActor
struct ScriptoriumTests {

    private func makeIsolatedStore() -> AnnotationStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScriptoriumTests-\(UUID().uuidString)", isDirectory: true)
        return AnnotationStore(directoryURL: dir)
    }

    @Test func normalizedPointClampsToUnitSquare() {
        let clamped = NormalizedPoint.from(
            location: CGPoint(x: -20, y: 250),
            in: CGSize(width: 100, height: 200)
        )
        #expect(clamped.x == 0.0)
        #expect(clamped.y == 1.0)
    }

    @Test func strokeHitDetectionMatchesSegment() {
        let stroke = AnnotationStroke(
            tool: .pen,
            points: [
                NormalizedPoint(x: 0.1, y: 0.5),
                NormalizedPoint(x: 0.9, y: 0.5)
            ]
        )

        #expect(stroke.hits(point: NormalizedPoint(x: 0.5, y: 0.51), radius: 0.02))
        #expect(!stroke.hits(point: NormalizedPoint(x: 0.5, y: 0.8), radius: 0.02))
    }

    @Test func addUndoRedoStroke() {
        let state = ReaderState(annotationStore: makeIsolatedStore())
        let stroke = AnnotationStroke(
            tool: .highlighterYellow,
            points: [NormalizedPoint(x: 0.2, y: 0.3), NormalizedPoint(x: 0.6, y: 0.3)]
        )

        state.addStroke(stroke, on: 0)
        #expect(state.strokes(for: 0).count == 1)
        #expect(state.canUndoAnnotation)
        #expect(!state.canRedoAnnotation)

        state.undoAnnotation()
        #expect(state.strokes(for: 0).isEmpty)
        #expect(!state.canUndoAnnotation)
        #expect(state.canRedoAnnotation)

        state.redoAnnotation()
        #expect(state.strokes(for: 0) == [stroke])
    }

    @Test func eraseSnapshotPreservesOriginalStrokeOrderOnUndo() {
        let state = ReaderState(annotationStore: makeIsolatedStore())
        let first = AnnotationStroke(tool: .pen, points: [NormalizedPoint(x: 0.1, y: 0.1), NormalizedPoint(x: 0.2, y: 0.1)])
        let second = AnnotationStroke(tool: .pencil, points: [NormalizedPoint(x: 0.1, y: 0.2), NormalizedPoint(x: 0.2, y: 0.2)])
        let third = AnnotationStroke(tool: .highlighterPink, points: [NormalizedPoint(x: 0.1, y: 0.3), NormalizedPoint(x: 0.2, y: 0.3)])

        state.addStroke(first, on: 0)
        state.addStroke(second, on: 0)
        state.addStroke(third, on: 0)

        let snapshot = state.strokes(for: 0)
        #expect(state.eraseStrokes(near: NormalizedPoint(x: 0.15, y: 0.2), on: 0, radius: 0.02))
        #expect(state.eraseStrokes(near: NormalizedPoint(x: 0.15, y: 0.3), on: 0, radius: 0.02))
        state.commitEraseSnapshot(on: 0, before: snapshot)

        #expect(state.strokes(for: 0) == [first])

        state.undoAnnotation()
        #expect(state.strokes(for: 0) == [first, second, third])

        state.redoAnnotation()
        #expect(state.strokes(for: 0) == [first])
    }

    @Test func loadingNewDocumentClearsInMemoryHistory() {
        let state = ReaderState(annotationStore: makeIsolatedStore())
        let stroke = AnnotationStroke(tool: .pen, points: [NormalizedPoint(x: 0.4, y: 0.4)])
        state.addStroke(stroke, on: 0)
        #expect(state.canUndoAnnotation)

        let document = PDFDocument()
        document.insert(PDFPage(), at: 0)
        state.loadDocument(document, title: "Nuovo")

        #expect(state.annotationsByPage.isEmpty)
        #expect(!state.canUndoAnnotation)
        #expect(!state.canRedoAnnotation)
    }

    @Test func autoSaveAndRestoreAnnotationsAcrossSessions() {
        let store = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: store.directoryURL) }

        let document = PDFDocument()
        document.insert(PDFPage(), at: 0)
        document.insert(PDFPage(), at: 1)

        let sessionA = ReaderState(annotationStore: store)
        sessionA.loadDocument(document, title: "Dante")

        let stroke = AnnotationStroke(
            tool: .highlighterYellow,
            points: [NormalizedPoint(x: 0.1, y: 0.2), NormalizedPoint(x: 0.8, y: 0.2)]
        )
        sessionA.addStroke(stroke, on: 1)

        // Riaprendo lo stesso PDF in una nuova istanza le annotazioni vengono ripristinate
        let sessionB = ReaderState(annotationStore: store)
        sessionB.loadDocument(document, title: "Dante")
        #expect(sessionB.strokes(for: 1) == [stroke])
        #expect(sessionB.strokes(for: 0).isEmpty)

        // Annullando tutti i tratti il file sidecar viene pulito
        sessionA.undoAnnotation()
        let sessionC = ReaderState(annotationStore: store)
        sessionC.loadDocument(document, title: "Dante")
        #expect(sessionC.annotationsByPage.isEmpty)
    }

    @Test func pdfExporterEmbedsInkWithoutMutatingOriginalDocument() throws {
        let document = PDFDocument()
        let page0 = PDFPage()
        let page1 = PDFPage()
        document.insert(page0, at: 0)
        document.insert(page1, at: 1)

        let penStroke = AnnotationStroke(
            tool: .pen,
            points: [
                NormalizedPoint(x: 0.1, y: 0.2),
                NormalizedPoint(x: 0.5, y: 0.4),
                NormalizedPoint(x: 0.8, y: 0.3)
            ]
        )
        let highlighterStroke = AnnotationStroke(
            tool: .highlighterPink,
            points: [
                NormalizedPoint(x: 0.2, y: 0.7),
                NormalizedPoint(x: 0.7, y: 0.7)
            ]
        )

        let exportedData = try PDFAnnotationExporter.exportData(
            document: document,
            annotationsByPage: [0: [penStroke, highlighterStroke], 1: [penStroke]]
        )

        // Il documento originale in memoria non deve essere modificato
        #expect(document.page(at: 0)?.annotations.isEmpty == true)
        #expect(document.page(at: 1)?.annotations.isEmpty == true)

        let reloaded = try #require(PDFDocument(data: exportedData))
        #expect(reloaded.page(at: 0)?.annotations.count == 2)
        #expect(reloaded.page(at: 1)?.annotations.count == 1)
        #expect(reloaded.page(at: 0)?.annotations.first?.type == "Ink")
    }

    @Test func pdfPointConversionMapsTopLeftOriginAccurately() {
        let page = PDFPage()
        let size = PDFPageRenderer.displaySize(for: page)

        let topLeft = PDFAnnotationExporter.pdfPoint(from: NormalizedPoint(x: 0, y: 0), on: page)
        let bottomRight = PDFAnnotationExporter.pdfPoint(from: NormalizedPoint(x: 1, y: 1), on: page)

        #expect(abs(topLeft.x - 0) < 0.01)
        #expect(abs(topLeft.y - size.height) < 0.01)
        #expect(abs(bottomRight.x - size.width) < 0.01)
        #expect(abs(bottomRight.y - 0) < 0.01)
    }
}
