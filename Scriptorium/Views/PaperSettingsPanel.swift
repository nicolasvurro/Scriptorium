//
//  PaperSettingsPanel.swift
//  Scriptorium
//

import SwiftUI

/// Pannello elegante ispirato a Folio per scegliere superficie d'appoggio, tipo di carta,
/// grammatura (sottigliezza), grana, tonalità e invecchiamento.
struct PaperSettingsPanel: View {
    @Bindable var state: ReaderState
    var onClose: () -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Intestazione
            HStack {
                Text("Carta e scrivania")
                    .font(.system(size: 16, weight: .semibold, design: .serif))
                    .foregroundStyle(ScriptoriumPalette.brassHighlight)

                Spacer()

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(red: 0.90, green: 0.85, blue: 0.76).opacity(0.8))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }

            // Atmosfera luminosa e ombre ambientali
            VStack(alignment: .leading, spacing: 8) {
                Text("Luce ambientale")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.92))

                HStack(spacing: 7) {
                    ForEach(AmbientLightPreset.allCases) { preset in
                        lightCard(preset)
                    }
                }
            }

            // Superficie opaca sotto il libro (Chiara non total white / Scura marrone)
            VStack(alignment: .leading, spacing: 8) {
                Text("Superficie")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.92))

                HStack(spacing: 10) {
                    ForEach(DeskSurface.allCases) { surface in
                        surfaceCard(surface)
                    }
                }
            }

            // Griglia 4×2 dei 7 tipi di carta + pulsante ripristina
            VStack(alignment: .leading, spacing: 9) {
                Text("Carta")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.92))

                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(PaperType.allCases) { paperType in
                        paperSwatchCard(paperType)
                    }

                    // 8° slot: reset ai valori nativi del tipo selezionato
                    VStack(spacing: 5) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                state.resetPaperSettings()
                            }
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(ScriptoriumPalette.brassHighlight.opacity(0.92))
                                .frame(maxWidth: .infinity)
                                .frame(height: 58)
                                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(ScriptoriumPalette.antiqueGold.opacity(0.22), lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Ripristina valori della carta")

                        Text("Reset")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color(red: 0.88, green: 0.82, blue: 0.72).opacity(0.75))
                    }
                }
            }

            // Slider tattili
            VStack(spacing: 13) {
                sliderRow(
                    title: "Grammatura",
                    valueLabel: state.paperSettings.weightSummary,
                    value: Binding(
                        get: { state.paperSettings.weightGsm },
                        set: { val in state.updatePaperSettings { $0.weightGsm = val } }
                    ),
                    range: 28...180
                )

                sliderRow(
                    title: "Grana",
                    valueLabel: "\(Int((state.paperSettings.tooth * 100).rounded()))%",
                    value: Binding(
                        get: { state.paperSettings.tooth },
                        set: { val in state.updatePaperSettings { $0.tooth = val } }
                    ),
                    range: 0...1
                )

                sliderRow(
                    title: "Tonalità",
                    valueLabel: state.paperSettings.shade < 0.35 ? "Chiara" : (state.paperSettings.shade < 0.68 ? "Avorio" : "Calda"),
                    value: Binding(
                        get: { state.paperSettings.shade },
                        set: { val in state.updatePaperSettings { $0.shade = val } }
                    ),
                    range: 0...1
                )

                sliderRow(
                    title: "Età",
                    valueLabel: state.paperSettings.age < 0.05 ? "Nuova" : "\(Int((state.paperSettings.age * 100).rounded()))%",
                    value: Binding(
                        get: { state.paperSettings.age },
                        set: { val in state.updatePaperSettings { $0.age = val } }
                    ),
                    range: 0...1
                )
            }
        }
        .padding(18)
        .frame(width: 318)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(red: 0.145, green: 0.115, blue: 0.092).opacity(0.86))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(ScriptoriumPalette.antiqueGold.opacity(0.28), lineWidth: 0.9)
        )
        .shadow(color: Color.black.opacity(0.45), radius: 24, x: 0, y: 12)
        .environment(\.colorScheme, .dark)
    }

    private func lightCard(_ preset: AmbientLightPreset) -> some View {
        let isSelected = (state.ambientLight == preset)
        return Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                state.setAmbientLight(preset)
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: preset.systemImage)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? ScriptoriumPalette.brassHighlight : Color(red: 0.90, green: 0.85, blue: 0.76).opacity(0.82))

                Text(preset.label)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? ScriptoriumPalette.brassHighlight : Color(red: 0.88, green: 0.82, blue: 0.74).opacity(0.78))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? ScriptoriumPalette.antiqueGold.opacity(0.18) : Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? ScriptoriumPalette.brassHighlight.opacity(0.82) : Color.white.opacity(0.10),
                        lineWidth: isSelected ? 1.2 : 0.7
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func surfaceCard(_ surface: DeskSurface) -> some View {
        let isSelected = (state.deskSurface == surface)
        return Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                state.setDeskSurface(surface)
            }
        } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(surface.previewColor)
                    .frame(width: 22, height: 22)
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.6)
                    )

                Text(surface.label)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? ScriptoriumPalette.brassHighlight : Color(red: 0.92, green: 0.87, blue: 0.78))

                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? ScriptoriumPalette.antiqueGold.opacity(0.16) : Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? ScriptoriumPalette.brassHighlight.opacity(0.82) : Color.white.opacity(0.10),
                        lineWidth: isSelected ? 1.2 : 0.7
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func paperSwatchCard(_ paperType: PaperType) -> some View {
        let isSelected = (state.paperSettings.type == paperType)
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                state.selectPaperType(paperType)
            }
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(PaperSettings.swatchColor(for: paperType))

                    // Accenno di vergatura sulla swatch della carta vergata
                    if paperType.laidLines > 0.5 {
                        VStack(spacing: 6) {
                            ForEach(0..<8, id: \.self) { _ in
                                Rectangle()
                                    .fill(Color.brown.opacity(0.09))
                                    .frame(height: 0.6)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }

                    Text("occasione,\negualmente\ne giusto,")
                        .font(.system(size: 9.2, weight: .regular, design: .serif))
                        .lineSpacing(1.5)
                        .foregroundStyle(Color(red: 0.16, green: 0.13, blue: 0.10).opacity(0.86))
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 4)
                }
                .frame(height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isSelected ? ScriptoriumPalette.brassHighlight : Color.black.opacity(0.22),
                            lineWidth: isSelected ? 2.0 : 0.75
                        )
                )

                Text(paperType.label)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(
                        isSelected
                            ? ScriptoriumPalette.brassHighlight
                            : Color(red: 0.90, green: 0.85, blue: 0.76).opacity(0.80)
                    )
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }

    private func sliderRow(
        title: String,
        valueLabel: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(red: 0.93, green: 0.88, blue: 0.79).opacity(0.88))

                Spacer()

                Text(valueLabel)
                    .font(.system(size: 11, weight: .regular).monospacedDigit())
                    .foregroundStyle(ScriptoriumPalette.antiqueGold.opacity(0.88))
            }

            Slider(value: value, in: range)
                .tint(ScriptoriumPalette.antiqueGold)
        }
    }
}
