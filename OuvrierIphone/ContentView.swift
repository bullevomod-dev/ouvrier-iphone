import SwiftUI
import Network

struct VueEtat: View {
    @State private var charge: Float = UIDevice.current.batteryLevel
    @State private var thermique: String = "—"
    @State private var pingMs: String = "—"
    @State private var etatConnexion: String = "recherche du cerveau"
    @State private var tachesRecues: Int = 0
    @State private var tachesTerminees: Int = 0
    @State private var occupe: Bool = false
    let base = "http://192.168.1.48:8765"
    let nom = UIDevice.current.name

    var body: some View {
        VStack(spacing: 16) {
            Text("Ouvrier iPhone").font(.title)
            Text(nom)
            Text("Température : \(thermique)")
            Text("Charge : \(Int(charge * 100)) %")
            Text("Connexion : \(etatConnexion)")
            Text("Ping serveur : \(pingMs)")
            Text("Tâches reçues : \(tachesRecues) · terminées : \(tachesTerminees)")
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
        }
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
        envoyer("/presence", ["nom": nom,
                              "charge": Int(charge * 100),
                              "temperature": thermique])
    }

    func chercherTache() {
        URLSession.shared.dataTask(with: URL(string: base + "/tache")!) { donnees, _, _ in
            guard let donnees = donnees,
                  let objet = try? JSONSerialization.jsonObject(with: donnees) as? [String: Any],
                  let paquets = objet["paquets"] as? Int else { return }
            DispatchQueue.main.async {
                occupe = true
                tachesRecues += 1
                etatConnexion = "au travail"
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let resultat = executerTache(paquets: paquets)
                envoyer("/resultat", ["nom": nom, "paquets": paquets,
                                      "resultat": String(resultat)])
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
