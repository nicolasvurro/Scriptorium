//
//  PaperSettings.swift
//  Scriptorium
//

import Foundation
import SwiftUI

// MARK: - Reading Surface (Minimalist Matte Studio Backdrop)

/// Superficie minimalista opaca sotto il libro aperto (niente legno o cornici 3D pesanti).
enum DeskSurface: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Bianco caldo morbido (mai bianco assoluto #FFFFFF).
    case warmWhite
    /// Marrone scuro caldo / terra d'ombra (mai nero assoluto #000000).
    case darkBrown

    var id: String { rawValue }

    var label: String {
        switch self {
        case .warmWhite: return "Chiara"
        case .darkBrown: return "Scura"
        }
    }

    var centerRGB: (Double, Double, Double) {
        switch self {
        case .warmWhite: return (0.915, 0.896, 0.862) // #EAE4DC
        case .darkBrown: return (0.215, 0.168, 0.138) // #372B23
        }
    }

    var edgeRGB: (Double, Double, Double) {
        switch self {
        case .warmWhite: return (0.855, 0.830, 0.788) // #DAD4C9
        case .darkBrown: return (0.145, 0.110, 0.088) // #251C16
        }
    }

    var previewColor: Color {
        let c = centerRGB
        return Color(red: c.0, green: c.1, blue: c.2)
    }

    private static let defaultsKey = "scriptorium.deskSurface"

    static func load() -> DeskSurface {
        guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
              let value = DeskSurface(rawValue: raw) else {
            return .darkBrown
        }
        return value
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.defaultsKey)
    }
}

// MARK: - Atmospheric Room Lighting Presets (Inspired by Folio lighting.js)

/// Atmosfere di luce e ombre ambientali della stanza durante la lettura.
enum AmbientLightPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Luce diurna morbida dalla finestra in alto a sinistra (nitida e naturale).
    case daylight
    /// Lampada a olio calda dallo Scriptorium con lieve respiro vivo della fiamma.
    case oilLamp
    /// Finestra al tramonto con fascio di luce dorato diagonale e ombre morbide dei montanti.
    case sunnyWindow
    /// Chiaroscuro serale intimo con luce calda da camino / studio notturno.
    case fireside

    var id: String { rawValue }

    var label: String {
        switch self {
        case .daylight: return "Finestra"
        case .oilLamp: return "Lampada"
        case .sunnyWindow: return "Tramonto"
        case .fireside: return "Sera"
        }
    }

    var systemImage: String {
        switch self {
        case .daylight: return "sun.max"
        case .oilLamp: return "lamp.desk.fill"
        case .sunnyWindow: return "sun.horizon.fill"
        case .fireside: return "flame.fill"
        }
    }

    /// Se questa sorgente ha un leggero respiro/tremolio organico della fiamma.
    var hasLivingFlame: Bool {
        self == .oilLamp || self == .fireside
    }

    private static let defaultsKey = "scriptorium.ambientLightPreset"

    static func load() -> AmbientLightPreset {
        guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
              let value = AmbientLightPreset(rawValue: raw) else {
            return .daylight
        }
        return value
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.defaultsKey)
    }
}

// MARK: - Paper Types (Inspired by Folio)

/// I 7 tipi classici di carta libraria, ciascuno con grammatura, spessore, grana e comportamento fisico propri.
enum PaperType: String, CaseIterable, Identifiable, Codable, Sendable {
    case wove
    case bright
    case antique
    case laid
    case bible
    case newsprint
    case coated

    var id: String { rawValue }

    var label: String {
        switch self {
        case .wove: return "Uso mano"
        case .bright: return "Bianca"
        case .antique: return "Avorio"
        case .laid: return "Vergata"
        case .bible: return "Bibbia"
        case .newsprint: return "Giornale"
        case .coated: return "Patinata"
        }
    }

    /// Grammatura predefinita (g/m²).
    var defaultGsm: Double {
        switch self {
        case .wove: return 100
        case .bright: return 90
        case .antique: return 70
        case .laid: return 90
        case .bible: return 36
        case .newsprint: return 45
        case .coated: return 115
        }
    }

    /// Mano / volume specifico (`cm³/g`): spessore foglio in µm = gsm × bulk.
    var bulk: Double {
        switch self {
        case .wove: return 1.64
        case .bright: return 1.20
        case .antique: return 2.23
        case .laid: return 1.50
        case .bible: return 1.15
        case .newsprint: return 1.80
        case .coated: return 0.96
        }
    }

    /// Grana predefinita (0...1).
    var defaultTooth: Double {
        switch self {
        case .wove: return 0.42
        case .bright: return 0.16
        case .antique: return 0.65
        case .laid: return 0.68
        case .bible: return 0.18
        case .newsprint: return 0.56
        case .coated: return 0.06
        }
    }

    /// Tonalità predefinita (0 = bianca fredda, 1 = crema antica calda).
    var defaultShade: Double {
        switch self {
        case .wove: return 0.48
        case .bright: return 0.12
        case .antique: return 0.72
        case .laid: return 0.76
        case .bible: return 0.22
        case .newsprint: return 0.52
        case .coated: return 0.14
        }
    }

    /// Visibilità della vergatura orizzontale (0...1).
    var laidLines: Double {
        switch self {
        case .laid: return 1.0
        case .antique: return 0.35
        case .wove: return 0.18
        default: return 0.0
        }
    }

    /// Tinta base neutra del tipo di carta.
    var baseRGB: (Double, Double, Double) {
        switch self {
        case .wove: return (0.945, 0.935, 0.905)
        case .bright: return (0.955, 0.962, 0.972)
        case .antique: return (0.945, 0.912, 0.850)
        case .laid: return (0.952, 0.916, 0.848)
        case .bible: return (0.952, 0.952, 0.948)
        case .newsprint: return (0.870, 0.862, 0.842)
        case .coated: return (0.960, 0.958, 0.952)
        }
    }

    /// Velocità relativa di ingiallimento con l'età.
    var lignin: Double {
        switch self {
        case .newsprint: return 1.0
        case .antique: return 0.55
        case .wove: return 0.45
        case .bright: return 0.30
        case .bible: return 0.30
        case .laid: return 0.18
        case .coated: return 0.12
        }
    }

    /// Rigidità intrinseca relativa della fibra.
    var stiffness: Double {
        switch self {
        case .laid: return 1.15
        case .coated: return 1.12
        case .bright: return 1.05
        case .wove: return 1.00
        case .antique: return 0.86
        case .bible: return 0.72
        case .newsprint: return 0.76
        }
    }
}

// MARK: - Paper Settings Bundle

/// Impostazioni attive della carta (condivise tra rendering texture, spessore 3D del volume e fisica di sfoglio).
struct PaperSettings: Codable, Equatable, Sendable {
    var type: PaperType = .wove
    var weightGsm: Double = 100
    var tooth: Double = 0.42
    var shade: Double = 0.48
    var age: Double = 0.0

    static let defaultSettings = PaperSettings()

    mutating func selectType(_ newType: PaperType) {
        type = newType
        weightGsm = newType.defaultGsm
        tooth = newType.defaultTooth
        shade = newType.defaultShade
    }

    mutating func resetToTypeDefaults() {
        weightGsm = type.defaultGsm
        tooth = type.defaultTooth
        shade = type.defaultShade
        age = 0.0
    }

    /// Spessore fisico di un singolo foglio in millimetri.
    var caliperMm: Double {
        let clampedGsm = min(max(weightGsm, 28.0), 180.0)
        return (clampedGsm * type.bulk) / 1000.0
    }

    /// Etichetta compatta per la UI (es. "100 g · 0.16 mm").
    var weightSummary: String {
        "\(Int(weightGsm.rounded())) g · \(String(format: "%.2f", caliperMm)) mm"
    }

    /// Colore finale del foglio dopo tonalità e invecchiamento (sRGB 0...1).
    var resolvedTintRGB: (Double, Double, Double) {
        let base = type.baseRGB
        let cool = (0.952, 0.962, 0.976)
        let warm = (0.922, 0.862, 0.748)

        let s = min(max(shade, 0.0), 1.0)
        let anchor = type.defaultShade
        let r0: Double
        let g0: Double
        let b0: Double
        if s <= anchor {
            let t = anchor > 0.001 ? s / anchor : 0.0
            r0 = cool.0 + (base.0 - cool.0) * t
            g0 = cool.1 + (base.1 - cool.1) * t
            b0 = cool.2 + (base.2 - cool.2) * t
        } else {
            let t = (1.0 - anchor) > 0.001 ? (s - anchor) / (1.0 - anchor) : 0.0
            r0 = base.0 + (warm.0 - base.0) * t
            g0 = base.1 + (warm.1 - base.1) * t
            b0 = base.2 + (warm.2 - base.2) * t
        }

        // Invecchiamento naturale della lignina (il blu cala per primo)
        let tone = min(max(age, 0.0), 1.0) * (0.35 + 0.65 * type.lignin)
        return (
            r0 * exp(-0.04 * tone),
            g0 * exp(-0.11 * tone),
            b0 * exp(-0.27 * tone)
        )
    }

    var previewColor: Color {
        let c = resolvedTintRGB
        return Color(red: c.0, green: c.1, blue: c.2)
    }

    /// Colore di preview di un tipo di carta nei suoi valori nativi.
    static func swatchColor(for type: PaperType) -> Color {
        let c = type.baseRGB
        return Color(red: c.0, green: c.1, blue: c.2)
    }

    /// Calcola la fisica reale del foglio in base a grammatura, mano e rigidezza della carta.
    var physicsProfile: PaperPhysicsProfile {
        let gsmNorm = min(max(weightGsm / 100.0, 0.28), 1.80)
        let thinness = 1.0 / max(pow(gsmNorm, 0.42) * type.stiffness, 0.55)
        let flex = min(max(1.08 * thinness, 0.78), 1.65)
        let sag = min(max(1.05 * thinness, 0.72), 1.62)
        let airy = min(max(1.0 / pow(gsmNorm, 0.36), 0.75), 1.72)
        let ring = min(max(pow(gsmNorm, 0.24) * type.stiffness, 0.70), 1.25)
        let curlBase = min(max(1.22 * (0.75 + 0.35 * flex), 0.95), 1.58)
        let flutter = min(max((airy - 0.85) * 0.055, 0.0), 0.065)
        let archScale = min(max(0.46 + 0.14 * (1.0 / flex), 0.38), 0.68)
        return PaperPhysicsProfile(
            flex: flex,
            sag: sag,
            airy: airy,
            ring: ring,
            archScale: archScale,
            curlBase: curlBase,
            flutterAmount: flutter,
            edgeFlare: min(max(0.18 + 0.08 * gsmNorm, 0.16), 0.30)
        )
    }

    /// Hash veloce e stabile per sapere quando rigenerare texture e geometria.
    var appearanceHash: Int {
        var hasher = Hasher()
        hasher.combine(type)
        hasher.combine(Int((weightGsm * 2).rounded()))
        hasher.combine(Int((tooth * 40).rounded()))
        hasher.combine(Int((shade * 40).rounded()))
        hasher.combine(Int((age * 40).rounded()))
        return hasher.finalize()
    }

    private static let defaultsKey = "scriptorium.paperSettings.v1"

    static func load() -> PaperSettings {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(PaperSettings.self, from: data) else {
            return .defaultSettings
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}
