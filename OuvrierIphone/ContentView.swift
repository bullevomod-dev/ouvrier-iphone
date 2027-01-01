import SwiftUI
import Network
import Darwin
import Metal
import AVFoundation
import AudioToolbox

struct VueEtat: View {
    @State private var charge: Float = UIDevice.current.batteryLevel
    @State private var thermique: String = "—"
    @State private var pingMs: String = "—"
    @State private var etatConnexion: String = "recherche du cerveau"
    @State private var tachesRecues: Int = 0
    @State private var tachesTerminees: Int = 0
    @State private var occupe: Bool = false
    @State private var chargeCpu: String = "—"
    @State private var ticksPrecedents: (actif: UInt64, total: UInt64)? = nil
    @State private var dernierMessage: String = "—"
    let voix = AVSpeechSynthesizer()
    let base = "http://192.168.1.48:8765"
    @State private var nom: String = UserDefaults.standard.string(forKey: "nomOuvrier") ?? UIDevice.current.name

    var body: some View {
        VStack(spacing: 16) {
            Text("Ouvrier iPhone").font(.title)
            Text(nom).font(.headline)
            HStack {
                ForEach(["Ouvrier6S","Ouvrier7","Ouvrier8","Ouvrier12","Ouvrier16"], id: \.self) { choix in
                    Button(choix) {
                        nom = choix
                        UserDefaults.standard.set(choix, forKey: "nomOuvrier")
                    }.font(.caption)
                }
            }
            Text("Température : \(thermique)")
            Text("Charge CPU : \(chargeCpu) · \(ProcessInfo.processInfo.processorCount) cœurs")
            Text("GPU : \(occupe ? "sollicité par la tâche" : "au repos") · chaleur \(thermique)")
            Text("Charge : \(Int(charge * 100)) %")
            Text("Connexion : \(etatConnexion)")
            Text("Ping serveur : \(pingMs)")
            Text("Tâches reçues : \(tachesRecues) · terminées : \(tachesTerminees)")
            Text("Dernier message : \(dernierMessage)")
        }
        .onAppear { demarrer() }
    }

    func demarrer() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        UIApplication.shared.isIdleTimerDisabled = true
        boucle()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            charge = UIDevice.current.batteryLevel
            switch ProcessInfo.processInfo.thermalState {
            case .nominal: thermique = "froide"
            case .fair: thermique = "tiède"
            case .serious: thermique = "chaude"
            case .critical: thermique = "très chaude"
            @unknown default: thermique = "inconnue"
            }
            mesurerCpu()
        }
    }

    func mesurerCpu() {
        var info = host_cpu_load_info()
        var nombre = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let resultat = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(nombre)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &nombre)
            }
        }
        guard resultat == KERN_SUCCESS else { return }
        let ticks = info.cpu_ticks
        let actif = UInt64(ticks.0) + UInt64(ticks.1) + UInt64(ticks.3)
        let total = actif + UInt64(ticks.2)
        if let precedent = ticksPrecedents, total > precedent.total {
            let pourcentage = Double(actif - precedent.actif) / Double(total - precedent.total) * 100
            chargeCpu = String(format: "%.0f %%", pourcentage)
        }
        ticksPrecedents = (actif, total)
    }

    func boucle() {
        let debut = Date()
        var requete = URLRequest(url: URL(string: base + "/ping")!)
        requete.timeoutInterval = 3
        URLSession.shared.dataTask(with: requete) { _, reponse, _ in
            DispatchQueue.main.async {
                if (reponse as? HTTPURLResponse)?.statusCode == 200 {
                    pingMs = String(format: "%.0f ms", Date().timeIntervalSince(debut) * 1000)
                    etatConnexion = "cerveau joint"
                    signalerPresence()
                    if !occupe { chercherTache() }
                } else {
                    pingMs = "—"
                    etatConnexion = "cerveau introuvable"
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { boucle() }
            }
        }.resume()
    }

    func envoyer(_ chemin: String, _ objet: [String: Any]) {
        var requete = URLRequest(url: URL(string: base + chemin)!)
        requete.httpMethod = "POST"
        requete.setValue("application/json", forHTTPHeaderField: "Content-Type")
        requete.httpBody = try? JSONSerialization.data(withJSONObject: objet)
        URLSession.shared.dataTask(with: requete).resume()
    }

    func signalerPresence() {
        envoyer("/presence", ["nom": UserDefaults.standard.string(forKey: "nomOuvrier") ?? nom,
                              "charge": Int(charge * 100),
                              "temperature": thermique])
    }

    func chercherTache() {
        URLSession.shared.dataTask(with: URL(string: base + "/tache")!) { donnees, _, _ in
            guard let donnees = donnees,
                  let objet = try? JSONSerialization.jsonObject(with: donnees) as? [String: Any] else { return }
            let type = objet["type"] as? String ?? "paquets"
            if type == "parler" || type == "alerte" {
                let texte = objet["texte"] as? String ?? "Message du cerveau"
                DispatchQueue.main.async {
                    dernierMessage = texte
                    tachesRecues += 1
                    let phrase = AVSpeechUtterance(string: texte)
                    phrase.voice = AVSpeechSynthesisVoice(language: "fr-FR")
                    phrase.rate = 0.48
                    voix.speak(phrase)
                    if type == "alerte" { AudioServicesPlaySystemSound(1005) }
                    tachesTerminees += 1
                }
                envoyer("/resultat", ["nom": nom, "type": type, "texte": texte])
                return
            }
            let paquets = objet["paquets"] as? Int ?? 0
            if type == "paquets" && paquets == 0 { return }
            DispatchQueue.main.async {
                occupe = true
                tachesRecues += 1
                etatConnexion = type == "mandelbrot" ? "fractale en cours" : "au travail"
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let debut = Date()
                var reponse: [String: Any] = ["nom": nom, "type": type]
                if type == "mandelbrot" || type == "mandelbrot-metal" {
                    let largeur = objet["largeur"] as? Int ?? 900
                    let hauteur = objet["hauteur"] as? Int ?? 900
                    let iterations = objet["iterations"] as? Int ?? 1000
                    let bande = objet["bande"] as? Int ?? 0
                    let bandes = objet["bandes"] as? Int ?? 1
                    let somme = type == "mandelbrot-metal"
                        ? calculerMandelbrotMetal(largeur: largeur, hauteur: hauteur,
                                                  iterations: iterations,
                                                  bande: bande, bandes: bandes)
                        : calculerMandelbrot(largeur: largeur, hauteur: hauteur,
                                             iterations: iterations,
                                             bande: bande, bandes: bandes)
                    reponse["bande"] = bande
                    reponse["somme"] = String(somme)
                } else {
                    reponse["paquets"] = paquets
                    reponse["resultat"] = String(executerTache(paquets: paquets))
                }
                reponse["duree_secondes"] = Date().timeIntervalSince(debut)
                envoyer("/resultat", reponse)
                DispatchQueue.main.async {
                    tachesTerminees += 1
                    occupe = false
                    etatConnexion = "cerveau joint"
                }
            }
        }.resume()
    }
}

func executerTache(paquets: Int) -> Int64 {
    var total: Int64 = 0
    let verrou = NSLock()
    DispatchQueue.concurrentPerform(iterations: paquets) { i in
        var x: Int64 = Int64(i) &+ 1
        for _ in 0..<10000 { x = (x &* 6364136223846793005) &+ 1442695040888963407 }
        verrou.lock(); total &+= x; verrou.unlock()
    }
    return total
}

// Fractale de Mandelbrot : chaque ouvrier calcule une bande horizontale.
func calculerMandelbrot(largeur: Int, hauteur: Int, iterations: Int,
                        bande: Int, bandes: Int) -> Int64 {
    let debutY = hauteur * bande / bandes
    let finY = hauteur * (bande + 1) / bandes
    var somme: Int64 = 0
    let verrou = NSLock()
    DispatchQueue.concurrentPerform(iterations: finY - debutY) { ligne in
        let y = debutY + ligne
        let imaginaire = -1.2 + 2.4 * Double(y) / Double(hauteur - 1)
        var sommeLigne: Int64 = 0
        for x in 0..<largeur {
            let reel = -2.0 + 3.0 * Double(x) / Double(largeur - 1)
            var zr = 0.0
            var zi = 0.0
            var iteration = 0
            while iteration < iterations && zr * zr + zi * zi <= 4.0 {
                let suivant = zr * zr - zi * zi + reel
                zi = 2.0 * zr * zi + imaginaire
                zr = suivant
                iteration += 1
            }
            sommeLigne += Int64(iteration)
        }
        verrou.lock(); somme += sommeLigne; verrou.unlock()
    }
    return somme
}

// Meme fractale, calculee par le GPU via Metal (float, pas de double sur GPU).
func calculerMandelbrotMetal(largeur: Int, hauteur: Int, iterations: Int,
                             bande: Int, bandes: Int) -> Int64 {
    guard let appareil = MTLCreateSystemDefaultDevice(),
          let file = appareil.makeCommandQueue() else { return -1 }
    let source = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void mandelbrot(device uint *sortie [[buffer(0)]],
                           constant uint &largeur [[buffer(1)]],
                           constant uint &hauteur [[buffer(2)]],
                           constant uint &iterations [[buffer(3)]],
                           constant uint &debutY [[buffer(4)]],
                           uint2 position [[thread_position_in_grid]]) {
        if (position.x >= largeur) return;
        uint y = debutY + position.y;
        float reel = -2.0f + 3.0f * float(position.x) / float(largeur - 1);
        float imaginaire = -1.2f + 2.4f * float(y) / float(hauteur - 1);
        float zr = 0.0f;
        float zi = 0.0f;
        uint iteration = 0;
        while (iteration < iterations && zr * zr + zi * zi <= 4.0f) {
            float suivant = zr * zr - zi * zi + reel;
            zi = 2.0f * zr * zi + imaginaire;
            zr = suivant;
            iteration++;
        }
        sortie[position.y * largeur + position.x] = iteration;
    }
    """
    guard let bibliotheque = try? appareil.makeLibrary(source: source, options: nil),
          let fonction = bibliotheque.makeFunction(name: "mandelbrot"),
          let pipeline = try? appareil.makeComputePipelineState(function: fonction) else { return -2 }
    let debutY = hauteur * bande / bandes
    let lignes = hauteur * (bande + 1) / bandes - debutY
    let nombre = largeur * lignes
    guard let tampon = appareil.makeBuffer(length: nombre * MemoryLayout<UInt32>.stride,
                                           options: .storageModeShared),
          let commande = file.makeCommandBuffer(),
          let encodeur = commande.makeComputeCommandEncoder() else { return -3 }
    var l = UInt32(largeur)
    var h = UInt32(hauteur)
    var it = UInt32(iterations)
    var dy = UInt32(debutY)
    encodeur.setComputePipelineState(pipeline)
    encodeur.setBuffer(tampon, offset: 0, index: 0)
    encodeur.setBytes(&l, length: MemoryLayout<UInt32>.stride, index: 1)
    encodeur.setBytes(&h, length: MemoryLayout<UInt32>.stride, index: 2)
    encodeur.setBytes(&it, length: MemoryLayout<UInt32>.stride, index: 3)
    encodeur.setBytes(&dy, length: MemoryLayout<UInt32>.stride, index: 4)
    let groupe = MTLSize(width: 16, height: 16, depth: 1)
    let grille = MTLSize(width: (largeur + 15) / 16, height: (lignes + 15) / 16, depth: 1)
    encodeur.dispatchThreadgroups(grille, threadsPerThreadgroup: groupe)
    encodeur.endEncoding()
    commande.commit()
    commande.waitUntilCompleted()
    let pointeur = tampon.contents().bindMemory(to: UInt32.self, capacity: nombre)
    var somme: Int64 = 0
    for i in 0..<nombre { somme += Int64(pointeur[i]) }
    return somme
}
