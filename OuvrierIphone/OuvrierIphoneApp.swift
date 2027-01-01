import UIKit
import SwiftUI

@UIApplicationMain
class DelegueApp: UIResponder, UIApplicationDelegate {
    var fenetre: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let fenetre = UIWindow(frame: UIScreen.main.bounds)
        fenetre.rootViewController = UIHostingController(rootView: VueEtat())
        fenetre.makeKeyAndVisible()
        self.fenetre = fenetre
        return true
    }
}
