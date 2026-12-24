//
//  AnnotationCanvasView.swift
//  Scriptorium
//

import SwiftUI

/// Livello interattivo di annotazione basato su SwiftUI `Canvas` con coordinate normalizzate [0, 1].
struct AnnotationCanvasView: View {
    @Bindable var state: ReaderState
    let pageIndex: Int
    let pageSize: CGSize

    @State private var activeStroke: AnnotationStroke?
    @State private var eraserLocation: CGPoint?
    @State private var eraseStartSnapshot: [AnnotationStroke]?
    @State private var didEraseInCurrentDrag: Bool = false

    /// Distanza minima normalizzata tra due punti consecutivi per tratti più fluidi e leggeri.
    private let minPointSpacing: Double = 0.0014
    private let eraserNormalizedRadius: Double = 0.022

    private var isInteractive: Bool {
        state.selectedTool != .none
    }

    var body: some View {
        ZStack {
            // Superficie di hit-testing non nulla così AppKit/SwiftUI non lasciano passare i drag all'SCNView sottostante
            if isInteractive {
                Color.white.opacity(0.001)
                    .overlay(
                        Rectangle()
                            .strokeBorder(ScriptoriumPalette.antiqueGold.opacity(0.22), lineWidth: 0.75)
                    )
            }

            // Tratto attivo in tempo reale (le annotazioni salvate sono già fuse in multiply nella texture 3D)
            // Usa alpha traslucido nativo perché `.blendMode(.multiply)` sopra un `SCNView` Metal non si fonde su macOS.
            Canvas { context, size in
                guard let activeStroke else { return }
                draw(activeStroke, in: &context, size: size)
            }
            .allowsHitTesting(false)

            // Indicatore circolare discreto durante l'uso della gomma
            if state.selectedTool == .eraser, let eraserLocation {
                let diameter = max(CGFloat(eraserNormalizedRadius * 2.0) * pageSize.width, 18)
                Circle()
                    .fill(Color.white.opacity(0.45))
                    .overlay(
                        Circle()
                            .strokeBorder(Color(red: 0.45, green: 0.25, blue: 0.23).opacity(0.75), lineWidth: 1.2)
                    )
                    .frame(width: diameter, height: diameter)
                    .position(eraserLocation)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: pageSize.width, height: pageSize.height)
        .contentShape(Rectangle())
        .gesture(annotationGesture, including: isInteractive ? .all : .none)
        .allowsHitTesting(isInteractive)
        .onChange(of: state.selectedTool) { _, _ in
            resetTransientState()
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

    private var annotationGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                handleDragChanged(location: value.location)
            }
            .onEnded { value in
                handleDragEnded(location: value.location)
            }
    }

    private func handleDragChanged(location: CGPoint) {
        let normalized = NormalizedPoint.from(location: location, in: pageSize)

        if state.selectedTool == .eraser {
            if eraseStartSnapshot == nil {
                eraseStartSnapshot = state.strokes(for: pageIndex)
            }
            eraserLocation = CGPoint(
                x: min(max(location.x, 0), pageSize.width),
                y: min(max(location.y, 0), pageSize.height)
            )
            if state.eraseStrokes(
                near: normalized,
                on: pageIndex,
                radius: eraserNormalizedRadius
            ) {
                didEraseInCurrentDrag = true
            }
            return
        }

        guard let strokeTool = StrokeTool(annotationTool: state.selectedTool) else {
            return
        }

        if activeStroke == nil {
            activeStroke = AnnotationStroke(tool: strokeTool, points: [normalized])
            return
        }

        guard let lastPoint = activeStroke?.points.last else { return }
        if lastPoint.distance(to: normalized) >= minPointSpacing {
            activeStroke?.points.append(normalized)
        }
    }

    private func handleDragEnded(location: CGPoint) {
        if state.selectedTool == .eraser {
            if didEraseInCurrentDrag, let snapshot = eraseStartSnapshot {
                state.commitEraseSnapshot(on: pageIndex, before: snapshot)
            }
            eraseStartSnapshot = nil
            didEraseInCurrentDrag = false
            eraserLocation = nil
            return
        }

        if var finishedStroke = activeStroke {
            let finalPoint = NormalizedPoint.from(location: location, in: pageSize)
            if let lastPoint = finishedStroke.points.last,
               lastPoint.distance(to: finalPoint) >= minPointSpacing {
                finishedStroke.points.append(finalPoint)
            }
            state.addStroke(finishedStroke, on: pageIndex)
            activeStroke = nil
        }
    }

    private func resetTransientState() {
        activeStroke = nil
        eraserLocation = nil
        if didEraseInCurrentDrag, let snapshot = eraseStartSnapshot {
            state.commitEraseSnapshot(on: pageIndex, before: snapshot)
        }
        eraseStartSnapshot = nil
        didEraseInCurrentDrag = false
    }
}
