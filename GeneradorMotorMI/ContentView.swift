import SwiftUI
import AVFoundation
import Combine
import CoreGraphics
import PDFKit  // Para futuras expansiones, pero renderer usa CoreGraphics

// --- 1. MOTOR MUSICAL ---
class MotorSincronizado: ObservableObject {
    static let shared = MotorSincronizado()
    
    private let engine = AVAudioEngine()
    private let sampler = AVAudioUnitSampler()
    private var displayLink: CADisplayLink?
    
    @Published var varianteActual: VarianteMI?
    @Published var indiceNotaActual: Int = -1
    @Published var estaReproduciendo = false
    @Published var contadorCiclo = 0
    
    private var cicloALanzar: [VarianteMI] = []
    private var tiempoInicio: CFTimeInterval = 0
    private let duracionNota: CFTimeInterval = 0.45  // Valor equilibrado para notas claras
    
    private init() {
        engine.attach(sampler)
        engine.connect(sampler, to: engine.mainMixerNode, format: nil)
        do {
            try engine.start()
            try sampler.loadSoundBankInstrument(at: Bundle.main.bundleURL, program: 21, bankMSB: 0x79, bankLSB: 0)
        } catch {
            print("Error al iniciar audio:", error)
        }
    }
    
    func iniciarCiclo(variantes: [VarianteMI]) {
        cicloALanzar = variantes
        estaReproduciendo = true
        indiceNotaActual = -1
        contadorCiclo = 0
        tiempoInicio = CACurrentMediaTime()
        
        displayLink?.invalidate()
        displayLink = CADisplayLink(target: self, selector: #selector(actualizarFrame))
        displayLink?.add(to: .main, forMode: .common)
    }
    
    @objc private func actualizarFrame() {
        guard let link = displayLink else { return }
        let t = link.timestamp - tiempoInicio
        let idxGlobal = Int(t / duracionNota)
        
        if idxGlobal >= cicloALanzar.count * 8 {
            detener()
            return
        }
        
        let vIdx = idxGlobal / 8
        let nIdx = idxGlobal % 8
        
        if nIdx != indiceNotaActual || (vIdx + 1) != contadorCiclo {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                indiceNotaActual = nIdx
                varianteActual = cicloALanzar[vIdx]
                contadorCiclo = vIdx + 1
                
                let nota = varianteActual!.notas[nIdx]
                let notaSegura = UInt8(max(0, min(127, nota)))
                
                sampler.startNote(notaSegura, withVelocity: 85, onChannel: 0)
                DispatchQueue.main.asyncAfter(deadline: .now() + duracionNota * 0.85) {
                    self.sampler.stopNote(notaSegura, onChannel: 0)
                }
            }
        }
    }
    
    func detener() {
        displayLink?.invalidate()
        displayLink = nil
        DispatchQueue.main.async {
            self.estaReproduciendo = false
            self.indiceNotaActual = -1
            self.contadorCiclo = 0
        }
        for i in 0...127 { sampler.stopNote(UInt8(i), onChannel: 0) }
    }
}

// --- 2. MODELO ---
struct VarianteMI: Identifiable, Equatable {
    let id = UUID()
    let nombre: String
    let notas: [Int]
    let hilera: Int
}

// --- 3. INTERFAZ ---
struct ContentView: View {
    @StateObject private var motor = MotorSincronizado.shared
    @State private var listaBase: [VarianteMI] = []
    @State private var pdfURL: URL?
    @State private var mostrandoShare = false
    
    var body: some View {
        VStack(spacing: 20) {
            Text("MOTOR MI: SISTEMA C PRO")
                .font(.system(size: 22, weight: .black))
                .padding(.top)
            
            if let actual = motor.varianteActual {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(actual.nombre)
                            .font(.title2)
                            .bold()
                            .foregroundStyle(.orange)
                        Spacer()
                        Text("VAR \(motor.contadorCiclo)/8")
                            .foregroundStyle(.secondary)
                    }
                    Text("HILERA: \(actual.hilera)")
                        .font(.title3)
                        .bold()
                }
                .padding()
                .background(Color.secondary.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 15))
                
                VStack(spacing: 15) {
                    HStack(spacing: 8) {
                        ForEach(0..<4) { i in
                            NotaCelda(nota: formatear(actual.notas[i]), activo: motor.indiceNotaActual == i, color: .blue)
                        }
                    }
                    Divider()
                    HStack(spacing: 8) {
                        ForEach(4..<8) { i in
                            NotaCelda(nota: formatear(actual.notas[i]), activo: motor.indiceNotaActual == i, color: .green)
                        }
                    }
                }
                .padding()
                .background(Color.black.opacity(0.03))
                .clipShape(RoundedRectangle(cornerRadius: 20))
            }
            
            HStack(spacing: 15) {
                Button("GENERAR") { generarCiclo() }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                
                Button(motor.estaReproduciendo ? "STOP" : "PLAY") {
                    motor.estaReproduciendo ? motor.detener() : motor.iniciarCiclo(variantes: listaBase)
                }
                .buttonStyle(.borderedProminent)
                .tint(motor.estaReproduciendo ? .red : .green)
            }
            
            Button("EXPORTAR PDF") { exportarPDF() }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .frame(maxWidth: .infinity)
        }
        .padding()
        .onAppear(perform: generarCiclo)
        .sheet(isPresented: $mostrandoShare) {
            if let url = pdfURL {
                ShareSheet(activityItems: [url])
            }
        }
    }
    
    // --- EXPORTACIÓN A PDF ---
    func exportarPDF() {
        let codigoReal = #"""
import SwiftUI
import AVFoundation
import Combine

// --- 1. MOTOR MUSICAL SINCRONIZADO ---
class MotorSincronizado: ObservableObject {
    static let shared = MotorSincronizado()
    private let engine = AVAudioEngine()
    private let sampler = AVAudioUnitSampler()
    private var displayLink: CADisplayLink?
    
    @Published var varianteActual: VarianteMI?
    @Published var indiceNotaActual: Int = -1
    @Published var estaReproduciendo = false
    @Published var contadorCiclo = 0
    
    private var cicloALanzar: [VarianteMI] = []
    private var tiempoInicio: CFTimeInterval = 0
    private let duracionNota: CFTimeInterval = 0.12
    
    init() {
        engine.attach(sampler)
        engine.connect(sampler, to: engine.mainMixerNode, format: nil)
        try? engine.start()
        // Patch 21: Accordion
        try? sampler.loadSoundBankInstrument(at: Bundle.main.bundleURL, program: 21, bankMSB: 0x79, bankLSB: 0)
    }
    
    func iniciarCiclo(variantes: [VarianteMI]) {
        self.cicloALanzar = variantes
        self.estaReproduciendo = true
        self.indiceNotaActual = -1
        self.tiempoInicio = CACurrentMediaTime()
        
        displayLink = CADisplayLink(target: self, selector: #selector(actualizarFrame))
        displayLink?.add(to: .main, forMode: .common)
    }
    
    @objc private func actualizarFrame() {
        guard let link = displayLink else { return }
        let tiempoTranscurrido = link.timestamp - tiempoInicio
        let indiceGlobal = Int(tiempoTranscurrido / duracionNota)
        
        if indiceGlobal >= (cicloALanzar.count * 8) {
            detener()
            return
        }
        
        let vIdx = indiceGlobal / 8
        let nIdx = indiceGlobal % 8
        
        if nIdx != indiceNotaActual || (vIdx + 1) != contadorCiclo {
            DispatchQueue.main.async {
                self.indiceNotaActual = nIdx
                self.varianteActual = self.cicloALanzar[vIdx]
                self.contadorCiclo = vIdx + 1
                
                let notaMIDI = self.varianteActual!.notas[nIdx]
                self.sampler.startNote(UInt8(max(0, min(127, notaMIDI))), withVelocity: 85, onChannel: 0)
                
                DispatchQueue.main.asyncAfter(deadline: .now() + (self.duracionNota * 0.8)) {
                    self.sampler.stopNote(UInt8(max(0, min(127, notaMIDI))), onChannel: 0)
                }
            }
        }
    }
    
    func detener() {
        displayLink?.invalidate()
        displayLink = nil
        DispatchQueue.main.async {
            self.estaReproduciendo = false
            self.indiceNotaActual = -1
            self.contadorCiclo = 0
        }
        for i in 0...127 { sampler.stopNote(UInt8(i), onChannel: 0) }
    }
}

// --- 2. MODELO DE DATOS ---
struct VarianteMI: Identifiable, Equatable {
    let id = UUID()
    let nombre: String
    let notas: [Int]
    let hilera: Int
}

// --- 3. INTERFAZ ---
struct ContentView: View {
    @StateObject private var motor = MotorSincronizado.shared
    @State private var listaBase: [VarianteMI] = []

    var body: some View {
        VStack(spacing: 25) {
            Text("MOTOR MI: ENTRENADOR PRO")
                .font(.system(size: 20, weight: .black))

            if let actual = motor.varianteActual {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(actual.nombre).font(.title3).bold().foregroundColor(.orange)
                        Spacer()
                        Text("VAR \(motor.contadorCiclo)/8").bold()
                    }
                    HStack {
                        Text("HILERA: \(actual.hilera)").font(.headline)
                        Circle().fill(colorParaHilera(actual.hilera)).frame(width: 15, height: 15)
                    }
                }
                .padding().background(Color.secondary.opacity(0.1)).cornerRadius(12)

                VStack(spacing: 15) {
                    HStack(spacing: 8) {
                        ForEach(0..<4) { i in
                            NotaCelda(nota: formatear(actual.notas[i]), activo: motor.indiceNotaActual == i, color: .blue)
                        }
                    }
                    Divider().background(Color.orange)
                    HStack(spacing: 8) {
                        ForEach(4..<8) { i in
                            NotaCelda(nota: formatear(actual.notas[i]), activo: motor.indiceNotaActual == i, color: .green)
                        }
                    }
                }
                .padding().frame(height: 180).background(Color.black.opacity(0.03)).cornerRadius(15)
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(motor.estaReproduciendo ? Color.green : Color.orange, lineWidth: 4))
            }

            // --- CONTROLES ---
            VStack(spacing: 15) {
                HStack(spacing: 15) {
                    Button(action: generarCiclo) {
                        VStack { Image(systemName: "dice.fill"); Text("GENERAR") }
                            .frame(maxWidth: .infinity).padding().background(motor.estaReproduciendo ? Color.gray : Color.blue).foregroundColor(.white).cornerRadius(12)
                    }.disabled(motor.estaReproduciendo)

                    Button(action: {
                        motor.estaReproduciendo ? motor.detener() : motor.iniciarCiclo(variantes: listaBase)
                    }) {
                        VStack {
                            Image(systemName: motor.estaReproduciendo ? "stop.fill" : "play.fill")
                            Text(motor.estaReproduciendo ? "STOP" : "PLAY")
                        }
                        .frame(maxWidth: .infinity).padding().background(motor.estaReproduciendo ? Color.red : Color.green).foregroundColor(.white).cornerRadius(12)
                    }
                }

                // NUEVO BOTÓN COMPARTIR
                if !listaBase.isEmpty {
                    ShareLink(item: generarTextoCompartir()) {
                        Label("COMPARTIR CICLO", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(motor.estaReproduciendo ? Color.gray : Color.purple)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }
                    .disabled(motor.estaReproduciendo)
                }
            }
        }
        .padding()
        .onAppear(perform: generarCiclo)
    }

    // --- LÓGICA DE COMPARTIR ---
    func generarTextoCompartir() -> String {
        let fecha = Date().formatted(date: .abbreviated, time: .shortened)
        var contenido = "CICLO MI - \(fecha)\n"
        contenido += "========================\n\n"
        
        for (idx, v) in listaBase.enumerated() {
            contenido += "\(idx + 1). \(v.nombre) (H\(v.hilera))\n"
            let n = v.notas.map { formatear($0) }
            contenido += "   [\(n[0...3].joined(separator: " "))] - [\(n[4...7].joined(separator: " "))]\n\n"
        }
        return contenido
    }

    // --- LÓGICA DE GENERACIÓN ---
    func generarCiclo() {
        var nuevas: [VarianteMI] = []
        var notaBaseGlobal = 60
        let estructuras = ["P5a-P7a", "P5d-P7d", "P5a-P7d", "P5d-P7a", "P7a-P5a", "P7d-P5d", "P7a-P5d", "P7d-P5a"].shuffled()

        for i in 0..<8 {
            let h = calcularHilera(notaBaseGlobal)
            let notas = calcularNotasEstructurales(nBase: notaBaseGlobal, nombre: estructuras[i])
            nuevas.append(VarianteMI(nombre: estructuras[i], notas: notas, hilera: h))
            
            let transporte: Int
            switch h {
            case 1: transporte = Bool.random() ? 1 : -2
            case 2: transporte = (Bool.random() ? [-1, 2] : [1, -2]).randomElement()!
            case 3: transporte = Bool.random() ? -1 : 2
            default: transporte = 1
            }
            notaBaseGlobal += transporte
            if notaBaseGlobal < 50 { notaBaseGlobal += 12 }
            if notaBaseGlobal > 70 { notaBaseGlobal -= 12 }
        }
        listaBase = nuevas
        motor.varianteActual = nuevas[0]
    }

    func calcularNotasEstructurales(nBase: Int, nombre: String) -> [Int] {
        let nP5 = (0..<4).map { nBase + ($0 * 5) }
        let nP7 = (0..<4).map { (nBase - 3) + ($0 * 7) }
        let nP7_inv = (0..<4).map { nBase + ($0 * 7) }
        let nP5_inv = (0..<4).map { (nBase + 3) + ($0 * 5) }
        
        switch nombre {
        case "P5a-P7a": return nP5 + nP7
        case "P5d-P7d": return Array(nP5.reversed()) + Array(nP7.reversed())
        case "P5a-P7d": return nP5 + Array(nP7.reversed())
        case "P5d-P7a": return Array(nP5.reversed()) + nP7
        case "P7a-P5a": return nP7_inv + nP5_inv
        case "P7d-P5d": return Array(nP7_inv.reversed()) + Array(nP5_inv.reversed())
        case "P7a-P5d": return nP7_inv + Array(nP5_inv.reversed())
        case "P7d-P5a": return Array(nP7_inv.reversed()) + nP5_inv
        default: return nP5 + nP7
        }
    }

    func calcularHilera(_ n: Int) -> Int {
        let mod = (n % 12 + 12) % 12
        if [0, 3, 6, 9].contains(mod) { return 1 }
        if [1, 4, 7, 10].contains(mod) { return 2 }
        return 3
    }

    func colorParaHilera(_ h: Int) -> Color {
        switch h {
        case 1: return .red
        case 2: return .gray
        default: return .blue
        }
    }

    func formatear(_ n: Int) -> String {
        let nombres = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        return "\(nombres[(n % 12 + 12) % 12])\((n / 12) - 1)"
    }
}

struct NotaCelda: View {
    let nota: String; let activo: Bool; let color: Color
    var body: some View {
        Text(nota).font(.system(size: activo ? 20 : 16, weight: .bold, design: .monospaced))
            .foregroundColor(activo ? .white : color).frame(maxWidth: .infinity).frame(height: 45)
            .background(activo ? color : Color.clear).cornerRadius(8)
    }
}

"""#  // Reemplaza con el código real que quieres exportar, o genera dinámicamente
        
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595.2, height: 841.8))  // A4
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Respaldo_Codigo_MI.pdf")
        
        do {
            let data = renderer.pdfData { context in
                var yCode: CGFloat = 50
                let margenInferior: CGFloat = 800  // Deja espacio para footer
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedSystemFont(ofSize: 8, weight: .regular),  // Pequeña para caber líneas largas
                    .foregroundColor: UIColor.darkGray
                ]
                
                context.beginPage()
                "RESPALDO CÓDIGO MI - \(Date().formatted())".draw(at: CGPoint(x: 50, y: 20), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 12)])
                
                let lineas = codigoReal.components(separatedBy: "\n")
                for linea in lineas {
                    if yCode > margenInferior {
                        context.beginPage()
                        yCode = 50
                    }
                    linea.draw(at: CGPoint(x: 50, y: yCode), withAttributes: attrs)
                    yCode += 10  // Espacio entre líneas (ajusta si necesitas más/menos)
                }
            }
            try data.write(to: url)
            pdfURL = url
            mostrandoShare = true
        } catch {
            print("Error generando PDF:", error)
        }
    }
    
    // --- GENERACIÓN ---
    private func generarCiclo() {
        var nuevas: [VarianteMI] = []
        var base = 60
        let estructuras = ["P5a-P7a", "P5d-P7d", "P5a-P7d", "P5d-P7a", "P7a-P5a", "P7d-P5d", "P7a-P5d", "P7d-P5a"].shuffled()
        
        for estructura in estructuras {
            let h = calcularHilera(base)
            nuevas.append(VarianteMI(nombre: estructura, notas: calcularNotas(nBase: base, nombre: estructura), hilera: h))
            
            let transporte: Int
            switch h {
            case 1: transporte = Bool.random() ? 1 : -2
            case 2: transporte = (Bool.random() ? [-1, 2] : [1, -2]).randomElement()!
            case 3: transporte = Bool.random() ? -1 : 2
            default: transporte = 1
            }
            base += transporte
            if base < 50 { base += 12 }
            if base > 70 { base -= 12 }
        }
        
        listaBase = nuevas
        motor.varianteActual = nuevas.first
    }
    
    private func calcularNotas(nBase: Int, nombre: String) -> [Int] {
        let nP5 = (0..<4).map { nBase + $0 * 5 }
        let nP7 = (0..<4).map { nBase - 3 + $0 * 7 }
        let nP7_i = (0..<4).map { nBase + $0 * 7 }
        let nP5_i = (0..<4).map { nBase + 3 + $0 * 5 }
        
        switch nombre {
        case "P5a-P7a": return nP5 + nP7
        case "P5d-P7d": return Array(nP5.reversed()) + Array(nP7.reversed())
        case "P5a-P7d": return nP5 + Array(nP7.reversed())
        case "P5d-P7a": return Array(nP5.reversed()) + nP7
        case "P7a-P5a": return nP7_i + nP5_i
        case "P7d-P5d": return Array(nP7_i.reversed()) + Array(nP5_i.reversed())
        case "P7a-P5d": return nP7_i + Array(nP5_i.reversed())
        case "P7d-P5a": return Array(nP7_i.reversed()) + nP5_i
        default: return nP5 + nP7  // Fallback, pero ahora todos cubiertos
        }
    }
    
    private func calcularHilera(_ n: Int) -> Int {
        let mod = (n % 12 + 12) % 12
        if [0, 3, 6, 9].contains(mod) { return 1 }
        if [1, 4, 7, 10].contains(mod) { return 2 }
        return 3
    }
    
    private func formatear(_ n: Int) -> String {
        let nombres = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        return "\(nombres[(n % 12 + 12) % 12])\((n / 12) - 1)"
    }
}

// --- SHARE SHEET ---
struct ShareSheet: UIViewControllerRepresentable {
    var activityItems: [Any]
    
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }
    
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// --- CELDA DE NOTA ---
struct NotaCelda: View {
    let nota: String
    let activo: Bool
    let color: Color
    
    var body: some View {
        Text(nota)
            .font(.system(size: activo ? 20 : 16, weight: .bold, design: .monospaced))
            .foregroundStyle(activo ? .white : color)
            .frame(maxWidth: .infinity)
            .frame(height: 45)
            .background(activo ? color : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
