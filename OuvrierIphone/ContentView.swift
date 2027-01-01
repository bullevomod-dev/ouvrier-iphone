// Ouvrier iPhone — squelette v0.1
// Application native iOS pour transformer un vieil iPhone en processeur auxiliaire.
// Écran d'état : température (état thermique), charge, connexion entrée/sortie, ping.
// Moteur : reçoit une tâche de calcul du serveur local, l'exécute sur tous les cœurs,
// renvoie le résultat. À compiler avec Xcode, ou à installer via AltStore.
import SwiftUI
import Network

struct VueEtat: View {
    @State private var charge: Float = UIDevice.current.batteryLevel
    @State private var thermique: String = "—"
    @State private var pingMs: String = "—"
    @State private var tachesRecues: Int = 0
    @State private var tachesTerminees: Int = 0
    let serveur = "192.168.1.48" // X270, à adapter

    var body: some View {
        VStack(spacing: 16) {
            Text("Ouvrier iPhone").font(.title)
            Text("Température : \(thermique)")
            Text("Charge : \(Int(charge * 100)) %")
            Text("Ping serveur : \(pingMs)")
            Text("Tâches reçues : \(tachesRecues) · terminées : \(tachesTerminees)")
        }
        .onAppear { demarrer() }
    }

    func demarrer() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        UIApplication.shared.isIdleTimerDisabled = true // écran toujours allumé
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            charge = UIDevice.current.batteryLevel
            switch ProcessInfo.processInfo.thermalState {
            case .nominal: thermique = "froide"
            case .fair: thermique = "tiède"
            case .serious: thermique = "chaude"
            case .critical: thermique = "très chaude"
            @unknown default: thermique = "inconnue"
            }
            mesurerPing()
        }
    }

    func mesurerPing() {
        let debut = Date()
        let connexion = NWConnection(host: NWEndpoint.Host(serveur),
                                     port: 8000, using: .tcp)
        connexion.stateUpdateHandler = { etat in
            if etat == .ready {
                let ms = Date().timeIntervalSince(debut) * 1000
                DispatchQueue.main.async { pingMs = String(format: "%.0f ms", ms) }
                connexion.cancel()
            }
        }
        connexion.start(queue: .global())
    }
}

// Moteur de calcul : exécute une tâche sur tous les cœurs disponibles.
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
