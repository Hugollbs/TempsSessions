import AppKit

// Mode utilitaire : dessine le widget dans une image puis quitte (pas d'app lancée).
if let flag = CommandLine.arguments.firstIndex(of: "--render-preview") {
    guard CommandLine.arguments.indices.contains(flag + 1) else {
        FileHandle.standardError.write(Data("Usage : TempsSessions --render-preview fichier.png\n".utf8))
        exit(2)
    }
    let output = URL(fileURLWithPath: CommandLine.arguments[flag + 1])
    do {
        try MainActor.assumeIsolated { try PreviewRenderer.render(to: output) }
        print("Aperçu écrit : \(output.path)")
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("Échec du rendu : \(error)\n".utf8))
        exit(1)
    }
}

// Mode utilitaire : dessine le tableau de bord (avec un historique fictif) dans des images puis quitte.
if let flag = CommandLine.arguments.firstIndex(of: "--render-stats") {
    guard CommandLine.arguments.indices.contains(flag + 1) else {
        FileHandle.standardError.write(Data("Usage : TempsSessions --render-stats dossier\n".utf8))
        exit(2)
    }
    let output = URL(fileURLWithPath: CommandLine.arguments[flag + 1], isDirectory: true)
    do {
        try MainActor.assumeIsolated { try StatsPreviewRenderer.render(to: output) }
        print("Images écrites dans : \(output.path)")
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("Échec du rendu : \(error)\n".utf8))
        exit(1)
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    // .accessory : pas d'icône dans le Dock, l'app vit dans la barre de menu.
    application.setActivationPolicy(.accessory)
    application.run()
}
