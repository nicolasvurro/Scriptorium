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

    var body: some View {
        ZStack {
            // Sfondo scrivania con gradiente caldo
            DeskBackground()
                .ignoresSafeArea()

            // Libro aperto centrato con spazio per le toolbar floating
            BookSpreadView(state: readerState)
                .padding(.horizontal, 28)
                .padding(.top, 76)
                .padding(.bottom, 84)

            // Barre floating superiore e inferiore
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
        }
        #if os(macOS)
        .frame(minWidth: 720, minHeight: 500)
        #endif
        .background {
            // Scorciatoie da tastiera discrete per macOS e iPadOS
            Group {
                Button("Pagina precedente") {
                    readerState.goToPrevious()
                }
                .keyboardShortcut(.leftArrow, modifiers: [])

                Button("Pagina successiva") {
                    readerState.goToNext()
                }
                .keyboardShortcut(.rightArrow, modifiers: [])

                Button("Apri PDF") {
                    isImporterPresented = true
                }
                .keyboardShortcut("o", modifiers: .command)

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
}

/// Sfondo scrivania caldo con illuminazione centrale e vignettatura morbida.
private struct DeskBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.89, green: 0.84, blue: 0.77),
                    Color(red: 0.81, green: 0.73, blue: 0.63),
                    Color(red: 0.70, green: 0.60, blue: 0.49)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // Alone di luce calda dall'alto per richiamare una lampada da scrivania
            RadialGradient(
                colors: [
                    Color(red: 0.99, green: 0.95, blue: 0.87).opacity(0.45),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.36),
                startRadius: 40,
                endRadius: 680
            )

            // Leggera vignettatura periferica calda
            RadialGradient(
                colors: [
                    Color.clear,
                    Color(red: 0.30, green: 0.21, blue: 0.14).opacity(0.24)
                ],
                center: .center,
                startRadius: 240,
                endRadius: 900
            )
        }
    }
}

#Preview {
    ContentView()
}
