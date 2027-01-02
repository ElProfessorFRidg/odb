/// Une couleur pour chaque thème, en hexadécimal. Les contrastes sont vérifiés par les tests.
public struct Teinte: Sendable {
    public let clair, sombre: UInt32
    public init(_ clair: UInt32, _ sombre: UInt32) { (self.clair, self.sombre) = (clair, sombre) }
}

/// Noir et orange. Le thème clair garde l'orange, assombri là où il porte du texte.
public enum Palette {
    /// Le noir tire vers l'orange, le blanc vers le sable.
    public static let fond = Teinte(0xF5ECE3, 0x0C0806)
    public static let surface = Teinte(0xFFFCF9, 0x1E1510)
    /// Pistes de jauge, champs, boutons ronds.
    public static let relief = Teinte(0xEADFD4, 0x33251C)
    public static let texte = Teinte(0x1B1512, 0xF8F4F0)
    public static let texteDoux = Teinte(0x66584D, 0xB7A89B)
    public static let trait = Teinte(0xE8DCD0, 0x2E2119)
    /// Le fin contour des cartes et des capsules, du haut vers le bas.
    public static let lisereHaut = Teinte(0xECE0D4, 0x4D392B)
    public static let lisere = Teinte(0xE0D1C2, 0x33251C)
    /// Texte, icônes et courbes de la marque.
    public static let marque = Teinte(0xA33D00, 0xFF7D1F)
    /// Grandes surfaces de la marque, sous `surMarque`. La carte de la voiture va de `marqueHaute` à `marqueBasse`.
    public static let marqueHaute = Teinte(0xFF9440, 0xFF9440)
    public static let marqueVive = Teinte(0xFF7D1F, 0xFF7D1F)
    public static let marqueBasse = Teinte(0xF0690F, 0xF0690F)
    public static let surMarque = Teinte(0x1F0D00, 0x1F0D00)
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
        // « En charge » se lirait comme la grosse batterie.
        case .enCharge: "Alimentée"
        }
    }

    /// Texte, icônes et courbes.
    public var encre: Teinte {
        switch self {
        case .bonne: Teinte(0x0B6B3A, 0x4ADE80)
        case .surveiller: Teinte(0x755000, 0xFFD23F)
        case .faible: Teinte(0xA3264A, 0xFF8AA8)
        case .urgent: Teinte(0xB3121D, 0xFF6B6B)
        case .inconnu: Teinte(0x5C5148, 0xB9AEA5)
        case .enCharge: Teinte(0x0F5C8A, 0x6CC7FF)
        }
    }

    /// Grande surface derrière l'encre.
    public var aplat: Teinte {
        switch self {
        case .bonne: Teinte(0xCDEFD9, 0x0F2A1A)
        case .surveiller: Teinte(0xFFEBB0, 0x322703)
        case .faible: Teinte(0xFFD6E0, 0x3A121E)
        case .urgent: Teinte(0xFFD1D1, 0x470C10)
        case .inconnu: Teinte(0xE7E0DA, 0x2A2521)
        case .enCharge: Teinte(0xD0EBFA, 0x0B2536)
        }
    }
}
