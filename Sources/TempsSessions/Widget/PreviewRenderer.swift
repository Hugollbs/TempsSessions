import AppKit
import SwiftUI
import TempsSessionsCore

/// `TempsSessions --render-preview fichier.png` dessine les états du widget dans une image.
/// Sert à vérifier le design sans écran, et à produire l'image du README.
@MainActor
enum PreviewRenderer {
    static func render(to fileURL: URL) throws {
        let now = Date()
        let earlier = now.addingTimeInterval(-42 * 60)
        let echecs = Session(category: .echecs, start: earlier, end: now)

        var samples: [WidgetContent] = SessionCategory.allCases.map { category in
            // L'étape de Project a un titre et un projet : on montre comment ils s'affichent.
            let task = category == .project
                ? TaskRef(projectID: 1, projectName: "Projet exemple", stepID: 1, stepTitle: "Rédiger le rapport de TP")
                : nil
            return WidgetContent.make(
                for: .started(Session(category: category, start: now, task: task), previous: category == .echecs ? nil : echecs),
                now: now)
        }
        samples.append(.make(for: .stopped(echecs), now: now))
        samples.append(.make(for: .nothingToStop, now: now))

        let sheet = VStack(alignment: .trailing, spacing: 14) {
            ForEach(Array(samples.enumerated()), id: \.offset) { index, content in
                // La barre est à des niveaux différents pour montrer qu'elle se vide.
                WidgetCapsule(content: content, progress: 1 - Double(index) / 8, pulses: false)
            }
        }
        .padding(36)
        .frame(width: 420)
        .background(
            LinearGradient(colors: [Color(hex: 0x3A4A66), Color(hex: 0x1F2A3D)],
                           startPoint: .topLeading, endPoint: .bottomTrailing))

        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try png.write(to: fileURL)
    }
}
