import Foundation

public enum ErreurELM: Error, Equatable, Sendable {
    case aucuneDonnee, erreurCAN, interrompue, commandeInconnue
    case refus(code: UInt8)
    case illisible
    case delaiDepasse, deconnecte
}

/// Rassemble les paquets Bluetooth jusqu'au caractère `>`, qui termine chaque réponse.
public struct TamponELM: Sendable {
    private var recu = ""
    public init() {}

    public mutating func ajouter(_ paquet: String) -> String? {
        recu += paquet.replacingOccurrences(of: "\0", with: "")
        guard let fin = recu.firstIndex(of: ">") else { return nil }
        defer { recu = String(recu[recu.index(after: fin)...]) }
        return String(recu[..<fin]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public mutating func vider() { recu = "" }

    /// Pendant une écoute, une trame entière est déjà là : inutile d'attendre la suivante.
    public func contient(_ t: Trame) -> Bool { ReponseELM.trame(recu, t) != nil }
}

public enum ReponseELM {
    private static func lignes(_ texte: String) -> [String] {
        texte.split(whereSeparator: \.isNewline)
            .map { $0.replacingOccurrences(of: " ", with: "").uppercased() }
            .filter { !$0.isEmpty && !$0.hasPrefix("SEARCHING") }
    }

    private static func erreur(_ lignes: [String]) -> ErreurELM? {
        for l in lignes {
            if l == "?" { return .commandeInconnue }
            if l.contains("NODATA") { return .aucuneDonnee }
            if l.contains("STOPPED") { return .interrompue }
            if ["CANERROR", "BUSERROR", "BUSINIT", "UNABLETOCONNECT", "BUFFERFULL", "DATAERROR"].contains(where: l.contains) { return .erreurCAN }
        }
        return nil
    }

    /// Réponse à ATRV, par exemple « 12.5V ».
    public static func tension(_ texte: String) throws -> Double {
        let l = lignes(texte)
        if let e = erreur(l) { throw e }
        guard let v = l.last(where: { $0.hasSuffix("V") }).flatMap({ Double($0.dropLast()) }), v > 5, v < 20 else { throw ErreurELM.illisible }
        return v
    }

    /// Les octets de la première trame entière de cet identifiant. Une ligne coupée ou d'une autre longueur est ignorée.
    public static func trame(_ texte: String, _ t: Trame) -> [UInt8]? {
        lignes(texte).first { $0.hasPrefix(t.identifiant) && $0.count == t.identifiant.count + 2 * t.octets }.flatMap { hexa($0.dropFirst(t.identifiant.count)) }
    }

    /// Toutes les trames entières, par identifiant. Celles du numéro de série disparaissent ici, avant d'être affichées, gardées ou notées au journal.
    public static func trames(_ texte: String) -> [String: [String]] {
        var r: [String: [String]] = [:]
        for l in lignes(texte) where l.count > 3 && l.count <= 19 && l.count % 2 == 1 && l.allSatisfy(\.isHexDigit) {
            let i = String(l.prefix(3))
            if !CommandeELM.tramesInterdites.contains(i) { r[i, default: []].append(String(l.dropFirst(3))) }
        }
        return r
    }
    public static func deborde(_ texte: String) -> Bool { lignes(texte).contains { $0.contains("BUFFERFULL") } }

    /// Octets utiles d'une réponse au service 0x22, trames ISO-TP réassemblées.
    public static func octets(_ texte: String, identifiant: String, reponse: String) throws -> [UInt8] {
        let l = lignes(texte)
        let trames = l.filter { $0.hasPrefix(reponse) }.compactMap { hexa($0.dropFirst(reponse.count)) }
        if trames.isEmpty { throw erreur(l) ?? .illisible }

        var refus: UInt8?
        var message: [UInt8] = []
        var longueur = 0
        var suivante: UInt8 = 1
        for t in trames where !t.isEmpty {
            switch t[0] >> 4 {
            case 0:
                let n = Int(t[0] & 0x0F)
                guard n > 0, t.count > n else { throw ErreurELM.illisible }
                let m = Array(t[1...n])
                if m[0] == 0x7F {
                    // 0x78 : le calculateur demande d'attendre, la vraie réponse suit.
                    if m.count >= 3, m[2] != 0x78 { refus = m[2] }
                } else {
                    (message, longueur) = (m, n)
                }
            case 1:
                guard t.count == 8 else { throw ErreurELM.illisible }
                longueur = Int(t[0] & 0x0F) << 8 | Int(t[1])
                message = Array(t[2...])
                suivante = 1
            case 2:
                guard longueur > 0, t[0] & 0x0F == suivante else { throw ErreurELM.illisible }
                message += t[1...]
                suivante = (suivante + 1) & 0x0F
            default: continue
            }
        }
        if message.isEmpty { throw refus.map(ErreurELM.refus) ?? erreur(l) ?? .illisible }
        guard let did = hexa(identifiant), message.count >= longueur, message.starts(with: [0x62] + did) else { throw erreur(l) ?? .illisible }
        return Array(message[(1 + did.count)..<longueur])
    }

    static func hexa(_ s: some StringProtocol) -> [UInt8]? {
        let c = Array(s)
        guard c.count % 2 == 0 else { return nil }
        var o: [UInt8] = []
        for i in stride(from: 0, to: c.count, by: 2) {
            guard let b = UInt8(String(c[i...i + 1]), radix: 16) else { return nil }
            o.append(b)
        }
        return o
    }
}
