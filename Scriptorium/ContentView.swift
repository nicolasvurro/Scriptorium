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

    // Auto-hide dell'interfaccia durante la lettura
    @State private var isChromeTemporarilyVisible = false
    @State private var isPointerInChromeZone = false
    @State private var hideChromeTask: Task<Void, Never>?

    private var shouldShowChrome: Bool {
        !readerState.hasDocument
            || readerState.isLibraryPresented
            || readerState.selectedTool != .none
            || readerState.isSettingsPresented
            || isPointerInChromeZone
            || isChromeTemporarilyVisible
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Superficie opaca minimalista (bianco caldo o marrone scuro)
                ScriptoriumDeskBackground(surface: readerState.deskSurface, isLampLit: readerState.isLampLit)
                    .ignoresSafeArea()

                // Codice aperto a tutta finestra sulla superficie opaca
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

                // Zone tattili sottili ai bordi alto/basso per richiamare le barre su touch (iOS/iPadOS)
                if readerState.hasDocument && !readerState.isLibraryPresented && !shouldShowChrome {
                    VStack {
                        Color.clear
                            .frame(height: 54)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                revealChromeTemporarily(seconds: 4.0)
                            }
                        Spacer()
                        Color.clear
                            .frame(height: 54)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                revealChromeTemporarily(seconds: 4.0)
                            }
                    }
                    .ignoresSafeArea()
                    .zIndex(4)
                }

                // Barre floating superiore e inferiore che scompaiono durante la lettura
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
                    .offset(y: shouldShowChrome ? 0 : -18)

                    Spacer()

                    BottomFloatingToolbar(state: readerState)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 18)
                        .offset(y: shouldShowChrome ? 0 : 18)
                }
                .opacity(shouldShowChrome ? 1.0 : 0.0)
                .allowsHitTesting(shouldShowChrome)
                .animation(.easeInOut(duration: 0.24), value: shouldShowChrome)
                .zIndex(5)

                // Pannello impostazioni carta & superficie (stile Folio)
                if readerState.isSettingsPresented && !readerState.isLibraryPresented {
                    ZStack(alignment: .topTrailing) {
                        Color.black.opacity(0.01)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    readerState.isSettingsPresented = false
                                }
                            }

                        PaperSettingsPanel(state: readerState) {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                readerState.isSettingsPresented = false
                            }
                        }
                        .padding(.top, 68)
                        .padding(.trailing, 20)
                    }
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                    .zIndex(8)
                }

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
            #if os(macOS)
            .onContinuousHover(coordinateSpace: .local) { phase in
                guard readerState.hasDocument && !readerState.isLibraryPresented else {
                    isPointerInChromeZone = false
                    return
                }
                switch phase {
                case .active(let location):
                    let edgeThreshold: CGFloat = 104
                    let inTop = location.y <= edgeThreshold
                    let inBottom = location.y >= max(geometry.size.height - edgeThreshold, 0)
                    let inside = inTop || inBottom
                    if inside {
                        hideChromeTask?.cancel()
                        isPointerInChromeZone = true
                    } else if isPointerInChromeZone {
                        isPointerInChromeZone = false
                        scheduleChromeHide(after: 0.75)
                    }
                case .ended:
                    isPointerInChromeZone = false
                }
            }
            #endif
        }
        .onChange(of: readerState.isLibraryPresented) { _, presented in
            if presented {
                readerState.isSettingsPresented = false
                hideChromeTask?.cancel()
                isChromeTemporarilyVisible = false
            } else if readerState.hasDocument {
                // Mostra brevemente le barre all'apertura, poi lasciale sparire per una lettura pulita
                revealChromeTemporarily(seconds: 2.2)
            }
        }
        .task {
            // Pre-riscalda le texture condivise subito dopo l'avvio (zero lag al primo clic!)
            try? await Task.sleep(for: .milliseconds(120))
            ScriptoriumMaterials.warmUp()
        }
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

    private func revealChromeTemporarily(seconds: Double) {
        hideChromeTask?.cancel()
        withAnimation(.easeOut(duration: 0.22)) {
            isChromeTemporarilyVisible = true
        }
        scheduleChromeHide(after: seconds)
    }

    private func scheduleChromeHide(after seconds: Double) {
        hideChromeTask?.cancel()
        hideChromeTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            if Task.isCancelled { return }
            if !isPointerInChromeZone && !readerState.isSettingsPresented && readerState.selectedTool == .none {
                withAnimation(.easeInOut(duration: 0.30)) {
                    isChromeTemporarilyVisible = false
                }
            }
        }
    }

    private func openBookSmoothly(_ entry: LibraryEntry) {
        do {
            // Nessun cross-fade tra due SCNView 4x MSAA: la copertina reale 3D già chiusa al centro
            // esegue direttamente l'apertura fluida del tomo a zero overhead di composizione.
            try readerState.openLibraryEntry(entry)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    ContentView()
}
