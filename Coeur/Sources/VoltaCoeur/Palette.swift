/// Une couleur pour chaque thème, en hexadécimal. Les contrastes sont vérifiés par les tests.
public struct Teinte: Sendable {
    public let clair, sombre: UInt32
    public init(_ clair: UInt32, _ sombre: UInt32) { (self.clair, self.sombre) = (clair, sombre) }
}

public enum Palette {
    public static let fond = Teinte(0xEEF4F5, 0x0C1B21)
    public static let surface = Teinte(0xFFFFFF, 0x152A32)
    public static let texte = Teinte(0x10262D, 0xE8F1F3)
    public static let texteDoux = Teinte(0x4A626A, 0xA3B8BF)
    public static let trait = Teinte(0xC9D8DC, 0x28424C)
    public static let marque = Teinte(0x0A5F73, 0x7CCFE2)
    public static let surMarque = Teinte(0xFFFFFF, 0x0C1B21)
}

/// Le statut tel qu'il est montré : un mot et une couleur, jamais la couleur seule.
public enum Affichage12V: CaseIterable, Sendable {
    case bonne, surveiller, faible, urgent, inconnu, enCharge

    public init(_ b: Bilan12V) {
        if b.enCharge { self = .enCharge; return }
        self = switch b.statut {
        case .bonne: .bonne
        case .surveiller: .surveiller
        case .faible: .faible
        case .urgent: .urgent
        case nil: .inconnu
        }
    }

    public var mot: String {
        switch self {
        case .bonne: "Bonne"
        case .surveiller: "À surveiller"
        case .faible: "Faible"
        case .urgent: "Urgent"
        case .inconnu: "Inconnu"
        case .enCharge: "En charge"
        }
    }

    /// Texte, icônes et courbes.
    public var encre: Teinte {
        switch self {
        case .bonne: Teinte(0x0B5F3F, 0x8BE3B4)
        case .surveiller: Teinte(0x6B4700, 0xFFD16E)
        case .faible: Teinte(0x8A3200, 0xFFB183)
        case .urgent: Teinte(0x98101F, 0xFFA3A3)
        case .inconnu: Teinte(0x3F565E, 0xB4C7CD)
        case .enCharge: Teinte(0x0A5F73, 0x8AD9EB)
        }
    }

    /// Grande surface derrière l'encre.
    public var aplat: Teinte {
        switch self {
        case .bonne: Teinte(0xCBEBD8, 0x123D2D)
        case .surveiller: Teinte(0xFFE3A1, 0x43330C)
        case .faible: Teinte(0xFFD2B5, 0x4A2711)
        case .urgent: Teinte(0xFFCBCB, 0x521A1F)
        case .inconnu: Teinte(0xD8E3E6, 0x1F343C)
        case .enCharge: Teinte(0xC6E6ED, 0x113C48)
        }
    }
}
