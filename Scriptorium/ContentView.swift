//
//  ContentView.swift
//  Scriptorium
//
//  Created by Nicolas Vurro on 24/12/2026.
//

import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var readerState = ReaderState()
    @State private var isImporterPresented = false
    @State private var isFolderImporterPresented = false
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            // Scrittoio in noce antico con lampada calda e sottomano in cuoio
            ScriptoriumDeskBackground(isLampLit: readerState.isLampLit)
                .ignoresSafeArea()

            // Codice aperto sulla scrivania 3D a tutta finestra (nessun bordo tagliato)
            BookSpreadView(
                state: readerState,
                onOpenPDF: {
                    isImporterPresented = true
                },
                onOpenLibrary: {
                    withAnimation(.easeInOut(duration: 0.28)) {
                        readerState.isLibraryPresented = true
                    }
                }
            )
            .ignoresSafeArea()

            // Barre floating superiore e inferiore in vetro scuro con filo d'ottone
            VStack {
                TopFloatingToolbar(
                    state: readerState,
                    isImporterPresented: $isImporterPresented,
                    onError: { message in
                        errorMessage = message
                    }
                )
                .padding(.horizontal, 16)
                .padding(.top, 16)

                Spacer()

                BottomFloatingToolbar(state: readerState)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 18)
            }
            .zIndex(5)

            // Vera libreria in legno di noce con soli scaffali e volumi reali
            if readerState.isLibraryPresented {
                LibraryShelfView(
                    state: readerState,
                    onSelectBook: { entry in
                        openBookSmoothly(entry)
                    },
                    onAddPDF: {
                        isImporterPresented = true
                    },
                    onImportFolder: {
                        isFolderImporterPresented = true
                    },
                    onError: { message in
                        errorMessage = message
                    }
                )
                .fileImporter(
                    isPresented: $isFolderImporterPresented,
                    allowedContentTypes: [.folder],
                    allowsMultipleSelection: false
                ) { result in
                    switch result {
                    case .success(let urls):
                        guard let url = urls.first else { return }
                        do {
                            try readerState.importFolderAsShelf(from: url)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    case .failure(let error):
                        errorMessage = error.localizedDescription
                    }
                }
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.36), value: readerState.isLibraryPresented)
        #if os(macOS)
        .frame(minWidth: 740, minHeight: 520)
        #endif
        .background {
            // Scorciatoie da tastiera discrete per macOS e iPadOS
            Group {
                Button("Pagina precedente") {
                    readerState.requestPageTurn(.backward)
                }
                .keyboardShortcut(.leftArrow, modifiers: [])

                Button("Pagina successiva") {
                    readerState.requestPageTurn(.forward)
                }
                .keyboardShortcut(.rightArrow, modifiers: [])

                Button("Apri PDF") {
                    isImporterPresented = true
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Apri libreria") {
                    withAnimation(.easeInOut(duration: 0.28)) {
                        readerState.isLibraryPresented.toggle()
                    }
                }
                .keyboardShortcut("l", modifiers: .command)

                Button("Annulla annotazione") {
                    readerState.undoAnnotation()
                }
                .keyboardShortcut("z", modifiers: .command)

                Button("Ripeti annotazione") {
                    readerState.redoAnnotation()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])

                Button("Aumenta zoom") {
                    readerState.zoomIn()
                }
                .keyboardShortcut("+", modifiers: .command)

                Button("Riduci zoom") {
                    readerState.zoomOut()
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("Ripristina zoom") {
                    readerState.resetZoom()
                }
                .keyboardShortcut("0", modifiers: .command)
            }
            .labelsHidden()
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .task(id: readerState.pdfDocument) {
            guard readerState.hasDocument else { return }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(60))
                    readerState.tickReadingMinute()
                } catch {
                    break
                }
            }
        }
        .alert(
            "Errore di apertura",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func openBookSmoothly(_ entry: LibraryEntry) {
        do {
            try withAnimation(.easeInOut(duration: 0.36)) {
                try readerState.openLibraryEntry(entry)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    ContentView()
}
