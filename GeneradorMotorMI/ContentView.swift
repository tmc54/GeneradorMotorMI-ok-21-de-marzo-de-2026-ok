import SwiftUI
import AVFoundation
import Combine
import WebKit

// ─────────────────────────────────────────────────────────────
// MARK: 1. MODELO
// ─────────────────────────────────────────────────────────────

struct VarianteMI: Identifiable, Equatable {
    let id = UUID()
    let nombre: String
    let notas: [Int]
    let hilera: Int
    let diagonal: Int
    var timbre: TipoTimbre = .seno   // timbre asignado a este bloque
}

struct DecisionLog: Identifiable {
    let id = UUID()
    let bloque: Int
    let hilera: Int
    let diagonal: Int
    let estructura: String
    let notas: [Int]
}

// ─────────────────────────────────────────────────────────────
// MARK: 2. LÓGICA MUSICAL
// ─────────────────────────────────────────────────────────────

struct LogicaMI {

    static let notaNames = ["C","Db","D","Eb","E","F","Gb","G","Ab","A","Bb","B"]

    static func formatear(_ n: Int) -> String {
        "\(notaNames[(n % 12 + 12) % 12])\((n / 12) - 1)"
    }

    static func hilera(nb: Int) -> Int {
        let mod = (nb % 12 + 12) % 12
        if [0,3,6,9].contains(mod)  { return 1 }
        if [1,4,7,10].contains(mod) { return 2 }
        return 3
    }

    // Nb1 = Nb del primer patrón (determina la hilera del bloque)
    // Nb1: primera nota si 'a', última nota si 'd' (posiciones 0-3)
    static func nb1(notas: [Int], nombre: String) -> Int {
        let pat1 = nombre.components(separatedBy: "-").first ?? ""
        return pat1.hasSuffix("a") ? notas[0] : notas[3]
    }

    // Nb2 = Nb del segundo patrón (determina la transición al bloque siguiente)
    // Nb2: primera nota si 'a', última nota si 'd' (posiciones 4-7)
    static func nb2(notas: [Int], nombre: String) -> Int {
        let partes = nombre.components(separatedBy: "-")
        let pat2 = partes.count >= 2 ? partes[1] : ""
        return pat2.hasSuffix("a") ? notas[4] : notas[7]
    }

    // Mantener nbReal como alias de nb1 para compatibilidad con la UI
    static func nbReal(notas: [Int], nombre: String) -> Int {
        nb1(notas: notas, nombre: nombre)
    }

    // Índices (0-7) de las dos Nb dentro del array de 8 notas
    static func indicesNb(_ nombre: String) -> Set<Int> {
        let partes = nombre.components(separatedBy: "-")
        var idx = Set<Int>()
        if partes.count >= 1 { idx.insert(partes[0].hasSuffix("a") ? 0 : 3) }
        if partes.count >= 2 { idx.insert(partes[1].hasSuffix("a") ? 4 : 7) }
        return idx
    }

    // Calcula las 8 notas del bloque desde Nb1
    // Condición ±3: Nb2 = Nb1 ± 3st (según la permutación)
    static func calcularNotas(_ nb1: Int, _ nombre: String) -> [Int] {
        let nb2_plus  = nb1 + 3   // Nb2 cuando P5 primero (Nb2 = Nb1 + 3)
        let nb2_minus = nb1 - 3   // Nb2 cuando P7 primero (Nb2 = Nb1 - 3)
        switch nombre {
        // P5 primero: Nb1=P5, Nb2=Nb1-3 (P7 Nb está 3st por debajo)
        case "P5a-P7a":
            return (0..<4).map { nb1 + $0*5 } + (0..<4).map { nb2_minus + $0*7 }
        case "P5d-P7d":
            let p1 = (0..<4).map { nb1 + $0*5 }.reversed() as [Int]
            let p2 = (0..<4).map { nb2_minus + $0*7 }.reversed() as [Int]
            return p1 + p2
        case "P5a-P7d":
            let p2 = (0..<4).map { nb2_minus + $0*7 }.reversed() as [Int]
            return (0..<4).map { nb1 + $0*5 } + p2
        case "P5d-P7a":
            let p1 = (0..<4).map { nb1 + $0*5 }.reversed() as [Int]
            return p1 + (0..<4).map { nb2_minus + $0*7 }
        // P7 primero: Nb1=P7, Nb2=Nb1+3 (P5 Nb está 3st por encima)
        case "P7a-P5a":
            return (0..<4).map { nb1 + $0*7 } + (0..<4).map { nb2_plus + $0*5 }
        case "P7d-P5d":
            let p1 = (0..<4).map { nb1 + $0*7 }.reversed() as [Int]
            let p2 = (0..<4).map { nb2_plus + $0*5 }.reversed() as [Int]
            return p1 + p2
        case "P7a-P5d":
            let p2 = (0..<4).map { nb2_plus + $0*5 }.reversed() as [Int]
            return (0..<4).map { nb1 + $0*7 } + p2
        case "P7d-P5a":
            let p1 = (0..<4).map { nb1 + $0*7 }.reversed() as [Int]
            return p1 + (0..<4).map { nb2_plus + $0*5 }
        default:
            return (0..<4).map { nb1 + $0*5 } + (0..<4).map { (nb1-3) + $0*7 }
        }
    }

    static func ajustarRango(_ n: Int) -> Int {
        var r = n
        while r < 48 { r += 12 }
        while r > 84 { r -= 12 }
        return r
    }

    static func nombreDiagonal(_ d: Int) -> String {
        switch d {
        case  1: return "Dad+1"   // sube hilera, derecha
        case -2: return "Dai-2"   // sube hilera, izquierda
        case  2: return "Ddd+2"   // baja hilera, derecha
        case -1: return "Ddi-1"   // baja hilera, izquierda
        default: return "—"
        }
    }

    static func nombreDiagonalStr(_ s: String) -> String { s }

    // 8 enlaces posibles del sistema (hilera_origen, intervalo_diagonal)
    // Cada uno se usa exactamente UNA vez en el ciclo
    static let todosLosEnlaces: [(Int, Int, String)] = [
        (1, +1, "Dad"), (1, -2, "Dai"),
        (2, +1, "Dad"), (2, -2, "Dai"), (2, -1, "Ddi"), (2, +2, "Ddd"),
        (3, -1, "Ddi"), (3, +2, "Ddd"),
    ]

    // Hilera destino de cada enlace
    static func hileraDestino(desdeHilera h: Int, diagonal d: Int) -> Int {
        switch (h, d) {
        case (1, +1), (1, -2): return 2
        case (2, +1), (2, -2): return 3
        case (2, -1), (2, +2): return 1
        case (3, -1), (3, +2): return 2
        default: return 2
        }
    }

    // ── GENERACIÓN DEL CICLO con reglas correctas ──
    //
    // Regla 1: Nb2(Bn) → Nb1(Bn+1) mediante diagonal válida
    // Regla 2: cada enlace (hilera_origen, diagonal) usado exactamente una vez
    // Regla 3: 8 permutaciones distintas (una por bloque)
    // Regla 4: Nb1 sin repetir pitch class entre bloques
    //
    static func generarCiclo(nBaseInicial: Int? = nil) -> ([VarianteMI], [DecisionLog]) {
        let todasEstructuras = [
            "P5a-P7a","P5d-P7d","P5a-P7d","P5d-P7a",
            "P7a-P5a","P7d-P5d","P7a-P5d","P7d-P5a"
        ]

        // Intentar hasta encontrar un ciclo válido (backtracking limitado)
        for _ in 0..<200 {
            if let resultado = intentarCiclo(
                nBase1Inicial: nBaseInicial ?? Int.random(in: 55...68),
                estructurasDisp: todasEstructuras.shuffled()
            ) {
                return resultado
            }
        }
        // Fallback: ciclo simple si no converge
        return cicloFallback(nBaseInicial ?? 60)
    }

    private static func intentarCiclo(
        nBase1Inicial: Int,
        estructurasDisp: [String]
    ) -> ([VarianteMI], [DecisionLog])? {

        var variantes: [VarianteMI] = []
        var logs: [DecisionLog] = []
        var enlacesUsados = Set<String>()   // "hilera_diag" e.g. "1_Dad"
        var nb1Actual = ajustarRango(nBase1Inicial)
        var nb1PitchClasses = Set<Int>()

        for (i, estructura) in estructurasDisp.enumerated() {
            let notas  = calcularNotas(nb1Actual, estructura)
            let myNb1  = nb1(notas: notas, nombre: estructura)
            let myNb2  = nb2(notas: notas, nombre: estructura)
            let h      = hilera(nb: myNb1)

            // Verificar Nb1 no repetido
            let pc1 = (myNb1 % 12 + 12) % 12
            guard !nb1PitchClasses.contains(pc1) else { return nil }

            // Diagonal de llegada (Nb2_prev → Nb1_actual)
            let (diagSt, diagNom): (Int, String)
            if i == 0 {
                diagSt = 0; diagNom = "—"
            } else {
                // Ya verificado al calcular el siguiente paso
                let hPrev = variantes[i-1].hilera
                // Obtener el enlace que usamos para llegar aquí
                let nb2Prev = nb2(notas: variantes[i-1].notas,
                                  nombre: variantes[i-1].nombre)
                let diff = myNb1 - nb2Prev
                let diffNorm = diff > 6 ? diff - 12 : diff < -6 ? diff + 12 : diff
                diagSt = diffNorm
                diagNom = nombreDiagonal(diffNorm).components(separatedBy:"+").first?
                    .components(separatedBy:"-").first ?? "Dad"
                let diagShort = diffNorm == 1 ? "Dad" : diffNorm == -2 ? "Dai" :
                                diffNorm == 2 ? "Ddd" : "Ddi"
                _ = diagShort
            }

            // Timbre sin repetir consecutivo
            let timbresDisp = TipoTimbre.allCases.filter {
                $0 != (variantes.last?.timbre ?? .sierra)
            }
            let timbreBloque = timbresDisp.randomElement() ?? .seno

            nb1PitchClasses.insert(pc1)
            variantes.append(VarianteMI(nombre: estructura, notas: notas,
                                        hilera: h, diagonal: diagSt,
                                        timbre: timbreBloque))
            logs.append(DecisionLog(bloque: i+1, hilera: h, diagonal: diagSt,
                                    estructura: estructura, notas: notas))

            // Calcular Nb1 del siguiente bloque via Nb2 → diagonal válida
            if i < 7 {
                // Elegir enlace no usado desde hilera de Nb2
                let hNb2 = hilera(nb: myNb2)
                let enlacesDisp = todosLosEnlaces.filter { eh, ed, en in
                    eh == hNb2 && !enlacesUsados.contains("\(eh)_\(en)")
                }.shuffled()

                guard let enlace = enlacesDisp.first else { return nil }
                let (_, ed, en) = enlace
                enlacesUsados.insert("\(hNb2)_\(en)")

                // Nb1 siguiente = Nb2 + diagonal (ajustar octava)
                var nb1Sig = myNb2 + ed
                nb1Sig = ajustarRango(nb1Sig)
                // Verificar que la hilera resultante es correcta
                guard hilera(nb: nb1Sig) == hileraDestino(desdeHilera: hNb2, diagonal: ed)
                else { return nil }
                nb1Actual = nb1Sig
            } else {
                // Último bloque: verificar cierre (Nb2_B8 → Nb1_B1 diagonal válida)
                let hNb2 = hilera(nb: myNb2)
                let nb1B1 = variantes[0].notas[indicesNb(variantes[0].nombre)
                    .filter { $0 < 4 }.first ?? 0]
                let diffCierre = nb1B1 - myNb2
                let diffNorm = diffCierre > 6 ? diffCierre-12 :
                               diffCierre < -6 ? diffCierre+12 : diffCierre
                let validDiffs: [Int] = hNb2 == 1 ? [1,-2] :
                                        hNb2 == 3 ? [-1,2] : [1,-2,-1,2]
                guard validDiffs.contains(diffNorm) else { return nil }
                // Verificar que el enlace de cierre no está ya usado
                let enCierre = diffNorm == 1 ? "Dad" : diffNorm == -2 ? "Dai" :
                               diffNorm == 2 ? "Ddd" : "Ddi"
                guard !enlacesUsados.contains("\(hNb2)_\(enCierre)") else { return nil }
            }
        }
        return (variantes, logs)
    }

    // Ciclo de emergencia si el backtracking no converge
    private static func cicloFallback(_ nb1: Int) -> ([VarianteMI], [DecisionLog]) {
        let estructuras = [
            "P7d-P5a","P5d-P7a","P5d-P7d","P5a-P7d",
            "P7a-P5a","P7a-P5d","P5a-P7a","P7d-P5d"
        ]
        var variantes: [VarianteMI] = []
        var logs: [DecisionLog] = []
        var nBase = ajustarRango(nb1)
        let offsets = [0, 1, 2, 1, 1, 2, 1, 2]
        for (i, estructura) in estructuras.enumerated() {
            let notas = calcularNotas(nBase, estructura)
            let h = hilera(nb: self.nb1(notas: notas, nombre: estructura))
            let timbresDisp = TipoTimbre.allCases.filter {
                $0 != (variantes.last?.timbre ?? .sierra)
            }
            variantes.append(VarianteMI(nombre: estructura, notas: notas,
                                        hilera: h, diagonal: i == 0 ? 0 : offsets[i],
                                        timbre: timbresDisp.randomElement() ?? .seno))
            logs.append(DecisionLog(bloque: i+1, hilera: h, diagonal: i == 0 ? 0 : offsets[i],
                                    estructura: estructura, notas: notas))
            nBase = ajustarRango(nBase + offsets[i])
        }
        return (variantes, logs)
    }
}

// ─────────────────────────────────────────────────────────────
// MARK: 3. OSCILADOR SINTÉTICO (sin soundbank externo)
// ─────────────────────────────────────────────────────────────

// Las 4 formas de onda disponibles
enum TipoTimbre: String, CaseIterable, Identifiable {
    case seno       = "seno"
    case triangular = "triang."
    case cuadrada   = "cuadrada"
    case sierra     = "sierra"
    var id: String { rawValue }
    var nombre: String { rawValue }
}

// Envelope ADSR procesado muestra a muestra
struct EnvelopeADSR {
    private(set) var estado: Estado = .silencio
    private var contador: Int = 0
    private var valorActual: Float = 0.0
    private var nivelRelease: Float = 0.0
    private var velocidad: Float = 1.0

    private var attackMuestras:  Int   = 220
    private var decayMuestras:   Int   = 4410
    private var sustainNivel:    Float = 0.7
    private var releaseMuestras: Int   = 2205

    enum Estado { case silencio, attack, decay, sustain, release }

    mutating func configurar(attack: Double, decay: Double,
                             sustain: Float, release: Double,
                             velocidad: Float) {
        let sr = 44100.0
        attackMuestras  = max(1, Int(attack  * sr))
        decayMuestras   = max(1, Int(decay   * sr))
        sustainNivel    = sustain
        releaseMuestras = max(1, Int(release * sr))
        self.velocidad  = velocidad
    }

    mutating func iniciarNota() {
        estado = .attack; contador = 0; valorActual = 0
    }

    mutating func soltarNota() {
        nivelRelease = valorActual
        estado = .release; contador = 0
    }

    mutating func siguiente() -> Float {
        switch estado {
        case .silencio:
            return 0
        case .attack:
            valorActual = Float(contador) / Float(attackMuestras) * velocidad
            contador += 1
            if contador >= attackMuestras { estado = .decay; contador = 0 }
        case .decay:
            let t = Float(contador) / Float(decayMuestras)
            valorActual = (velocidad - sustainNivel * velocidad) * (1 - t)
                        + sustainNivel * velocidad
            contador += 1
            if contador >= decayMuestras { estado = .sustain }
        case .sustain:
            valorActual = sustainNivel * velocidad
        case .release:
            let t = Float(contador) / Float(releaseMuestras)
            valorActual = nivelRelease * (1 - t)
            contador += 1
            if contador >= releaseMuestras { estado = .silencio; valorActual = 0 }
        }
        return max(0, valorActual)
    }
}

class OsciladorMI {
    private let engine     = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let sampleRate: Double = 44100.0

    // Estado compartido entre hilo de audio y hilo principal
    private var frecuencia:    Double       = 440.0
    private var envelope:      EnvelopeADSR = EnvelopeADSR()
    private var fase:          Double       = 0.0
    private var timbreActual:  TipoTimbre   = .seno
    private let lock = NSLock()

    // Timbre seleccionable: 4 formas de onda
    var timbreNormal: TipoTimbre = .seno
    var timbreAcento: TipoTimbre = .sierra

    init() { configurar() }

    private func configurar() {
        let format = AVAudioFormat(
            standardFormatWithSampleRate: sampleRate, channels: 1)!

        sourceNode = AVAudioSourceNode(format: format) {
            [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self = self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            self.lock.lock()
            for frame in 0..<Int(frameCount) {
                // 4 formas de onda seleccionables
                let f = self.fase
                let muestra: Float
                switch self.timbreActual {
                case .seno:
                    // Seno puro — suave, neutro
                    muestra = Float(sin(2.0 * .pi * f))
                case .triangular:
                    // Triangular — más cálida que seno, impares decrecen rápido
                    muestra = (
                        1.000 * Float(sin(2.0 * .pi * f))
                      - 0.111 * Float(sin(6.0 * .pi * f))
                      + 0.040 * Float(sin(10.0 * .pi * f))
                    ) * 0.82
                case .cuadrada:
                    // Cuadrada suavizada — brillante, electrónica
                    muestra = (
                        1.000 * Float(sin(2.0 * .pi * f))
                      + 0.333 * Float(sin(6.0 * .pi * f))
                      + 0.200 * Float(sin(10.0 * .pi * f))
                      + 0.143 * Float(sin(14.0 * .pi * f))
                    ) * 0.60
                case .sierra:
                    // Diente de sierra — rica en armónicos, más agresiva
                    muestra = (
                        1.000 * Float(sin(2.0 * .pi * f))
                      + 0.500 * Float(sin(4.0 * .pi * f))
                      + 0.333 * Float(sin(6.0 * .pi * f))
                      + 0.250 * Float(sin(8.0 * .pi * f))
                      + 0.200 * Float(sin(10.0 * .pi * f))
                    ) * 0.50
                }
                let sample = muestra * self.envelope.siguiente()
                self.fase += self.frecuencia / self.sampleRate
                if self.fase >= 1.0 { self.fase -= 1.0 }
                for buf in abl {
                    UnsafeMutableBufferPointer<Float>(buf)[frame] = sample
                }
            }
            self.lock.unlock()
            return noErr
        }

        engine.attach(sourceNode!)
        engine.connect(sourceNode!, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.8
        try? engine.start()
    }

    static func midiAHz(_ midi: Int) -> Double {
        440.0 * pow(2.0, Double(midi - 69) / 12.0)
    }

    func tocar(midi: Int, duracion: Double, acento: Bool) {
        lock.lock()
        frecuencia    = OsciladorMI.midiAHz(midi)
        timbreActual = acento ? timbreAcento : timbreNormal
        if acento {
            // Ataque fuerte + decay pronunciado → contraste claro con notas normales
            envelope.configurar(
                attack:    0.003,           // ataque muy rápido (percusivo)
                decay:     duracion * 0.4,  // caída en 40% de la duración
                sustain:   0.08,            // sustain muy bajo → efecto staccato
                release:   duracion * 0.1,
                velocidad: 1.0
            )
        } else {
            // Nota normal: ataque suave, sustain estable
            envelope.configurar(
                attack:    0.010,
                decay:     duracion * 0.06,
                sustain:   0.70,
                release:   duracion * 0.18,
                velocidad: 0.60
            )
        }
        envelope.iniciarNota()
        lock.unlock()

        DispatchQueue.global(qos: .userInteractive).asyncAfter(
            deadline: .now() + duracion * 0.82) {
            self.lock.lock()
            self.envelope.soltarNota()
            self.lock.unlock()
        }
    }
}

// ─────────────────────────────────────────────────────────────
// MARK: 4. MOTOR PRINCIPAL
// ─────────────────────────────────────────────────────────────

class MotorSincronizado: ObservableObject {
    static let shared = MotorSincronizado()
    private let osc = OsciladorMI()

    @Published var varianteActual: VarianteMI?
    @Published var indiceNotaActual: Int = -1
    @Published var estaReproduciendo = false
    @Published var contadorCiclo = 0
    @Published var progresoGlobal: Int = 0

    @Published var bpmNotas: Double = 206.0 {
        didSet { duracionNota = 60.0 / min(max(bpmNotas, 40), 480) / 2.0 }
    }
    @Published var duracionNota: Double = 0.2 { didSet { actualizarRateTextura() } }
    @Published var silenciosActivos = false
    @Published var cantidadSilencios: Double = 10
    @Published var segundosSilencioMax: Double = 1.5
    @Published var silencioActual: Double = 0.0
    @Published var cantidadAcentos: Double = 10
    @Published var mapaAcentos: Set<Int> = []
    @Published var colorFondoCiclo: Color = Color.blue.opacity(0.1)

    // ── Visualizador danzante ──
    @Published var pulsoActivo:  Bool         = false
    @Published var esAcento:     Bool         = false
    @Published var enSilencio:   Bool         = false
    @Published var midiActual:   Int          = 60
    @Published var hileraActual: Int          = 1
    @Published var timbreActivo: TipoTimbre   = .seno
    @Published var bloqueNombre: String       = ""

    @Published var timbreNormal: TipoTimbre = .seno    { didSet { osc.timbreNormal = timbreNormal } }
    @Published var timbreAcento: TipoTimbre = .sierra  { didSet { osc.timbreAcento = timbreAcento } }
    @Published var timbreAleatorio: Bool = false  // asigna timbre distinto por bloque

    // ── Poesía sincronizada ──
    @Published var poesiaActiva: Bool = false {
        didSet { poesiaActiva ? iniciarRitmoPoema() : detenerRitmoPoema() }
    }
    // Nivel 1 — unidad rítmica (ritmo natural de lectura, timer independiente)
    @Published var palabraActual: String = ""
    @Published var velocidadBase: Double = 0.8  // segundos por unidad corta (1)
    private var indiceUnidad: Int = 0
    private var tareaPoema: DispatchWorkItem?
    // Nivel 2 — verso
    @Published var versoActual: String = ""
    private var indiceVerso: Int = 0
    private var contadorNotasVerso: Int = 0
    @Published var notasPorVerso: Double = 16
    // Nivel 3 — poema completo (fondo fijo, no rota)
    var poemaCompleto: String { MotorSincronizado.poemaCompleto }

    // ── Nivel 1: unidades rítmicas con duración y pausa naturales ──
    // duración: 1=corta 2=media 3=larga (× velocidad base)
    // pausa: 0=ninguna 1=coma 2=verso 3=estrofa
    static let unidadesRitmicas: [(texto: String, duracion: Int, pausa: Int)] = [
        ("ENTRE LAS ALGAS",                               2, 3),
        ("PUL",                                           1, 0),
        ("VE",                                            1, 0),
        ("RI",                                            1, 0),
        ("ZADAS Y EL",                                    2, 0),
        ("RECHINAR,",                                     2, 1),
        ("DESLIZAR,",                                     2, 1),
        ("ENTRETEJER DE GUIJARROS",                       3, 3),
        ("ME DEFINO",                                     2, 1),
        ("O,",                                            1, 1),
        ("¿NO SOY YO EL SOPLO DE VIENTO?",                3, 3),
        ("SOY EL CONJUNTO DE PULSACIONES UNIDAS",         3, 2),
        ("HACIA",                                         1, 0),
        ("UN",                                            1, 0),
        ("MISMO",                                         1, 0),
        ("DESENLACE AISLADO",                             2, 3),
        ("O, UN ÚNICO ELEMENTO QUE,",                     2, 1),
        ("SUFRE,",                                        1, 1),
        ("SE ANULA…",                                     2, 3),
        ("MOLÉCULAS ENLAZADAS EN UN ORDEN",               3, 1),
        ("PREDETERMINADO.",                               2, 3),
        ("ORGANISMOS",                                    2, 0),
        ("CALCÁREOS",                                     2, 2),
        ("Y",                                             1, 0),
        ("SIGLOS",                                        1, 0),
        ("SUPERPONIÉNDOSE:",                              2, 1),
        ("BARRERA CORALINA,",                             2, 3),
        ("INTELIGENCIA",                                  2, 1),
        ("FRAG",                                          1, 0),
        ("MEN",                                           1, 0),
        ("TA",                                            1, 0),
        ("DA",                                            1, 2),
        ("EN MIL",                                        1, 0),
        ("CONOCIMIENTOS OPUESTOS.",                       2, 3),
        ("GEL",                                           2, 3),
        ("MATERIA CASI",                                  2, 0),
        ("PLÁSTICA",                                      1, 0),
        ("DE IRIDISCENTES PÁLPITOS.",                     3, 3),
        ("GOTEO",                                         1, 0),
        ("DE",                                            1, 0),
        ("TENTÁCULOS VENENOSOS.",                         2, 3),
        ("PARTE PRESCINDIBLE DEL PAISAJE",                3, 2),
        ("O… ¡TANTAS PROMETEDORAS POSIBILIDADES!",        3, 2),
        ("¡QUIÉN SABE!",                                  2, 2),
        ("SÓLO SOY UN SER HUMANO.",                       3, 3),
    ]

    // ── Nivel 2: versos (para capa media) ──
    static let versosPoema: [String] = [
        "ENTRE LAS ALGAS",
        "PULVERIZADAS Y EL RECHINAR, DESLIZAR, ENTRETEJER DE GUIJARROS",
        "ME DEFINO O, ¿NO SOY YO EL SOPLO DE VIENTO?",
        "SOY EL CONJUNTO DE PULSACIONES UNIDAS",
        "HACIA UN MISMO DESENLACE AISLADO",
        "O, UN ÚNICO ELEMENTO QUE,",
        "SUFRE, SE ANULA…",
        "MOLÉCULAS ENLAZADAS EN UN ORDEN PREDETERMINADO.",
        "ORGANISMOS CALCÁREOS",
        "Y SIGLOS SUPERPONIÉNDOSE: BARRERA CORALINA,",
        "INTELIGENCIA FRAGMENTADA",
        "EN MIL CONOCIMIENTOS OPUESTOS.",
        "GEL",
        "MATERIA CASI PLÁSTICA DE IRIDISCENTES PÁLPITOS.",
        "GOTEO DE TENTÁCULOS VENENOSOS.",
        "PARTE PRESCINDIBLE DEL PAISAJE",
        "O… ¡TANTAS PROMETEDORAS POSIBILIDADES!",
        "¡QUIÉN SABE!",
        "SÓLO SOY UN SER HUMANO.",
    ]

    // ── Nivel 3: poema completo ──
    static let poemaCompleto: String = versosPoema.joined(separator: "\n")

    // Disposición tipográfica exacta del PDF — línea por línea
    // (texto, sangría como fracción del ancho disponible)
    static let lineasPoema: [(texto: String, sangria: Double)] = [
        ("ENTRE LAS ALGAS",                                    0.00),
        ("PUL",                                                0.00),
        (" VE",                                                0.06),
        ("RI",                                                 0.00),
        (" ZADAS Y EL",                                        0.06),
        (" RECHINAR, DESLIZAR, ENTRETEJER DE GUIJARROS",       0.06),
        ("ME DEFINO",                                          0.00),
        (" O,",                                                0.06),
        (" ¿NO SOY YO EL SOPLO DE VIENTO?",                   0.06),
        ("SOY EL CONJUNTO DE PULSACIONES UNIDAS",              0.00),
        ("HACIA",                                              0.00),
        (" UN",                                                0.06),
        (" MISMO",                                             0.06),
        (" DESENLACE AISLADO",                                 0.06),
        ("O, UN ÚNICO ELEMENTO QUE,",                          0.00),
        ("SUFRE,",                                             0.00),
        (" SE ANULA…",                                         0.06),
        ("MOLÉCULAS ENLAZADAS EN UN ORDEN",                    0.00),
        (" PREDETERMINADO.",                                   0.06),
        ("ORGANISMOS",                                         0.00),
        (" CALCÁREOS",                                         0.06),
        ("Y",                                                  0.00),
        (" SIGLOS",                                            0.06),
        (" SUPERPONIÉNDOSE: BARRERA CORALINA,",                0.06),
        ("INTELIGENCIA",                                       0.00),
        ("FRAG",                                               0.00),
        (" MEN",                                               0.06),
        (" TA",                                                0.06),
        ("DA",                                                 0.00),
        ("EN MIL",                                             0.00),
        (" CONOCIMIENTOS OPUESTOS.",                           0.06),
        ("GEL",                                                0.00),
        ("MATERIA CASI",                                       0.00),
        (" PLÁSTICA",                                          0.06),
        (" DE IRIDISCENTES PÁLPITOS.",                         0.06),
        ("GOTEO",                                              0.00),
        (" DE",                                                0.06),
        (" TENTÁCULOS VENENOSOS.",                             0.06),
        ("PARTE PRESCINDIBLE DEL PAISAJE",                     0.00),
        ("O… ¡TANTAS PROMETEDORAS POSIBILIDADES!",             0.00),
        (" ¡QUIÉN SABE!",                                      0.06),
        (" SÓLO SOY UN SER HUMANO.",                           0.06),
    ]

    // ── Textura MP3 sincronizada ──
    // BPM del loop: ~103.4 → corchea = 60/103.36/2 ≈ 0.2902s
    // rate = duracionNotaBase / duracionNota  (proporcional)
    static let bpmNativoLoop: Double = 103.36

    @Published var bpmTextura: Double = 103.36 {
        didSet { actualizarRateTextura() }
    }
    @Published var texturaActiva: Bool = false {
        didSet { texturaActiva ? iniciarTextura() : detenerTextura() }
    }
    @Published var volumenTextura: Float = 0.7 {
        didSet { texturaPlayerNode?.volume = volumenTextura }
    }
    private var texturaEngine:     AVAudioEngine?
    private var texturaPlayerNode: AVAudioPlayerNode?
    private var texturaVarispeed:  AVAudioUnitVarispeed?
    var texturaBuffer:     AVAudioPCMBuffer?

    func cargarTextura() {
        guard let url = Bundle.main.url(forResource: "textura", withExtension: "mp3") else {
            print("textura.mp3 no encontrado en el Bundle"); return
        }
        do {
            let engine    = AVAudioEngine()
            let player    = AVAudioPlayerNode()
            let varispeed = AVAudioUnitVarispeed()
            engine.attach(player)
            engine.attach(varispeed)
            let audioFile  = try AVAudioFile(forReading: url)
            let format     = audioFile.processingFormat
            let frameCount = AVAudioFrameCount(audioFile.length)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                                frameCapacity: frameCount) else { return }
            try audioFile.read(into: buffer)
            engine.connect(player,    to: varispeed,            format: format)
            engine.connect(varispeed, to: engine.mainMixerNode, format: format)
            try engine.start()
            self.texturaEngine     = engine
            self.texturaPlayerNode = player
            self.texturaVarispeed  = varispeed
            self.texturaBuffer     = buffer
            player.volume          = volumenTextura
            print("textura.mp3 cargado ✓")
        } catch {
            print("Error cargando textura: \(error)")
        }
    }

    func iniciarTextura_pub() { iniciarTextura() }

    private func iniciarTextura() {
        guard let player = texturaPlayerNode,
              let buffer = texturaBuffer else { return }
        player.stop()
        player.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
        try? texturaEngine?.start()
        player.play()
        actualizarRateTextura()
    }

    private func detenerTextura() {
        texturaPlayerNode?.stop()
    }

    func actualizarRateTextura() {
        guard texturaActiva else { return }
        let rate = Float(bpmTextura / MotorSincronizado.bpmNativoLoop)
        texturaVarispeed?.rate = min(max(rate, 0.25), 4.0)
    }

        private var cicloALanzar: [VarianteMI] = []
    private var mapaPausas: [Int: Double] = [:]
    private var tareaActual: DispatchWorkItem?

    var alFinalizarCiclo: (() -> Void)?

    func cambiarColorAleatorio() {
        let colores: [Color] = [.blue, .purple, .green, .orange, .cyan, .indigo, .mint]
        DispatchQueue.main.async {
            self.colorFondoCiclo = colores.randomElement()?.opacity(0.12) ?? .blue.opacity(0.1)
        }
    }

    func iniciarCiclo(variantes: [VarianteMI]) {
        detener()
        cicloALanzar = variantes
        estaReproduciendo = true
        progresoGlobal = 0
        contadorNotasVerso = 0
        configurarAleatoriedad(total: variantes.count * 8)
        ejecutarPaso(0)
    }

    private func configurarAleatoriedad(total: Int) {
        mapaPausas.removeAll(); mapaAcentos.removeAll()
        if silenciosActivos && cantidadSilencios > 0 {
            var pos = Set<Int>()
            let n = min(Int(cantidadSilencios), total - 1)
            while pos.count < n { pos.insert(Int.random(in: 0..<total)) }
            pos.forEach { mapaPausas[$0] = Double.random(in: 0.1...segundosSilencioMax) }
        }
        if cantidadAcentos > 0 {
            let n = min(Int(cantidadAcentos), total)
            while mapaAcentos.count < n { mapaAcentos.insert(Int.random(in: 0..<total)) }
        }
    }

    private func ejecutarPaso(_ idx: Int) {
        let total = cicloALanzar.count * 8
        guard idx < total, estaReproduciendo else {
            DispatchQueue.main.async {
                self.detener()
                self.cambiarColorAleatorio()
                self.alFinalizarCiclo?()
            }
            return
        }

        let vIdx       = idx / 8
        let nIdx       = idx % 8
        let pausaExtra = mapaPausas[idx] ?? 0.0
        let acento     = mapaAcentos.contains(idx)

        DispatchQueue.main.async {
            self.varianteActual   = self.cicloALanzar[vIdx]
            self.indiceNotaActual = nIdx
            self.contadorCiclo    = vIdx + 1
            self.progresoGlobal   = idx + 1
            self.silencioActual   = pausaExtra
            // ── Visualizador danzante ──
            let v = self.cicloALanzar[vIdx]
            self.midiActual   = v.notas[nIdx]
            self.hileraActual = v.hilera
            self.timbreActivo = v.timbre
            self.bloqueNombre = v.nombre
            self.esAcento     = acento
            self.enSilencio   = pausaExtra > 0
            self.pulsoActivo  = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) {
                self.pulsoActivo = false
            }
            if self.poesiaActiva {
                // Nivel 2 — verso (sigue basado en notas)
                self.contadorNotasVerso += 1
                if self.contadorNotasVerso >= Int(self.notasPorVerso) {
                    self.contadorNotasVerso = 0
                    self.versoActual = MotorSincronizado.versosPoema[self.indiceVerso]
                    self.indiceVerso = (self.indiceVerso + 1) % MotorSincronizado.versosPoema.count
                }
                // Nivel 1 — unidades rítmicas: timer independiente (iniciado al activar poesía)
            }
        }

        let midi = cicloALanzar[vIdx].notas[nIdx]
        // Si aleatoriedad tímbrica activa, aplicar timbre del bloque
        if timbreAleatorio && nIdx == 0 {
            osc.timbreNormal = cicloALanzar[vIdx].timbre
        }
        osc.tocar(midi: midi, duracion: duracionNota, acento: acento)

        tareaActual = DispatchWorkItem { [weak self] in
            self?.ejecutarPaso(idx + 1)
        }
        DispatchQueue.global(qos: .userInteractive).asyncAfter(
            deadline: .now() + duracionNota + pausaExtra,
            execute: tareaActual!)
    }

    func detener() {
        tareaActual?.cancel()
        estaReproduciendo = false
        DispatchQueue.main.async {
            self.indiceNotaActual = -1
            self.contadorCiclo = 0
            self.progresoGlobal = 0
        }
    }

    func detenerTodo() {
        detener()
        detenerTextura()
        detenerRitmoPoema()
        DispatchQueue.main.async { self.texturaActiva = false }
    }

    // Ritmo natural del poema — timer independiente de las notas
    func iniciarRitmoPoema() {
        detenerRitmoPoema()
        indiceUnidad = 0
        avanzarUnidad()
    }

    private func avanzarUnidad() {
        guard poesiaActiva else { return }
        let u = MotorSincronizado.unidadesRitmicas[indiceUnidad]
        // Calcular duración total: duracion × base + pausa
        let pausas: [Double] = [0.0, 0.45, 1.1, 1.9]
        let durTotal = Double(u.duracion) * velocidadBase + pausas[u.pausa]
        DispatchQueue.main.async {
            self.palabraActual = u.texto
            NotificationCenter.default.post(name: .nuevaPalabraPoema, object: nil)
        }
        indiceUnidad = (indiceUnidad + 1) % MotorSincronizado.unidadesRitmicas.count
        let tarea = DispatchWorkItem { [weak self] in self?.avanzarUnidad() }
        tareaPoema = tarea
        DispatchQueue.main.asyncAfter(deadline: .now() + durTotal, execute: tarea)
    }

    func detenerRitmoPoema() {
        tareaPoema?.cancel()
        tareaPoema = nil
    }
}

// ─────────────────────────────────────────────────────────────
// MARK: 5. VISTA DE LOG / TRAYECTORIA
// ─────────────────────────────────────────────────────────────

struct LogView: View {
    let logs: [DecisionLog]

    var distHileras:     [Int: Int]    { Dictionary(grouping: logs, by: { $0.hilera }).mapValues { $0.count } }
    var distDiagonales:  [Int: Int]    { Dictionary(grouping: logs.filter { $0.diagonal != 0 }, by: { $0.diagonal }).mapValues { $0.count } }
    var distEstructuras: [String: Int] { Dictionary(grouping: logs, by: { $0.estructura }).mapValues { $0.count } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("TRAYECTORIA DEL CICLO").font(.headline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(logs) { log in
                        VStack(spacing: 2) {
                            Text("H\(log.hilera)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(colorH(log.hilera))
                            Text(log.estructura.replacingOccurrences(of: "P", with: ""))
                                .font(.system(size: 10))
                            if log.diagonal != 0 {
                                Text(LogicaMI.nombreDiagonal(log.diagonal))
                                    .font(.system(size: 9))
                                    .foregroundColor(.orange)
                            }
                        }
                        .padding(6)
                        .background(Color.secondary.opacity(0.08))
                        .cornerRadius(8)
                    }
                }
            }

            Divider()

            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hileras").font(.caption.bold())
                    ForEach([1,2,3], id: \.self) { h in
                        HStack(spacing: 4) {
                            Circle().fill(colorH(h)).frame(width: 8, height: 8)
                            Text("H\(h): \(distHileras[h, default: 0])")
                                .font(.system(size: 12, design: .monospaced))
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Diagonales").font(.caption.bold())
                    ForEach([1,-1,2,-2], id: \.self) { d in
                        Text("\(LogicaMI.nombreDiagonal(d)): \(distDiagonales[d, default: 0])")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.orange)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Estructuras").font(.caption.bold())
                    ForEach(distEstructuras.sorted(by: { $0.key < $1.key }), id: \.key) { k, v in
                        Text("\(k.replacingOccurrences(of: "P", with: "")): \(v)")
                            .font(.system(size: 10, design: .monospaced))
                    }
                }
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(12)
    }

    func colorH(_ h: Int) -> Color {
        switch h { case 1: return .red; case 2: return .gray; default: return .blue }
    }
}

// ─────────────────────────────────────────────────────────────
// MARK: 6. GENERADOR HTML
// ─────────────────────────────────────────────────────────────

struct HTMLGenerador {

    static func pagina(logs: [DecisionLog]) -> String {
        let fmt = DateFormatter()
        fmt.dateStyle = .medium; fmt.timeStyle = .short
        let fecha = fmt.string(from: Date())

        // Bloques del ciclo en HTML
        var bloques = ""
        for log in logs {
            let notas = log.notas.map { LogicaMI.formatear($0) }
            let nbIdx = LogicaMI.indicesNb(log.estructura)
            let primera = (0..<4).map { i -> String in
                let s = notas[i]
                return nbIdx.contains(i)
                    ? "<span style=\'color:#C0580A;font-weight:bold\'>\(s)</span>" : s
            }.joined(separator: " · ")
            let segunda = (4..<8).map { i -> String in
                let s = notas[i]
                return nbIdx.contains(i)
                    ? "<span style=\'color:#C0580A;font-weight:bold\'>\(s)</span>" : s
            }.joined(separator: " · ")
            let diag = log.diagonal != 0
                ? "<span class='diag'>\(LogicaMI.nombreDiagonal(log.diagonal))</span>" : ""
            let hColor = log.hilera == 1 ? "#e74c3c" : (log.hilera == 2 ? "#888" : "#3498db")
            bloques += """
            <div class='bloque'>
              <div class='bloque-header'>
                <span class='num'>\(log.bloque)</span>
                <span class='estructura'>\(log.estructura)</span>
                <span class='hilera' style='color:\(hColor)'>H\(log.hilera)</span>
                \(diag)
              </div>
              <div class='notas'>
                <span class='grupo'>\(primera)</span>
                <span class='sep'>|</span>
                <span class='grupo'>\(segunda)</span>
              </div>
            </div>
            """
        }

        // Distribuciones
        let distH = Dictionary(grouping: logs, by: { $0.hilera }).mapValues { $0.count }
        let distD = Dictionary(grouping: logs.filter { $0.diagonal != 0 }, by: { $0.diagonal }).mapValues { $0.count }
        let seq   = logs.map { "H\($0.hilera)" }.joined(separator: " → ")

        let statsH = [1,2,3].map {
            "<span style='color:\($0==1 ? "#e74c3c" : $0==2 ? "#888" : "#3498db")'>H\($0): \(distH[$0,default:0])</span>"
        }.joined(separator: " &nbsp; ")

        let statsD = [1,-1,2,-2].map {
            "<span>\(LogicaMI.nombreDiagonal($0)): \(distD[$0,default:0])</span>"
        }.joined(separator: " &nbsp; ")

        return """
        <!DOCTYPE html>
        <html lang="es">
        <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Sistema MI — Ciclo</title>
        <style>
          * { box-sizing: border-box; margin: 0; padding: 0; }
          body { font-family: -apple-system, sans-serif; background: #111; color: #eee;
                 padding: 20px; font-size: 15px; }
          h1 { font-size: 22px; color: #fff; margin-bottom: 4px; }
          .fecha { color: #888; font-size: 13px; margin-bottom: 24px; }
          h2 { font-size: 14px; text-transform: uppercase; letter-spacing: 1px;
               color: #aaa; margin: 20px 0 10px; border-bottom: 1px solid #333; padding-bottom: 6px; }
          .bloque { background: #1c1c1e; border-radius: 10px; padding: 12px 14px;
                    margin-bottom: 10px; }
          .bloque-header { display: flex; align-items: center; gap: 10px; margin-bottom: 6px; }
          .num { background: #333; border-radius: 50%; width: 24px; height: 24px;
                 display: flex; align-items: center; justify-content: center;
                 font-size: 12px; font-weight: bold; flex-shrink: 0; }
          .estructura { font-weight: bold; font-size: 15px; }
          .hilera { font-weight: bold; }
          .diag { color: #e67e22; font-size: 12px; }
          .notas { font-family: monospace; font-size: 14px; color: #ccc;
                   display: flex; gap: 10px; align-items: center; flex-wrap: wrap; }
          .grupo { color: #e8e8e8; }
          .sep { color: #555; }
          .stats { background: #1c1c1e; border-radius: 10px; padding: 12px 14px; }
          .stats p { margin-bottom: 6px; line-height: 1.7; }
          .seq { font-family: monospace; font-size: 13px; color: #aaa;
                 word-break: break-word; margin-top: 8px; }

          /* EXPLICACIÓN */
          .explicacion { background: #1c1c1e; border-radius: 10px; padding: 14px;
                         margin-bottom: 10px; }
          .explicacion h3 { font-size: 13px; color: #e67e22; margin-bottom: 6px; }
          .explicacion p, .explicacion li { font-size: 13px; color: #bbb; line-height: 1.6; }
          .explicacion ul { padding-left: 18px; }
          .tag { display: inline-block; background: #2c2c2e; border-radius: 4px;
                 padding: 1px 6px; font-family: monospace; font-size: 12px; color: #7ecfff; }
        </style>
        </head>
        <body>

        <h1>Sistema MI</h1>
        <div class="fecha">\(fecha)</div>

        <h2>Ciclo generado</h2>
        \(bloques)

        <h2>Trayectoria</h2>
        <div class="stats">
          <p>\(statsH)</p>
          <p style="color:#e67e22">\(statsD)</p>
          <div class="seq">\(seq)</div>
        </div>

        <h2>Sobre el sistema</h2>
        <style>
          .expl-entry { margin:6px 0; }
          .expl-term  { display:block; background:#1c1c1e; border:1px solid #333;
                        border-radius:8px; padding:10px 14px; font-size:14px;
                        font-weight:bold; color:#7ecfff; cursor:pointer;
                        list-style:none; }
          .expl-term::-webkit-details-marker { display:none; }
          .expl-entry[open] .expl-term { border-radius:8px 8px 0 0; color:#fff; }
          .expl-body  { padding:12px 14px; font-size:13px; color:#ccc;
                        line-height:1.65; background:#1c1c1e;
                        border:1px solid #333; border-top:none;
                        border-radius:0 0 8px 8px; margin-bottom:4px; }
          .expl-body p, .expl-body ul { margin:0 0 6px; }
          .expl-body li { margin-bottom:4px; }
        </style>

        <details class="expl-entry">
          <summary class="expl-term">Estructura del ciclo</summary>
          <div class="expl-body"><p>Cada ciclo contiene <strong>8 bloques</strong>, cada uno con una
          permutación distinta. Cada bloque combina dos patrones
          (<span class="tag">P5</span> y <span class="tag">P7</span>) produciendo
          <strong>8 notas con 8 pitch classes distintos</strong> (4 + 4).</p>
          <p>El ciclo es <strong>circular</strong>: no tiene punto de inicio fijo.
          Las 8 permutaciones se usan exactamente una vez cada una.</p></div>
        </details>

        <details class="expl-entry">
          <summary class="expl-term">Patrones P5 y P7</summary>
          <div class="expl-body"><ul>
            <li><span class="tag">P5</span> — tres cuartas justas (+5 st cada una)</li>
            <li><span class="tag">P7</span> — tres quintas justas (+7 st cada una)</li>
            <li>P5 + P7 = 12 st = octava (intervalos complementarios)</li>
            <li><strong>a</strong> = ascendente &nbsp; <strong>d</strong> = descendente</li>
          </ul></div>
        </details>

        <details class="expl-entry">
          <summary class="expl-term">Nb1 y Nb2 — las dos Notas Base</summary>
          <div class="expl-body">
          <p>Cada bloque tiene <strong>dos Notas Base</strong>:</p>
          <ul>
            <li><strong>Nb1</strong> — Nb del primer patrón. Determina la <em>hilera del bloque</em> (H1, H2 o H3).
            Es la primera nota si el patrón es ascendente, la última si es descendente.</li>
            <li><strong>Nb2</strong> — Nb del segundo patrón. Determina la <em>transición al bloque siguiente</em>.
            Es la que conecta con Nb1 del próximo bloque mediante una diagonal válida.</li>
          </ul>
          <p>Condición ±3: Nb1 y Nb2 están siempre a <strong>3 st de distancia horizontal</strong>
          — un botón adyacente en la misma diagonal. Permanecen en la misma hilera.</p>
          </div>
        </details>

        <details class="expl-entry">
          <summary class="expl-term">Regla de transición: Nb2 → Nb1 siguiente</summary>
          <div class="expl-body">
          <p>La <strong>Nb2 del bloque actual</strong> conecta con la <strong>Nb1 del bloque siguiente</strong>
          mediante una diagonal válida:</p>
          <ul>
            <li>Desde H1 (Nb2): Dad +1 st → H2, &nbsp; Dai −2 st → H2</li>
            <li>Desde H2 (Nb2): Dad +1 st → H3, &nbsp; Dai −2 st → H3,
              &nbsp; Ddi −1 st → H1, &nbsp; Ddd +2 st → H1</li>
            <li>Desde H3 (Nb2): Ddi −1 st → H2, &nbsp; Ddd +2 st → H2</li>
          </ul>
          <p>El ciclo es <strong>cerrado</strong>: Nb2 del último bloque conecta con Nb1 del primero.</p>
          </div>
        </details>

        <details class="expl-entry">
          <summary class="expl-term">Posiciones H1 / H2 / H3</summary>
          <div class="expl-body"><ul>
            <li><span class="tag" style="color:#e74c3c">H1</span> — diagonal inferior.
              Notas: C, Eb, Gb, A. Solo conecta con H2.</li>
            <li><span class="tag">H2</span> — pivote central.
              Notas: Db, E, G, Bb. Conecta con H1 y H3 (4 opciones de transición).</li>
            <li><span class="tag" style="color:#3498db">H3</span> — diagonal superior.
              Notas: D, F, Ab, B. Solo conecta con H2.</li>
          </ul>
          <p style="margin-top:8px">Las tres hileras son <strong>necesarias</strong>: sin una de ellas
          no hay suficientes enlaces para completar el ciclo.</p></div>
        </details>

        <details class="expl-entry">
          <summary class="expl-term">Los 8 enlaces — condición de completitud</summary>
          <div class="expl-body">
          <p>El sistema tiene exactamente <strong>8 enlaces posibles</strong> (hilera + diagonal)
          y el ciclo tiene exactamente <strong>8 transiciones</strong>:</p>
          <ul>
            <li style="color:#e74c3c">H1: Dad+1, Dai−2 &nbsp;(2 enlaces)</li>
            <li>H2: Dad+1, Dai−2, Ddi−1, Ddd+2 &nbsp;(4 enlaces)</li>
            <li style="color:#3498db">H3: Ddi−1, Ddd+2 &nbsp;(2 enlaces)</li>
          </ul>
          <p>Cada enlace se usa <strong>exactamente una vez</strong> por ciclo.
          El ciclo recorre exhaustivamente todo el espacio diagonal del sistema.</p>
          <p>Esto genera <strong>192 secuencias válidas</strong> = 24 ciclos distintos × 8 rotaciones.</p>
          </div>
        </details>

        <details class="expl-entry">
          <summary class="expl-term">Diagonales de transición</summary>
          <div class="expl-body"><ul>
            <li><span class="tag">Dad +1 st</span> — sube hilera, derecha (sube tono)</li>
            <li><span class="tag">Dai −2 st</span> — sube hilera, izquierda (baja tono)</li>
            <li><span class="tag">Ddd +2 st</span> — baja hilera, derecha (sube tono)</li>
            <li><span class="tag">Ddi −1 st</span> — baja hilera, izquierda (baja tono)</li>
          </ul>
          <p style="margin-top:8px">El nombre describe el movimiento <em>espacial</em> en el teclado,
          independiente del efecto tonal — planos conceptuales separados.</p></div>
        </details>

        <details class="expl-entry">
          <summary class="expl-term">Aleatoriedad — niveles y espacio de posibilidades</summary>
          <div class="expl-body"><ul>
            <li><strong>1. Secuencia de enlaces</strong> — 192 secuencias válidas (24 ciclos × 8 rotaciones).
              Cada enlace usado exactamente una vez.</li>
            <li><strong>2. Transposición</strong> — 4 pitch classes posibles para Nb1 del primer bloque
              (uno por hilera). El resto de la cadena queda determinado.</li>
            <li><strong>3. Octava</strong> — ~3 opciones de octava por enlace dentro del rango del instrumento.</li>
            <li><strong>4. Permutación interna</strong> — qué combinación a/d dentro del bloque
              (~6 de 8 permutaciones dan 8 pitch classes distintos).</li>
            <li><strong>5. Timbre por bloque</strong> — seno · triangular · cuadrada · sierra,
              sin repetición entre bloques consecutivos.</li>
          </ul>
          <p style="margin-top:8px">Total estimado: <strong>≈ 8,5 × 10¹²</strong> ciclos posibles.</p>
          <p style="margin-top:6px">Niveles 1–3: decisiones <strong>espaciales</strong> (topografía del teclado).
          Nivel 4: decisiones <strong>gestuales y tonales</strong>.
          Nivel 5: dimensión <strong>tímbrica</strong>.</p>
          <p style="margin-top:6px">Objetivo: entrenar la <strong>toma de decisión
          en tiempo real</strong> como base para la improvisación.</p></div>
        </details>

        <h2>Índice de conceptos</h2>
        <p style="font-size:12px;color:#888;margin-bottom:12px">Toca cualquier término para ver su definición.</p>
        <style>
          .idx-letra { font-size:11px; font-weight:bold; color:#2E75B6; letter-spacing:2px; margin:18px 0 6px; border-bottom:1px solid #333; padding-bottom:4px; }
          .idx-entry { margin:4px 0; }
          .idx-term  { display:inline-block; background:#1c1c1e; border:1px solid #333; border-radius:6px; padding:5px 12px; font-size:13px; color:#e67e22; cursor:pointer; list-style:none; }
          .idx-term::-webkit-details-marker { display:none; }
          .idx-entry[open] .idx-term { border-radius:6px 6px 0 0; }
          .idx-def   { padding:10px 14px; font-size:13px; color:#ddd; line-height:1.6; background:#1c1c1e; border:1px solid #333; border-top:none; border-radius:0 0 6px 6px; margin-bottom:2px; }
          .idx-refs  { margin-top:6px; font-size:11px; color:#888; font-style:italic; }
        </style>

        <div class="idx-letra">A</div>
        <details class="idx-entry">
          <summary class="idx-term">a (ascendente)</summary>
          <div class="idx-def">Sufijo que indica que un patrón sube tonalmente. En un patrón ascendente la Nb es la primera nota.<div class="idx-refs">→ Nb1, Nb2, P5, P7</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Aleatoriedad (5 niveles)</summary>
          <div class="idx-def">1. Secuencia de enlaces (192 válidas)<br>2. Transposición (4 pitch classes por hilera)<br>3. Octava (~3 opciones por enlace)<br>4. Permutación interna (~6 válidas por bloque)<br>5. Timbre por bloque<br><br>Total: ≈ 8,5 × 10¹² ciclos posibles.<div class="idx-refs">→ Enlace, Permutación, Timbre</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Anti-repetición de enlace</summary>
          <div class="idx-def">Cada enlace (hilera+diagonal) aparece exactamente UNA vez en el ciclo completo. Condición más fuerte que la no-repetición consecutiva: garantiza que el ciclo recorre exhaustivamente los 8 enlaces del sistema.<div class="idx-refs">→ Enlace, Ciclo</div></div>
        </details>

        <div class="idx-letra">B</div>
        <details class="idx-entry">
          <summary class="idx-term">Binomio P5-P7</summary>
          <div class="idx-def">Unión de P5 y P7 en un bloque bajo la condición ±3. Produce 8 notas con 8 pitch classes distintos. Nb1 y Nb2 están a 3 st de distancia horizontal (misma hilera).<div class="idx-refs">→ Nb1, Nb2, Condición ±3</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Bloque</summary>
          <div class="idx-def">Unidad del ciclo: una permutación (P5/P7, a/d) con sus 8 notas. Tiene Nb1 (determina hilera) y Nb2 (determina transición al siguiente). Las 8 permutaciones se usan exactamente una vez por ciclo.<div class="idx-refs">→ Nb1, Nb2, Permutación</div></div>
        </details>

        <div class="idx-letra">C</div>
        <details class="idx-entry">
          <summary class="idx-term">Ciclo</summary>
          <div class="idx-def">Secuencia circular de 8 bloques donde cada enlace (hilera+diagonal) aparece exactamente una vez. 192 secuencias válidas = 24 ciclos distintos × 8 rotaciones. El punto de inicio es aleatorio.<div class="idx-refs">→ Enlace, Bloque</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Condición ±3</summary>
          <div class="idx-def">Nb1 y Nb2 del mismo bloque están siempre a 3 st de distancia horizontal. Ambas permanecen en la misma hilera. Nb2 = Nb1 − 3 cuando P5 es el primer patrón; Nb2 = Nb1 + 3 cuando P7 es el primero.<div class="idx-refs">→ Nb1, Nb2, Hilera</div></div>
        </details>

        <div class="idx-letra">D</div>
        <details class="idx-entry">
          <summary class="idx-term">d (descendente)</summary>
          <div class="idx-def">Sufijo que indica que un patrón baja tonalmente. En un patrón descendente la Nb es la última nota (nota de llegada).<div class="idx-refs">→ Nb1, Nb2, P5, P7</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Dad</summary>
          <div class="idx-def">Diagonal ascendente derecha: +1 st. Sube de hilera, va a la derecha. Verificado: E(h1)→F(h2). Usado desde H1 y H2 (hacia H2 y H3 respectivamente).<div class="idx-refs">→ H1, H2, H3, Enlace</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Dai</summary>
          <div class="idx-def">Diagonal ascendente izquierda: −2 st. Sube de hilera, va a la izquierda. El pitch baja mientras la hilera sube — cruce entre planos. Verificado: E(h1)→D(h2).<div class="idx-refs">→ Planos conceptuales, H1, H2</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Ddd</summary>
          <div class="idx-def">Diagonal descendente derecha: +2 st. Baja de hilera, va a la derecha. El pitch sube mientras la hilera baja. Verificado: F(h2)→G(h1).<div class="idx-refs">→ H2, H3, Enlace</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Ddi</summary>
          <div class="idx-def">Diagonal descendente izquierda: −1 st. Baja de hilera, va a la izquierda. Verificado: F(h2)→E(h1).<div class="idx-refs">→ H2, H3, Enlace</div></div>
        </details>

        <div class="idx-letra">E</div>
        <details class="idx-entry">
          <summary class="idx-term">Enlace</summary>
          <div class="idx-def">Par (hilera_origen, diagonal) que define una transición entre bloques. El sistema tiene 8 enlaces posibles (H1:2, H2:4, H3:2). Cada enlace se usa exactamente una vez por ciclo → el ciclo es completo y exhaustivo.<div class="idx-refs">→ Anti-repetición, Ciclo</div></div>
        </details>

        <div class="idx-letra">H</div>
        <details class="idx-entry">
          <summary class="idx-term">H1</summary>
          <div class="idx-def">Bloque cuya Nb1 pertenece a {C, Eb, Gb, A}. Solo conecta hacia H2 (2 enlaces: Dad+1, Dai−2). Sus Nb2 apuntan siempre a H2.<div class="idx-refs">→ Nb1, Nb2, Enlace</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">H2</summary>
          <div class="idx-def">Bloque cuya Nb1 pertenece a {Db, E, G, Bb}. Pivote central con 4 enlaces: Dad+1 y Dai−2 hacia H3, Ddi−1 y Ddd+2 hacia H1. Único punto con 4 opciones de transición.<div class="idx-refs">→ Nb1, Enlace</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">H3</summary>
          <div class="idx-def">Bloque cuya Nb1 pertenece a {D, F, Ab, B}. Solo conecta hacia H2 (2 enlaces: Ddi−1, Ddd+2). Sus Nb2 apuntan siempre a H2.<div class="idx-refs">→ Nb1, Nb2, Enlace</div></div>
        </details>

        <div class="idx-letra">N</div>
        <details class="idx-entry">
          <summary class="idx-term">Nb1 (Nota Base 1)</summary>
          <div class="idx-def">Nb del primer patrón del bloque. Determina la hilera (H1, H2 o H3). Es la primera nota si el patrón es ascendente, la última si es descendente (notas 0–3).<div class="idx-refs">→ Nb2, Hilera, Bloque</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Nb2 (Nota Base 2)</summary>
          <div class="idx-def">Nb del segundo patrón del bloque. Determina la transición al bloque siguiente: Nb2(Bn) conecta con Nb1(Bn+1) mediante una diagonal válida. Es la primera nota si el patrón es ascendente, la última si es descendente (notas 4–7).<div class="idx-refs">→ Nb1, Enlace, Transición</div></div>
        </details>

        <div class="idx-letra">P</div>
        <details class="idx-entry">
          <summary class="idx-term">P5 (patrón de cuartas)</summary>
          <div class="idx-def">Cadena de 3 cuartas justas (+5 st). Ejemplo ascendente: C4→F4→Bb4→Eb5. Cuando P5 es el primer patrón: Nb2 = Nb1 − 3 st.<div class="idx-refs">→ Nb1, Nb2, Condición ±3</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">P7 (patrón de quintas)</summary>
          <div class="idx-def">Cadena de 3 quintas justas (+7 st). Ejemplo ascendente: C4→G4→D5→A5. Cuando P7 es el primer patrón: Nb2 = Nb1 + 3 st.<div class="idx-refs">→ Nb1, Nb2, Condición ±3</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Permutación</summary>
          <div class="idx-def">Una de las 8 combinaciones posibles: (P5 ó P7 primero) × (a ó d para cada patrón) = 8 permutaciones. Cada una se usa exactamente una vez por ciclo.<div class="idx-refs">→ Bloque, Ciclo</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Planos conceptuales</summary>
          <div class="idx-def">Motor-espacial (movimiento de la mano), Visual-topográfico (el teclado como diagrama) y Auditivo-tonal (alturas en st) son tres planos independientes. Mezclarlos genera confusión pedagógica. Ejemplo: Dai sube de hilera (espacial) pero baja 2 st (tonal).<div class="idx-refs">→ Dad, Dai, Ddd, Ddi</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Pitch class</summary>
          <div class="idx-def">Clase de altura independiente de la octava. Cada bloque produce exactamente 8 pitch classes distintos. Las 4 notas cromáticas restantes son C#/Db, D, G, G#/Ab (en el binomio desde C/Eb).<div class="idx-refs">→ Binomio P5-P7</div></div>
        </details>

        <div class="idx-letra">T</div>
        <details class="idx-entry">
          <summary class="idx-term">Timbre</summary>
          <div class="idx-def">Color sonoro por bloque. 4 formas de onda: seno, triangular, cuadrada, sierra. Sin repetición entre bloques consecutivos.<div class="idx-refs">→ Aleatoriedad</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Transición</summary>
          <div class="idx-def">Conexión entre bloques: Nb2(Bn) → Nb1(Bn+1) mediante un enlace (hilera, diagonal) válido. Cada uno de los 8 enlaces del sistema se usa exactamente una vez por ciclo.<div class="idx-refs">→ Nb2, Nb1, Enlace</div></div>
        </details>
        </body>
        </html>
        """
    }
}

struct WebViewer: View {
    let html: String
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            WebViewWrapper(html: html)
                .navigationTitle("Sistema MI")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Cerrar") { dismiss() }
                    }
                }
        }
    }
}

struct WebViewWrapper: UIViewRepresentable {
    let html: String
    func makeUIView(context: Context) -> WKWebView { WKWebView() }
    func updateUIView(_ wv: WKWebView, context: Context) {
        wv.loadHTMLString(html, baseURL: nil)
    }
}

// ─────────────────────────────────────────────────────────────
// MARK: 7. INTERFAZ PRINCIPAL
// ─────────────────────────────────────────────────────────────

struct ContentView: View {
    @StateObject private var motor = MotorSincronizado.shared
    @State private var listaBase: [VarianteMI] = []
    @State private var historialLogs: [DecisionLog] = []
    @State private var mostrarLog = false
    @State private var mostrandoWeb = false
    @State private var fileUrl: URL?
    @State private var mostrandoShare = false
    @State private var copiadoExitoso = false
    @State private var mostrandoVisualizador = false

    var body: some View {
        ScrollView {
            VStack(spacing: 25) {

                HStack {
                    Text("SISTEMA MI").font(.title.bold())
                    Spacer()
                    Text("\(motor.progresoGlobal) / 64")
                        .font(.system(.title3, design: .monospaced)).bold()
                        .padding(8)
                        .background(motor.colorFondoCiclo.opacity(0.3))
                        .cornerRadius(8)
                }

                bloqueActivoView

                controlesView

                HStack(spacing: 15) {
                    Button {
                        motor.cambiarColorAleatorio()
                        generarCiclo()
                    } label: {
                        VStack {
                            Image(systemName: "dice.fill")
                            Text("GENERAR")
                        }
                        .frame(maxWidth: .infinity).padding()
                        .background(.blue)
                        .foregroundColor(.white).cornerRadius(12)
                    }.disabled(motor.estaReproduciendo)

                    Button {
                        motor.estaReproduciendo
                            ? motor.detener()
                            : motor.iniciarCiclo(variantes: listaBase)
                    } label: {
                        VStack {
                            Image(systemName: motor.estaReproduciendo
                                  ? "stop.fill" : "play.fill")
                            Text(motor.estaReproduciendo ? "STOP" : "PLAY")
                        }
                        .frame(maxWidth: .infinity).padding()
                        .background(motor.estaReproduciendo ? .red : .green)
                        .foregroundColor(.white).cornerRadius(12)
                    }
                }


                Button {
                    mostrandoVisualizador = true
                } label: {
                    Label("Modo Visualizador", systemImage: "figure.dance")
                        .frame(maxWidth: .infinity).padding()
                        .background(LinearGradient(
                            colors: [Color(hue:0.77,saturation:0.8,brightness:0.7),
                                     Color(hue:0.62,saturation:0.9,brightness:0.9)],
                            startPoint: .leading, endPoint: .trailing))
                        .foregroundColor(.white).cornerRadius(12)
                }

                Button {
                    mostrarLog.toggle()
                } label: {
                    Label(mostrarLog ? "Ocultar trayectoria" : "Ver trayectoria",
                          systemImage: "chart.bar")
                        .frame(maxWidth: .infinity).padding()
                        .background(Color.indigo.opacity(0.8))
                        .foregroundColor(.white).cornerRadius(12)
                }

                if mostrarLog, !historialLogs.isEmpty {
                    LogView(logs: historialLogs)
                }

            }.padding()
        }
        .onAppear {
            motor.alFinalizarCiclo = {
                generarCiclo()
                motor.iniciarCiclo(variantes: listaBase)
            }
            generarCiclo()
        }
        .fullScreenCover(isPresented: $mostrandoVisualizador) {
            VisualizadorDanzaView(motor: motor, activo: $mostrandoVisualizador)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $mostrandoShare) {
            if let url = fileUrl { ShareSheet(activityItems: [url]) }
        }
        .sheet(isPresented: $mostrandoWeb) {
            WebViewer(html: HTMLGenerador.pagina(logs: historialLogs))
        }
    }

    // ── Subvistas (extraídas para aliviar la inferencia de tipos) ──

    @ViewBuilder
    var bloqueActivoView: some View {
        if let actual = motor.varianteActual {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    colorearNombre(actual.nombre).font(.title3).bold()
                    Spacer()
                    Text("BLOQUE \(motor.contadorCiclo) / 8").bold()
                }
                HStack(spacing: 8) {
                    Text("H\(actual.hilera)").font(.headline)
                    Circle().fill(colorH(actual.hilera)).frame(width: 14, height: 14)
                    if actual.diagonal != 0 {
                        Text(LogicaMI.nombreDiagonal(actual.diagonal))
                            .font(.caption).foregroundColor(.orange)
                    }
                }
            }
            .padding()
            .background(motor.colorFondoCiclo)
            .cornerRadius(12)

            let nbIdx = LogicaMI.indicesNb(actual.nombre)
            let reproduciendo = motor.estaReproduciendo
            let hilera = actual.hilera
            VStack(spacing: 15) {
                HStack(spacing: 5) {
                    ForEach(0..<4) { i in
                        let idxG = (motor.contadorCiclo - 1) * 8 + i
                        NotaCelda(
                            nota: LogicaMI.formatear(actual.notas[i]),
                            activo: motor.indiceNotaActual == i,
                            color: colorDireccion(actual.nombre, bloque: 1),
                            acentuada: motor.mapaAcentos.contains(idxG),
                            esNb: nbIdx.contains(i))
                    }
                }
                Divider().background(colorH(hilera))
                HStack(spacing: 5) {
                    ForEach(4..<8) { i in
                        let idxG = (motor.contadorCiclo - 1) * 8 + i
                        NotaCelda(
                            nota: LogicaMI.formatear(actual.notas[i]),
                            activo: motor.indiceNotaActual == i,
                            color: colorDireccion(actual.nombre, bloque: 2),
                            acentuada: motor.mapaAcentos.contains(idxG),
                            esNb: nbIdx.contains(i))
                    }
                }
            }
            .padding()
            .background(Color.black.opacity(0.03))
            .cornerRadius(15)
            .overlay(
                RoundedRectangle(cornerRadius: 15)
                    .stroke(reproduciendo ? colorH(hilera) : .orange, lineWidth: 6))
        }
    }

    @ViewBuilder
    var controlesView: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Acentos Aleatorios: \(Int(motor.cantidadAcentos))").font(.headline)
                Slider(value: $motor.cantidadAcentos, in: 0...40, step: 1)
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Poesía fractal").font(.headline)
                    Spacer()
                    Toggle("", isOn: $motor.poesiaActiva).labelsHidden()
                }
                if motor.poesiaActiva {
                    HStack(spacing: 6) {
                        Text("Vel.").font(.caption2).foregroundColor(.white.opacity(0.7))
                            .frame(width: 28)
                        Slider(value: $motor.velocidadBase, in: 0.3...2.0, step: 0.1)
                        Text(String(format: "%.1f", motor.velocidadBase) + "s")
                            .font(.system(size: 11, design: .monospaced)).foregroundColor(.orange)
                            .frame(width: 32)
                    }
                    HStack(spacing: 6) {
                        Text("Verso").font(.caption2).foregroundColor(.white.opacity(0.5))
                            .frame(width: 28)
                        Slider(value: $motor.notasPorVerso, in: 4...64, step: 4)
                        Text("\(Int(motor.notasPorVerso))")
                            .font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
                            .frame(width: 20)
                    }
                    Text("ritmo natural de lectura · pausa corta=0.45s · verso=1.1s · estrofa=1.9s")
                        .font(.caption2).foregroundColor(.secondary.opacity(0.7))
                }
            }
            Divider()
            timbreView
            Divider()
            silenciosView
            Divider()
            texturaView
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Tempo notas").font(.caption.bold())
                    Spacer()
                    Text("\(Int(motor.bpmNotas)) BPM")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(.orange)
                }
                Slider(value: $motor.bpmNotas, in: 40...480, step: 1)
                Text("corchea = \(motor.duracionNota, specifier: "%.3f")s")
                    .font(.caption2).foregroundColor(.secondary)
            }
            HStack(spacing: 10) {
                Button("GUARDAR TXT") { exportarTodo() }
                    .frame(maxWidth: .infinity).padding()
                    .background(Color.purple).foregroundColor(.white).cornerRadius(12)
                Button("VER EXPLICACIÓN") { copiarResumen() }
                    .frame(maxWidth: .infinity).padding()
                    .background(copiadoExitoso ? .green : .blue)
                    .foregroundColor(.white).cornerRadius(12)
            }
            Button("EXPORTAR CODE (.swift)") { exportarCodigo() }
                .frame(maxWidth: .infinity).padding()
                .background(Color.teal).foregroundColor(.white).cornerRadius(12)
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(12)
    }

    @ViewBuilder
    var timbreView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Timbre").font(.headline)
                Spacer()
                Toggle("", isOn: $motor.timbreAleatorio).labelsHidden()
                Text("aleatorio por bloque").font(.caption).foregroundColor(.secondary)
            }
            if motor.timbreAleatorio {
                Text("Cada bloque usará un timbre distinto al anterior")
                    .font(.caption2).foregroundColor(.secondary).padding(.vertical, 2)
            } else {
                HStack {
                    Text("Normal").font(.caption).foregroundColor(.secondary)
                        .frame(width: 55, alignment: .leading)
                    Picker("", selection: $motor.timbreNormal) {
                        ForEach(TipoTimbre.allCases) { t in Text(t.nombre).tag(t) }
                    }.pickerStyle(.segmented)
                }
                HStack {
                    Text("Acento").font(.caption).foregroundColor(.orange)
                        .frame(width: 55, alignment: .leading)
                    Picker("", selection: $motor.timbreAcento) {
                        ForEach(TipoTimbre.allCases) { t in Text(t.nombre).tag(t) }
                    }.pickerStyle(.segmented)
                }
            }
        }
    }

    @ViewBuilder
    var silenciosView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Silencios Intercalados", isOn: $motor.silenciosActivos).font(.headline)
            if motor.silenciosActivos {
                Text("Cantidad: \(Int(motor.cantidadSilencios))").font(.caption.bold())
                Slider(value: $motor.cantidadSilencios, in: 0...40, step: 1)
                Text("Pausa Máx: \(motor.segundosSilencioMax, specifier: "%.2f")s").font(.caption.bold())
                Slider(value: $motor.segundosSilencioMax, in: 0.1...3.0, step: 0.1)
            }
        }
    }

    @ViewBuilder
    var texturaView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Textura").font(.headline)
                Spacer()
                Toggle("", isOn: $motor.texturaActiva)
                    .labelsHidden()
                    .onChange(of: motor.texturaActiva) { activa in
                        if activa && motor.texturaBuffer == nil {
                            motor.cargarTextura()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                motor.iniciarTextura_pub()
                            }
                        }
                    }
            }
            if motor.texturaActiva {
                HStack(spacing: 6) {
                    Text("Vol").font(.caption).foregroundColor(.secondary).frame(width: 28)
                    Slider(value: $motor.volumenTextura, in: 0...1, step: 0.01)
                    Text(String(format: "%.2f", motor.volumenTextura))
                        .font(.system(size: 11, design: .monospaced)).frame(width: 35)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("BPM textura").font(.caption.bold())
                        Spacer()
                        Text("\(Int(motor.bpmTextura)) BPM")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundColor(.cyan)
                        Button("= notas") { motor.bpmTextura = motor.bpmNotas / 2.0 }
                            .font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.cyan.opacity(0.2))
                            .foregroundColor(.cyan).cornerRadius(4)
                    }
                    Slider(value: $motor.bpmTextura, in: 40...240, step: 1)
                    Text("nativo: 103 BPM · rate: \(String(format: "%.2f", motor.bpmTextura / 103.36))×")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    var poesiaView: some View {
        if motor.poesiaActiva {
            VStack(spacing: 6) {
                Text(motor.palabraActual.isEmpty ? "·" : motor.palabraActual)
                    .font(.system(size: 28, weight: .bold, design: .serif))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .animation(.easeInOut(duration: 0.18), value: motor.palabraActual)
                    .id(motor.palabraActual)
                    .transition(.opacity)
                HStack(spacing: 8) {
                    Text("Vel.").font(.caption2).foregroundColor(.secondary)
                    Slider(value: $motor.velocidadBase, in: 0.3...2.0, step: 0.1)
                        .frame(maxWidth: 140)
                    Text(String(format: "%.1fs", motor.velocidadBase))
                        .font(.caption2).foregroundColor(.orange)
                }
            }
            .padding(.vertical, 8).padding(.horizontal, 12)
            .background(Color.black.opacity(0.35))
            .cornerRadius(12)
        }
    }

    // ── Helpers ──

    func generarCiclo() {
        let (variantes, logs) = LogicaMI.generarCiclo()
        listaBase     = variantes
        historialLogs = logs
        motor.varianteActual = variantes.first
    }

    func colorH(_ h: Int) -> Color {
        switch h { case 1: return .red; case 2: return .gray; default: return .blue }
    }

    func colorDireccion(_ nombre: String, bloque: Int) -> Color {
        let partes = nombre.components(separatedBy: "-")
        guard partes.count >= bloque else { return .primary }
        return partes[bloque - 1].hasSuffix("a") ? .green : .red
    }

    func colorearNombre(_ nombre: String) -> Text {
        var t = Text("")
        for (idx, parte) in nombre.components(separatedBy: "-").enumerated() {
            for ch in parte {
                let s = String(ch)
                let c: Color = (s == "7" || s == "d") ? .red
                             : (s == "5" || s == "a") ? .green : .primary
                t = t + Text(s).foregroundColor(c)
            }
            if idx == 0 { t = t + Text("-").foregroundColor(.orange) }
        }
        return t
    }

    func copiarResumen() {
        mostrandoWeb = true
    }

    func exportarTodo() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Sesion_MI_\(Int(Date().timeIntervalSince1970)).txt")

        let fmt = DateFormatter()
        fmt.dateStyle = .medium; fmt.timeStyle = .short
        let sep40 = String(repeating: "─", count: 40)
        var con = "SISTEMA MI — SESIÓN DE TRABAJO\n"
        con += "\(fmt.string(from: Date()))\n"
        con += sep40 + "\n\n"

        // ── Ciclo generado ──
        con += "CICLO GENERADO\n\n"
        for log in historialLogs {
            let nbIdx = LogicaMI.indicesNb(log.estructura)
            let notasStr = log.notas.enumerated().map { i, n in
                let s = LogicaMI.formatear(n)
                return nbIdx.contains(i) ? "*\(s)*" : s
            }.joined(separator: " ")
            let diag = log.diagonal != 0 ? " [\(LogicaMI.nombreDiagonal(log.diagonal))]" : ""
            con += "  \(log.bloque). \(log.estructura) [H\(log.hilera)]\(diag)\n"
            con += "     \(notasStr)\n"
        }

        // ── Trayectoria ──
        con += "\n" + sep40 + "\n"
        con += "TRAYECTORIA\n\n"

        let distH = Dictionary(grouping: historialLogs, by: { $0.hilera }).mapValues { $0.count }
        con += "  Hileras:\n"
        for h in [1,2,3] { con += "    H\(h): \(distH[h, default: 0])\n" }

        let distD = Dictionary(
            grouping: historialLogs.filter { $0.diagonal != 0 },
            by: { $0.diagonal }).mapValues { $0.count }
        con += "  Diagonales:\n"
        for d in [1,-1,2,-2] {
            con += "    \(LogicaMI.nombreDiagonal(d)): \(distD[d, default: 0])\n"
        }

        let distE = Dictionary(grouping: historialLogs, by: { $0.estructura }).mapValues { $0.count }
        con += "  Estructuras:\n"
        for (k,v) in distE.sorted(by: { $0.key < $1.key }) {
            con += "    \(k): \(v)\n"
        }

        let seq = historialLogs.map { "H\($0.hilera)" }.joined(separator: " → ")
        con += "\n  Secuencia: \(seq)\n"

        // ── Explicación del sistema ──
        con += "\n" + sep40 + "\n"
        con += "SOBRE EL SISTEMA\n\n"

        con += "Estructura del ciclo\n"
        con += "  Cada ciclo contiene 8 bloques. Cada bloque combina dos patrones\n"
        con += "  (P5 y P7) produciendo 8 notas distintas (4 + 4).\n\n"

        con += "Patrones P5 y P7\n"
        con += "  P5 — tres cuartas justas (+5 st cada una)\n"
        con += "  P7 — tres quintas justas (+7 st cada una)\n"
        con += "  P5 + P7 = 12 st = octava (intervalos complementarios)\n"
        con += "  a = ascendente   d = descendente\n\n"

        con += "Condición ±3 (Nota Base)\n"
        con += "  Las Notas Base (Nb) de P5 y P7 dentro del mismo bloque están\n"
        con += "  siempre a 3 st de distancia horizontal — un botón adyacente en\n"
        con += "  la misma diagonal. Intervalo disjunto, no conjunto.\n"
        con += "  Nb = primera nota si ascendente, última nota si descendente.\n\n"

        con += "Posiciones H1 / H2 / H3\n"
        con += "  H1 — diagonal inferior (zona baja del teclado, 2 opciones)\n"
        con += "  H2 — pivote central (4 opciones de transición)\n"
        con += "  H3 — diagonal superior (zona alta del teclado, 2 opciones)\n"
        con += "  H1 y H3 solo conectan con H2. Nunca H1 ↔ H3 directamente.\n\n"

        con += "Diagonales de transición\n"
        con += "  Dad +1 st — sube hilera, derecha (sube tono)\n"
        con += "  Dai −2 st — sube hilera, izquierda (baja tono)\n"
        con += "  Ddd +2 st — baja hilera, derecha (sube tono)\n"
        con += "  Ddi −1 st — baja hilera, izquierda (baja tono)\n"
        con += "  (a/d = dirección de hilera, independiente del efecto tonal)\n"
        con += "   no dirección tonal — planos independientes)\n\n"

        con += "Niveles de aleatoriedad\n"
        con += "  1. Orden de los 8 bloques del ciclo (8! = 40.320 permutaciones)\n"
        con += "  2. Transición diagonal entre bloques:\n"
        con += "       H1: Dad +1 st  ó  Dai −2 st  [2 opciones → H2]\n"
        con += "       H2: Dad +1 st  ó  Dai −2 st  → H3  [4 opciones total]\n"
        con += "           Ddd +2 st  ó  Ddi −1 st  → H1\n"
        con += "       H3: Ddd +2 st  ó  Ddi −1 st  [2 opciones → H2]\n"
        con += "  3. Condición anti-repetición: ningún enlace consecutivo igual\n"
        con += "       Enlace = (hilera_origen, diagonal)\n"
        con += "       H1/H3 pasan de 2 a 1 opción libre si hay enlace previo\n"
        con += "       H2 pasa de 4 a 3 opciones libres si hay enlace previo\n"
        con += "  4. Patrón de inicio dentro del bloque (P5 o P7 primero)\n"
        con += "  5. Orientación de la condición ±3\n"
        con += "  6. Combinaciones a/d (P5a/P5d × P7a/P7d)\n"
        con += "  7. Timbre por bloque (opcional): seno, triangular, cuadrada, sierra\n"
        con += "       Sin repetición tímbrica entre bloques consecutivos\n"
        con += "  Niveles 1-3: decisiones espaciales (dónde estás en el teclado)\n"
        con += "  Niveles 4-6: decisiones gestuales y tonales\n"
        con += "  Nivel 7:     dimensión tímbrica (color sonoro)\n\n"

        con += "Objetivo pedagógico\n"
        con += "  Entrenar la toma de decisión en tiempo real (TR) bajo\n"
        con += "  restricciones topográficas — base para la improvisación.\n"
        con += "  Las restricciones son geométricas, no tonales: el alumno\n"
        con += "  decide 'a qué posición me muevo', no 'qué nota suena bien'.\n"

        try? con.write(to: url, atomically: true, encoding: .utf8)
        fileUrl = url; mostrandoShare = true
    }

    func exportarCodigo() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(CodigoFuenteRepo.nombreArchivo)
        try? CodigoFuenteRepo.textoCompleto.write(to: url, atomically: true, encoding: .utf8)
        fileUrl = url; mostrandoShare = true
    }
}

// ─────────────────────────────────────────────────────────────
// MARK: 7. COMPONENTES
// ─────────────────────────────────────────────────────────────

struct NotaCelda: View {
    let nota: String; let activo: Bool; let color: Color
    let acentuada: Bool; let esNb: Bool

    private let naranja = Color(red: 0.75, green: 0.35, blue: 0.04)  // #C0580A

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Text(nota)
                .font(.system(size: activo ? 18 : 14,
                              weight: acentuada ? .heavy : .bold,
                              design: .monospaced))
                .foregroundColor(
                    activo ? .white :
                    esNb    ? naranja :
                    acentuada ? color.opacity(0.8) : color)
                .frame(maxWidth: .infinity).frame(height: 40)
                .background(activo ? (esNb ? naranja : color) :
                             acentuada ? color.opacity(0.1) : Color.clear)
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(esNb && !activo ? naranja.opacity(0.6) :
                                acentuada ? Color.white.opacity(0.6) : Color.clear,
                                lineWidth: esNb || acentuada ? 2 : 0))
                .scaleEffect(acentuada && activo ? 1.15 : 1.0)
            // Punto marcador Nb
            if esNb && !activo {
                Circle()
                    .fill(naranja)
                    .frame(width: 6, height: 6)
                    .padding(3)
            }
        }
    }
}

extension Notification.Name {
    static let nuevaPalabraPoema = Notification.Name("nuevaPalabraPoema")
}

struct ShareSheet: UIViewControllerRepresentable {
    var activityItems: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }
    func updateUIViewController(_ ui: UIActivityViewController, context: Context) {}
}

// ─────────────────────────────────────────────────────────────
// ─────────────────────────────────────────────────────────────
// ─────────────────────────────────────────────────────────────
// ─────────────────────────────────────────────────────────────
// MARK: 8. VISUALIZADOR DANZANTE
// ─────────────────────────────────────────────────────────────

// ── Tipos de criatura ──
enum TipoCriatura: CaseIterable {
    case gota       // círculo que se aplasta y estira
    case gusano     // cadena de círculos en serpenteo
    case estrellita // gota con pinchos blandos
    case globo      // gota grande con reflejos
}

// ── Un segmento del gusano ──
struct Segmento {
    var x: CGFloat; var y: CGFloat
}

// ── Criatura ──
struct Criatura: Identifiable {
    let id         = UUID()
    var tipo:      TipoCriatura
    var x:         CGFloat        // posición del centro / cabeza
    var y:         CGFloat
    var vx:        CGFloat = 0
    var vy:        CGFloat = 0
    var rot:       Double  = 0
    var vrot:      Double  = 0
    var sx:        CGFloat = 1    // squish X
    var sy:        CGFloat = 1    // squish Y
    var radio:     CGFloat        // tamaño base
    var color:     Color
    var opacidad:  Double  = 0.9
    var fase:      Double  = 0    // fase de animación individual
    var segmentos: [Segmento] = [] // para gusano
}

// ── Paleta alegre ──
let paletaViva: [Color] = [
    Color(hue: 0.07,  saturation: 1.0, brightness: 1.0),
    Color(hue: 0.14,  saturation: 1.0, brightness: 1.0),
    Color(hue: 0.33,  saturation: 0.9, brightness: 0.95),
    Color(hue: 0.54,  saturation: 0.9, brightness: 1.0),
    Color(hue: 0.85,  saturation: 0.9, brightness: 1.0),
    Color(hue: 0.95,  saturation: 1.0, brightness: 1.0),
    Color(hue: 0.72,  saturation: 0.8, brightness: 1.0),
    Color(hue: 0.47,  saturation: 0.9, brightness: 1.0),
]

// ── Path: gota que se deforma ──
// cx,cy = 0 (se posicionará con .position)
func pathGota(radio: CGFloat, sx: CGFloat, sy: CGFloat,
              pinchosN: Int, pinchoAltura: CGFloat, fase: Double) -> Path {
    let n = 32
    var pts: [CGPoint] = []
    for k in 0..<n {
        let a    = (Double(k) / Double(n)) * 2 * .pi
        var r    = radio
        // Ondulación viva suave
        r += radio * 0.18 * CGFloat(sin(fase * 2.1 + Double(k) * 2.3))
        // Pinchos blandos opcionales
        if pinchosN > 0 {
            let ciclo = Double(k % (n / pinchosN))
            let t     = ciclo / Double(n / pinchosN)
            let pinch = pinchoAltura * CGFloat(sin(t * .pi))
            r += pinch
        }
        pts.append(CGPoint(x: r * sx * CGFloat(cos(a)),
                           y: r * sy * CGFloat(sin(a))))
    }
    // Suavizar con catmull-rom simplificado
    var path = Path()
    let c = pts.count
    for i in 0..<c {
        let p0 = pts[(i + c - 1) % c]
        let p1 = pts[i]
        let p2 = pts[(i + 1) % c]
        let p3 = pts[(i + 2) % c]
        if i == 0 { path.move(to: p1) }
        let cp1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6,
                          y: p1.y + (p2.y - p0.y) / 6)
        let cp2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6,
                          y: p2.y - (p3.y - p1.y) / 6)
        path.addCurve(to: p2, control1: cp1, control2: cp2)
    }
    path.closeSubpath()
    return path
}

struct VisualizadorDanzaView: View {
    @ObservedObject var motor: MotorSincronizado
    @Binding var activo: Bool

    @State private var criaturas:   [Criatura] = []
    @State private var timer:       Timer?     = nil
    @State private var flashOp:     Double     = 0
    @State private var notaLabel:   String     = ""
    @State private var notaOp:      Double     = 0
    @State private var notaColor:   Color      = .white
    @State private var ancho:       CGFloat    = 390
    @State private var alto:        CGFloat    = 844
    // Posición base (destino de cada salto)
    @State private var offsetPalabraX: CGFloat = 0
    @State private var offsetPalabraY: CGFloat = 0
    @State private var offsetVersoX:   CGFloat = 0
    @State private var offsetVersoY:   CGFloat = 0
    // Deriva continua sobre la posición base
    @State private var derivaX: CGFloat = 0
    @State private var derivaY: CGFloat = 0
    @State private var floatTimer:  Timer? = nil
    @State private var derivaTimer: Timer? = nil
    // zona central donde viven las criaturas (0.55 del tamaño)
    var zonaR: CGFloat { min(ancho, alto) * 0.27 }
    var cx: CGFloat { ancho / 2 }
    var cy: CGFloat { alto  / 2 }

    func fondoH(_ h: Int) -> Color {
        switch h {
        case 1:  return Color(hue: 0.96, saturation: 0.50, brightness: 0.13)
        case 2:  return Color(hue: 0.60, saturation: 0.40, brightness: 0.12)
        default: return Color(hue: 0.73, saturation: 0.50, brightness: 0.13)
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {

                // ── Fondo de color según hilera ──
                fondoH(motor.hileraActual).ignoresSafeArea()
                    .animation(.easeInOut(duration: 0.7), value: motor.hileraActual)

                // Flash acento
                Color.white.opacity(flashOp).ignoresSafeArea()

                // ── Criaturas (periféricas, no sobre el texto) ──
                ForEach(criaturas) { c in
                    criaturaView(c)
                }

                // ════════════════════════════════════════
                // ZONA CENTRAL — POESÍA FRACTAL
                // Tres capas siempre visibles simultáneamente,
                // cada una con su propio color y tamaño.
                // El lector puede enfocar cualquier nivel.
                // ════════════════════════════════════════
                if motor.poesiaActiva {
                    // ══════════════════════════════════════════════════
                    // CAPA 3 — FONDO: Poema completo, tipografía PDF
                    // Escala automáticamente para llenar la pantalla.
                    // ══════════════════════════════════════════════════
                    let fondoAncho  = geo.size.width * 0.88
                    let tituloAltura: CGFloat = geo.size.height * 0.07
                    let fondoPad    = geo.size.height * 0.08 + tituloAltura
                    let fondoAltura = geo.size.height - fondoPad - geo.size.height * 0.05
                    let nLineas     = CGFloat(MotorSincronizado.lineasPoema.count)
                    // Tamaño máximo por altura (llenar pantalla verticalmente)
                    let tamPorAltura = fondoAltura / (nLineas * 1.62)
                    // Tamaño máximo por anchura (línea más larga sin cortar)
                    // Línea más larga: "RECHINAR, DESLIZAR, ENTRETEJER DE GUIJARROS" (43 chars)
                    // + sangría 6% → ancho efectivo = fondoAncho * 0.94
                    // GillSans mayúsculas ≈ 0.54× fontSize de promedio
                    let tamPorAncho  = fondoAncho * 0.94 / (43.0 * 0.54)
                    let tamFondo     = max(min(tamPorAltura, tamPorAncho), 8.0)
                    let colorFondo  = Color(hue: 0.11, saturation: 0.3, brightness: 1.0)

                    // ── TÍTULO ──
                    Text("ALGAS, CORALES y MEDUSAS")
                        .font(.custom("Optima", size: min(tamFondo * 1.4, geo.size.width / 18, 26)))
                        .foregroundColor(colorFondo.opacity(0.55))
                        .tracking(3.5)
                        .frame(width: fondoAncho, alignment: .leading)
                        .position(x: geo.size.width / 2,
                                  y: geo.size.height * 0.06)
                        .allowsHitTesting(false)

                    VStack(alignment: .leading, spacing: tamFondo * 0.62) {
                        ForEach(Array(MotorSincronizado.lineasPoema.enumerated()), id: \.offset) { _, linea in
                            HStack(spacing: 0) {
                                Text(linea.texto)
                                    .font(.custom("GillSans",
                                                   size: tamFondo))
                                    .foregroundColor(colorFondo.opacity(0.68))
                                    .tracking(0.6)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.leading, CGFloat(linea.sangria) * fondoAncho)
                                Spacer()
                            }
                        }
                    }
                    .frame(width: fondoAncho,
                           height: fondoAltura,
                           alignment: .topLeading)
                    .position(x: geo.size.width / 2,
                              y: fondoPad + fondoAltura / 2)
                    .allowsHitTesting(false)

                    // ══════════════════════════════════════════════════
                    // CAPA 2 — VERSO: zona superior (1/3 superior)
                    // Se mueve libremente dentro de su zona exclusiva.
                    // ══════════════════════════════════════════════════
                    // Centro base del verso: tercio superior de pantalla
                    let versoCX = geo.size.width / 2
                    let versoCY = geo.size.height * 0.28
                    Text(motor.versoActual.isEmpty ? " " : motor.versoActual)
                        .font(.custom("Optima",
                                      size: min(geo.size.width / 20, 24)))
                        .foregroundColor(Color(hue: 0.52, saturation: 0.45, brightness: 1.0))
                        .tracking(2.0)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .shadow(color: Color(hue: 0.52, saturation: 0.8, brightness: 0.6).opacity(0.6),
                                radius: 12, x: 0, y: 0)
                        .frame(width: geo.size.width * 0.80)
                        .position(x: versoCX + offsetVersoX,
                                  y: versoCY + offsetVersoY)
                        .animation(.easeInOut(duration: 0.45), value: motor.versoActual)
                        .animation(.easeInOut(duration: 5.0), value: offsetVersoX)
                        .animation(.easeInOut(duration: 5.0), value: offsetVersoY)
                        .id("v" + motor.versoActual)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(x: 0, y: 12)),
                            removal:   .opacity.combined(with: .offset(x: 0, y: -12))))

                    // ══════════════════════════════════════════════════
                    // CAPA 1 — PALABRA: posición aleatoria en cada cambio
                    // Zona: franja central amplia (20%–80% ancho, 35%–80% alto)
                    // para no tapar el comienzo del poema ni el HUD.
                    // ══════════════════════════════════════════════════
                    let textoActual = motor.palabraActual.isEmpty ? " " : motor.palabraActual
                    let frameAncho  = geo.size.width * 0.82
                    let tamDeseado  = min(geo.size.width / 7, 58.0)
                    // Palabras del grupo: se muestran apiladas verticalmente
                    // Tamaño = min(deseado, lo que cabe la palabra más larga)
                    let palabras    = textoActual.components(separatedBy: " ").filter { !$0.isEmpty }
                    let masLarga    = palabras.map { $0.count }.max() ?? 1
                    // Baskerville mayúsculas ≈ 0.60 × fontSize
                    let tamStack    = min(tamDeseado, frameAncho / (CGFloat(masLarga) * 0.60))

                    VStack(spacing: tamStack * 0.08) {
                        ForEach(Array(palabras.enumerated()), id: \.offset) { _, pal in
                            Text(pal)
                                .font(.custom("Baskerville", size: tamStack))
                                .foregroundColor(.white.opacity(0.93))
                                .shadow(color: .white.opacity(0.28), radius: 22, x: 0, y: 0)
                                .tracking(min(2.5, tamStack * 0.04))
                                .fixedSize()
                        }
                    }
                    .frame(width: frameAncho)
                    .position(x: offsetPalabraX + derivaX,
                              y: offsetPalabraY + derivaY)
                    .animation(.easeInOut(duration: 0.28), value: motor.palabraActual)
                    .animation(.easeInOut(duration: 4.0), value: derivaX)
                    .animation(.easeInOut(duration: 4.0), value: derivaY)
                    .id("p" + motor.palabraActual)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }

                // ── HUD: todo en esquina superior derecha ──
                VStack {
                    HStack {
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            // Nota — compacta, esquina superior derecha
                            Text(notaLabel)
                                .font(.system(size: 36, weight: .black, design: .rounded))
                                .foregroundColor(notaColor)
                                .shadow(color: notaColor.opacity(0.5), radius: 10, x: 0, y: 0)
                                .opacity(notaOp)
                                .animation(.easeOut(duration: 0.15), value: notaColor)
                            Text(motor.bloqueNombre)
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundColor(.white.opacity(0.28))
                            Text("H\(motor.hileraActual)  \(motor.progresoGlobal)/64")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundColor(.white.opacity(0.22))
                            if motor.enSilencio {
                                Text("· · ·")
                                    .font(.system(size: 12, weight: .ultraLight))
                                    .foregroundColor(.white.opacity(0.35))
                            }
                        }
                        .padding(.trailing, 18).padding(.top, 52)
                    }

                    Spacer()

                    // ── Botón cerrar ──
                    Button { activo = false } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 32))
                            .foregroundColor(.white.opacity(0.25))
                    }
                    .padding(.bottom, 44)
                }
            }
            .onAppear {
                ancho = geo.size.width
                alto  = geo.size.height
                crearCriaturas()
                iniciarTimer()
                iniciarFlotacion()
                nuevaPosicionPalabra()
                NotificationCenter.default.addObserver(
                    forName: .nuevaPalabraPoema, object: nil, queue: .main) { _ in
                    nuevaPosicionPalabra()
                }
            }
        }
        .onChange(of: motor.pulsoActivo) { v in if v { reaccionarNota() } }
        .onDisappear {
            timer?.invalidate()
            floatTimer?.invalidate()
            derivaTimer?.invalidate()
            NotificationCenter.default.removeObserver(
                self, name: .nuevaPalabraPoema, object: nil)
        }
    }

    func iniciarFlotacion() {
        floatTimer?.invalidate()
        derivaTimer?.invalidate()

        // Verso: deriva lenta en su zona
        floatTimer = Timer.scheduledTimer(withTimeInterval: 3.2, repeats: true) { _ in
            let ang = Double.random(in: 0...(2 * .pi))
            let rx  = CGFloat.random(in: 25...65)
            let ry  = CGFloat.random(in: 10...28)
            DispatchQueue.main.async {
                withAnimation(.easeInOut(duration: 5.5)) {
                    offsetVersoX = cos(ang) * rx
                    offsetVersoY = sin(ang) * ry
                }
            }
        }
        floatTimer?.fire()

        // Palabra: deriva continua suave sobre su posición base
        // Amplitud pequeña (±18pt) para no alejarse del punto de destino
        derivaTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in
            let ang = Double.random(in: 0...(2 * .pi))
            let r   = CGFloat.random(in: 6...18)
            DispatchQueue.main.async {
                withAnimation(.easeInOut(duration: 4.0)) {
                    derivaX = cos(ang) * r
                    derivaY = sin(ang) * r
                }
            }
        }
        derivaTimer?.fire()
    }

    // Llamar cada vez que cambie la palabra
    func nuevaPosicionPalabra() {
        // El frame de la palabra tiene ancho = 70% de pantalla
        // .position() centra el frame en el punto → margen = 35% ancho en X
        // Altura estimada del texto: ~1.5 líneas × tamaño fuente
        let tamFuente  = min(ancho / 7, 58)
        let margenX    = ancho * 0.42          // mitad del frame 82% + holgura
        let margenY    = tamFuente * 2.5       // stacked words can be taller
        let margenTop  = max(alto * 0.18, 80)  // espacio para HUD superior derecho
        let margenBot  = max(alto * 0.10, 60)  // espacio para botón cerrar

        let x = CGFloat.random(in: margenX ... ancho - margenX)
        let y = CGFloat.random(in: margenTop + margenY ... alto - margenBot - margenY)
        withAnimation(.easeInOut(duration: 0.22)) {
            offsetPalabraX = x
            offsetPalabraY = y
        }
    }

    // ── Render de cada criatura ──
    @ViewBuilder
    func criaturaView(_ c: Criatura) -> some View {
        switch c.tipo {

        case .gota, .globo:
            let pinchos = c.tipo == .globo ? 0 : 0
            let pa      = c.tipo == .globo ? 0 as CGFloat : 0
            ZStack {
                // Cuerpo
                pathGota(radio: c.radio, sx: c.sx, sy: c.sy,
                         pinchosN: pinchos, pinchoAltura: pa, fase: c.fase)
                    .fill(c.color.opacity(c.opacidad))
                // Reflejo si es globo
                if c.tipo == .globo {
                    Ellipse()
                        .fill(Color.white.opacity(0.22))
                        .frame(width: c.radio * c.sx * 0.45,
                               height: c.radio * c.sy * 0.28)
                        .offset(x: -c.radio * c.sx * 0.18,
                                y: -c.radio * c.sy * 0.22)
                }
            }
            .rotationEffect(.radians(c.rot))
            .position(x: c.x, y: c.y)

        case .estrellita:
            pathGota(radio: c.radio, sx: c.sx, sy: c.sy,
                     pinchosN: 5,
                     pinchoAltura: c.radio * 0.45 * CGFloat(0.7 + 0.3 * sin(c.fase * 3)),
                     fase: c.fase)
                .fill(c.color.opacity(c.opacidad))
                .rotationEffect(.radians(c.rot))
                .position(x: c.x, y: c.y)

        case .gusano:
            // Dibuja segmentos conectados
            ZStack {
                // Línea de conexión entre segmentos
                if c.segmentos.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: c.segmentos[0].x - c.x,
                                           y: c.segmentos[0].y - c.y))
                        for s in c.segmentos.dropFirst() {
                            p.addLine(to: CGPoint(x: s.x - c.x, y: s.y - c.y))
                        }
                    }
                    .stroke(c.color.opacity(c.opacidad * 0.5),
                            style: StrokeStyle(lineWidth: c.radio * 0.55,
                                               lineCap: .round,
                                               lineJoin: .round))
                }
                // Cabeza
                pathGota(radio: c.radio * 0.85, sx: c.sx, sy: c.sy,
                         pinchosN: 0, pinchoAltura: 0, fase: c.fase)
                    .fill(c.color.opacity(c.opacidad))
                    .offset(x: c.segmentos.first.map { $0.x - c.x } ?? 0,
                            y: c.segmentos.first.map { $0.y - c.y } ?? 0)
                // Ojitos cómicos
                let hx = c.segmentos.first.map { $0.x - c.x } ?? 0
                let hy = c.segmentos.first.map { $0.y - c.y } ?? 0
                Circle().fill(Color.white)
                    .frame(width: c.radio * 0.38, height: c.radio * 0.38)
                    .offset(x: hx - c.radio*0.22, y: hy - c.radio*0.18)
                Circle().fill(Color.white)
                    .frame(width: c.radio * 0.38, height: c.radio * 0.38)
                    .offset(x: hx + c.radio*0.22, y: hy - c.radio*0.18)
                Circle().fill(Color.black)
                    .frame(width: c.radio * 0.18, height: c.radio * 0.18)
                    .offset(x: hx - c.radio*0.20, y: hy - c.radio*0.16)
                Circle().fill(Color.black)
                    .frame(width: c.radio * 0.18, height: c.radio * 0.18)
                    .offset(x: hx + c.radio*0.24, y: hy - c.radio*0.16)
            }
            .position(x: c.x, y: c.y)
        }
    }

    // ── Crear criaturas centradas ──
    func crearCriaturas() {
        let tipos: [TipoCriatura] = [.gota,.gota,.gota,.gota,
                                     .gusano,.gusano,.gusano,
                                     .estrellita,.estrellita,.estrellita,
                                     .globo,.globo,.globo,.globo]
        criaturas = tipos.enumerated().map { idx, tipo in
            let ang = Double(idx) / Double(tipos.count) * 2 * .pi
            // Nacen en zona central (radio pequeño)
            let r   = zonaR * CGFloat.random(in: 0.05...0.45)
            var c   = Criatura(
                tipo:   tipo,
                x:      cx + r * CGFloat(cos(ang)),
                y:      cy + r * CGFloat(sin(ang)),
                rot:    Double.random(in: 0..<(2 * .pi)),
                vrot:   Double.random(in: -0.008...0.008),
                radio:  tipo == .gusano ? CGFloat.random(in: 10...14)
                                        : CGFloat.random(in: 16...34),
                color:  paletaViva[idx % paletaViva.count],
                fase:   Double.random(in: 0..<10)
            )
            if tipo == .gusano {
                let nSeg = Int.random(in: 5...9)
                c.segmentos = (0..<nSeg).map { k in
                    Segmento(x: c.x - CGFloat(k) * c.radio * 1.4,
                             y: c.y + CGFloat.random(in: -4...4))
                }
            }
            return c
        }
    }

    // ── Timer 60fps ──
    func iniciarTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0/60.0, repeats: true) { _ in
            DispatchQueue.main.async { tick() }
        }
    }

    func tick() {
        let pausa    = motor.enSilencio || !motor.estaReproduciendo
        let friccion: CGFloat = pausa ? 0.78 : 0.965

        for i in criaturas.indices {
            criaturas[i].fase += pausa ? 0.018 : 0.038

            // ── Atracción al centro: fuerte y proporcional a la distancia ──
            let dx   = cx - criaturas[i].x
            let dy   = cy - criaturas[i].y
            let dist = sqrt(dx*dx + dy*dy)
            // Fuerza lineal con la distancia: lejos = más fuerza
            let k: CGFloat = 0.012
            criaturas[i].vx += dx * k
            criaturas[i].vy += dy * k

            // ── Repulsión entre criaturas ──
            for j in criaturas.indices where j != i {
                let ex = criaturas[i].x - criaturas[j].x
                let ey = criaturas[i].y - criaturas[j].y
                let d  = sqrt(ex*ex + ey*ey) + 1
                if d < 62 {
                    let f: CGFloat = 1.2 / d
                    criaturas[i].vx += ex * f
                    criaturas[i].vy += ey * f
                }
            }

            // ── Integrar ──
            criaturas[i].x    += criaturas[i].vx
            criaturas[i].y    += criaturas[i].vy
            criaturas[i].rot  += criaturas[i].vrot
            criaturas[i].vx   *= friccion
            criaturas[i].vy   *= friccion
            criaturas[i].vrot *= pausa ? 0.88 : 0.978

            // Squish recovery
            criaturas[i].sx += (1.0 - criaturas[i].sx) * 0.14
            criaturas[i].sy += (1.0 - criaturas[i].sy) * 0.14

            // Límite blando: empuje suave de vuelta
            let mx: CGFloat = 70, my: CGFloat = 120
            if criaturas[i].x < mx        { criaturas[i].vx += (mx - criaturas[i].x) * 0.15 }
            if criaturas[i].x > ancho-mx  { criaturas[i].vx -= (criaturas[i].x-(ancho-mx))*0.15 }
            if criaturas[i].y < my        { criaturas[i].vy += (my - criaturas[i].y) * 0.15 }
            if criaturas[i].y > alto-my   { criaturas[i].vy -= (criaturas[i].y-(alto-my))*0.15 }

            // Opacidad en silencio
            if pausa {
                let t = Date().timeIntervalSinceReferenceDate
                criaturas[i].opacidad = 0.28 + 0.18*sin(t*1.0 + Double(i)*0.9)
            } else {
                criaturas[i].opacidad = min(criaturas[i].opacidad + 0.035, 0.92)
            }

            // ── Actualizar segmentos del gusano ──
            if criaturas[i].tipo == .gusano && !criaturas[i].segmentos.isEmpty {
                let sep: CGFloat = criaturas[i].radio * 1.35
                criaturas[i].segmentos[0].x = criaturas[i].x
                criaturas[i].segmentos[0].y = criaturas[i].y
                for s in 1..<criaturas[i].segmentos.count {
                    let prev = criaturas[i].segmentos[s-1]
                    let curr = criaturas[i].segmentos[s]
                    let ddx  = curr.x - prev.x
                    let ddy  = curr.y - prev.y
                    let dd   = sqrt(ddx*ddx + ddy*ddy) + 0.001
                    // Mantener separación sep
                    if dd > sep {
                        let nx = prev.x + ddx/dd * sep
                        let ny = prev.y + ddy/dd * sep
                        // Serpenteo lateral vivo
                        let perp = CGFloat(sin(criaturas[i].fase * 2.2 + Double(s) * 1.1))
                        criaturas[i].segmentos[s].x = nx + (-ddy/dd) * perp * sep * 0.5
                        criaturas[i].segmentos[s].y = ny + ( ddx/dd) * perp * sep * 0.5
                    }
                }
            }
        }
    }

    // ── Reacción a nota ──
    func reaccionarNota() {
        let acento  = motor.esAcento
        let midi    = motor.midiActual
        let energia = CGFloat(max(midi - 48, 0)) / 36.0
        let impulso: CGFloat = (acento ? 3.5 : 1.4) + energia * (acento ? 2.0 : 1.0)

        for i in criaturas.indices {
            // Dirección aleatoria — sin sesgo de bordes
            let ang  = Double.random(in: 0..<(2 * .pi))
            let mag  = impulso * CGFloat.random(in: 0.6...1.5)
            criaturas[i].vx   += CGFloat(cos(ang)) * mag
            criaturas[i].vy   += CGFloat(sin(ang)) * mag
            criaturas[i].vrot += Double.random(in: -0.08...0.08) * (acento ? 4.0 : 1.5)

            // Squish cómico (más extremo en acentos)
            if acento {
                let sq = CGFloat.random(in: 0.40...0.65)
                criaturas[i].sx = sq
                criaturas[i].sy = 1.0 / sq   // conserva volumen
            } else {
                let sq = CGFloat.random(in: 0.72...1.28)
                criaturas[i].sx = sq
                criaturas[i].sy = 2.0 - sq
            }
            criaturas[i].opacidad = acento ? 1.0 : Double.random(in: 0.65...0.95)
            if acento {
                criaturas[i].color = paletaViva[Int.random(in: 0..<paletaViva.count)]
            }
        }

        if acento {
            withAnimation(.easeOut(duration: 0.06))  { flashOp = 0.15 }
            withAnimation(.easeOut(duration: 0.28).delay(0.06)) { flashOp = 0 }
        }
        notaLabel = LogicaMI.formatear(midi)
        notaColor = paletaViva[Int.random(in: 0..<paletaViva.count)]
        notaOp    = 1.0
        withAnimation(.easeOut(duration: acento ? 1.1 : 0.6)) { notaOp = 0 }
    }
}

// MARK: 9. REPOSITORIO DE CÓDIGO (auto-exportable)
// ─────────────────────────────────────────────────────────────

struct CodigoFuenteRepo {

    static var nombreArchivo: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd_HH.mm"
        return "ContentView_\(fmt.string(from: Date())).swift"
    }

    static let textoCompleto: String = #"""
import SwiftUI
import AVFoundation
import Combine
import WebKit

// ─────────────────────────────────────────────────────────────
// MARK: 1. MODELO
// ─────────────────────────────────────────────────────────────

struct VarianteMI: Identifiable, Equatable {
    let id = UUID()
    let nombre: String
    let notas: [Int]
    let hilera: Int
    let diagonal: Int
    var timbre: TipoTimbre = .seno   // timbre asignado a este bloque
}

struct DecisionLog: Identifiable {
    let id = UUID()
    let bloque: Int
    let hilera: Int
    let diagonal: Int
    let estructura: String
    let notas: [Int]
}

// ─────────────────────────────────────────────────────────────
// MARK: 2. LÓGICA MUSICAL
// ─────────────────────────────────────────────────────────────

struct LogicaMI {

    static let notaNames = ["C","C#","D","D#","E","F","F#","G","G#","A","A#","B"]

    static func formatear(_ n: Int) -> String {
        "\(notaNames[(n % 12 + 12) % 12])\((n / 12) - 1)"
    }

    static func hilera(nb: Int) -> Int {
        let mod = (nb % 12 + 12) % 12
        if [0,3,6,9].contains(mod)  { return 1 }
        if [1,4,7,10].contains(mod) { return 2 }
        return 3
    }

    static func nbReal(notas: [Int], nombre: String) -> Int {
        let primerPatron = nombre.components(separatedBy: "-").first ?? ""
        return primerPatron.hasSuffix("a") ? notas[0] : notas[3]
    }

    // Índices (0-7) de las dos Nb dentro del array de 8 notas
    static func indicesNb(_ nombre: String) -> Set<Int> {
        let partes = nombre.components(separatedBy: "-")
        var idx = Set<Int>()
        if partes.count >= 1 { idx.insert(partes[0].hasSuffix("a") ? 0 : 3) }
        if partes.count >= 2 { idx.insert(partes[1].hasSuffix("a") ? 4 : 7) }
        return idx
    }

    static func calcularNotas(_ nBase: Int, _ nombre: String) -> [Int] {
        let nP5:   [Int] = (0..<4).map { nBase + $0 * 5 }
        let nP7:   [Int] = (0..<4).map { (nBase - 3) + $0 * 7 }
        let nP7_i: [Int] = (0..<4).map { nBase + $0 * 7 }
        let nP5_i: [Int] = (0..<4).map { (nBase + 3) + $0 * 5 }
        let r5   = nP5.reversed()   as [Int]
        let r7   = nP7.reversed()   as [Int]
        let r7i  = nP7_i.reversed() as [Int]
        let r5i  = nP5_i.reversed() as [Int]
        switch nombre {
        case "P5a-P7a": return nP5  + nP7
        case "P5d-P7d": return r5   + r7
        case "P5a-P7d": return nP5  + r7
        case "P5d-P7a": return r5   + nP7
        case "P7a-P5a": return nP7_i + nP5_i
        case "P7d-P5d": return r7i  + r5i
        case "P7a-P5d": return nP7_i + r5i
        case "P7d-P5a": return r7i  + nP5_i
        default:        return nP5  + nP7
        }
    }

    static func ajustarRango(_ n: Int) -> Int {
        var r = n
        while r < 48 { r += 12 }
        while r > 84 { r -= 12 }
        return r
    }

    static func nombreDiagonal(_ d: Int) -> String {
        switch d {
        case  1: return "Dad+1"   // sube hilera, derecha
        case -2: return "Dai-2"   // sube hilera, izquierda
        case  2: return "Ddd+2"   // baja hilera, derecha
        case -1: return "Ddi-1"   // baja hilera, izquierda
        default: return "—"
        }
    }

    static func nombreDiagonalStr(_ s: String) -> String { s }

    // Opciones de diagonal por hilera
    // H1: sube a H2 → Dad +1 ó Dai -2
    // H2: baja a H1 → Ddd +2 ó Ddi -1  |  sube a H3 → Dad +1 ó Dai -2
    // H3: baja a H2 → Ddd +2 ó Ddi -1
    static let opcionesDiagonal: [Int: [(Int, String)]] = [
        1: [(+1,"Dad"), (-2,"Dai")],
        2: [(+1,"Dad"), (-2,"Dai"), (+2,"Ddd"), (-1,"Ddi")],
        3: [(+2,"Ddd"), (-1,"Ddi")],
    ]

    // Elige diagonal aleatoria desde hilera h,
    // evitando repetir el enlace previo (hilera_origen, nombre_diagonal)
    static func diagonal(desdeHilera h: Int,
                         enlacePrevio: (Int, String)? = nil) -> (Int, String) {
        let todas = opcionesDiagonal[h] ?? [(+1,"Dad")]
        let libres = todas.filter { st, nm in
            guard let prev = enlacePrevio else { return true }
            return !(prev.0 == h && prev.1 == nm)
        }
        return (libres.isEmpty ? todas : libres).randomElement()!
    }

    static func generarCiclo(nBaseInicial: Int? = nil) -> ([VarianteMI], [DecisionLog]) {
        let estructuras = [
            "P5a-P7a","P5d-P7d","P5a-P7d","P5d-P7a",
            "P7a-P5a","P7d-P5d","P7a-P5d","P7d-P5a"
        ].shuffled()

        var variantes: [VarianteMI] = []
        var logs: [DecisionLog] = []
        var nBase = nBaseInicial ?? Int.random(in: 55...65)
        var enlacePrevio: (Int, String)? = nil

        for (i, estructura) in estructuras.enumerated() {
            let notas = calcularNotas(nBase, estructura)
            let nb    = nbReal(notas: notas, nombre: estructura)
            let h     = hilera(nb: nb)

            // Diagonal usada para llegar a este bloque
            let (diagSt, diagNom): (Int, String)
            if i == 0 {
                diagSt = 0; diagNom = "—"
            } else {
                let hPrev = variantes[i-1].hilera
                (diagSt, diagNom) = diagonal(desdeHilera: hPrev,
                                             enlacePrevio: enlacePrevio)
                enlacePrevio = (hPrev, diagNom)
            }

            // Asignar timbre aleatorio garantizando que no repita el del bloque anterior
            let timbresDisp = TipoTimbre.allCases.filter {
                $0 != (variantes.last?.timbre ?? .sierra)
            }
            let timbreBloque = timbresDisp.randomElement() ?? .seno
            variantes.append(VarianteMI(nombre: estructura, notas: notas,
                                        hilera: h, diagonal: diagSt,
                                        timbre: timbreBloque))
            logs.append(DecisionLog(bloque: i+1, hilera: h, diagonal: diagSt,
                                    estructura: estructura, notas: notas))

            // Calcular nBase para el siguiente bloque
            let (sigSt, sigNom) = diagonal(desdeHilera: h,
                                           enlacePrevio: enlacePrevio)
            enlacePrevio = (h, sigNom)
            nBase = ajustarRango(nBase + sigSt)
        }
        return (variantes, logs)
    }
}

// ─────────────────────────────────────────────────────────────
// MARK: 3. OSCILADOR SINTÉTICO (sin soundbank externo)
// ─────────────────────────────────────────────────────────────

// Las 4 formas de onda disponibles
enum TipoTimbre: String, CaseIterable, Identifiable {
    case seno       = "seno"
    case triangular = "triang."
    case cuadrada   = "cuadrada"
    case sierra     = "sierra"
    var id: String { rawValue }
    var nombre: String { rawValue }
}

// Envelope ADSR procesado muestra a muestra
struct EnvelopeADSR {
    private(set) var estado: Estado = .silencio
    private var contador: Int = 0
    private var valorActual: Float = 0.0
    private var nivelRelease: Float = 0.0
    private var velocidad: Float = 1.0

    private var attackMuestras:  Int   = 220
    private var decayMuestras:   Int   = 4410
    private var sustainNivel:    Float = 0.7
    private var releaseMuestras: Int   = 2205

    enum Estado { case silencio, attack, decay, sustain, release }

    mutating func configurar(attack: Double, decay: Double,
                             sustain: Float, release: Double,
                             velocidad: Float) {
        let sr = 44100.0
        attackMuestras  = max(1, Int(attack  * sr))
        decayMuestras   = max(1, Int(decay   * sr))
        sustainNivel    = sustain
        releaseMuestras = max(1, Int(release * sr))
        self.velocidad  = velocidad
    }

    mutating func iniciarNota() {
        estado = .attack; contador = 0; valorActual = 0
    }

    mutating func soltarNota() {
        nivelRelease = valorActual
        estado = .release; contador = 0
    }

    mutating func siguiente() -> Float {
        switch estado {
        case .silencio:
            return 0
        case .attack:
            valorActual = Float(contador) / Float(attackMuestras) * velocidad
            contador += 1
            if contador >= attackMuestras { estado = .decay; contador = 0 }
        case .decay:
            let t = Float(contador) / Float(decayMuestras)
            valorActual = (velocidad - sustainNivel * velocidad) * (1 - t)
                        + sustainNivel * velocidad
            contador += 1
            if contador >= decayMuestras { estado = .sustain }
        case .sustain:
            valorActual = sustainNivel * velocidad
        case .release:
            let t = Float(contador) / Float(releaseMuestras)
            valorActual = nivelRelease * (1 - t)
            contador += 1
            if contador >= releaseMuestras { estado = .silencio; valorActual = 0 }
        }
        return max(0, valorActual)
    }
}

class OsciladorMI {
    private let engine     = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let sampleRate: Double = 44100.0

    // Estado compartido entre hilo de audio y hilo principal
    private var frecuencia:    Double       = 440.0
    private var envelope:      EnvelopeADSR = EnvelopeADSR()
    private var fase:          Double       = 0.0
    private var timbreActual:  TipoTimbre   = .seno
    private let lock = NSLock()

    // Timbre seleccionable: 4 formas de onda
    var timbreNormal: TipoTimbre = .seno
    var timbreAcento: TipoTimbre = .sierra

    init() { configurar() }

    private func configurar() {
        let format = AVAudioFormat(
            standardFormatWithSampleRate: sampleRate, channels: 1)!

        sourceNode = AVAudioSourceNode(format: format) {
            [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self = self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            self.lock.lock()
            for frame in 0..<Int(frameCount) {
                // 4 formas de onda seleccionables
                let f = self.fase
                let muestra: Float
                switch self.timbreActual {
                case .seno:
                    // Seno puro — suave, neutro
                    muestra = Float(sin(2.0 * .pi * f))
                case .triangular:
                    // Triangular — más cálida que seno, impares decrecen rápido
                    muestra = (
                        1.000 * Float(sin(2.0 * .pi * f))
                      - 0.111 * Float(sin(6.0 * .pi * f))
                      + 0.040 * Float(sin(10.0 * .pi * f))
                    ) * 0.82
                case .cuadrada:
                    // Cuadrada suavizada — brillante, electrónica
                    muestra = (
                        1.000 * Float(sin(2.0 * .pi * f))
                      + 0.333 * Float(sin(6.0 * .pi * f))
                      + 0.200 * Float(sin(10.0 * .pi * f))
                      + 0.143 * Float(sin(14.0 * .pi * f))
                    ) * 0.60
                case .sierra:
                    // Diente de sierra — rica en armónicos, más agresiva
                    muestra = (
                        1.000 * Float(sin(2.0 * .pi * f))
                      + 0.500 * Float(sin(4.0 * .pi * f))
                      + 0.333 * Float(sin(6.0 * .pi * f))
                      + 0.250 * Float(sin(8.0 * .pi * f))
                      + 0.200 * Float(sin(10.0 * .pi * f))
                    ) * 0.50
                }
                let sample = muestra * self.envelope.siguiente()
                self.fase += self.frecuencia / self.sampleRate
                if self.fase >= 1.0 { self.fase -= 1.0 }
                for buf in abl {
                    UnsafeMutableBufferPointer<Float>(buf)[frame] = sample
                }
            }
            self.lock.unlock()
            return noErr
        }

        engine.attach(sourceNode!)
        engine.connect(sourceNode!, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.8
        try? engine.start()
    }

    static func midiAHz(_ midi: Int) -> Double {
        440.0 * pow(2.0, Double(midi - 69) / 12.0)
    }

    func tocar(midi: Int, duracion: Double, acento: Bool) {
        lock.lock()
        frecuencia    = OsciladorMI.midiAHz(midi)
        timbreActual = acento ? timbreAcento : timbreNormal
        if acento {
            // Ataque fuerte + decay pronunciado → contraste claro con notas normales
            envelope.configurar(
                attack:    0.003,           // ataque muy rápido (percusivo)
                decay:     duracion * 0.4,  // caída en 40% de la duración
                sustain:   0.08,            // sustain muy bajo → efecto staccato
                release:   duracion * 0.1,
                velocidad: 1.0
            )
        } else {
            // Nota normal: ataque suave, sustain estable
            envelope.configurar(
                attack:    0.010,
                decay:     duracion * 0.06,
                sustain:   0.70,
                release:   duracion * 0.18,
                velocidad: 0.60
            )
        }
        envelope.iniciarNota()
        lock.unlock()

        DispatchQueue.global(qos: .userInteractive).asyncAfter(
            deadline: .now() + duracion * 0.82) {
            self.lock.lock()
            self.envelope.soltarNota()
            self.lock.unlock()
        }
    }
}

// ─────────────────────────────────────────────────────────────
// MARK: 4. MOTOR PRINCIPAL
// ─────────────────────────────────────────────────────────────

class MotorSincronizado: ObservableObject {
    static let shared = MotorSincronizado()
    private let osc = OsciladorMI()

    @Published var varianteActual: VarianteMI?
    @Published var indiceNotaActual: Int = -1
    @Published var estaReproduciendo = false
    @Published var contadorCiclo = 0
    @Published var progresoGlobal: Int = 0

    @Published var duracionNota: Double = 0.2
    @Published var silenciosActivos = false
    @Published var cantidadSilencios: Double = 10
    @Published var segundosSilencioMax: Double = 1.5
    @Published var silencioActual: Double = 0.0
    @Published var cantidadAcentos: Double = 10
    @Published var mapaAcentos: Set<Int> = []
    @Published var colorFondoCiclo: Color = Color.blue.opacity(0.1)

    @Published var timbreNormal: TipoTimbre = .seno    { didSet { osc.timbreNormal = timbreNormal } }
    @Published var timbreAcento: TipoTimbre = .sierra  { didSet { osc.timbreAcento = timbreAcento } }
    @Published var timbreAleatorio: Bool = false  // asigna timbre distinto por bloque

    private var cicloALanzar: [VarianteMI] = []
    private var mapaPausas: [Int: Double] = [:]
    private var tareaActual: DispatchWorkItem?

    var alFinalizarCiclo: (() -> Void)?

    func cambiarColorAleatorio() {
        let colores: [Color] = [.blue, .purple, .green, .orange, .cyan, .indigo, .mint]
        DispatchQueue.main.async {
            self.colorFondoCiclo = colores.randomElement()?.opacity(0.12) ?? .blue.opacity(0.1)
        }
    }

    func iniciarCiclo(variantes: [VarianteMI]) {
        detener()
        cicloALanzar = variantes
        estaReproduciendo = true
        progresoGlobal = 0
        configurarAleatoriedad(total: variantes.count * 8)
        ejecutarPaso(0)
    }

    private func configurarAleatoriedad(total: Int) {
        mapaPausas.removeAll(); mapaAcentos.removeAll()
        if silenciosActivos && cantidadSilencios > 0 {
            var pos = Set<Int>()
            let n = min(Int(cantidadSilencios), total - 1)
            while pos.count < n { pos.insert(Int.random(in: 0..<total)) }
            pos.forEach { mapaPausas[$0] = Double.random(in: 0.1...segundosSilencioMax) }
        }
        if cantidadAcentos > 0 {
            let n = min(Int(cantidadAcentos), total)
            while mapaAcentos.count < n { mapaAcentos.insert(Int.random(in: 0..<total)) }
        }
    }

    private func ejecutarPaso(_ idx: Int) {
        let total = cicloALanzar.count * 8
        guard idx < total, estaReproduciendo else {
            DispatchQueue.main.async {
                self.detener()
                self.cambiarColorAleatorio()
                self.alFinalizarCiclo?()
            }
            return
        }

        let vIdx       = idx / 8
        let nIdx       = idx % 8
        let pausaExtra = mapaPausas[idx] ?? 0.0
        let acento     = mapaAcentos.contains(idx)

        DispatchQueue.main.async {
            self.varianteActual   = self.cicloALanzar[vIdx]
            self.indiceNotaActual = nIdx
            self.contadorCiclo    = vIdx + 1
            self.progresoGlobal   = idx + 1
            self.silencioActual   = pausaExtra
        }

        let midi = cicloALanzar[vIdx].notas[nIdx]
        // Si aleatoriedad tímbrica activa, aplicar timbre del bloque
        if timbreAleatorio && nIdx == 0 {
            osc.timbreNormal = cicloALanzar[vIdx].timbre
        }
        osc.tocar(midi: midi, duracion: duracionNota, acento: acento)

        tareaActual = DispatchWorkItem { [weak self] in
            self?.ejecutarPaso(idx + 1)
        }
        DispatchQueue.global(qos: .userInteractive).asyncAfter(
            deadline: .now() + duracionNota + pausaExtra,
            execute: tareaActual!)
    }

    func detener() {
        tareaActual?.cancel()
        estaReproduciendo = false
        DispatchQueue.main.async {
            self.indiceNotaActual = -1
            self.contadorCiclo = 0
            self.progresoGlobal = 0
        }
    }
}

// ─────────────────────────────────────────────────────────────
// MARK: 5. VISTA DE LOG / TRAYECTORIA
// ─────────────────────────────────────────────────────────────

struct LogView: View {
    let logs: [DecisionLog]

    var distHileras:     [Int: Int]    { Dictionary(grouping: logs, by: { $0.hilera }).mapValues { $0.count } }
    var distDiagonales:  [Int: Int]    { Dictionary(grouping: logs.filter { $0.diagonal != 0 }, by: { $0.diagonal }).mapValues { $0.count } }
    var distEstructuras: [String: Int] { Dictionary(grouping: logs, by: { $0.estructura }).mapValues { $0.count } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("TRAYECTORIA DEL CICLO").font(.headline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(logs) { log in
                        VStack(spacing: 2) {
                            Text("H\(log.hilera)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(colorH(log.hilera))
                            Text(log.estructura.replacingOccurrences(of: "P", with: ""))
                                .font(.system(size: 10))
                            if log.diagonal != 0 {
                                Text(LogicaMI.nombreDiagonal(log.diagonal))
                                    .font(.system(size: 9))
                                    .foregroundColor(.orange)
                            }
                        }
                        .padding(6)
                        .background(Color.secondary.opacity(0.08))
                        .cornerRadius(8)
                    }
                }
            }

            Divider()

            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hileras").font(.caption.bold())
                    ForEach([1,2,3], id: \.self) { h in
                        HStack(spacing: 4) {
                            Circle().fill(colorH(h)).frame(width: 8, height: 8)
                            Text("H\(h): \(distHileras[h, default: 0])")
                                .font(.system(size: 12, design: .monospaced))
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Diagonales").font(.caption.bold())
                    ForEach([1,-1,2,-2], id: \.self) { d in
                        Text("\(LogicaMI.nombreDiagonal(d)): \(distDiagonales[d, default: 0])")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.orange)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Estructuras").font(.caption.bold())
                    ForEach(distEstructuras.sorted(by: { $0.key < $1.key }), id: \.key) { k, v in
                        Text("\(k.replacingOccurrences(of: "P", with: "")): \(v)")
                            .font(.system(size: 10, design: .monospaced))
                    }
                }
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(12)
    }

    func colorH(_ h: Int) -> Color {
        switch h { case 1: return .red; case 2: return .gray; default: return .blue }
    }
}

// ─────────────────────────────────────────────────────────────
// MARK: 6. GENERADOR HTML
// ─────────────────────────────────────────────────────────────

struct HTMLGenerador {

    static func pagina(logs: [DecisionLog]) -> String {
        let fmt = DateFormatter()
        fmt.dateStyle = .medium; fmt.timeStyle = .short
        let fecha = fmt.string(from: Date())

        // Bloques del ciclo en HTML
        var bloques = ""
        for log in logs {
            let notas = log.notas.map { LogicaMI.formatear($0) }
            let nbIdx = LogicaMI.indicesNb(log.estructura)
            let primera = (0..<4).map { i -> String in
                let s = notas[i]
                return nbIdx.contains(i)
                    ? "<span style=\'color:#C0580A;font-weight:bold\'>\(s)</span>" : s
            }.joined(separator: " · ")
            let segunda = (4..<8).map { i -> String in
                let s = notas[i]
                return nbIdx.contains(i)
                    ? "<span style=\'color:#C0580A;font-weight:bold\'>\(s)</span>" : s
            }.joined(separator: " · ")
            let diag = log.diagonal != 0
                ? "<span class='diag'>\(LogicaMI.nombreDiagonal(log.diagonal))</span>" : ""
            let hColor = log.hilera == 1 ? "#e74c3c" : (log.hilera == 2 ? "#888" : "#3498db")
            bloques += """
            <div class='bloque'>
              <div class='bloque-header'>
                <span class='num'>\(log.bloque)</span>
                <span class='estructura'>\(log.estructura)</span>
                <span class='hilera' style='color:\(hColor)'>H\(log.hilera)</span>
                \(diag)
              </div>
              <div class='notas'>
                <span class='grupo'>\(primera)</span>
                <span class='sep'>|</span>
                <span class='grupo'>\(segunda)</span>
              </div>
            </div>
            """
        }

        // Distribuciones
        let distH = Dictionary(grouping: logs, by: { $0.hilera }).mapValues { $0.count }
        let distD = Dictionary(grouping: logs.filter { $0.diagonal != 0 }, by: { $0.diagonal }).mapValues { $0.count }
        let seq   = logs.map { "H\($0.hilera)" }.joined(separator: " → ")

        let statsH = [1,2,3].map {
            "<span style='color:\($0==1 ? "#e74c3c" : $0==2 ? "#888" : "#3498db")'>H\($0): \(distH[$0,default:0])</span>"
        }.joined(separator: " &nbsp; ")

        let statsD = [1,-1,2,-2].map {
            "<span>\(LogicaMI.nombreDiagonal($0)): \(distD[$0,default:0])</span>"
        }.joined(separator: " &nbsp; ")

        return """
        <!DOCTYPE html>
        <html lang="es">
        <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Sistema MI — Ciclo</title>
        <style>
          * { box-sizing: border-box; margin: 0; padding: 0; }
          body { font-family: -apple-system, sans-serif; background: #111; color: #eee;
                 padding: 20px; font-size: 15px; }
          h1 { font-size: 22px; color: #fff; margin-bottom: 4px; }
          .fecha { color: #888; font-size: 13px; margin-bottom: 24px; }
          h2 { font-size: 14px; text-transform: uppercase; letter-spacing: 1px;
               color: #aaa; margin: 20px 0 10px; border-bottom: 1px solid #333; padding-bottom: 6px; }
          .bloque { background: #1c1c1e; border-radius: 10px; padding: 12px 14px;
                    margin-bottom: 10px; }
          .bloque-header { display: flex; align-items: center; gap: 10px; margin-bottom: 6px; }
          .num { background: #333; border-radius: 50%; width: 24px; height: 24px;
                 display: flex; align-items: center; justify-content: center;
                 font-size: 12px; font-weight: bold; flex-shrink: 0; }
          .estructura { font-weight: bold; font-size: 15px; }
          .hilera { font-weight: bold; }
          .diag { color: #e67e22; font-size: 12px; }
          .notas { font-family: monospace; font-size: 14px; color: #ccc;
                   display: flex; gap: 10px; align-items: center; flex-wrap: wrap; }
          .grupo { color: #e8e8e8; }
          .sep { color: #555; }
          .stats { background: #1c1c1e; border-radius: 10px; padding: 12px 14px; }
          .stats p { margin-bottom: 6px; line-height: 1.7; }
          .seq { font-family: monospace; font-size: 13px; color: #aaa;
                 word-break: break-word; margin-top: 8px; }

          /* EXPLICACIÓN */
          .explicacion { background: #1c1c1e; border-radius: 10px; padding: 14px;
                         margin-bottom: 10px; }
          .explicacion h3 { font-size: 13px; color: #e67e22; margin-bottom: 6px; }
          .explicacion p, .explicacion li { font-size: 13px; color: #bbb; line-height: 1.6; }
          .explicacion ul { padding-left: 18px; }
          .tag { display: inline-block; background: #2c2c2e; border-radius: 4px;
                 padding: 1px 6px; font-family: monospace; font-size: 12px; color: #7ecfff; }
        </style>
        </head>
        <body>

        <h1>Sistema MI</h1>
        <div class="fecha">\(fecha)</div>

        <h2>Ciclo generado</h2>
        \(bloques)

        <h2>Trayectoria</h2>
        <div class="stats">
          <p>\(statsH)</p>
          <p style="color:#e67e22">\(statsD)</p>
          <div class="seq">\(seq)</div>
        </div>

        <h2>Sobre el sistema</h2>

        <div class="explicacion">
          <h3>Estructura del ciclo</h3>
          <p>Cada ciclo contiene <strong>8 bloques</strong>. Cada bloque combina dos patrones
          (<span class="tag">P5</span> y <span class="tag">P7</span>) produciendo
          <strong>8 notas distintas</strong> (4 + 4), separadas por la línea divisoria.</p>
        </div>

        <div class="explicacion">
          <h3>Patrones P5 y P7</h3>
          <ul>
            <li><span class="tag">P5</span> — tres cuartas justas (+5 st cada una)</li>
            <li><span class="tag">P7</span> — tres quintas justas (+7 st cada una)</li>
            <li>P5 + P7 = 12 st = octava (intervalos complementarios)</li>
            <li><strong>a</strong> = ascendente &nbsp; <strong>d</strong> = descendente</li>
          </ul>
        </div>

        <div class="explicacion">
          <h3>Condición ±3 (Nota Base)</h3>
          <p>Las Notas Base (Nb) de P5 y P7 dentro del mismo bloque están siempre
          a <strong>3 st de distancia horizontal</strong> — un botón adyacente en la
          misma diagonal. Intervalo disjunto, no conjunto.</p>
        </div>

        <div class="explicacion">
          <h3>Posiciones H1 / H2 / H3</h3>
          <ul>
            <li><span class="tag" style="color:#e74c3c">H1</span> — diagonal inferior (zona baja del teclado)</li>
            <li><span class="tag">H2</span> — pivote central (única posición con 4 opciones de transición)</li>
            <li><span class="tag" style="color:#3498db">H3</span> — diagonal superior (zona alta del teclado)</li>
          </ul>
        </div>

        <div class="explicacion">
          <h3>Diagonales de transición</h3>
          <ul>
            <li><span class="tag">Dad +1 st</span> — sube hilera, derecha (sube tono)</li>
            <li><span class="tag">Dai −2 st</span> — sube hilera, izquierda (baja tono)</li>
            <li><span class="tag">Ddd +2 st</span> — baja hilera, derecha (sube tono)</li>
            <li><span class="tag">Ddi −1 st</span> — baja hilera, izquierda (baja tono)</li>
          </ul>
          <p style="margin-top:8px">Desde H2: 4 opciones. Desde H1 o H3: 2 opciones
          (solo hacia el pivote).</p>
        </div>

        <div class="explicacion">
          <h3>Aleatoriedad — 7 niveles</h3>
          <ul>
            <li><strong>1.</strong> Orden de los 8 bloques — 8! = 40.320 permutaciones</li>
            <li><strong>2.</strong> Diagonal de transición por hilera:
              <br>&nbsp;&nbsp;H1 → H2: Dad +1 st ó Dai −2 st &nbsp;[2 opciones]
              <br>&nbsp;&nbsp;H2 → H3: Dad +1 st ó Dai −2 st &nbsp;[4 total]
              <br>&nbsp;&nbsp;H2 → H1: Ddd +2 st ó Ddi −1 st
              <br>&nbsp;&nbsp;H3 → H2: Ddd +2 st ó Ddi −1 st &nbsp;[2 opciones]
            </li>
            <li><strong>3.</strong> <em>Anti-repetición</em>: ningún enlace (hilera, diagonal) consecutivo igual — H1/H3 quedan con 1 opción libre, H2 con 3</li>
            <li><strong>4.</strong> Patrón de inicio dentro del bloque (P5 ó P7 primero)</li>
            <li><strong>5.</strong> Orientación de la condición ±3</li>
            <li><strong>6.</strong> Combinaciones a/d (P5a/P5d × P7a/P7d)</li>
            <li><strong>7.</strong> <em>Timbre por bloque</em> (opcional): seno · triangular · cuadrada · sierra — sin repetición entre bloques consecutivos</li>
          </ul>
          <p style="margin-top:8px">Niveles 1–3: decisiones <strong>espaciales</strong>.
          Niveles 4–6: decisiones <strong>gestuales y tonales</strong>.
          Nivel 7: dimensión <strong>tímbrica</strong>.</p>
          <p style="margin-top:6px">Objetivo: entrenar la <strong>toma de decisión
          en tiempo real</strong> como base para la improvisación.</p>
        </div>

        <h2>Índice de conceptos</h2>
        <p style="font-size:12px;color:#888;margin-bottom:12px">Toca cualquier término para ver su definición.</p>
        <style>
          .idx-letra { font-size:11px; font-weight:bold; color:#2E75B6; letter-spacing:2px; margin:18px 0 6px; border-bottom:1px solid #333; padding-bottom:4px; }
          .idx-entry { margin:4px 0; }
          .idx-term  { display:inline-block; background:#1c1c1e; border:1px solid #333; border-radius:6px; padding:5px 12px; font-size:13px; color:#e67e22; cursor:pointer; list-style:none; }
          .idx-term::-webkit-details-marker { display:none; }
          .idx-entry[open] .idx-term { border-radius:6px 6px 0 0; }
          .idx-def   { padding:10px 14px; font-size:13px; color:#ddd; line-height:1.6; background:#1c1c1e; border:1px solid #333; border-top:none; border-radius:0 0 6px 6px; margin-bottom:2px; }
          .idx-refs  { margin-top:6px; font-size:11px; color:#888; font-style:italic; }
        </style>
        <div class="idx-letra">A</div>
        <details class="idx-entry">
          <summary class="idx-term">a (ascendente)</summary>
          <div class="idx-def">Sufijo que indica que un patrón sube tonalmente: cada nota es más aguda que la anterior. En un patrón ascendente, la Nb es la primera nota.<div class="idx-refs">→ Nb, P5, P7</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Adyacencia (botones)</summary>
          <div class="idx-def">Cada botón tiene 6 botones adyacentes: ±1 st (Dad, Ddi), ±2 st (Dai, Ddd), ±3 st (horizontal). Geometría hexagonal.<div class="idx-refs">→ Dad, Dai, Ddd, Ddi</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Aleatoriedad (7 niveles)</summary>
          <div class="idx-def">1. Orden de los 8 bloques (8! = 40.320 permutaciones)<br>2. Diagonal de transición<br>3. Condición anti-repetición<br>4. Patrón de inicio (P5 o P7)<br>5. Orientación ±3<br>6. Combinaciones a/d<br>7. Timbre por bloque<br><br>Niveles 1–3: espaciales. 4–6: tonales. 7: tímbrico.<div class="idx-refs">→ Anti-repetición, Timbre, TR</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Anti-repetición</summary>
          <div class="idx-def">Ningún enlace (hilera_origen, diagonal) puede repetirse en dos transiciones consecutivas. H1/H3: de 2 a 1 opción libre. H2: de 4 a 3.<div class="idx-refs">→ Enlace, H1, H2, H3</div></div>
        </details>
        <div class="idx-letra">B</div>
        <details class="idx-entry">
          <summary class="idx-term">Binomio P5-P7</summary>
          <div class="idx-def">Unión de P5 y P7 bajo la condición ±3. Genera 8 notas completamente distintas. Unidad estructural básica.<div class="idx-refs">→ Condición ±3, P5, P7</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Bloque</summary>
          <div class="idx-def">Unidad del ciclo: dos patrones (P5+P7) en una posición de hilera. Produce 8 sonidos distintos. Tiene dos Nb.<div class="idx-refs">→ Binomio P5-P7, Nb</div></div>
        </details>
        <div class="idx-letra">C</div>
        <details class="idx-entry">
          <summary class="idx-term">Ciclo</summary>
          <div class="idx-def">Secuencia de 8 bloques con orden aleatorio. Produce 64 eventos sonoros.<div class="idx-refs">→ Ciclo Maestro, Permutaciones</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Ciclo Maestro (1231a2a)</summary>
          <div class="idx-def">Ciclo verificado: H2→H1→H2→H3→H2→H1→H2→H3. 8 permutaciones agotadas. Cierre perfecto: notas del bloque 8 a −1 st del bloque 1.<div class="idx-refs">→ Bloque, Permutaciones</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Cimiento grave</summary>
          <div class="idx-def">Metáfora para la Nb: la nota más grave del patrón como coordenada de ubicación, independiente de la dirección.<div class="idx-refs">→ Nb</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Condición ±3</summary>
          <div class="idx-def">Las Nb de P5 y P7 en el mismo bloque están separadas por 3 st horizontal — intervalo disjunto.<div class="idx-refs">→ Binomio, Disjunto, Nb</div></div>
        </details>
        <div class="idx-letra">D</div>
        <details class="idx-entry">
          <summary class="idx-term">d (descendente)</summary>
          <div class="idx-def">Sufijo que indica que el patrón baja tonalmente. La Nb es la última nota — la nota de llegada.<div class="idx-refs">→ Nb, P5, P7</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Dad</summary>
          <div class="idx-def">Diagonal ascendente derecha: +1 st. Sube de hilera, va a la derecha. Verificado: E(h1)→F(h2). Usado en H1→H2 y H2→H3.<div class="idx-refs">→ H1, H2, H3</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Dai</summary>
          <div class="idx-def">Diagonal ascendente izquierda: −2 st. Sube de hilera, va a la izquierda. El pitch baja mientras la hilera sube. Verificado: E(h1)→D(h2).<div class="idx-refs">→ Planos conceptuales, H1, H2</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Ddd</summary>
          <div class="idx-def">Diagonal descendente derecha: +2 st. Baja de hilera, va a la derecha. El pitch sube mientras la hilera baja. Verificado: F(h2)→G(h1).<div class="idx-refs">→ Planos conceptuales, H2, H3</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Ddi</summary>
          <div class="idx-def">Diagonal descendente izquierda: −1 st. Baja de hilera, va a la izquierda. Verificado: F(h2)→E(h1).<div class="idx-refs">→ H2, H3</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Decisión en TR</summary>
          <div class="idx-def">El alumno elige entre opciones durante la ejecución sin partitura. Contrasta con la interpretación clásica.<div class="idx-refs">→ Improvisación, TR</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Diagonal</summary>
          <div class="idx-def">Movimiento entre hileras adyacentes. Genera ±1 st (Dad, Ddi) o ±2 st (Dai, Ddd).<div class="idx-refs">→ Dad, Dai, Ddd, Ddi</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Digitación (1-2-3-5)</summary>
          <div class="idx-def">Dedos 1, 2, 3 y 5. El dedo 4 no se usa. Cada patrón ocupa 3 hileras → determina H1, H2, H3.<div class="idx-refs">→ H1, H2, H3</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Disjunto (intervalo)</summary>
          <div class="idx-def">Intervalo de 3 st. Movimiento horizontal. Intervalo de la condición ±3.<div class="idx-refs">→ Condición ±3, Horizontal</div></div>
        </details>
        <div class="idx-letra">E</div>
        <details class="idx-entry">
          <summary class="idx-term">Eje melódico</summary>
          <div class="idx-def">Eje horizontal del teclado (MI horizontal): izquierda = grave, derecha = agudo.<div class="idx-refs">→ Planos conceptuales</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Enlace</summary>
          <div class="idx-def">Par (hilera_origen, diagonal) que define una transición. La anti-repetición impide repetir dos enlaces consecutivos.<div class="idx-refs">→ Anti-repetición</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Envelope ADSR</summary>
          <div class="idx-def">Attack-Decay-Sustain-Release por muestra (44100 Hz). Acentos: attack 3ms, decay 40%, sustain 8%. Normales: sustain 70%.<div class="idx-refs">→ Oscilador</div></div>
        </details>
        <div class="idx-letra">F</div>
        <details class="idx-entry">
          <summary class="idx-term">Factor 1</summary>
          <div class="idx-def">Orientación del binomio: P5 grave o P7 grave. 2 opciones.<div class="idx-refs">→ Permutaciones</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Factor 2</summary>
          <div class="idx-def">Combinaciones a/d: P5a+P7a, P5a+P7d, P5d+P7a, P5d+P7d. 4 opciones.<div class="idx-refs">→ Permutaciones</div></div>
        </details>
        <div class="idx-letra">H</div>
        <details class="idx-entry">
          <summary class="idx-term">H1</summary>
          <div class="idx-def">Bloque en h1-h2-h3. Extremo inferior. Solo conecta con H2.<br>Opciones: Dad +1 st ó Dai −2 st [2 opciones].<div class="idx-refs">→ Dad, Dai, H2</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">H2</summary>
          <div class="idx-def">Bloque en h2-h3-h4. Pivote central. 4 opciones:<br>→ H3: Dad +1 st ó Dai −2 st<br>→ H1: Ddd +2 st ó Ddi −1 st<div class="idx-refs">→ Dad, Dai, Ddd, Ddi, H1, H3</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">H3</summary>
          <div class="idx-def">Bloque en h3-h4-h5. Extremo superior. Solo conecta con H2.<br>Opciones: Ddd +2 st ó Ddi −1 st [2 opciones].<div class="idx-refs">→ Ddd, Ddi, H2</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Hilera</summary>
          <div class="idx-def">Cada una de las 5 diagonales del MI, numeradas h1 (abajo) a h5 (arriba).<div class="idx-refs">→ MI, Visual-topográfico</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Horizontal</summary>
          <div class="idx-def">Movimiento entre botones de la misma diagonal. ±3 st. No cambia de hilera.<div class="idx-refs">→ Condición ±3, Diagonal</div></div>
        </details>
        <div class="idx-letra">I</div>
        <details class="idx-entry">
          <summary class="idx-term">Improvisación</summary>
          <div class="idx-def">Objetivo final. Las restricciones son topográficas, no tonales — reduce la carga cognitiva.<div class="idx-refs">→ Decisión en TR, Aleatoriedad</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Isomórfico</summary>
          <div class="idx-def">El Sistema C produce la misma digitación para el mismo patrón en cualquier tonalidad.<div class="idx-refs">→ Sistema C</div></div>
        </details>
        <div class="idx-letra">M</div>
        <details class="idx-entry">
          <summary class="idx-term">MI (Manual I)</summary>
          <div class="idx-def">Teclado melódico, mano derecha. Base del análisis topográfico. Do (C) en la primera hilera.<div class="idx-refs">→ Sistema C</div></div>
        </details>
        <div class="idx-letra">N</div>
        <details class="idx-entry">
          <summary class="idx-term">Nb (Nota Base)</summary>
          <div class="idx-def">Coordenada de ubicación del patrón. Siempre la nota más grave:<br>— Ascendente: primera nota<br>— Descendente: última nota<br><br>Destacada en naranja (#C0580A). Distinta del punto de inicio del gesto en patrones descendentes.<div class="idx-refs">→ Condición ±3, Cimiento grave</div></div>
        </details>
        <div class="idx-letra">O</div>
        <details class="idx-entry">
          <summary class="idx-term">Oscilador sintético</summary>
          <div class="idx-def">AVAudioEngine + AVAudioSourceNode. Sin soundbank externo. 4 formas de onda con envelope ADSR por muestra.<div class="idx-refs">→ Envelope ADSR, Timbre</div></div>
        </details>
        <div class="idx-letra">P</div>
        <details class="idx-entry">
          <summary class="idx-term">P5 (patrón de cuartas)</summary>
          <div class="idx-def">3 cuartas justas (+5 st). Ejemplo: C5→F5→Bb5→Eb6.<div class="idx-refs">→ Binomio, Nb</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">P7 (patrón de quintas)</summary>
          <div class="idx-def">3 quintas justas (+7 st). Ejemplo: A4→E5→B5→F#6. P5+P7 = 12 st = octava.<div class="idx-refs">→ Binomio, Nb</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Permutaciones (8)</summary>
          <div class="idx-def">Factor 1 × Factor 2 = 2 × 4 = 8 variantes del binomio.<div class="idx-refs">→ Factor 1, Factor 2</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Pitch class</summary>
          <div class="idx-def">Clase de altura independiente de la octava. El binomio produce 8 pitch classes. Las 4 restantes: C#, D, G, G#.<div class="idx-refs">→ Binomio</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Pivote (H2)</summary>
          <div class="idx-def">Único paso obligado entre H1 y H3. Único punto con 4 opciones de transición.<div class="idx-refs">→ H2</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Planos conceptuales</summary>
          <div class="idx-def">Motor-espacial: movimiento de la mano.<br>Visual-topográfico: el teclado como diagrama.<br>Auditivo-tonal: alturas e intervalos en st.<br><br>Mezclarlos genera confusión pedagógica.<div class="idx-refs">→ Dad, Dai, Ddd, Ddi</div></div>
        </details>
        <div class="idx-letra">R</div>
        <details class="idx-entry">
          <summary class="idx-term">Registro (16&#39;, 8&#39;, 4&#39;)</summary>
          <div class="idx-def">3 lengüetas por botón del MI. 8&#39;=real. 16&#39;=8vb. 4&#39;=8va. 7 combinaciones tímbricas. Límite: ~4000 Hz.<div class="idx-refs">→ MI</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Restricción topográfica</summary>
          <div class="idx-def">Las restricciones del ciclo son geométricas, no tonales. El alumno decide posición, no nota.<div class="idx-refs">→ Planos conceptuales</div></div>
        </details>
        <div class="idx-letra">S</div>
        <details class="idx-entry">
          <summary class="idx-term">Sistema C</summary>
          <div class="idx-def">El Do (C) está en la 1ª hilera del MI. Instrumento isomórfico.<div class="idx-refs">→ Isomórfico, MI</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">st (semitono)</summary>
          <div class="idx-def">Unidad de intervalo del sistema. Signo negativo: guión largo −.</div>
        </details>
        <div class="idx-letra">T</div>
        <details class="idx-entry">
          <summary class="idx-term">Timbre</summary>
          <div class="idx-def">Color sonoro. 4 formas de onda: seno, triangular, cuadrada, sierra.<br>Modo manual (Normal/Acento) o aleatorio por bloque sin repetición consecutiva.<div class="idx-refs">→ Oscilador, Aleatoriedad</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Topografía</summary>
          <div class="idx-def">Descripción espacial del teclado MI como mapa de alturas y posiciones.<div class="idx-refs">→ MI, Visual-topográfico</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">TR (tiempo real)</summary>
          <div class="idx-def">Contexto en el que las decisiones se toman durante la performance sin pre-determinación.<div class="idx-refs">→ Decisión en TR, Improvisación</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Trayectoria</summary>
          <div class="idx-def">Secuencia de decisiones (hilera, diagonal, estructura) de un ciclo. Visualizada en LogView.<div class="idx-refs">→ Aleatoriedad</div></div>
        </details>
        <div class="idx-letra">V</div>
        <details class="idx-entry">
          <summary class="idx-term">Visual-topográfico</summary>
          <div class="idx-def">Plano que describe el teclado como diagrama (MI horizontal). Base del sistema Dad/Dai/Ddd/Ddi.<div class="idx-refs">→ Planos conceptuales</div></div>
        </details>
        <details class="idx-entry">
          <summary class="idx-term">Voces extremas</summary>
          <div class="idx-def">Dedos 1 y 5. En el cambio P5↔P7 se desplazan ±3 st en sentidos contrarios sobre su propia diagonal.<div class="idx-refs">→ Condición ±3, Digitación</div></div>
        </details>

        </body>
        </html>
        """
    }
}

struct WebViewer: View {
    let html: String
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            WebViewWrapper(html: html)
                .navigationTitle("Sistema MI")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Cerrar") { dismiss() }
                    }
                }
        }
    }
}

struct WebViewWrapper: UIViewRepresentable {
    let html: String
    func makeUIView(context: Context) -> WKWebView { WKWebView() }
    func updateUIView(_ wv: WKWebView, context: Context) {
        wv.loadHTMLString(html, baseURL: nil)
    }
}

// ─────────────────────────────────────────────────────────────
// MARK: 7. INTERFAZ PRINCIPAL
// ─────────────────────────────────────────────────────────────

struct ContentView: View {
    @StateObject private var motor = MotorSincronizado.shared
    @State private var listaBase: [VarianteMI] = []
    @State private var historialLogs: [DecisionLog] = []
    @State private var mostrarLog = false
    @State private var mostrandoWeb = false
    @State private var fileUrl: URL?
    @State private var mostrandoShare = false
    @State private var copiadoExitoso = false

    var body: some View {
        ScrollView {
            VStack(spacing: 25) {

                HStack {
                    Text("SISTEMA MI").font(.title.bold())
                    Spacer()
                    Text("\(motor.progresoGlobal) / 64")
                        .font(.system(.title3, design: .monospaced)).bold()
                        .padding(8)
                        .background(motor.colorFondoCiclo.opacity(0.3))
                        .cornerRadius(8)
                }

                if let actual = motor.varianteActual {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            colorearNombre(actual.nombre).font(.title3).bold()
                            Spacer()
                            Text("BLOQUE \(motor.contadorCiclo) / 8").bold()
                        }
                        HStack(spacing: 8) {
                            Text("H\(actual.hilera)").font(.headline)
                            Circle().fill(colorH(actual.hilera)).frame(width: 14, height: 14)
                            if actual.diagonal != 0 {
                                Text(LogicaMI.nombreDiagonal(actual.diagonal))
                                    .font(.caption).foregroundColor(.orange)
                            }
                        }
                    }
                    .padding()
                    .background(motor.colorFondoCiclo)
                    .cornerRadius(12)

                    VStack(spacing: 15) {
                        HStack(spacing: 5) {
                            ForEach(0..<4) { i in
                                let idxG = (motor.contadorCiclo - 1) * 8 + i
                                NotaCelda(
                                    nota: LogicaMI.formatear(actual.notas[i]),
                                    activo: motor.indiceNotaActual == i,
                                    color: colorDireccion(actual.nombre, bloque: 1),
                                    acentuada: motor.mapaAcentos.contains(idxG),
                                    esNb: LogicaMI.indicesNb(actual.nombre).contains(i))
                            }
                        }
                        Divider().background(colorH(actual.hilera))
                        HStack(spacing: 5) {
                            ForEach(4..<8) { i in
                                let idxG = (motor.contadorCiclo - 1) * 8 + i
                                NotaCelda(
                                    nota: LogicaMI.formatear(actual.notas[i]),
                                    activo: motor.indiceNotaActual == i,
                                    color: colorDireccion(actual.nombre, bloque: 2),
                                    acentuada: motor.mapaAcentos.contains(idxG),
                                    esNb: LogicaMI.indicesNb(actual.nombre).contains(i))
                            }
                        }
                    }
                    .padding()
                    .background(Color.black.opacity(0.03))
                    .cornerRadius(15)
                    .overlay(
                        RoundedRectangle(cornerRadius: 15)
                            .stroke(motor.estaReproduciendo
                                    ? colorH(actual.hilera) : .orange,
                                    lineWidth: 6))
                }

                VStack(alignment: .leading, spacing: 15) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Acentos Aleatorios: \(Int(motor.cantidadAcentos))")
                            .font(.headline)
                        Slider(value: $motor.cantidadAcentos, in: 0...40, step: 1)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Timbre").font(.headline)
                            Spacer()
                            Toggle("", isOn: $motor.timbreAleatorio)
                                .labelsHidden()
                            Text("aleatorio por bloque")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        if motor.timbreAleatorio {
                            Text("Cada bloque usará un timbre distinto al anterior")
                                .font(.caption2).foregroundColor(.secondary)
                                .padding(.vertical, 2)
                        } else {
                            HStack {
                                Text("Normal").font(.caption).foregroundColor(.secondary)
                                    .frame(width: 55, alignment: .leading)
                                Picker("", selection: $motor.timbreNormal) {
                                    ForEach(TipoTimbre.allCases) { t in
                                        Text(t.nombre).tag(t)
                                    }
                                }.pickerStyle(.segmented)
                            }
                            HStack {
                                Text("Acento").font(.caption).foregroundColor(.orange)
                                    .frame(width: 55, alignment: .leading)
                                Picker("", selection: $motor.timbreAcento) {
                                    ForEach(TipoTimbre.allCases) { t in
                                        Text(t.nombre).tag(t)
                                    }
                                }.pickerStyle(.segmented)
                            }
                        }
                    }
                    Divider()
                    Toggle("Silencios Intercalados", isOn: $motor.silenciosActivos)
                        .font(.headline)
                    if motor.silenciosActivos {
                        Text("Cantidad: \(Int(motor.cantidadSilencios))")
                            .font(.caption.bold())
                        Slider(value: $motor.cantidadSilencios, in: 0...40, step: 1)
                        Text("Pausa Máx: \(motor.segundosSilencioMax, specifier: "%.2f")s")
                            .font(.caption.bold())
                        Slider(value: $motor.segundosSilencioMax, in: 0.1...3.0, step: 0.1)
                    }
                    Divider()
                    Text("Velocidad de Nota: \(motor.duracionNota, specifier: "%.2f")s")
                        .font(.caption.bold())
                    Slider(value: $motor.duracionNota, in: 0.05...0.8, step: 0.01)

                    HStack(spacing: 10) {
                        Button("GUARDAR TXT") { exportarTodo() }
                            .frame(maxWidth: .infinity).padding()
                            .background(Color.purple)
                            .foregroundColor(.white).cornerRadius(12)
                        Button("VER EXPLICACIÓN") { copiarResumen() }
                            .frame(maxWidth: .infinity).padding()
                            .background(copiadoExitoso ? .green : .blue)
                            .foregroundColor(.white).cornerRadius(12)
                    }
                    Button("EXPORTAR CODE (.swift)") { exportarCodigo() }
                        .frame(maxWidth: .infinity).padding()
                        .background(Color.teal)
                        .foregroundColor(.white).cornerRadius(12)
                }
                .padding()
                .background(Color.secondary.opacity(0.05))
                .cornerRadius(12)

                HStack(spacing: 15) {
                    Button {
                        motor.cambiarColorAleatorio()
                        generarCiclo()
                    } label: {
                        VStack {
                            Image(systemName: "dice.fill")
                            Text("GENERAR")
                        }
                        .frame(maxWidth: .infinity).padding()
                        .background(.blue)
                        .foregroundColor(.white).cornerRadius(12)
                    }.disabled(motor.estaReproduciendo)

                    Button {
                        motor.estaReproduciendo
                            ? motor.detener()
                            : motor.iniciarCiclo(variantes: listaBase)
                    } label: {
                        VStack {
                            Image(systemName: motor.estaReproduciendo
                                  ? "stop.fill" : "play.fill")
                            Text(motor.estaReproduciendo ? "STOP" : "PLAY")
                        }
                        .frame(maxWidth: .infinity).padding()
                        .background(motor.estaReproduciendo ? .red : .green)
                        .foregroundColor(.white).cornerRadius(12)
                    }
                }

                Button {
                    mostrarLog.toggle()
                } label: {
                    Label(mostrarLog ? "Ocultar trayectoria" : "Ver trayectoria",
                          systemImage: "chart.bar")
                        .frame(maxWidth: .infinity).padding()
                        .background(Color.indigo.opacity(0.8))
                        .foregroundColor(.white).cornerRadius(12)
                }

                if mostrarLog, !historialLogs.isEmpty {
                    LogView(logs: historialLogs)
                }

            }.padding()
        }
        .onAppear {
            motor.alFinalizarCiclo = {
                generarCiclo()
                motor.iniciarCiclo(variantes: listaBase)
            }
            generarCiclo()
        }
        .sheet(isPresented: $mostrandoShare) {
            if let url = fileUrl { ShareSheet(activityItems: [url]) }
        }
        .sheet(isPresented: $mostrandoWeb) {
            WebViewer(html: HTMLGenerador.pagina(logs: historialLogs))
        }
    }

    // ── Helpers ──

    func generarCiclo() {
        let (variantes, logs) = LogicaMI.generarCiclo()
        listaBase     = variantes
        historialLogs = logs
        motor.varianteActual = variantes.first
    }

    func colorH(_ h: Int) -> Color {
        switch h { case 1: return .red; case 2: return .gray; default: return .blue }
    }

    func colorDireccion(_ nombre: String, bloque: Int) -> Color {
        let partes = nombre.components(separatedBy: "-")
        guard partes.count >= bloque else { return .primary }
        return partes[bloque - 1].hasSuffix("a") ? .green : .red
    }

    func colorearNombre(_ nombre: String) -> Text {
        var t = Text("")
        for (idx, parte) in nombre.components(separatedBy: "-").enumerated() {
            for ch in parte {
                let s = String(ch)
                let c: Color = (s == "7" || s == "d") ? .red
                             : (s == "5" || s == "a") ? .green : .primary
                t = t + Text(s).foregroundColor(c)
            }
            if idx == 0 { t = t + Text("-").foregroundColor(.orange) }
        }
        return t
    }

    func copiarResumen() {
        mostrandoWeb = true
    }

    func exportarTodo() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Sesion_MI_\(Int(Date().timeIntervalSince1970)).txt")

        let fmt = DateFormatter()
        fmt.dateStyle = .medium; fmt.timeStyle = .short
        let sep40 = String(repeating: "─", count: 40)
        var con = "SISTEMA MI — SESIÓN DE TRABAJO\n"
        con += "\(fmt.string(from: Date()))\n"
        con += sep40 + "\n\n"

        // ── Ciclo generado ──
        con += "CICLO GENERADO\n\n"
        for log in historialLogs {
            let nbIdx = LogicaMI.indicesNb(log.estructura)
            let notasStr = log.notas.enumerated().map { i, n in
                let s = LogicaMI.formatear(n)
                return nbIdx.contains(i) ? "*\(s)*" : s
            }.joined(separator: " ")
            let diag = log.diagonal != 0 ? " [\(LogicaMI.nombreDiagonal(log.diagonal))]" : ""
            con += "  \(log.bloque). \(log.estructura) [H\(log.hilera)]\(diag)\n"
            con += "     \(notasStr)\n"
        }

        // ── Trayectoria ──
        con += "\n" + sep40 + "\n"
        con += "TRAYECTORIA\n\n"

        let distH = Dictionary(grouping: historialLogs, by: { $0.hilera }).mapValues { $0.count }
        con += "  Hileras:\n"
        for h in [1,2,3] { con += "    H\(h): \(distH[h, default: 0])\n" }

        let distD = Dictionary(
            grouping: historialLogs.filter { $0.diagonal != 0 },
            by: { $0.diagonal }).mapValues { $0.count }
        con += "  Diagonales:\n"
        for d in [1,-1,2,-2] {
            con += "    \(LogicaMI.nombreDiagonal(d)): \(distD[d, default: 0])\n"
        }

        let distE = Dictionary(grouping: historialLogs, by: { $0.estructura }).mapValues { $0.count }
        con += "  Estructuras:\n"
        for (k,v) in distE.sorted(by: { $0.key < $1.key }) {
            con += "    \(k): \(v)\n"
        }

        let seq = historialLogs.map { "H\($0.hilera)" }.joined(separator: " → ")
        con += "\n  Secuencia: \(seq)\n"

        // ── Explicación del sistema ──
        con += "\n" + sep40 + "\n"
        con += "SOBRE EL SISTEMA\n\n"

        con += "Estructura del ciclo\n"
        con += "  Cada ciclo contiene 8 bloques. Cada bloque combina dos patrones\n"
        con += "  (P5 y P7) produciendo 8 notas distintas (4 + 4).\n\n"

        con += "Patrones P5 y P7\n"
        con += "  P5 — tres cuartas justas (+5 st cada una)\n"
        con += "  P7 — tres quintas justas (+7 st cada una)\n"
        con += "  P5 + P7 = 12 st = octava (intervalos complementarios)\n"
        con += "  a = ascendente   d = descendente\n\n"

        con += "Condición ±3 (Nota Base)\n"
        con += "  Las Notas Base (Nb) de P5 y P7 dentro del mismo bloque están\n"
        con += "  siempre a 3 st de distancia horizontal — un botón adyacente en\n"
        con += "  la misma diagonal. Intervalo disjunto, no conjunto.\n"
        con += "  Nb = primera nota si ascendente, última nota si descendente.\n\n"

        con += "Posiciones H1 / H2 / H3\n"
        con += "  H1 — diagonal inferior (zona baja del teclado, 2 opciones)\n"
        con += "  H2 — pivote central (4 opciones de transición)\n"
        con += "  H3 — diagonal superior (zona alta del teclado, 2 opciones)\n"
        con += "  H1 y H3 solo conectan con H2. Nunca H1 ↔ H3 directamente.\n\n"

        con += "Diagonales de transición\n"
        con += "  Dad +1 st — sube hilera, derecha (sube tono)\n"
        con += "  Dai −2 st — sube hilera, izquierda (baja tono)\n"
        con += "  Ddd +2 st — baja hilera, derecha (sube tono)\n"
        con += "  Ddi −1 st — baja hilera, izquierda (baja tono)\n"
        con += "  (a/d = dirección de hilera, independiente del efecto tonal)\n"
        con += "   no dirección tonal — planos independientes)\n\n"

        con += "Niveles de aleatoriedad\n"
        con += "  1. Orden de los 8 bloques del ciclo (8! = 40.320 permutaciones)\n"
        con += "  2. Transición diagonal entre bloques:\n"
        con += "       H1: Dad +1 st  ó  Dai −2 st  [2 opciones → H2]\n"
        con += "       H2: Dad +1 st  ó  Dai −2 st  → H3  [4 opciones total]\n"
        con += "           Ddd +2 st  ó  Ddi −1 st  → H1\n"
        con += "       H3: Ddd +2 st  ó  Ddi −1 st  [2 opciones → H2]\n"
        con += "  3. Condición anti-repetición: ningún enlace consecutivo igual\n"
        con += "       Enlace = (hilera_origen, diagonal)\n"
        con += "       H1/H3 pasan de 2 a 1 opción libre si hay enlace previo\n"
        con += "       H2 pasa de 4 a 3 opciones libres si hay enlace previo\n"
        con += "  4. Patrón de inicio dentro del bloque (P5 o P7 primero)\n"
        con += "  5. Orientación de la condición ±3\n"
        con += "  6. Combinaciones a/d (P5a/P5d × P7a/P7d)\n"
        con += "  7. Timbre por bloque (opcional): seno, triangular, cuadrada, sierra\n"
        con += "       Sin repetición tímbrica entre bloques consecutivos\n"
        con += "  Niveles 1-3: decisiones espaciales (dónde estás en el teclado)\n"
        con += "  Niveles 4-6: decisiones gestuales y tonales\n"
        con += "  Nivel 7:     dimensión tímbrica (color sonoro)\n\n"

        con += "Objetivo pedagógico\n"
        con += "  Entrenar la toma de decisión en tiempo real (TR) bajo\n"
        con += "  restricciones topográficas — base para la improvisación.\n"
        con += "  Las restricciones son geométricas, no tonales: el alumno\n"
        con += "  decide 'a qué posición me muevo', no 'qué nota suena bien'.\n"

        try? con.write(to: url, atomically: true, encoding: .utf8)
        fileUrl = url; mostrandoShare = true
    }

    func exportarCodigo() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(CodigoFuenteRepo.nombreArchivo)
        try? CodigoFuenteRepo.textoCompleto.write(to: url, atomically: true, encoding: .utf8)
        fileUrl = url; mostrandoShare = true
    }
}

// ─────────────────────────────────────────────────────────────
// MARK: 7. COMPONENTES
// ─────────────────────────────────────────────────────────────

struct NotaCelda: View {
    let nota: String; let activo: Bool; let color: Color
    let acentuada: Bool; let esNb: Bool

    private let naranja = Color(red: 0.75, green: 0.35, blue: 0.04)  // #C0580A

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Text(nota)
                .font(.system(size: activo ? 18 : 14,
                              weight: acentuada ? .heavy : .bold,
                              design: .monospaced))
                .foregroundColor(
                    activo ? .white :
                    esNb    ? naranja :
                    acentuada ? color.opacity(0.8) : color)
                .frame(maxWidth: .infinity).frame(height: 40)
                .background(activo ? (esNb ? naranja : color) :
                             acentuada ? color.opacity(0.1) : Color.clear)
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(esNb && !activo ? naranja.opacity(0.6) :
                                acentuada ? Color.white.opacity(0.6) : Color.clear,
                                lineWidth: esNb || acentuada ? 2 : 0))
                .scaleEffect(acentuada && activo ? 1.15 : 1.0)
            // Punto marcador Nb
            if esNb && !activo {
                Circle()
                    .fill(naranja)
                    .frame(width: 6, height: 6)
                    .padding(3)
            }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    var activityItems: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }
    func updateUIViewController(_ ui: UIActivityViewController, context: Context) {}
}
"""#
}
