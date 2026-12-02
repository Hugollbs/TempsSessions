import Foundation

/// Les catégories de session. Les `rawValue` sont écrites dans le fichier de données :
/// ne pas les renommer, sinon les anciennes sessions deviennent illisibles.
public enum SessionCategory: String, CaseIterable, Codable, Identifiable {
    case divertissement
    case echecs
    case n7
    case ae
    case clubZik

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .divertissement: return "Divertissement"
        case .echecs: return "Échecs"
        case .n7: return "N7"
        case .ae: return "AE"
        case .clubZik: return "Club Zik"
        }
    }

    /// Lettre du raccourci global, à combiner avec ⌃⌥.
    public var shortcutLetter: String {
        switch self {
        case .divertissement: return "D"
        case .echecs: return "E"
        case .n7: return "N"
        case .ae: return "A"
        case .clubZik: return "Z"
        }
    }

    /// Couleur au format 0xRRGGBB (palette système macOS en mode sombre).
    public var colorHex: UInt32 {
        switch self {
        case .divertissement: return 0xFF9F0A
        case .echecs: return 0x30D158
        case .n7: return 0x0A84FF
        case .ae: return 0xBF5AF2
        case .clubZik: return 0xFF375F
        }
    }
}

/// Lettre du raccourci qui arrête la session en cours sans en lancer une autre.
public let stopShortcutLetter = "S"
