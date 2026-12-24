import AppKit
import SwiftUI
import TempsSessionsCore

/// `TempsSessions --render-overlay fichier.png` dessine le panneau dans ses états (données fictives).
@MainActor
enum OverlayPreviewRenderer {
    static func render(to fileURL: URL) throws {
        let project = Color(hex: SessionCategory.project.colorHex)
        let green = Color(hex: 0x30D158)
        // Couleurs de projets (palette de Project), une par ligne.
        let rose = Color(hex: 0xEB6F92), gold = Color(hex: 0xF6C177), foam = Color(hex: 0x9CCFD8), iris = Color(hex: 0xC4A7E7)

        let list = OverlayModel()
        list.show(title: "Project", subtitle: "Que fais-tu ?", state: .rows([
            OverlayRow(id: "1", title: "Rédiger le rapport de TP", subtitle: "Projet exemple · déjà 1 h 20 · à reprendre",
                       trailing: "3,2 h/j", symbol: "arrow.clockwise.circle.fill", tint: rose, accent: rose),
            OverlayRow(id: "2", title: "Lire le sujet du projet long", subtitle: "Autre projet", trailing: "1,5 h/j",
                       symbol: "circle", tint: foam, accent: foam),
            OverlayRow(id: "3", title: "Préparer l'oral", subtitle: "Troisième projet · en cours", trailing: "0,8 h/j",
                       symbol: "play.fill", tint: gold, accent: gold),
            OverlayRow(id: "4", title: "Envoyer le dossier d'inscription", subtitle: "Démarches · terminé, à valider dans Project",
                       trailing: nil, symbol: "checkmark.circle.fill", tint: green, accent: iris),
        ]), footer: "↑↓ choisir · ⏎ lancer · esc fermer", selected: 0)

        let question = OverlayModel()
        question.show(title: "Rédiger le rapport de TP", subtitle: "Projet exemple · 1 h 20 sur cette étape", state: .rows([
            OverlayRow(id: "done", title: "Terminé", subtitle: "Coche l'étape dans Project (à valider là-bas)",
                       trailing: nil, symbol: "checkmark.circle.fill", tint: green),
            OverlayRow(id: "resume", title: "À reprendre", subtitle: "Elle reste en tête la prochaine fois",
                       trailing: nil, symbol: "arrow.clockwise.circle.fill", tint: project),
        ]), footer: "↑↓ choisir · ⏎ valider · esc ignorer", selected: 1)

        let failure = OverlayModel()
        failure.show(title: "Project", subtitle: nil, state: .message("Project injoignable (réseau)"), footer: "esc fermer")

        let sheet = VStack(alignment: .trailing, spacing: 6) {
            OverlayCard(model: list)
            OverlayCard(model: question)
            OverlayCard(model: failure)
        }
        .padding(36)
        .frame(width: OverlayLayout.width + 72)
        .background(
            LinearGradient(colors: [Color(hex: 0x3A4A66), Color(hex: 0x1F2A3D)],
                           startPoint: .topLeading, endPoint: .bottomTrailing))

        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: fileURL)
    }
}
