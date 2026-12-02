import AppKit

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
// .accessory : pas d'icône dans le Dock, l'app vit dans la barre de menu.
application.setActivationPolicy(.accessory)
application.run()
