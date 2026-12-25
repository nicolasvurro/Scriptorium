//
//  FloatingToolbars.swift
//  Scriptorium
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Top Floating Toolbar

/// Barra floating superiore in stile scriptorium: libreria, apri PDF, titolo, segnalibro, esporta e timer.
struct TopFloatingToolbar: View {
    @Bindable var state: ReaderState
    @Binding var isImporterPresented: Bool
    var onError: (String) -> Void

    @State private var isExporterPresented = false
    @State private var exportedFile: ExportedPDFFile?

    var body: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.28)) {
                    state.isLibraryPresented = true
                }
            } label: {
                Label("Libreria", systemImage: "books.vertical")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(ScriptoriumPalette.brassHighlight)
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Apri lo scaffale dello Scriptorium (⌘L)")

            Button {
                isImporterPresented = true
            } label: {
                Label("Apri PDF", systemImage: "folder")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 14.5, weight: .medium))
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Apri un file PDF (⌘O)")

            toolbarDivider

            Text(state.documentTitle)
                .font(.system(size: 13.5, weight: .medium, design: .serif))
                .foregroundStyle(Color(red: 0.97, green: 0.93, blue: 0.85))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 260, alignment: .center)

            toolbarDivider

            Button {
                state.toggleBookmark()
            } label: {
                Image(systemName: state.isCurrentSpreadBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(
                        state.isCurrentSpreadBookmarked
                            ? Color(red: 0.86, green: 0.25, blue: 0.26)
                            : Color(red: 0.95, green: 0.90, blue: 0.82)
                    )
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!state.hasDocument)
            .opacity(state.hasDocument ? 1.0 : 0.35)
            .help(state.isCurrentSpreadBookmarked ? "Rimuovi segnalibro" : "Aggiungi segnalibro")

            Button {
                prepareExport()
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!state.hasDocument)
            .opacity(state.hasDocument ? 1.0 : 0.35)
            .help("Esporta copia PDF con annotazioni")
            .accessibilityLabel("Esporta PDF annotato")

            Button {
                state.isSettingsPresented.toggle()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(
                        state.isSettingsPresented
                            ? ScriptoriumPalette.brassHighlight
                            : Color(red: 0.95, green: 0.90, blue: 0.82)
                    )
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Carta e superficie")
            .accessibilityLabel("Carta e superficie")

            Button {
                withAnimation(.easeInOut(duration: 0.35)) {
                    state.isLampLit.toggle()
                }
            } label: {
                Image(systemName: state.isLampLit ? "lamp.desk.fill" : "lamp.desk")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(
                        state.isLampLit
                            ? ScriptoriumPalette.brassHighlight
                            : Color(red: 0.86, green: 0.80, blue: 0.72).opacity(0.6)
                    )
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(state.isLampLit ? "Spegni la lampada a olio" : "Accendi la lampada a olio")
            .accessibilityLabel("Lampada a olio")

            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.85))
                Text(state.readingTimerText)
                    .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color(red: 0.96, green: 0.92, blue: 0.84))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.28), in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(ScriptoriumPalette.antiqueGold.opacity(0.20), lineWidth: 0.6)
            )
            .help("Tempo di lettura della sessione")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .scriptoriumPillStyle()
        .fileImporter(
            isPresented: $isImporterPresented,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    try state.loadDocument(from: url)
                } catch {
                    onError(error.localizedDescription)
                }
            case .failure(let error):
                onError(error.localizedDescription)
            }
        }
        .fileExporter(
            isPresented: $isExporterPresented,
            document: exportedFile,
            contentType: .pdf,
            defaultFilename: "\(state.documentTitle)-annotato"
        ) { result in
            exportedFile = nil
            if case .failure(let error) = result {
                onError(error.localizedDescription)
            }
        }
    }

    private func prepareExport() {
        do {
            let data = try state.exportAnnotatedPDF()
            exportedFile = ExportedPDFFile(data: data)
            isExporterPresented = true
        } catch {
            onError(error.localizedDescription)
        }
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(ScriptoriumPalette.antiqueGold.opacity(0.24))
            .frame(width: 0.75, height: 18)
    }
}

// MARK: - Bottom Floating Toolbar

/// Barra floating inferiore: navigazione pagine, indicatore (es. 12 – 13), strumenti e undo/redo.
struct BottomFloatingToolbar: View {
    @Bindable var state: ReaderState

    var body: some View {
        HStack(spacing: 10) {
            // Navigazione pagina precedente / successiva
            HStack(spacing: 4) {
                Button {
                    state.requestPageTurn(.backward)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!state.canGoBackward)
                .opacity(state.canGoBackward ? 1.0 : 0.32)
                .help("Pagina precedente")

                Text(state.pageIndicatorText)
                    .font(.system(size: 13, weight: .medium, design: .serif).monospacedDigit())
                    .foregroundStyle(Color(red: 0.96, green: 0.91, blue: 0.82))
                    .frame(minWidth: 54)
                    .multilineTextAlignment(.center)

                Button {
                    state.requestPageTurn(.forward)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!state.canGoForward)
                .opacity(state.canGoForward ? 1.0 : 0.32)
                .help("Pagina successiva")
            }

            Rectangle()
                .fill(ScriptoriumPalette.antiqueGold.opacity(0.24))
                .frame(width: 0.75, height: 18)

            // Selettore strumenti di annotazione
            HStack(spacing: 4) {
                ForEach(AnnotationTool.allCases) { tool in
                    toolButton(for: tool)
                }
            }

            Rectangle()
                .fill(ScriptoriumPalette.antiqueGold.opacity(0.24))
                .frame(width: 0.75, height: 18)

            // Cronologia undo / redo annotazioni
            HStack(spacing: 2) {
                Button {
                    state.undoAnnotation()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 28, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!state.canUndoAnnotation)
                .opacity(state.canUndoAnnotation ? 1.0 : 0.30)
                .help("Annulla annotazione (⌘Z)")
                .accessibilityLabel("Annulla annotazione")

                Button {
                    state.redoAnnotation()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 28, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!state.canRedoAnnotation)
                .opacity(state.canRedoAnnotation ? 1.0 : 0.30)
                .help("Ripeti annotazione (⇧⌘Z)")
                .accessibilityLabel("Ripeti annotazione")
            }

            Rectangle()
                .fill(ScriptoriumPalette.antiqueGold.opacity(0.24))
                .frame(width: 0.75, height: 18)

            // Controlli zoom scena 3D (⌘+ / ⌘- / ⌘0)
            HStack(spacing: 2) {
                Button {
                    state.zoomOut()
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .font(.system(size: 12.5, weight: .medium))
                        .frame(width: 26, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!state.hasDocument || state.zoomLevel <= ReaderState.minZoomLevel + 0.01)
                .opacity(state.hasDocument && state.zoomLevel > ReaderState.minZoomLevel + 0.01 ? 1.0 : 0.30)
                .help("Riduci zoom (⌘-)")

                Button {
                    state.resetZoom()
                } label: {
                    Text("\(Int((state.zoomLevel * 100).rounded()))%")
                        .font(.system(size: 11.5, weight: .medium, design: .serif).monospacedDigit())
                        .frame(minWidth: 38)
                        .foregroundStyle(
                            state.zoomLevel > 1.05
                                ? ScriptoriumPalette.brassHighlight
                                : Color(red: 0.96, green: 0.91, blue: 0.82)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!state.hasDocument)
                .help("Ripristina zoom (⌘0)")

                Button {
                    state.zoomIn()
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 12.5, weight: .medium))
                        .frame(width: 26, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!state.hasDocument || state.zoomLevel >= ReaderState.maxZoomLevel - 0.01)
                .opacity(state.hasDocument && state.zoomLevel < ReaderState.maxZoomLevel - 0.01 ? 1.0 : 0.30)
                .help("Aumenta zoom (⌘+)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .scriptoriumPillStyle()
    }

    private func toolButton(for tool: AnnotationTool) -> some View {
        let isSelected = state.selectedTool == tool

        return Button {
            state.selectedTool = tool
        } label: {
            ZStack {
                if isSelected {
                    Circle()
                        .fill(selectionBackground(for: tool))
                        .overlay(
                            Circle()
                                .strokeBorder(ScriptoriumPalette.antiqueGold.opacity(0.50), lineWidth: 0.75)
                        )
                }

                Image(systemName: tool.systemImage)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(iconForeground(for: tool, isSelected: isSelected))

                // Puntino cromatico discreto per distinguere evidenziatore giallo e rosa
                if tool == .highlighterYellow || tool == .highlighterPink {
                    Circle()
                        .fill(tool.tintColor)
                        .frame(width: 6.5, height: 6.5)
                        .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 0.5))
                        .offset(x: 7, y: 7)
                }
            }
            .frame(width: 30, height: 30)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(tool.label)
        .accessibilityLabel(tool.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func selectionBackground(for tool: AnnotationTool) -> Color {
        switch tool {
        case .highlighterYellow:
            return tool.tintColor.opacity(0.30)
        case .highlighterPink:
            return tool.tintColor.opacity(0.28)
        case .none:
            return ScriptoriumPalette.antiqueGold.opacity(0.22)
        default:
            return ScriptoriumPalette.antiqueGold.opacity(0.18)
        }
    }

    private func iconForeground(for tool: AnnotationTool, isSelected: Bool) -> Color {
        switch tool {
        case .highlighterYellow, .highlighterPink:
            return isSelected ? ScriptoriumPalette.brassHighlight : Color(red: 0.94, green: 0.89, blue: 0.80).opacity(0.86)
        case .none:
            return isSelected ? ScriptoriumPalette.brassHighlight : Color(red: 0.88, green: 0.82, blue: 0.72).opacity(0.75)
        default:
            return isSelected ? ScriptoriumPalette.brassHighlight : Color(red: 0.93, green: 0.88, blue: 0.79).opacity(0.82)
        }
    }
}
