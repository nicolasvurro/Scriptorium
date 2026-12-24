//
//  PageAnnotation.swift
//  Scriptorium
//

import CoreGraphics
import Foundation
import SwiftUI

/// Punto normalizzato nell'intervallo [0, 1] relativo alle dimensioni effettive della pagina PDF.
struct NormalizedPoint: Codable, Equatable, Sendable {
    var x: Double
    var y: Double

    /// Converte una coordinata locale della vista in coordinate normalizzate [0, 1].
    static func from(location: CGPoint, in size: CGSize) -> NormalizedPoint {
        guard size.width > 0, size.height > 0 else {
            return NormalizedPoint(x: 0, y: 0)
        }
        return NormalizedPoint(
            x: min(max(Double(location.x / size.width), 0.0), 1.0),
            y: min(max(Double(location.y / size.height), 0.0), 1.0)
        )
    }

    /// Converte il punto normalizzato nella coordinata reale della vista.
    func cgPoint(in size: CGSize) -> CGPoint {
        CGPoint(x: x * size.width, y: y * size.height)
    }

    func distance(to other: NormalizedPoint) -> Double {
        let dx = x - other.x
        let dy = y - other.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// Strumenti di disegno che producono tratti sulla pagina.
enum StrokeTool: String, Codable, CaseIterable, Sendable {
    case pen
    case pencil
    case highlighterYellow
    case highlighterPink

    init?(annotationTool: AnnotationTool) {
        switch annotationTool {
        case .pen:
            self = .pen
        case .pencil:
            self = .pencil
        case .highlighterYellow:
            self = .highlighterYellow
        case .highlighterPink:
            self = .highlighterPink
        case .none, .eraser:
            return nil
        }
    }

    var strokeColor: Color {
        switch self {
        case .pen:
            // Inchiostro blu-antracite in stile penna stilografica
            return Color(red: 0.12, green: 0.20, blue: 0.38)
        case .pencil:
            // Grafite scura morbida
            return Color(red: 0.28, green: 0.27, blue: 0.25)
        case .highlighterYellow:
            return Color(red: 0.99, green: 0.85, blue: 0.20)
        case .highlighterPink:
            return Color(red: 0.97, green: 0.50, blue: 0.66)
        }
    }

    var opacity: Double {
        switch self {
        case .pen:
            return 0.92
        case .pencil:
            return 0.64
        case .highlighterYellow:
            return 0.42
        case .highlighterPink:
            return 0.36
        }
    }

    /// Spessore del tratto espresso come frazione della larghezza della pagina.
    var normalizedLineWidth: Double {
        switch self {
        case .pen:
            return 0.0034
        case .pencil:
            return 0.0025
        case .highlighterYellow, .highlighterPink:
            return 0.028
        }
    }

    var isHighlighter: Bool {
        switch self {
        case .highlighterYellow, .highlighterPink:
            return true
        case .pen, .pencil:
            return false
        }
    }

    var lineCap: CGLineCap {
        isHighlighter ? .butt : .round
    }

    func lineWidth(for pageSize: CGSize) -> CGFloat {
        max(CGFloat(normalizedLineWidth) * pageSize.width, isHighlighter ? 6.0 : 1.0)
    }
}

/// Singolo tratto di annotazione associato a una pagina PDF.
struct AnnotationStroke: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let tool: StrokeTool
    var points: [NormalizedPoint]

    init(id: UUID = UUID(), tool: StrokeTool, points: [NormalizedPoint] = []) {
        self.id = id
        self.tool = tool
        self.points = points
    }

    /// Genera un percorso morbido tramite interpolazione quadratica sui punti medi.
    func path(in size: CGSize) -> Path {
        var path = Path()
        guard !points.isEmpty else { return path }

        let cgPoints = points.map { $0.cgPoint(in: size) }
        guard cgPoints.count > 1 else {
            // Singolo tocco: disegna un segmento microscopico per far apparire il puntino
            path.move(to: cgPoints[0])
            path.addLine(to: CGPoint(x: cgPoints[0].x + 0.01, y: cgPoints[0].y + 0.01))
            return path
        }

        path.move(to: cgPoints[0])
        if cgPoints.count == 2 {
            path.addLine(to: cgPoints[1])
            return path
        }

        for index in 1..<(cgPoints.count - 1) {
            let current = cgPoints[index]
            let next = cgPoints[index + 1]
            let midPoint = CGPoint(
                x: (current.x + next.x) * 0.5,
                y: (current.y + next.y) * 0.5
            )
            path.addQuadCurve(to: midPoint, control: current)
        }

        if let last = cgPoints.last {
            path.addLine(to: last)
        }

        return path
    }

    /// Verifica se la gomma (in coordinate normalizzate) interseca il tratto.
    func hits(point: NormalizedPoint, radius: Double) -> Bool {
        guard !points.isEmpty else { return false }

        // Per evidenziatori larghi amplia leggermente la tolleranza di cancellazione
        let effectiveRadius = radius + (tool.normalizedLineWidth * 0.5)

        if points.count == 1 {
            return points[0].distance(to: point) <= effectiveRadius
        }

        for index in 0..<(points.count - 1) {
            let start = points[index]
            let end = points[index + 1]
            if Self.distanceFromPoint(point, toSegmentStart: start, end: end) <= effectiveRadius {
                return true
            }
        }
        return false
    }

    private static func distanceFromPoint(
        _ p: NormalizedPoint,
        toSegmentStart a: NormalizedPoint,
        end b: NormalizedPoint
    ) -> Double {
        let abx = b.x - a.x
        let aby = b.y - a.y
        let abLengthSquared = abx * abx + aby * aby

        guard abLengthSquared > 0 else {
            return p.distance(to: a)
        }

        let t = min(max(((p.x - a.x) * abx + (p.y - a.y) * aby) / abLengthSquared, 0.0), 1.0)
        let projection = NormalizedPoint(x: a.x + t * abx, y: a.y + t * aby)
        return p.distance(to: projection)
    }
}

/// Azione reversibile per la cronologia undo/redo delle annotazioni.
enum AnnotationUndoAction: Equatable, Sendable {
    case addStroke(pageIndex: Int, stroke: AnnotationStroke)
    case replacePageStrokes(pageIndex: Int, before: [AnnotationStroke], after: [AnnotationStroke])
}
