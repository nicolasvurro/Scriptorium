//
//  FloatingToolbars.swift
//  Scriptorium
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shared Pill Modifier

private struct FloatingPillStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.22), radius: 14, x: 0, y: 6)
            .shadow(color: Color.black.opacity(0.10), radius: 2, x: 0, y: 1)
    }
}

private extension View {
    func floatingPillStyle() -> some View {
        modifier(FloatingPillStyle())
    }
}

// MARK: - Top Floating Toolbar

/// Barra floating superiore: apri PDF, titolo, segnalibro, esporta PDF annotato e timer di lettura.
struct TopFloatingToolbar: View {
    @Bindable var state: ReaderState
    @Binding var isImporterPresented: Bool
    var onError: (String) -> Void

    @State private var isExporterPresented = false
    @State private var exportedFile: ExportedPDFFile?

    var body: some View {
        HStack(spacing: 14) {
            Button {
                isImporterPresented = true
            } label: {
                Label("Apri PDF", systemImage: "folder")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Apri un file PDF")

            toolbarDivider

            Text(state.documentTitle)
                .font(.system(size: 13.5, weight: .medium, design: .serif))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 280, alignment: .center)

            toolbarDivider

            Button {
                state.toggleBookmark()
            } label: {
                Image(systemName: state.isCurrentSpreadBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(
                        state.isCurrentSpreadBookmarked
                            ? Color(red: 0.72, green: 0.16, blue: 0.19)
                            : Color.primary
                    )
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!state.hasDocument)
            .opacity(state.hasDocument ? 1.0 : 0.4)
            .help(state.isCurrentSpreadBookmarked ? "Rimuovi segnalibro" : "Aggiungi segnalibro")

            Button {
                prepareExport()
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14.5, weight: .medium))
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!state.hasDocument)
            .opacity(state.hasDocument ? 1.0 : 0.4)
            .help("Esporta copia PDF con annotazioni")
            .accessibilityLabel("Esporta PDF annotato")

            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(.secondary)
                Text(state.readingTimerText)
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.06), in: Capsule())
            .help("Tempo di lettura della sessione")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .floatingPillStyle()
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
            .fill(Color.primary.opacity(0.14))
            .frame(width: 0.75, height: 18)
    }
}

// MARK: - Bottom Floating Toolbar

/// Barra floating inferiore: navigazione pagine, indicatore (es. 12 – 13) e strumenti di annotazione.
struct BottomFloatingToolbar: View {
    @Bindable var state: ReaderState

    var body: some View {
        HStack(spacing: 10) {
            // Navigazione pagina precedente / successiva
            HStack(spacing: 4) {
                Button {
                    state.goToPrevious()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!state.canGoBackward)
                .opacity(state.canGoBackward ? 1.0 : 0.35)
                .help("Pagina precedente")

                Text(state.pageIndicatorText)
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .frame(minWidth: 54)
                    .multilineTextAlignment(.center)

                Button {
                    state.goToNext()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!state.canGoForward)
                .opacity(state.canGoForward ? 1.0 : 0.35)
                .help("Pagina successiva")
            }

            Rectangle()
                .fill(Color.primary.opacity(0.14))
                .frame(width: 0.75, height: 18)

            // Selettore strumenti di annotazione
            HStack(spacing: 4) {
                ForEach(AnnotationTool.allCases) { tool in
                    toolButton(for: tool)
                }
            }

            Rectangle()
                .fill(Color.primary.opacity(0.14))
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
                .opacity(state.canUndoAnnotation ? 1.0 : 0.32)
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
                .opacity(state.canRedoAnnotation ? 1.0 : 0.32)
                .help("Ripeti annotazione (⇧⌘Z)")
                .accessibilityLabel("Ripeti annotazione")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .floatingPillStyle()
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
                }

                Image(systemName: tool.systemImage)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(iconForeground(for: tool, isSelected: isSelected))

                // Puntino cromatico discreto per distinguere i due evidenziatori
                if tool == .highlighterYellow || tool == .highlighterPink {
                    Circle()
                        .fill(tool.tintColor)
                        .frame(width: 6, height: 6)
                        .overlay(Circle().stroke(Color.black.opacity(0.2), lineWidth: 0.5))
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
            return tool.tintColor.opacity(0.32)
        case .highlighterPink:
            return tool.tintColor.opacity(0.28)
        case .none:
            return Color.primary.opacity(0.14)
        default:
            return tool.tintColor.opacity(0.22)
        }
    }

    private func iconForeground(for tool: AnnotationTool, isSelected: Bool) -> Color {
        switch tool {
        case .highlighterYellow, .highlighterPink:
            return isSelected ? Color.primary : Color.primary.opacity(0.82)
        case .none:
            return isSelected ? Color.primary : Color.secondary
        default:
            return isSelected ? tool.tintColor : Color.primary.opacity(0.8)
        }
    }
}
