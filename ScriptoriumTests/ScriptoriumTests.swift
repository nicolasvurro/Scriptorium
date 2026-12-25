//
//  ScriptoriumTests.swift
//  ScriptoriumTests
//
//  Created by Nicolas Vurro on 24/12/2026.
//

import CoreGraphics
import Foundation
import PDFKit
import SceneKit
import simd
import Testing
@testable import Scriptorium

@MainActor
struct ScriptoriumTests {

    private func makeIsolatedStore() -> AnnotationStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScriptoriumTests-Annotations-\(UUID().uuidString)", isDirectory: true)
        return AnnotationStore(directoryURL: dir)
    }

    private func makeIsolatedLibrary() -> LibraryStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScriptoriumTests-Library-\(UUID().uuidString)", isDirectory: true)
        return LibraryStore(directoryURL: dir)
    }

    private func makeState() -> ReaderState {
        ReaderState(
            annotationStore: makeIsolatedStore(),
            libraryStore: makeIsolatedLibrary()
        )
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
        let state = makeState()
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
        let state = makeState()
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
        let state = makeState()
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

        let library = makeIsolatedLibrary()
        defer { try? FileManager.default.removeItem(at: library.directoryURL) }

        let sessionA = ReaderState(annotationStore: store, libraryStore: library)
        sessionA.loadDocument(document, title: "Dante")

        let stroke = AnnotationStroke(
            tool: .highlighterYellow,
            points: [NormalizedPoint(x: 0.1, y: 0.2), NormalizedPoint(x: 0.8, y: 0.2)]
        )
        sessionA.addStroke(stroke, on: 1)

        // Riaprendo lo stesso PDF in una nuova istanza le annotazioni vengono ripristinate
        let sessionB = ReaderState(annotationStore: store, libraryStore: library)
        sessionB.loadDocument(document, title: "Dante")
        #expect(sessionB.strokes(for: 1) == [stroke])
        #expect(sessionB.strokes(for: 0).isEmpty)

        // Annullando tutti i tratti il file sidecar viene pulito
        sessionA.undoAnnotation()
        let sessionC = ReaderState(annotationStore: store, libraryStore: library)
        sessionC.loadDocument(document, title: "Dante")
        #expect(sessionC.annotationsByPage.isEmpty)
    }

    @Test func libraryStorePersistsAndRestoresProgressAndBookmarks() throws {
        let annotations = makeIsolatedStore()
        let library = makeIsolatedLibrary()
        defer {
            try? FileManager.default.removeItem(at: annotations.directoryURL)
            try? FileManager.default.removeItem(at: library.directoryURL)
        }

        let document = PDFDocument()
        for index in 0..<6 {
            document.insert(PDFPage(), at: index)
        }

        let sessionA = ReaderState(annotationStore: annotations, libraryStore: library)
        sessionA.loadDocument(document, title: "De Architectura", registerInLibrary: true)
        #expect(sessionA.libraryEntries.count == 1)

        sessionA.goToNext()
        sessionA.toggleBookmark()
        #expect(sessionA.currentSpreadIndex == 1)
        #expect(sessionA.isCurrentSpreadBookmarked)

        let entry = try #require(sessionA.libraryEntries.first)

        // Nuova sessione: riaprendo il volume dallo scaffale riprende pagina e segnalibri
        let sessionB = ReaderState(annotationStore: annotations, libraryStore: library)
        #expect(sessionB.libraryEntries.count == 1)
        try sessionB.openLibraryEntry(entry)
        #expect(sessionB.currentSpreadIndex == 1)
        #expect(sessionB.isCurrentSpreadBookmarked)

        sessionB.removeLibraryEntry(entry)
        #expect(sessionB.libraryEntries.isEmpty)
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

    @Test func pageTurnRequestAndCommitFlow() {
        let state = makeState()
        let document = PDFDocument()
        for index in 0..<6 {
            document.insert(PDFPage(), at: index)
        }
        state.loadDocument(document, title: "Codex")

        // Non è possibile tornare indietro dalla prima pagina
        #expect(state.targetSpreadIndex(for: .backward) == nil)
        #expect(state.targetSpreadIndex(for: .forward) == 1)

        // requestPageTurn non cambia ancora la pagina finché la vista non conferma l'atterraggio
        state.requestPageTurn(.forward)
        #expect(state.turnRequestID == 1)
        #expect(state.requestedTurnDirection == .forward)
        #expect(state.currentSpreadIndex == 0)

        state.commitTurn(to: 1, direction: .forward)
        #expect(state.currentSpreadIndex == 1)
        #expect(state.targetSpreadIndex(for: .backward) == 0)
        #expect(state.targetSpreadIndex(for: .forward) == 2)
    }

    @Test func leafMeshPhysicsKeepsSpinePinnedAndUnitNormals() {
        let physics = LeafMeshPhysics()
        let rightRest = physics.computeGeometry(
            parameters: LeafTurnParameters(progress: 0.0),
            pageWidth: 1.4,
            pageHeight: 2.0,
            rightStackHeight: 0.08,
            leftStackHeight: 0.04
        )
        let leftRest = physics.computeGeometry(
            parameters: LeafTurnParameters(progress: 1.0),
            pageWidth: 1.4,
            pageHeight: 2.0,
            rightStackHeight: 0.08,
            leftStackHeight: 0.04
        )

        // Il dorso (stazione 0) resta inchiodato a x ≈ 0
        #expect(abs(rightRest.positions[0].x) < 0.001)
        #expect(abs(leftRest.positions[0].x) < 0.001)

        // A t = 0 il margine destro è in +X; a t = 1 è in -X
        let edgeIdx = LeafMeshPhysics.horizontalSegments
        #expect(rightRest.positions[edgeIdx].x > 1.2)
        #expect(leftRest.positions[edgeIdx].x < -1.2)

        // Normali unitarie valide anche con arrotolamento conico attivo
        let curled = physics.computeGeometry(
            parameters: LeafTurnParameters(
                progress: 0.28,
                bend: -0.2,
                curlAmount: 1.0,
                curlAngle: 0.42,
                pivotU: 0.72,
                pivotV: 0.25,
                cone: 1.3
            ),
            pageWidth: 1.4,
            pageHeight: 2.0,
            rightStackHeight: 0.08,
            leftStackHeight: 0.04
        )
        for normal in curled.normals {
            #expect(abs(simd_length(normal) - 1.0) < 0.01)
        }
        // Il bordo libero si solleva chiaramente sopra la pila
        #expect(curled.positions[edgeIdx].z > 0.12)
    }

    @Test func leafMeshPhysicsNeverSinksBelowRestingStacks() {
        let physics = LeafMeshPhysics()
        let rightH = 0.10
        let leftH = 0.06
        let pageW = 1.4

        for progress in [0.1, 0.3, 0.5, 0.7, 0.9] {
            let geo = physics.computeGeometry(
                parameters: LeafTurnParameters(progress: progress, bend: -0.15, curlAmount: 0.8),
                pageWidth: pageW,
                pageHeight: 2.0,
                rightStackHeight: rightH,
                leftStackHeight: leftH
            )
            // Oltre la zona di piega del dorso nessun vertice penetra sotto la base della pila (z >= 0)
            for i in 6..<LeafMeshPhysics.stationCount {
                let p = geo.positions[i]
                #expect(p.z >= 0.0)
            }
        }
    }

    @Test func appStartsInLibraryAndZoomClampsCorrectly() {
        let state = makeState()
        #expect(state.isLibraryPresented)
        #expect(state.zoomLevel == ReaderState.minZoomLevel)

        state.requestZoom(5.0)
        #expect(state.requestedZoomLevel == ReaderState.maxZoomLevel)

        state.requestZoom(0.2)
        #expect(state.requestedZoomLevel == ReaderState.minZoomLevel)

        state.zoomIn()
        #expect(state.requestedZoomLevel > ReaderState.minZoomLevel)
        #expect(state.zoomLevel == state.requestedZoomLevel)

        // Gesti rapidi consecutivi si sommano correttamente
        let afterFirst = state.requestedZoomLevel
        state.zoomIn()
        #expect(state.requestedZoomLevel > afterFirst)

        // Gesti camera diretti (pinch/rotella) aggiornano entrambe le proprietà senza rilanciare requestID
        let prevID = state.zoomRequestID
        state.syncZoomLevelFromCamera(1.9)
        #expect(state.zoomRequestID == prevID)
        #expect(abs(state.requestedZoomLevel - 1.9) < 0.001)
        state.zoomOut()
        #expect(abs(state.requestedZoomLevel - 1.55) < 0.001)

        state.resetZoom()
        #expect(state.requestedZoomLevel == ReaderState.minZoomLevel)
    }

    @Test func emptyLibraryStartsWithDefaultShelfOnly() {
        let library = makeIsolatedLibrary()
        defer { try? FileManager.default.removeItem(at: library.directoryURL) }

        let catalog = library.loadCatalog()
        #expect(catalog.shelves == [LibraryShelf.defaultShelf])
        #expect(catalog.entries.isEmpty)
    }

    @Test func legacyLibraryEntriesDecodeOntoDefaultShelf() throws {
        let library = makeIsolatedLibrary()
        defer { try? FileManager.default.removeItem(at: library.directoryURL) }
        try FileManager.default.createDirectory(at: library.directoryURL, withIntermediateDirectories: true)

        let legacyJSON = """
        [
          {
            "bookmarks": [0],
            "coverColorIndex": 1,
            "id": "legacy-doc-1",
            "lastOpenedAt": "2026-12-24T10:00:00Z",
            "lastSpreadIndex": 2,
            "pageCount": 12,
            "storedFileName": "legacy-doc-1.pdf",
            "title": "Codex Antiquus"
          }
        ]
        """
        let metadataURL = library.directoryURL.appendingPathComponent("library.json")
        try Data(legacyJSON.utf8).write(to: metadataURL)

        let catalog = library.loadCatalog()
        #expect(catalog.shelves == [LibraryShelf.defaultShelf])
        #expect(catalog.entries.count == 1)
        #expect(catalog.entries.first?.shelfID == LibraryShelf.defaultID)
        #expect(catalog.entries.first?.title == "Codex Antiquus")
    }

    @Test func importFolderCreatesNamedShelfAndRemoveShelfProtectsDefault() throws {
        let library = makeIsolatedLibrary()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Filosofia-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: library.directoryURL)
            try? FileManager.default.removeItem(at: folder)
        }

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let docA = PDFDocument()
        docA.insert(PDFPage(), at: 0)
        docA.insert(PDFPage(), at: 1)
        let docB = PDFDocument()
        docB.insert(PDFPage(), at: 0)
        try #require(docA.write(to: folder.appendingPathComponent("Etica.pdf")))
        try #require(docB.write(to: folder.appendingPathComponent("Metafisica.pdf")))
        // File non-PDF da ignorare
        try Data("nota".utf8).write(to: folder.appendingPathComponent("appunti.txt"))

        let result = try library.importFolder(at: folder)
        #expect(result.importedCount == 2)
        #expect(result.shelf.name == folder.lastPathComponent)

        var catalog = library.loadCatalog()
        #expect(catalog.shelves.count == 2)
        #expect(catalog.entries.filter { $0.shelfID == result.shelf.id }.count == 2)

        // Lo scaffale principale non deve mai essere rimosso
        try library.removeShelf(id: LibraryShelf.defaultID)
        catalog = library.loadCatalog()
        #expect(catalog.shelves.contains(where: { $0.id == LibraryShelf.defaultID }))

        // Rimuovendo lo scaffale della cartella spariscono anche i suoi volumi
        try library.removeShelf(id: result.shelf.id)
        catalog = library.loadCatalog()
        #expect(catalog.shelves == [LibraryShelf.defaultShelf])
        #expect(catalog.entries.isEmpty)
    }

    @Test func highlighterStrokeAppearsInBakedPageTexture() throws {
        let doc = PDFDocument()
        let page = PDFPage()
        doc.insert(page, at: 0)

        let stroke = AnnotationStroke(
            tool: .highlighterYellow,
            points: [
                NormalizedPoint(x: 0.2, y: 0.5),
                NormalizedPoint(x: 0.8, y: 0.5)
            ]
        )

        let plain = try #require(
            BookPageTextureBuilder.makeTexture(
                page: page,
                strokes: [],
                pageSize: CGSize(width: 400, height: 560),
                scale: 1.0,
                side: .right,
                maxDimension: 600
            )
        )
        let highlighted = try #require(
            BookPageTextureBuilder.makeTexture(
                page: page,
                strokes: [stroke],
                pageSize: CGSize(width: 400, height: 560),
                scale: 1.0,
                side: .right,
                maxDimension: 600
            )
        )

        func blueChannel(in image: CGImage, x: Int, y: Int) -> UInt8 {
            var pixel: [UInt8] = [0, 0, 0, 0]
            let cs = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: &pixel,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return 255 }
            ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
            return pixel[2]
        }

        let cx = highlighted.width / 2
        let cy = highlighted.height / 2
        let plainBlue = blueChannel(in: plain, x: cx, y: cy)
        let litBlue = blueChannel(in: highlighted, x: cx, y: cy)
        // L'evidenziatore giallo in multiply abbatte chiaramente il canale blu rispetto alla carta avorio
        #expect(litBlue + 25 < plainBlue)
    }

    @Test func projectedPageRectsHavePositiveHeightAndCenterInViewport() {
        let view = SCNView(frame: CGRect(x: 0, y: 0, width: 1280, height: 800))
        let controller = Book3DSceneController()
        let state = makeState()
        let doc = PDFDocument()
        doc.insert(PDFPage(), at: 0)
        doc.insert(PDFPage(), at: 1)
        state.loadDocument(doc, title: "Proiezione")

        controller.attach(to: view, state: state, displayScale: 2.0)
        controller.setPreviewState(openProgress: nil)

        let leftRect = controller.projectPageRect(side: -1.0, in: view)
        let rightRect = controller.projectPageRect(side: 1.0, in: view)

        #expect(leftRect.width > 200)
        #expect(leftRect.height > 250)
        #expect(rightRect.width > 200)
        #expect(rightRect.height > 250)
        #expect(leftRect.midX < rightRect.midX)
        #expect(leftRect.minY > 0 && leftRect.maxY < 800)
    }

    @Test func paperSettingsScaleCaliperAndPhysicsAcrossTypes() {
        var bible = PaperSettings()
        bible.selectType(.bible)
        var coated = PaperSettings()
        coated.selectType(.coated)

        // La carta Bibbia è molto più sottile, flessibile e leggera della Patinata
        #expect(bible.caliperMm < coated.caliperMm * 0.5)
        #expect(bible.physicsProfile.flex > coated.physicsProfile.flex)
        #expect(bible.physicsProfile.airy > coated.physicsProfile.airy)
        #expect(bible.physicsProfile.flutterAmount > coated.physicsProfile.flutterAmount)

        // Modifica e ripristino dei valori predefiniti del tipo
        bible.weightGsm = 140
        bible.age = 0.8
        bible.resetToTypeDefaults()
        #expect(bible.weightGsm == PaperType.bible.defaultGsm)
        #expect(bible.age == 0.0)
    }

    @Test func deskSurfacesAvoidPureWhiteAndPureBlack() {
        let light = DeskSurface.warmWhite.centerRGB
        let dark = DeskSurface.darkBrown.centerRGB
        // Chiara: mai bianco assoluto #FFFFFF
        #expect(light.0 < 0.96 && light.1 < 0.96 && light.2 < 0.96)
        // Scura: marrone caldo, mai nero assoluto #000000
        #expect(dark.0 > dark.1 && dark.1 > dark.2 && dark.2 > 0.08)
    }

    @Test func turningLeafMatchesRestingGeometryExactlyAtEndpoints() {
        let physics = LeafMeshPhysics()
        let block = physics.solveOpenBlock(pageWidth: 1.24, leftStackHeight: 0.02, rightStackHeight: 0.36)
        let landedExact = physics.computeGeometry(
            parameters: LeafTurnParameters(progress: 1.0),
            pageWidth: 1.24,
            pageHeight: 2.0,
            rightStackHeight: 0.36,
            leftStackHeight: 0.02,
            cachedBlock: block,
            includeFlightClearance: false
        )
        let resting = physics.restingGeometry(
            side: -1.0,
            pageWidth: 1.24,
            pageHeight: 2.0,
            block: block
        )
        var maxDelta: Float = 0
        for i in 0..<landedExact.positions.count {
            maxDelta = max(maxDelta, simd_distance(landedExact.positions[i], resting.positions[i]))
        }
        #expect(maxDelta < 0.0005)

        // Durante il trascinamento/holding vicino a t = 1 mantiene sempre clearance positiva anti Z-fighting
        let heldNearEnd = physics.computeGeometry(
            parameters: LeafTurnParameters(progress: 0.99),
            pageWidth: 1.24,
            pageHeight: 2.0,
            rightStackHeight: 0.36,
            leftStackHeight: 0.02,
            cachedBlock: block,
            includeFlightClearance: true
        )
        #expect(heldNearEnd.positions[0].z > resting.positions[0].z + 0.002)
    }
}
