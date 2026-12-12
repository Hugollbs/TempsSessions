import SwiftUI

/// Le halo qui respire autour de la pastille.
/// Vue à part, avec SON état : à chaque réapparition (après un « Arrêté »), SwiftUI en crée une neuve
/// avec `pulse = false`, et l'animation repart. Un état partagé par toute la capsule restait à `true`
/// et figeait le halo (bug de la 1.1.1).
private struct PulsingHalo: View {
    let tint: Color
    let pulses: Bool
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(tint.opacity(0.45))
            .frame(width: 22, height: 22)
            .scaleEffect(pulse ? 1.35 : 0.7)
            .opacity(pulse ? 0 : 0.9)
            .onAppear {
                guard pulses else { return }
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
            }
    }
}

/// La capsule elle-même, sans fenêtre ni animation d'entrée : on peut la rendre en image.
/// Style : capsule noire façon Dynamic Island, texte blanc, une seule couleur d'accent.
struct WidgetCapsule: View {
    let content: WidgetContent
    /// 1 = barre pleine, 0 = vide (temps d'affichage restant).
    let progress: Double
    let pulses: Bool

    var body: some View {
        HStack(spacing: 12) {
            indicator
            VStack(alignment: .leading, spacing: 2) {
                Text(content.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let subtitle = content.subtitle {
                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            .contentTransition(.numericText())
            // Le titre d'une étape de Project peut être long : on le coupe au lieu de déborder de la fenêtre.
            .frame(maxWidth: 250, alignment: .leading)
            // Pas de Spacer : la capsule épouse son texte au lieu de remplir la fenêtre.
        }
        .frame(minWidth: 164, alignment: .leading)
        .padding(.bottom, 13) // place pour la barre
        // En `overlay` : la barre prend la largeur du texte sans l'influencer
        // (une GeometryReader dans la pile étirerait la capsule sur toute la fenêtre).
        .overlay(alignment: .bottom) { progressBar }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.black.opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.35), radius: 16, x: 0, y: 8)
        .animation(.smooth(duration: 0.3), value: content)
    }

    /// Pastille de couleur avec un halo qui respire, ou un anneau vide à l'arrêt.
    private var indicator: some View {
        ZStack {
            if content.isActive {
                PulsingHalo(tint: content.tint, pulses: pulses)
                Circle()
                    .fill(content.tint)
                    .frame(width: 10, height: 10)
                    .shadow(color: content.tint.opacity(0.8), radius: 5)
            } else {
                Circle()
                    .strokeBorder(content.tint, lineWidth: 1.5)
                    .frame(width: 10, height: 10)
            }
        }
        .frame(width: 22, height: 22)
    }

    /// Fine ligne qui se vide pendant l'affichage : indique que le widget va disparaître.
    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.10))
                Capsule().fill(content.tint.opacity(0.9))
                    .frame(width: max(0, proxy.size.width * progress))
            }
        }
        .frame(height: 2)
    }
}

/// Dimensions de la fenêtre qui héberge la capsule (marges comprises pour l'ombre).
enum WidgetLayout {
    static let panelSize = CGSize(width: 330, height: 120)
    static let topInset: CGFloat = 8
    static let trailingInset: CGFloat = 14
}

/// Racine affichée dans la fenêtre : ajoute l'animation d'entrée et de sortie.
struct WidgetRootView: View {
    @ObservedObject var model: WidgetModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        WidgetCapsule(content: model.content, progress: model.progress, pulses: !reduceMotion)
            // Entrée : glisse depuis la droite en grossissant ; sortie : fondu vers la droite.
            .offset(x: model.isVisible || reduceMotion ? 0 : 28)
            .scaleEffect(model.isVisible || reduceMotion ? 1 : 0.9, anchor: .topTrailing)
            .opacity(model.isVisible ? 1 : 0)
            .animation(animation, value: model.isVisible)
            .padding(.top, WidgetLayout.topInset)
            .padding(.trailing, WidgetLayout.trailingInset)
            .frame(width: WidgetLayout.panelSize.width, height: WidgetLayout.panelSize.height,
                   alignment: .topTrailing)
    }

    private var animation: Animation {
        if reduceMotion { return .easeInOut(duration: 0.15) }
        return model.isVisible ? .spring(duration: 0.5, bounce: 0.2) : .easeIn(duration: 0.3)
    }
}
