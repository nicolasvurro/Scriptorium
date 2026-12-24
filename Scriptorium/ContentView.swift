//
//  ContentView.swift
//  Scriptorium
//
//  Created by Nicolas Vurro on 24/12/2026.
//

import PDFKit
import SwiftUI

struct ContentView: View {
    @State private var readerState = ReaderState()
    @State private var isImporterPresented = false
    @State private var errorMessage: String?
    @State private var openingRequest: BookOpeningRequest?

    var body: some View {
        ZStack {
            // Scrittoio in noce antico con lampada calda e sottomano in cuoio
            ScriptoriumDeskBackground(isLampLit: readerState.isLampLit)
                .ignoresSafeArea()

            // Codice aperto centrato sullo scrittoio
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
            .padding(.horizontal, 30)
            .padding(.top, 78)
            .padding(.bottom, 86)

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

            // Vera libreria in legno di noce con dorsi verticali e lampada a olio
            if readerState.isLibraryPresented {
                LibraryShelfView(
                    state: readerState,
                    onSelectBook: { entry in
                        openBookWithAnimation(entry)
                    },
                    onAddPDF: {
                        isImporterPresented = true
                    },
                    onError: { message in
                        errorMessage = message
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                .zIndex(10)
            }

            // Animazione fisica del libro estratto dalla libreria che si apre sullo scrittoio
            if let request = openingRequest {
                BookOpeningOverlay(
                    request: request,
                    isLampLit: readerState.isLampLit,
                    onComplete: {
                        withAnimation(.easeOut(duration: 0.22)) {
                            openingRequest = nil
                        }
                    }
                )
                .transition(.opacity)
                .zIndex(20)
            }
        }
        .animation(.easeInOut(duration: 0.28), value: readerState.isLibraryPresented)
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

    private func openBookWithAnimation(_ entry: LibraryEntry) {
        do {
            try readerState.openLibraryEntry(entry)
            openingRequest = BookOpeningRequest(
                entry: entry,
                pdfURL: readerState.libraryFileURL(for: entry),
                targetSpreadIndex: readerState.currentSpreadIndex
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    ContentView()
}
