//
//  LeafMeshPhysics.swift
//  Scriptorium
//

import Foundation
import simd

/// Profilo fisico leggero della carta: controlla morbidezza, peso, sfarfallio e curvatura di riposo.
struct PaperPhysicsProfile: Equatable, Sendable {
    /// Flessibilità relativa (`1.0` carta libro standard; `> 1.0` più sottile e morbida).
    var flex: Double
    /// Quanto si incurva/cede il bordo libero per gravità e inerzia.
    var sag: Double
    /// Presa dell'aria sul foglio leggero (rallenta lievemente la caduta e attiva il flutter).
    var airy: Double
    /// Frequenza relativa di richiamo elastico del bordo libero.
    var ring: Double
    /// Altezza relativa dell'arco di riposo vicino alla piega centrale.
    var archScale: Double
    /// Intensità base dell'arrotolamento allo sfoglio.
    var curlBase: Double
    /// Micro-vibrazione del bordo sui fogli più sottili in movimento rapido.
    var flutterAmount: Double
    /// Svasatura laterale del taglio pagine.
    var edgeFlare: Double

    static let scriptoriumFine = PaperPhysicsProfile(
        flex: 1.18,
        sag: 1.15,
        airy: 1.32,
        ring: 0.86,
        archScale: 0.56,
        curlBase: 1.32,
        flutterAmount: 0.036,
        edgeFlare: 0.24
    )
}

/// Parametri fisici che descrivono la curvatura istantanea di un foglio 3D.
struct LeafTurnParameters: Equatable, Sendable {
    var progress: Double
    var bend: Double = 0
    var curlAmount: Double = 0
    var curlPower: Double = 0.86
    var curlSpan: Double = 1.85
    var curlAngle: Double = 0
    var pivotU: Double = 0.72
    var pivotV: Double = 0.5
    var cone: Double = 0
}

/// Geometria risultante per un foglio 3D deformato.
struct LeafMeshGeometry: Sendable {
    let positions: [SIMD3<Float>]
    let normals: [SIMD3<Float>]
}

/// Forma fisica completa del blocco pagine aperto (fedele a `BlockShape` in `block.js` di Folio):
/// ogni strato `l = 0...blockLayers` ha uguale lunghezza d'arco `pageWidth`, parte ortogonale all'arco
/// del dorso e si distende fino al taglio esterno producendo curva del dorso, vuoto inferiore e taglio a ventaglio reali.
struct OpenBlockShape: Sendable {
    let layers: Int
    let stationsCount: Int
    /// Coordinate positive (dal dorso verso l'esterno) per ciascun lato: `0 = destra (+X)`, `1 = sinistra (poi specchiata a -X)`.
    let rightX: [Double]
    let rightZ: [Double]
    let rightA: [Double]
    let leftX: [Double]
    let leftZ: [Double]
    let leftA: [Double]
    /// Distanza dal centro in cui il foglio inferiore di ciascun lato poggia sul piatto (definisce l'arco cavo del dorso).
    let footRight: Double
    let footLeft: Double
    /// Estensione massima del taglio esterno sul fondo (`l = 0, i = NARC`) per dimensionare i piatti con precisione reale.
    let outerBottomRightX: Double
    let outerBottomLeftX: Double
    /// Punto condiviso della cucitura centrale nel gutter.
    let gutterX: Double
    let gutterZ: Double
    /// Altezza delle due pile usate per risolvere questo blocco.
    let leftHeight: Double
    let rightHeight: Double

    /// Indice della pagina leggibile superiore (`l = layers`).
    var topLayerOffset: Int { layers * stationsCount }
}

/// Motore matematico puro (indipendente da SceneKit/SwiftUI) per il libro aperto e lo sfoglio fisico:
/// - risolutore multistrato `BlockShape` (ispirato a `block.js` di Folio) con lunghezza d'arco esatta;
/// - taglio testa, piede e fore-edge curvo a ventaglio multistrato + arco cavo della rilegatura;
/// - foglio in movimento con catena incernierata, compensazione esatta del drift (`0.0000` all'atterraggio),
///   clearance costante anti Z-fighting e arrotolamento conico.
struct LeafMeshPhysics: Sendable {
    static let horizontalSegments = 40
    static let verticalSegments = 18
    static let blockLayers = 10
    static let stationCount = horizontalSegments + 1
    static let rowCount = verticalSegments + 1

    private static let swapRange = 0.16
    private static let coneMin = 0.6
    private static let coneMax = 1.8

    // Tabelle pre-calcolate per le 3 funzioni base di `leafCurve` (`block.js` di Folio)
    private static let qN = 256
    private static let qMax = 24.0
    private static let tableE: [Double] = (0...(qN + 1)).map { i in
        let q = (Double(i) / Double(qN)) * qMax
        return (1.0 + q + 0.35 * q * q) * exp(-q)
    }
    private static let tableB: [Double] = (0...(qN + 1)).map { i in
        let q = (Double(i) / Double(qN)) * qMax
        return q * q * exp(1.6 - q) * 0.5
    }
    private static let tableD: [Double] = (0...(qN + 1)).map { i in
        let q = (Double(i) / Double(qN)) * qMax
        let d = (q - 5.2) / 2.6
        return exp(-d * d)
    }

    let profile: PaperPhysicsProfile
    let stations: [Double]
    let rows: [Double]
    let frontIndices: [UInt32]
    let backIndices: [UInt32]
    let frontTexCoords: [SIMD2<Float>]
    let backTexCoords: [SIMD2<Float>]

    private let stationLookup: [Double]
    private let tipWeights: [Double]

    init(profile: PaperPhysicsProfile = .scriptoriumFine) {
        self.profile = profile
        var sValues: [Double] = []
        sValues.reserveCapacity(Self.stationCount)
        for i in 0..<Self.stationCount {
            let linear = Double(i) / Double(Self.horizontalSegments)
            let clustered = 0.24 * linear + 0.76 * pow(linear, 1.9)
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
        self.tipWeights = sValues.map { pow($0, 1.52) }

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
            let v = Float(1.0 - rValues[j])
            for i in 0..<Self.stationCount {
                let u = Float(sValues[i])
                fUV.append(SIMD2<Float>(u, v))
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
                fIndices.append(contentsOf: [a, b, d, a, d, c])
                bIndices.append(contentsOf: [a, d, b, a, c, d])
            }
        }
        self.frontIndices = fIndices
        self.backIndices = bIndices
    }

    // MARK: - Exact Multi-Layer Open Book Solver (Folio BlockShape)

    /// Risolve la curva di un singolo foglio da `(x0, z0)` con angolo iniziale `a0` fino ad adagiarsi piatto a `z1`
    /// preservando esattamente la lunghezza d'arco `width`.
    private func solveLeafCurve(
        into X: inout [Double],
        intoZ Z: inout [Double],
        intoA A: inout [Double],
        offset: Int,
        width: Double,
        x0: Double,
        z0: Double,
        a0: Double,
        z1: Double,
        len: Double,
        droop: Double
    ) {
        let rise = z1 - z0
        let nq = 44
        let qs = Double(Self.qN) / Self.qMax
        let safeLen = max(len, 1e-4)

        var eArr = [Double](repeating: 0, count: nq)
        var bArr = [Double](repeating: 0, count: nq)
        var hArr = [Double](repeating: 0, count: nq)

        var s0 = 0.0
        for i in 0..<nq {
            let t = Double(i + 1) / Double(nq)
            let s1 = width * (0.12 * t + 0.88 * t * t)
            let f = min(Double(Self.qN), (((s0 + s1) * 0.5) / safeLen) * qs)
            let j = Int(f)
            let w = f - Double(j)
            let te = Self.tableE[j] + (Self.tableE[j + 1] - Self.tableE[j]) * w
            let tb = Self.tableB[j] + (Self.tableB[j + 1] - Self.tableB[j]) * w
            let td = Self.tableD[j] + (Self.tableD[j + 1] - Self.tableD[j]) * w
            eArr[i] = a0 * te - droop * td
            bArr[i] = tb
            hArr[i] = s1 - s0
            s0 = s1
        }

        // Ricerca Newton + bisezione per trovare `k` così che la curva arrivi esattamente a `z1`
        var lo = -2.2
        var hi = 2.2
        var k = 0.0
        for _ in 0..<20 {
            var z = 0.0
            var dz = 0.0
            for i in 0..<nq {
                let a = eArr[i] + k * bArr[i]
                if a > 1.5 {
                    z += 0.99749 * hArr[i]
                } else if a < -1.5 {
                    z -= 0.99749 * hArr[i]
                } else {
                    z += sin(a) * hArr[i]
                    dz += cos(a) * bArr[i] * hArr[i]
                }
            }
            let err = z - rise
            if abs(err) < 1e-5 { break }
            if err > 0 { hi = k } else { lo = k }
            let candidate = dz > 1e-4 ? (k - err / dz) : 0.5 * (lo + hi)
            k = (candidate > lo && candidate < hi) ? candidate : 0.5 * (lo + hi)
        }

        func angleAt(_ s: Double) -> Double {
            let f = min(Double(Self.qN), (s / safeLen) * qs)
            let j = Int(f)
            let w = f - Double(j)
            let te = Self.tableE[j] + (Self.tableE[j + 1] - Self.tableE[j]) * w
            let tb = Self.tableB[j] + (Self.tableB[j + 1] - Self.tableB[j]) * w
            let td = Self.tableD[j] + (Self.tableD[j + 1] - Self.tableD[j]) * w
            let a = a0 * te + k * tb - droop * td
            return min(max(a, -1.5), 1.5)
        }

        var x = x0
        var z = z0
        var s = 0.0
        X[offset] = x
        Z[offset] = z
        A[offset] = a0
        for i in 1..<Self.stationCount {
            let s1 = stations[i] * width
            let ds = (s1 - s) / 3.0
            for m in 0..<3 {
                let a = angleAt(s + (Double(m) + 0.5) * ds)
                x += cos(a) * ds
                z += sin(a) * ds
            }
            s = s1
            X[offset + i] = x
            Z[offset + i] = z
            A[offset + i] = angleAt(s)
        }
    }

    /// Risolve l'intera sezione 3D del blocco pagine aperto (sinistra e destra) con le identiche equazioni di `block.js`.
    func solveOpenBlock(
        pageWidth: Double,
        leftStackHeight hL: Double,
        rightStackHeight hR: Double
    ) -> OpenBlockShape {
        let nl = Self.blockLayers
        let ns = Self.stationCount
        let totalVerts = (nl + 1) * ns
        let deg = Double.pi / 180.0
        // Scala centimetri ↔ unità scena (`pageHeight = 2.0` corrisponde a `22.6 cm`)
        let cm = 2.0 / 22.6

        let totalH = max(1e-4, hL + hR)
        let q = (hR - hL) / totalH
        let hi = max(hL, hR)
        let lop = smoothstep(0.25, 1.0, abs(q))
        let depth = min(0.95 * cm, lerp(0.42 * hi + 0.10 * cm, 0.30 * hi + 0.12 * cm, lop))
        let zg = max(0.02 * cm, hi - depth + 0.02 * cm)

        func solveSide(h: Double) -> (X: [Double], Z: [Double], A: [Double], foot: Double) {
            var sx = [Double](repeating: 0, count: totalVerts)
            var sz = [Double](repeating: 0, count: totalVerts)
            var sa = [Double](repeating: 0, count: totalVerts)

            let isThick = h >= hi - 1e-6
            let top = max(h, 0.002)
            let drop = top - zg
            let aTop: Double
            if drop > 0 {
                let denom = max(0.62 * cm, 0.75 * drop + 0.30 * cm)
                aTop = acos(min(max(1.0 - drop / denom, 0.18), 1.0))
            } else {
                aTop = lerp(20.0, -26.0, smoothstep(0.0, 1.6 * cm, -drop)) * deg
            }
            let aLow = 7.0 * deg

            // Lungo l'arco del dorso dall'apertura (l = nl) giù fino al piatto (l = 0)
            var startX = [Double](repeating: 0, count: nl + 1)
            var startZ = [Double](repeating: 0, count: nl + 1)
            let dv = top / Double(nl)
            func angAt(_ v: Double) -> Double {
                aLow + (max(aTop, isThick ? 20.0 * deg : 8.0 * deg) - aLow) * pow(v, 0.62)
            }
            startX[nl] = 0.0
            startZ[nl] = zg
            var ax = 0.0
            var az = zg
            for l in stride(from: nl - 1, through: 0, by: -1) {
                let a = angAt((Double(l) + 0.5) / Double(nl))
                ax += dv * sin(a)
                az -= dv * cos(a)
                startX[l] = ax
                startZ[l] = az
            }

            let zf = startZ[0]
            let footZ = max(0.012 * cm, zg - top)
            let high = smoothstep(0.012 * cm, 0.40 * cm, footZ)

            for l in 0...nl {
                let v = Double(l) / Double(nl)
                let x0 = startX[l]
                let z0 = startZ[l] - (zf - footZ) * (1.0 - v)
                let z1 = v * top + 0.012 * cm
                let a0 = (l == nl) ? aTop : min(angAt(v), lerp(angAt(v), aTop, max(v * v, high)))
                let rise = abs(z1 - z0)
                let len = 0.24 * cm + 0.30 * rise + 0.09 * v * top + 0.32 * max(0.0, z0 - z1)
                let swell = 0.036 * v * min(1.0, top / (1.2 * cm))
                solveLeafCurve(
                    into: &sx,
                    intoZ: &sz,
                    intoA: &sa,
                    offset: l * ns,
                    width: pageWidth,
                    x0: x0,
                    z0: z0,
                    a0: a0,
                    z1: z1,
                    len: len,
                    droop: swell
                )
            }
            return (sx, sz, sa, sx[0])
        }

        let rSide = solveSide(h: hR)
        let lSide = solveSide(h: hL)
        let topIdx = nl * ns
        let outerBottomR = rSide.X[ns - 1]
        let outerBottomL = lSide.X[ns - 1]

        return OpenBlockShape(
            layers: nl,
            stationsCount: ns,
            rightX: rSide.X,
            rightZ: rSide.Z,
            rightA: rSide.A,
            leftX: lSide.X,
            leftZ: lSide.Z,
            leftA: lSide.A,
            footRight: rSide.foot,
            footLeft: lSide.foot,
            outerBottomRightX: outerBottomR,
            outerBottomLeftX: outerBottomL,
            gutterX: rSide.X[topIdx],
            gutterZ: rSide.Z[topIdx],
            leftHeight: hL,
            rightHeight: hR
        )
    }

    // MARK: - Compatibility Helpers

    func sharedGutterZ(leftStackHeight: Double, rightStackHeight: Double) -> Double {
        let block = solveOpenBlock(pageWidth: 1.35, leftStackHeight: leftStackHeight, rightStackHeight: rightStackHeight)
        return block.gutterZ
    }

    func foreEdgeFan(stackHeight: Double) -> Double {
        stackHeight * (profile.edgeFlare * 1.45)
    }

    func spineArchFoot(stackHeight: Double) -> Double {
        min(stackHeight * 0.36, 0.14)
    }

    func stackSurfaceZ(
        normalizedX u: Double,
        pageWidth: Double,
        stackHeight: Double,
        oppositeStackHeight: Double? = nil
    ) -> Double {
        let clamped = min(max(u, 0.0), 1.0)
        let opp = oppositeStackHeight ?? stackHeight
        let block = solveOpenBlock(pageWidth: pageWidth, leftStackHeight: opp, rightStackHeight: stackHeight)
        let o = block.topLayerOffset
        let targetX = clamped * pageWidth
        var idx = 0
        while idx < Self.horizontalSegments - 1 && block.rightX[o + idx + 1] < targetX {
            idx += 1
        }
        let x0 = block.rightX[o + idx]
        let x1 = block.rightX[o + idx + 1]
        let frac = min(max((targetX - x0) / max(x1 - x0, 1e-6), 0.0), 1.0)
        return lerp(block.rightZ[o + idx], block.rightZ[o + idx + 1], frac)
    }

    // MARK: - Resting Top Page Geometry

    func restingGeometry(
        side: Double,
        pageWidth: Double,
        pageHeight: Double,
        block: OpenBlockShape
    ) -> LeafMeshGeometry {
        let count = Self.stationCount * Self.rowCount
        var positions = [SIMD3<Float>](repeating: .zero, count: count)
        let o = block.topLayerOffset
        let xs = side > 0 ? block.rightX : block.leftX
        let zs = side > 0 ? block.rightZ : block.leftZ

        for j in 0..<Self.rowCount {
            let y = (rows[j] - 0.5) * pageHeight
            for i in 0..<Self.stationCount {
                let x = side * xs[o + i]
                let z = zs[o + i]
                positions[j * Self.stationCount + i] = SIMD3<Float>(Float(x), Float(y), Float(z))
            }
        }

        let normals = computeNormals(positions: positions, flipSign: side < 0)
        return LeafMeshGeometry(positions: positions, normals: normals)
    }

    func restingGeometry(
        side: Double,
        pageWidth: Double,
        pageHeight: Double,
        stackHeight: Double,
        oppositeStackHeight: Double? = nil
    ) -> LeafMeshGeometry {
        let opp = oppositeStackHeight ?? stackHeight
        let block = side > 0
            ? solveOpenBlock(pageWidth: pageWidth, leftStackHeight: opp, rightStackHeight: stackHeight)
            : solveOpenBlock(pageWidth: pageWidth, leftStackHeight: stackHeight, rightStackHeight: opp)
        return restingGeometry(side: side, pageWidth: pageWidth, pageHeight: pageHeight, block: block)
    }

    // MARK: - Multi-Layer Curved Paper Block Skirts (Head, Tail & Concave Fanned Fore-Edge)

    struct BlockMeshData: Sendable {
        let positions: [SIMD3<Float>]
        let normals: [SIMD3<Float>]
        let texCoords: [SIMD2<Float>]
        let indices: [UInt32]
    }

    /// Costruisce tutte le facce curve multistrato (`NLAY × NARC`) del blocco pagine (testa, piede e taglio a ventaglio),
    /// esattamente come `layEdges()` di Folio: ogni foglio segue la propria curva reale fino al bordo svasato!
    func restingBlockSkirts(
        side: Double,
        pageWidth: Double,
        pageHeight: Double,
        block: OpenBlockShape
    ) -> BlockMeshData {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var texCoords: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        let nl = block.layers
        let ns = block.stationsCount
        let halfH = Float(pageHeight * 0.5)
        let xs = side > 0 ? block.rightX : block.leftX
        let zs = side > 0 ? block.rightZ : block.leftZ

        func addGrid(y: Float, normal: SIMD3<Float>, flipWinding: Bool) {
            let baseIdx = UInt32(positions.count)
            for l in 0...nl {
                let vLayer = Float(l) / Float(nl)
                for i in 0..<ns {
                    let o = l * ns + i
                    positions.append(SIMD3<Float>(Float(side * xs[o]), y, Float(zs[o])))
                    normals.append(normal)
                    texCoords.append(SIMD2<Float>(vLayer, Float(stations[i])))
                }
            }
            for l in 0..<nl {
                for i in 0..<(ns - 1) {
                    let a = baseIdx + UInt32(l * ns + i)
                    let b = a + 1
                    let c = a + UInt32(ns)
                    let d = c + 1
                    if flipWinding {
                        indices.append(contentsOf: [a, d, b, a, c, d])
                    } else {
                        indices.append(contentsOf: [a, b, d, a, d, c])
                    }
                }
            }
        }

        // 1. Piede curvo multistrato (y = -halfH, rivolto al lettore)
        addGrid(y: -halfH, normal: SIMD3<Float>(0, -1, 0), flipWinding: side < 0)
        // 2. Testa curva multistrato (y = +halfH)
        addGrid(y: halfH, normal: SIMD3<Float>(0, 1, 0), flipWinding: side > 0)

        // 3. Taglio esterno (fore-edge) curvo concavo a ventaglio (`nl + 1` strati lungo la curva reale dei fogli!)
        let foreStart = UInt32(positions.count)
        let lastStation = ns - 1
        for l in 0...nl {
            let o = l * ns + lastStation
            let lPrev = max(0, l - 1) * ns + lastStation
            let lNext = min(nl, l + 1) * ns + lastStation
            let tx = Float(side * (xs[lNext] - xs[lPrev]))
            let tz = Float(zs[lNext] - zs[lPrev])
            let len = max(hypot(tx, tz), 1e-5)
            // Normale uscente perpendicolare alla curva del taglio a ventaglio
            let fn = side > 0
                ? simd_normalize(SIMD3<Float>(tz / len, 0, -tx / len))
                : simd_normalize(SIMD3<Float>(-tz / len, 0, tx / len))
            let x = Float(side * xs[o])
            let z = Float(zs[o])
            let vLayer = Float(l) / Float(nl)

            positions.append(SIMD3<Float>(x, -halfH, z))
            normals.append(fn)
            texCoords.append(SIMD2<Float>(vLayer, 0.0))

            positions.append(SIMD3<Float>(x, halfH, z))
            normals.append(fn)
            texCoords.append(SIMD2<Float>(vLayer, 1.0))
        }

        for l in 0..<nl {
            let a = foreStart + UInt32(l * 2)
            let b = a + 1
            let c = a + 2
            let d = a + 3
            if side > 0 {
                indices.append(contentsOf: [a, b, d, a, d, c])
            } else {
                indices.append(contentsOf: [a, d, b, a, c, d])
            }
        }

        return BlockMeshData(positions: positions, normals: normals, texCoords: texCoords, indices: indices)
    }

    func restingBlockSkirts(
        side: Double,
        pageWidth: Double,
        pageHeight: Double,
        stackHeight: Double,
        oppositeStackHeight: Double? = nil
    ) -> BlockMeshData {
        let opp = oppositeStackHeight ?? stackHeight
        let block = side > 0
            ? solveOpenBlock(pageWidth: pageWidth, leftStackHeight: opp, rightStackHeight: stackHeight)
            : solveOpenBlock(pageWidth: pageWidth, leftStackHeight: stackHeight, rightStackHeight: opp)
        return restingBlockSkirts(side: side, pageWidth: pageWidth, pageHeight: pageHeight, block: block)
    }

    // MARK: - Dynamic Turning Leaf Geometry (Zero Landing Drift + Constant Anti-Z-Fight Clearance)

    func computeGeometry(
        parameters: LeafTurnParameters,
        pageWidth: Double,
        pageHeight: Double,
        rightStackHeight: Double,
        leftStackHeight: Double,
        cachedBlock: OpenBlockShape? = nil,
        includeFlightClearance: Bool = true
    ) -> LeafMeshGeometry {
        let t = min(max(parameters.progress, 0.0), 1.0)
        let nc = Self.stationCount
        let nr = Self.rowCount
        let block = cachedBlock ?? solveOpenBlock(pageWidth: pageWidth, leftStackHeight: leftStackHeight, rightStackHeight: rightStackHeight)
        let o = block.topLayerOffset

        var rightX = [Double](repeating: 0, count: nc)
        var rightZ = [Double](repeating: 0, count: nc)
        var leftX = [Double](repeating: 0, count: nc)
        var leftZ = [Double](repeating: 0, count: nc)
        var rightAngles = [Double](repeating: 0, count: nc)
        var leftAngles = [Double](repeating: 0, count: nc)
        var rightDX = [Double](repeating: 0, count: nc)
        var rightDZ = [Double](repeating: 0, count: nc)
        var leftDX = [Double](repeating: 0, count: nc)
        var leftDZ = [Double](repeating: 0, count: nc)

        for i in 0..<nc {
            rightX[i] = block.rightX[o + i]
            rightZ[i] = block.rightZ[o + i]
            rightAngles[i] = block.rightA[o + i]
            leftX[i] = -block.leftX[o + i]
            leftZ[i] = block.leftZ[o + i]
            // Specchia l'angolo tangente dal lato destro verso -X
            leftAngles[i] = Double.pi - block.leftA[o + i]
        }

        var irx = rightX[0], irz = rightZ[0]
        var ilx = leftX[0], ilz = leftZ[0]
        for i in 1..<nc {
            let ds = (stations[i] - stations[i - 1]) * pageWidth
            let mr = 0.5 * (rightAngles[i - 1] + rightAngles[i])
            irx += cos(mr) * ds
            irz += sin(mr) * ds
            rightDX[i] = rightX[i] - irx
            rightDZ[i] = rightZ[i] - irz

            let ml = 0.5 * (leftAngles[i - 1] + leftAngles[i])
            ilx += cos(ml) * ds
            ilz += sin(ml) * ds
            leftDX[i] = leftX[i] - ilx
            leftDZ[i] = leftZ[i] - ilz
        }

        // Lookup rapido dell'altezza della pila sottostante per la collisione senza risolvere di nuovo il blocco!
        func stackTopZ(atAbsX absX: Double, isLeft: Bool) -> Double {
            let xs = isLeft ? block.leftX : block.rightX
            let zs = isLeft ? block.leftZ : block.rightZ
            var idx = 0
            while idx < Self.horizontalSegments - 1 && xs[o + idx + 1] < absX {
                idx += 1
            }
            let x0 = xs[o + idx]
            let x1 = xs[o + idx + 1]
            let frac = min(max((absX - x0) / max(x1 - x0, 1e-6), 0.0), 1.0)
            return lerp(zs[o + idx], zs[o + idx + 1], frac)
        }

        var bx = [Double](repeating: 0, count: nc)
        var bz = [Double](repeating: 0, count: nc)
        var tx = [Double](repeating: 0, count: nc)
        var tz = [Double](repeating: 0, count: nc)

        // Clearance costante positiva mentre il foglio è in volo/trascinato: ZERO Z-fighting vicino a t = 0 o t = 1!
        let eps = includeFlightClearance ? 0.0038 : 0.0
        var x = lerp(rightX[0], leftX[0], t)
        var z = lerp(rightZ[0], leftZ[0], t) + eps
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

            let cx = x + lerp(rightDX[i], leftDX[i], t)
            var cz = z + lerp(rightDZ[i], leftDZ[i], t)

            if stations[i] > 0.09 {
                let isLeftSide = cx < 0
                let minZ = stackTopZ(atAbsX: abs(cx), isLeft: isLeftSide) + eps
                if cz < minZ {
                    z += (minZ - cz)
                    cz = minZ
                }
            }

            bx[i] = cx
            bz[i] = cz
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

    private func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let t = min(max((x - edge0) / max(edge1 - edge0, 1e-9), 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }
}
