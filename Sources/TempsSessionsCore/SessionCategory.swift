import Foundation

/// Les catégories de session. Les `rawValue` sont écrites dans le fichier de données :
/// ne pas les renommer, sinon les anciennes sessions deviennent illisibles.
public enum SessionCategory: String, CaseIterable, Codable, Identifiable {
    case divertissement
    case echecs
    case n7
    case ae
    /// Travail sur une étape de Project (la tâche est enregistrée dans la session, voir `TaskRef`).
    case project

    public var id: String { rawValue }

    /// Anciennes valeurs encore présentes dans d'anciens fichiers, et la catégorie qui les remplace.
    /// « Club Zik » a été fusionnée dans « AE » (v1.1.1).
    public static let legacyAliases: [String: SessionCategory] = ["clubZik": .ae]

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if let category = SessionCategory(rawValue: raw) ?? Self.legacyAliases[raw] {
            self = category
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "Catégorie inconnue : \(raw)"))
        }
    }

    public var displayName: String {
        switch self {
        case .divertissement: return "Divertissement"
        case .echecs: return "Échecs"
        case .n7: return "N7"
        case .ae: return "AE"
        case .project: return "Project"
        }
    }

    /// Lettre du raccourci global, à combiner avec ⌃⌥.
    public var shortcutLetter: String {
        switch self {
        case .divertissement: return "D"
        case .echecs: return "E"
        case .n7: return "N"
        case .ae: return "A"
        // Pas de session directe : ⌃⌥T ouvre le choix de la tâche.
        case .project: return "T"
        }
    }

    /// Couleur au format 0xRRGGBB (palette système macOS en mode sombre).
    public var colorHex: UInt32 {
        switch self {
        case .divertissement: return 0xFF9F0A
        case .echecs: return 0x30D158
        case .n7: return 0x0A84FF
        case .ae: return 0xBF5AF2
        case .project: return 0xFFD60A
        }
    }
}

/// Lettre du raccourci qui arrête la session en cours sans en lancer une autre.
public let stopShortcutLetter = "S"
