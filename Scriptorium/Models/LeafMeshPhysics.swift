//
//  LeafMeshPhysics.swift
//  Scriptorium
//

import Foundation
import simd

/// Parametri fisici che descrivono la curvatura istantanea di un foglio 3D.
/// Ispirato a una catena incernierata nel dorso con arrotolamento conico sull'angolo afferrato.
struct LeafTurnParameters: Equatable, Sendable {
    /// Avanzamento dello sfoglio: `0` appoggiato sulla pila destra, `1` sulla pila sinistra.
    var progress: Double
    /// Ritardo (positivo) o anticipo (negativo) del bordo libero rispetto al moto dalla rilegatura.
    var bend: Double = 0
    /// Intensità dell'arrotolamento del bordo libero lontano dalla pila sottostante.
    var curlAmount: Double = 0
    /// Esponente di crescita della curva lungo il raggio del rotolo.
    var curlPower: Double = 0.86
    /// Ampiezza di riferimento del rotolo (in unità pagina).
    var curlSpan: Double = 1.65
    /// Inclinazione della linea di piega in radianti (`0` verticale, `±0.5` angolo).
    var curlAngle: Double = 0
    /// Posizione orizzontale della linea di piega lungo la larghezza della pagina (0...1).
    var pivotU: Double = 0.72
    /// Posizione verticale dell'impugnatura lungo l'altezza della pagina (0 basso, 1 alto).
    var pivotV: Double = 0.5
    /// Effetto conico: stringe il rotolo vicino all'angolo tenuto e lo apre verso il margine libero.
    var cone: Double = 0
}

/// Geometria risultante per un foglio 3D deformato.
struct LeafMeshGeometry: Sendable {
    let positions: [SIMD3<Float>]
    let normals: [SIMD3<Float>]
}

/// Motore matematico puro (indipendente da SceneKit/SwiftUI) per il calcolo di un foglio di carta reale:
/// - sezione trasversale a catena incernierata al dorso centrale (`x = 0`);
/// - arco naturale di riposo sopra la pila sinistra/destra;
/// - collisione garantita così il foglio non penetra mai nella pila sottostante né oltrepassa il dorso;
/// - arrotolamento conico che si srotola passando per la verticale (`t = 0.5`) e si riarrotola dall'altro lato.
struct LeafMeshPhysics: Sendable {
    static let horizontalSegments = 28
    static let verticalSegments = 14
    static let stationCount = horizontalSegments + 1
    static let rowCount = verticalSegments + 1

    private static let swapRange = 0.16
    private static let coneMin = 0.6
    private static let coneMax = 1.8

    /// Stazioni orizzontali `[0, 1]` leggermente più fitte vicino al dorso per rendere morbida la piega.
    let stations: [Double]
    /// Stazioni verticali `[0, 1]`.
    let rows: [Double]
    /// Indici dei triangoli per il lato frontale (front-facing da `+Z` quando il foglio è a destra).
    let frontIndices: [UInt32]
    /// Indici dei triangoli invertiti per il retro (front-facing da `+Z` quando il foglio è a sinistra).
    let backIndices: [UInt32]
    /// Coordinate UV per il lato frontale (`u: 0 → 1` da dorso a margine destro).
    let frontTexCoords: [SIMD2<Float>]
    /// Coordinate UV per il retro (`u: 1 → 0` così il testo è sempre dritto e mai specchiato).
    let backTexCoords: [SIMD2<Float>]

    /// Tabella rapida da `s ∈ [0, 1]` all'indice di stazione frazionario.
    private let stationLookup: [Double]
    private let tipWeights: [Double]

    init() {
        var sValues: [Double] = []
        sValues.reserveCapacity(Self.stationCount)
        for i in 0..<Self.stationCount {
            let linear = Double(i) / Double(Self.horizontalSegments)
            // Addensa i punti vicino al dorso dove la curvatura del codice è maggiore
            let clustered = pow(linear, 1.32)
            sValues.append(clustered)
        }
        sValues[0] = 0
        sValues[Self.stationCount - 1] = 1
        self.stations = sValues

        var rValues: [Double] = []
        rValues.reserveCapacity(Self.rowCount)
        for j in 0..<Self.rowCount {
            rValues.append(Double(j) / Double(Self.verticalSegments))
        }
        self.rows = rValues

        self.tipWeights = sValues.map { pow($0, 1.55) }

        let lookupSize = 256
        var lookup = [Double](repeating: 0, count: lookupSize + 2)
        var cursor = 0
        for m in 0...(lookupSize + 1) {
            let s = min(1.0, Double(m) / Double(lookupSize))
            while cursor < Self.horizontalSegments - 1 && sValues[cursor + 1] < s {
                cursor += 1
            }
            let span = max(sValues[cursor + 1] - sValues[cursor], 1e-9)
            let frac = min(max((s - sValues[cursor]) / span, 0.0), 1.0)
            lookup[m] = Double(cursor) + frac
        }
        self.stationLookup = lookup

        var fUV: [SIMD2<Float>] = []
        var bUV: [SIMD2<Float>] = []
        fUV.reserveCapacity(Self.stationCount * Self.rowCount)
        bUV.reserveCapacity(Self.stationCount * Self.rowCount)

        for j in 0..<Self.rowCount {
            // In SceneKit con CGImage/Metal UV v=0 corrisponde al bordo superiore (+Y) e v=1 all'inferiore (-Y)
            let v = Float(1.0 - rValues[j])
            for i in 0..<Self.stationCount {
                let u = Float(sValues[i])
                fUV.append(SIMD2<Float>(u, v))
                // Sul retro il dorso diventa il bordo destro dell'immagine (u = 1)
                bUV.append(SIMD2<Float>(1.0 - u, v))
            }
        }
        self.frontTexCoords = fUV
        self.backTexCoords = bUV

        var fIndices: [UInt32] = []
        var bIndices: [UInt32] = []
        let quadCount = Self.horizontalSegments * Self.verticalSegments
        fIndices.reserveCapacity(quadCount * 6)
        bIndices.reserveCapacity(quadCount * 6)

        for j in 0..<Self.verticalSegments {
            for i in 0..<Self.horizontalSegments {
                let a = UInt32(j * Self.stationCount + i)
                let b = a + 1
                let c = a + UInt32(Self.stationCount)
                let d = c + 1

                // Fronte (CCW visto da +Z quando la pagina è a destra)
                fIndices.append(contentsOf: [a, b, d, a, d, c])
                // Retro (winding opposto così è visibile solo dopo aver superato la verticale)
                bIndices.append(contentsOf: [a, d, b, a, c, d])
            }
        }
        self.frontIndices = fIndices
        self.backIndices = bIndices
    }

    // MARK: - Resting Stack Profile

    /// Altezza caratteristica del profilo a schiena d'asino della pagina aperta sul codice.
    /// Il bordo del dorso (`u = 0`) parte dalla base della rilegatura e sale dolcemente sopra la pila
    /// senza mai scendere sotto il blocco `SCNBox` sottostante.
    func stackSurfaceZ(
        normalizedX u: Double,
        pageWidth: Double,
        stackHeight: Double
    ) -> Double {
        let clamped = min(max(u, 0.0), 1.0)
        let rise = 1.0 - exp(-clamped * 7.5)
        let arch = sin(pow(clamped, 0.76) * Double.pi) * (pageWidth * 0.032)
        return max(0.0, stackHeight * (0.45 + 0.55 * rise) + arch)
    }

    /// Genera i vertici e le normali per una pagina ferma appoggiata sul lato destro (`side = 1`) o sinistro (`side = -1`).
    func restingGeometry(
        side: Double,
        pageWidth: Double,
        pageHeight: Double,
        stackHeight: Double
    ) -> LeafMeshGeometry {
        let count = Self.stationCount * Self.rowCount
        var positions = [SIMD3<Float>](repeating: .zero, count: count)

        for j in 0..<Self.rowCount {
            let y = (rows[j] - 0.5) * pageHeight
            for i in 0..<Self.stationCount {
                let u = stations[i]
                let x = side * u * pageWidth
                let z = stackSurfaceZ(normalizedX: u, pageWidth: pageWidth, stackHeight: stackHeight)
                positions[j * Self.stationCount + i] = SIMD3<Float>(Float(x), Float(y), Float(z))
            }
        }

        let normals = computeNormals(positions: positions, flipSign: side < 0)
        return LeafMeshGeometry(positions: positions, normals: normals)
    }

    // MARK: - Curved 3D Paper Block Skirts (Fore-Edge, Top, Bottom)

    struct BlockMeshData: Sendable {
        let positions: [SIMD3<Float>]
        let normals: [SIMD3<Float>]
        let texCoords: [SIMD2<Float>]
        let indices: [UInt32]
    }

    /// Costruisce le 3 facce curve del blocco pagine solido (bordo inferiore, superiore ed esterno)
    /// partendo esattamente dal profilo `stackSurfaceZ` fino alla base `z = 0`:
    /// nessuna scatola piatta sporge mai attraverso il testo e la spina mostra uno spessore reale e scolpito.
    func restingBlockSkirts(
        side: Double,
        pageWidth: Double,
        pageHeight: Double,
        stackHeight: Double
    ) -> BlockMeshData {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var texCoords: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        let halfH = pageHeight * 0.5
        let baseZ: Double = 0.0

        func addQuadStrip(
            topPoints: [SIMD3<Float>],
            bottomPoints: [SIMD3<Float>],
            normal: SIMD3<Float>,
            uValues: [Float],
            reverseWinding: Bool
        ) {
            let startVertex = UInt32(positions.count)
            for k in 0..<topPoints.count {
                positions.append(bottomPoints[k])
                normals.append(normal)
                texCoords.append(SIMD2<Float>(0.0, uValues[k]))

                positions.append(topPoints[k])
                normals.append(normal)
                texCoords.append(SIMD2<Float>(1.0, uValues[k]))
            }

            for k in 0..<(topPoints.count - 1) {
                let b0 = startVertex + UInt32(k * 2)
                let t0 = b0 + 1
                let b1 = b0 + 2
                let t1 = b0 + 3
                if reverseWinding {
                    indices.append(contentsOf: [b0, t1, b1, b0, t0, t1])
                } else {
                    indices.append(contentsOf: [b0, b1, t1, b0, t1, t0])
                }
            }
        }

        // 1. Bordo inferiore curvo (y = -halfH, normale verso -Y)
        var bottomTopPts: [SIMD3<Float>] = []
        var bottomBasePts: [SIMD3<Float>] = []
        var edgeUVs: [Float] = []
        for i in 0..<Self.stationCount {
            let u = stations[i]
            let x = Float(side * u * pageWidth)
            let z = Float(stackSurfaceZ(normalizedX: u, pageWidth: pageWidth, stackHeight: stackHeight))
            bottomTopPts.append(SIMD3<Float>(x, Float(-halfH), z))
            bottomBasePts.append(SIMD3<Float>(x, Float(-halfH), Float(baseZ)))
            edgeUVs.append(Float(u))
        }
        addQuadStrip(
            topPoints: bottomTopPts,
            bottomPoints: bottomBasePts,
            normal: SIMD3<Float>(0, -1, 0),
            uValues: edgeUVs,
            reverseWinding: side < 0
        )

        // 2. Bordo superiore curvo (y = +halfH, normale verso +Y)
        var topTopPts: [SIMD3<Float>] = []
        var topBasePts: [SIMD3<Float>] = []
        for i in 0..<Self.stationCount {
            let u = stations[i]
            let x = Float(side * u * pageWidth)
            let z = Float(stackSurfaceZ(normalizedX: u, pageWidth: pageWidth, stackHeight: stackHeight))
            topTopPts.append(SIMD3<Float>(x, Float(halfH), z))
            topBasePts.append(SIMD3<Float>(x, Float(halfH), Float(baseZ)))
        }
        addQuadStrip(
            topPoints: topTopPts,
            bottomPoints: topBasePts,
            normal: SIMD3<Float>(0, 1, 0),
            uValues: edgeUVs,
            reverseWinding: side > 0
        )

        // 3. Taglio esterno (fore-edge) svasato come un blocco reale di centinaia di fogli
        let outerZ = Float(stackSurfaceZ(normalizedX: 1.0, pageWidth: pageWidth, stackHeight: stackHeight))
        let outerTopX = Float(side * pageWidth)
        // Svasatura visibile dalla prospettiva del lettore per mostrare lo spessore stratificato del volume
        let outerBottomX = Float(side * (pageWidth + stackHeight * 0.44))
        let foreTopPts = [
            SIMD3<Float>(outerTopX, Float(-halfH), outerZ),
            SIMD3<Float>(outerTopX, Float(halfH), outerZ)
        ]
        let foreBasePts = [
            SIMD3<Float>(outerBottomX, Float(-halfH), Float(baseZ)),
            SIMD3<Float>(outerBottomX, Float(halfH), Float(baseZ))
        ]
        addQuadStrip(
            topPoints: foreTopPts,
            bottomPoints: foreBasePts,
            normal: simd_normalize(SIMD3<Float>(Float(side), 0, 0.08)),
            uValues: [0.0, 1.0],
            reverseWinding: side < 0
        )

        return BlockMeshData(positions: positions, normals: normals, texCoords: texCoords, indices: indices)
    }

    // MARK: - Dynamic Turning Leaf Geometry

    /// Calcola la mesh 3D completa del foglio in movimento con catena incernierata,
    /// collisione con le pile e arrotolamento conico.
    func computeGeometry(
        parameters: LeafTurnParameters,
        pageWidth: Double,
        pageHeight: Double,
        rightStackHeight: Double,
        leftStackHeight: Double
    ) -> LeafMeshGeometry {
        let t = min(max(parameters.progress, 0.0), 1.0)
        let nc = Self.stationCount
        let nr = Self.rowCount

        // 1. Profili di riposo (destro e sinistro) e relativi angoli tangenti
        var rightX = [Double](repeating: 0, count: nc)
        var rightZ = [Double](repeating: 0, count: nc)
        var leftX = [Double](repeating: 0, count: nc)
        var leftZ = [Double](repeating: 0, count: nc)
        var rightAngles = [Double](repeating: 0, count: nc)
        var leftAngles = [Double](repeating: 0, count: nc)

        for i in 0..<nc {
            let u = stations[i]
            rightX[i] = u * pageWidth
            rightZ[i] = stackSurfaceZ(normalizedX: u, pageWidth: pageWidth, stackHeight: rightStackHeight)
            leftX[i] = -u * pageWidth
            leftZ[i] = stackSurfaceZ(normalizedX: u, pageWidth: pageWidth, stackHeight: leftStackHeight)
        }

        for i in 0..<nc {
            let a = max(0, i - 1)
            let b = min(nc - 1, i + 1)
            rightAngles[i] = atan2(rightZ[b] - rightZ[a], max(rightX[b] - rightX[a], 1e-6))
            // Sul lato sinistro la direzione dal dorso verso il bordo punta verso -X (angolo ≈ π)
            leftAngles[i] = atan2(leftZ[b] - leftZ[a], min(leftX[b] - leftX[a], -1e-6))
            if leftAngles[i] < 0 {
                leftAngles[i] += Double.pi * 2.0
            }
        }

        // 2. Integrazione della catena incernierata nel dorso (BX, BZ)
        var bx = [Double](repeating: 0, count: nc)
        var bz = [Double](repeating: 0, count: nc)
        var tx = [Double](repeating: 0, count: nc)
        var tz = [Double](repeating: 0, count: nc)

        let gutterClearance = pageWidth * 0.004
        var x = lerp(rightX[0], leftX[0], t)
        var z = lerp(rightZ[0], leftZ[0], t) + gutterClearance * sin(t * Double.pi)
        var prevAngle = lerp(rightAngles[0], leftAngles[0], t)
        bx[0] = x
        bz[0] = z

        for i in 1..<nc {
            let ds = (stations[i] - stations[i - 1]) * pageWidth
            let nextAngle = lerp(rightAngles[i], leftAngles[i], t) + parameters.bend * tipWeights[i]
            let midAngle = 0.5 * (prevAngle + nextAngle)

            x += cos(midAngle) * ds
            z += sin(midAngle) * ds
            prevAngle = nextAngle

            // Collisione morbida con la pila sottostante oltre la zona di piega del dorso
            if stations[i] > 0.09 {
                let isLeftSide = x < 0
                let normalizedAbsX = min(abs(x) / max(pageWidth, 1e-6), 1.0)
                let stackH = isLeftSide ? leftStackHeight : rightStackHeight
                let minZ = stackSurfaceZ(
                    normalizedX: normalizedAbsX,
                    pageWidth: pageWidth,
                    stackHeight: stackH
                ) + gutterClearance
                if z < minZ {
                    z = minZ
                }
            }

            bx[i] = x
            bz[i] = z
        }

        for i in 0..<nc {
            let a = max(0, i - 1)
            let b = min(nc - 1, i + 1)
            let dx = bx[b] - bx[a]
            let dz = bz[b] - bz[a]
            let len = max(hypot(dx, dz), 1e-6)
            tx[i] = dx / len
            tz[i] = dz / len
        }

        // 3. Arrotolamento conico che si srotola vicino alla verticale (t = 0.5)
        let upSign = t < 0.5 ? 1.0 : -1.0
        let swap = min(1.0, abs(t - 0.5) / Self.swapRange)
        let smoothSwap = swap * swap * (3.0 - 2.0 * swap)
        let amount = parameters.curlAmount * smoothSwap
        let hasCurl = amount > 0.002

        let spanWorld = max(parameters.curlSpan * pageWidth, pageWidth * 0.25)
        let step = spanWorld / 64.0
        let cone = parameters.cone
        let cosA = cos(parameters.curlAngle)
        let sinA = sin(parameters.curlAngle)
        let px = parameters.pivotU * pageWidth
        let py = (parameters.pivotV - 0.5) * pageHeight
        let signSin = sinA >= 0 ? 1.0 : -1.0
        let ex = (abs(sinA) * cone) / max(pageHeight, 1e-6)
        let ey = (-cosA * signSin * cone) / max(pageHeight, 1e-6)

        var along: [Double] = []
        var out: [Double] = []
        if hasCurl {
            let tableCount = Int(ceil((hypot(pageWidth, pageHeight) + step * 2.0) / (step * (cone != 0 ? Self.coneMin : 1.0)))) + 2
            along = [Double](repeating: 0, count: tableCount + 1)
            out = [Double](repeating: 0, count: tableCount + 1)
            for k in 1...tableCount {
                let angle = min(
                    amount * pow(((Double(k) - 0.5) * step) / spanWorld, parameters.curlPower),
                    Double.pi
                )
                along[k] = along[k - 1] + cos(angle) * step
                out[k] = out[k - 1] + sin(angle) * step
            }
        }

        // 4. Costruzione griglia vertici 3D
        var positions = [SIMD3<Float>](repeating: .zero, count: nc * nr)
        let lookupMax = Double(stationLookup.count - 2)

        for j in 0..<nr {
            let y0 = (rows[j] - 0.5) * pageHeight
            for i in 0..<nc {
                let x0 = stations[i] * pageWidth
                let xi = hasCurl ? ((x0 - px) * cosA + (y0 - py) * sinA) : 0.0

                if xi <= 0 || !hasCurl {
                    positions[j * nc + i] = SIMD3<Float>(Float(bx[i]), Float(y0), Float(bz[i]))
                    continue
                }

                let g = cone != 0
                    ? min(max(exp((x0 - px) * ex + (y0 - py) * ey), Self.coneMin), Self.coneMax)
                    : 1.0
                let scaledIndex = xi / (step * g)
                let maxTableIdx = Double(along.count - 2)
                let clampedIndex = min(max(scaledIndex, 0.0), maxTableIdx)
                let k = Int(clampedIndex)
                let kf = clampedIndex - Double(k)

                let way = g * lerp(along[k], along[k + 1], kf) - xi
                let outOffset = g * lerp(out[k], out[k + 1], kf) * upSign

                let mappedS = min(max((x0 + cosA * way) / max(pageWidth, 1e-6), 0.0), 1.0)
                let lookupPos = min(mappedS * Double(stationLookup.count - 2), lookupMax)
                let m = Int(lookupPos)
                let mf = lookupPos - Double(m)
                let stationF = min(lerp(stationLookup[m], stationLookup[m + 1], mf), Double(Self.horizontalSegments) - 1e-4)
                let b = Int(stationF)
                let hFrac = stationF - Double(b)

                let baseX = lerp(bx[b], bx[b + 1], hFrac)
                let baseZ = lerp(bz[b], bz[b + 1], hFrac)
                let tanX = lerp(tx[b], tx[b + 1], hFrac)
                let tanZ = lerp(tz[b], tz[b + 1], hFrac)

                // Spostamento lungo la normale (-tanZ, +tanX) così il rotolo si solleva sempre sopra la pila
                let finalX = baseX - tanZ * outOffset
                let finalY = y0 + sinA * way
                let finalZ = baseZ + tanX * outOffset

                positions[j * nc + i] = SIMD3<Float>(Float(finalX), Float(finalY), Float(finalZ))
            }
        }

        let normals = computeNormals(positions: positions, flipSign: false)
        return LeafMeshGeometry(positions: positions, normals: normals)
    }

    private func computeNormals(positions: [SIMD3<Float>], flipSign: Bool) -> [SIMD3<Float>] {
        let nc = Self.stationCount
        let nr = Self.rowCount
        var normals = [SIMD3<Float>](repeating: SIMD3<Float>(0, 0, 1), count: nc * nr)
        let sign: Float = flipSign ? -1.0 : 1.0

        for j in 0..<nr {
            let j0 = max(0, j - 1)
            let j1 = min(nr - 1, j + 1)
            for i in 0..<nc {
                let i0 = max(0, i - 1)
                let i1 = min(nc - 1, i + 1)
                let dx = positions[j * nc + i1] - positions[j * nc + i0]
                let dy = positions[j1 * nc + i] - positions[j0 * nc + i]
                let crossProd = simd_cross(dx, dy) * sign
                let len = simd_length(crossProd)
                normals[j * nc + i] = len > 1e-6 ? (crossProd / len) : SIMD3<Float>(0, 0, 1)
            }
        }
        return normals
    }

    private func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }
}
