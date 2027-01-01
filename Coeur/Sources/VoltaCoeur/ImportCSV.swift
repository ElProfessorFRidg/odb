import Foundation

public enum ErreurImport: Error, Equatable, Sendable { case vide, sansHeure, sansValeur }

/// Lit les deux exports CSV de Car Scanner : une ligne par valeur (`SECONDS;PID;VALUE;UNITS`) ou une colonne par capteur
/// (`time,"Nom (unité)",…`). Le fichier ne contient que l'heure : le jour vient du nom du fichier, `2027-01-03_08-15-20.csv`.
public struct ImportCSV: Sendable {
    public struct Colonne: Identifiable, Sendable {
        public var nom, unite: String
        public var grandeur: Grandeur?
        public var nombre: Int
        public var id: String { nom + "|" + unite }
    }

    public private(set) var colonnes: [Colonne] = []
    /// Le jour n'était pas dans le fichier : il faut le demander.
    public private(set) var jourManquant = false
    private var valeurs: [(t: TimeInterval, colonne: Int, brute: String, v: Double)] = []
    private var absolu = false
    private var jour: Date

    public init(_ texte: String, fichier: String, jour parDefaut: Date = Date(), calendrier: Calendar = .current) throws {
        jour = calendrier.startOfDay(for: parDefaut)
        let lignes = Self.decouper(texte)
        guard let entete = lignes.first?.map({ $0.trimmingCharacters(in: .whitespaces) }), lignes.count > 1 else { throw ErreurImport.vide }
        let debut = Self.date(dansNom: fichier, calendrier)
        let maj = entete.map { $0.uppercased() }

        var temps: [(ligne: [String], t: TimeInterval)] = []
        guard let iT = maj.firstIndex(where: { ["SECONDS", "TIME", "DATE", "DATETIME", "TIMESTAMP"].contains($0) }) else { throw ErreurImport.sansHeure }
        var saut = 0.0, dernier = -1.0
        for l in lignes.dropFirst() where l.count > iT {
            guard let (t, complet) = Self.instant(l[iT], calendrier) else { continue }
            if complet { absolu = true }
            // Après minuit, l'heure repart de zéro.
            if !complet, dernier - t > 43200 { saut += 86400 }
            dernier = t
            temps.append((l, t + (complet ? 0 : saut)))
        }
        guard let premier = temps.first?.t else { throw ErreurImport.sansHeure }

        if let iP = maj.firstIndex(of: "PID"), let iV = maj.firstIndex(of: "VALUE") {
            let iU = maj.firstIndex(of: "UNITS")
            var index: [String: Int] = [:]
            for (l, t) in temps where l.count > max(iP, iV) {
                let u = iU.flatMap { $0 < l.count ? l[$0] : nil } ?? ""
                guard let v = Self.nombre(l[iV]), !l[iP].isEmpty else { continue }
                let i = index[l[iP] + "|" + u] ?? {
                    colonnes.append(Colonne(nom: l[iP], unite: u, nombre: 0))
                    index[l[iP] + "|" + u] = colonnes.count - 1
                    return colonnes.count - 1
                }()
                valeurs.append((t, i, l[iV], v))
                colonnes[i].nombre += 1
            }
        } else {
            var index: [Int: Int] = [:]
            for (i, nom) in entete.enumerated() where i != iT && !nom.isEmpty && !["LATITUDE", "LONGTITUDE", "LONGITUDE"].contains(maj[i]) {
                var n = nom, u = ""
                if nom.hasSuffix(")"), let p = nom.lastIndex(of: "(") {
                    u = nom[nom.index(after: p)...].dropLast().trimmingCharacters(in: .whitespaces)
                    n = nom[..<p].trimmingCharacters(in: .whitespaces)
                }
                index[i] = colonnes.count
                colonnes.append(Colonne(nom: n, unite: u, nombre: 0))
            }
            for (l, t) in temps {
                for (i, c) in index where i < l.count {
                    guard let v = Self.nombre(l[i]) else { continue }
                    valeurs.append((t, c, l[i], v))
                    colonnes[c].nombre += 1
                }
            }
            let vides = colonnes.map { $0.nombre == 0 }
            if vides.contains(true) {
                var nouveau: [Int] = [], n = 0
                for v in vides { nouveau.append(v ? -1 : n); if !v { n += 1 } }
                colonnes = zip(colonnes, vides).filter { !$1 }.map(\.0)
                valeurs = valeurs.map { ($0.t, nouveau[$0.colonne], $0.brute, $0.v) }
            }
        }
        guard !valeurs.isEmpty else { throw ErreurImport.sansValeur }
        for i in colonnes.indices { colonnes[i].grandeur = Self.deviner(colonnes[i]) }
        // Deux colonnes ne remplissent jamais la même grandeur : la plus fournie gagne.
        for g in Grandeur.allCases {
            let c = colonnes.indices.filter { colonnes[$0].grandeur == g }
            if let garde = c.max(by: { colonnes[$0].nombre < colonnes[$1].nombre }) { for i in c where i != garde { colonnes[i].grandeur = nil } }
        }

        if absolu { return }
        guard let debut else { jourManquant = true; return }
        jour = calendrier.startOfDay(for: debut)
        // Des secondes comptées depuis le début de l'enregistrement, et non depuis minuit.
        if premier < 3600, debut.timeIntervalSince(jour) - premier > 600 { jour = debut.addingTimeInterval(-premier) }
    }

    public mutating func choisirJour(_ d: Date, calendrier: Calendar = .current) { jour = calendrier.startOfDay(for: d) }
    public mutating func associer(_ id: String, _ g: Grandeur?) {
        for i in colonnes.indices {
            if colonnes[i].id == id { colonnes[i].grandeur = g } else if g != nil, colonnes[i].grandeur == g { colonnes[i].grandeur = nil }
        }
    }

    /// Les mesures à ajouter : une par minute et par grandeur, sans les valeurs impossibles ni celles déjà importées.
    public func mesures(connues: [Mesure] = [], profil: Profil = .e208) -> (nouvelles: [Mesure], doublons: Int) {
        struct Cle: Hashable { let g: Grandeur, minute: Int }
        func minute(_ d: Date) -> Int { Int((d.timeIntervalSinceReferenceDate / 60).rounded(.down)) }
        let deja = Set(connues.filter { $0.source == .csv }.map { Cle(g: $0.grandeur, minute: minute($0.date)) })
        var vues: Set<Cle> = [], releves: [Int: UUID] = [:], r: [Mesure] = [], doublons = 0
        for x in valeurs.sorted(by: { $0.t < $1.t }) {
            guard let g = colonnes[x.colonne].grandeur else { continue }
            var v = x.v
            if g == .celluleMin || g == .celluleMax, v < 10 { v = (v * 1000).rounded() }
            let bornes = g == .tension12V ? 5...17 : profil.donnees.first { $0.grandeur == g }.map { $0.min...$0.max } ?? -Double.infinity...Double.infinity
            guard bornes.contains(v) else { continue }
            let date = absolu ? Date(timeIntervalSince1970: x.t) : jour.addingTimeInterval(x.t)
            let c = Cle(g: g, minute: minute(date))
            guard vues.insert(c).inserted else { continue }
            if deja.contains(c) { doublons += 1; continue }
            let releve = releves[c.minute] ?? UUID()
            releves[c.minute] = releve
            r.append(Mesure(date: date, source: .csv, grandeur: g, brute: x.brute, valeur: v, releve: releve))
        }
        return (r, doublons)
    }

    // MARK: Détection

    static func deviner(_ c: Colonne) -> Grandeur? {
        let n = " " + c.nom.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr")).lowercased() + " "
        let u = c.unite.lowercased().replacingOccurrences(of: "℃", with: "°c")
        func a(_ mots: String...) -> Bool { mots.contains { n.contains($0) } }
        let batterie = a("batter", "hv", "pack", "traction", "bms")
        switch u {
        case "v", "mv":
            if a("cell") { return a("min", "low", "bass") ? .celluleMin : a("max", "high", "haut") ? .celluleMax : nil }
            if a("12v", "12 v", "aux", "module", "obd", "servi", "adapt") { return .tension12V }
            return batterie ? .tensionPack : nil
        case "%":
            if a("soh", "state of health", "sante", "health") { return .sante }
            return a("soc", "state of charge", "charge") && !a("moteur", "engine", "load", "calcul") ? .charge : nil
        case "a": return batterie ? .courantPack : nil
        case "°c":
            if a("ext", "ambian", "ambient", "outside") { return .temperatureExterieure }
            return batterie && !a("min", "max") ? .temperature : nil
        case "kwh": return a("rest", "remain", "avail", "energie", "energy") && !a("consom", "total", "used") ? .energie : nil
        case "km": return a("odomet", "kilometrage", "compteur") ? .kilometrage : nil
        default: return nil
        }
    }

    static func nombre(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let d = Double(t), d.isFinite else { return nil }
        return d
    }

    /// Secondes depuis minuit, ou date complète en secondes depuis 1970.
    static func instant(_ s: String, _ calendrier: Calendar) -> (TimeInterval, complet: Bool)? {
        if let v = nombre(s) { return v > 1e12 ? (v / 1000, true) : v > 1e9 ? (v, true) : (v, false) }
        let n = s.split { !$0.isNumber && $0 != "." }.compactMap { Double($0) }
        if n.count == 3, s.contains(":") { return (n[0] * 3600 + n[1] * 60 + n[2], false) }
        guard n.count >= 5, n[0] > 1900 else { return nil }
        let c = DateComponents(year: Int(n[0]), month: Int(n[1]), day: Int(n[2]), hour: Int(n[3]), minute: Int(n[4]))
        return calendrier.date(from: c).map { ($0.timeIntervalSince1970 + (n.count > 5 ? n[5] : 0), true) }
    }

    static func date(dansNom nom: String, _ calendrier: Calendar) -> Date? {
        let n = nom.split { !$0.isNumber }.compactMap { Int($0) }
        guard let i = n.firstIndex(where: { (2000...2100).contains($0) }), n.count > i + 2, (1...12).contains(n[i + 1]), (1...31).contains(n[i + 2]) else { return nil }
        let h = n.count > i + 4 ? Array(n[(i + 3)...]) : [0, 0]
        return calendrier.date(from: DateComponents(year: n[i], month: n[i + 1], day: n[i + 2], hour: h[0], minute: h[1], second: h.count > 2 ? h[2] : 0))
    }

    /// Découpe un CSV, avec guillemets. Le séparateur est celui qui revient le plus dans l'en-tête.
    static func decouper(_ texte: String) -> [[String]] {
        let t = texte.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").drop { $0 == "\u{FEFF}" }
        var dehors = true
        var compte: [Character: Int] = [:]
        for c in t.prefix(while: { $0 != "\n" }) {
            if c == "\"" { dehors.toggle() } else if dehors, ";,\t".contains(c) { compte[c, default: 0] += 1 }
        }
        let sep = compte.max { $0.value < $1.value }?.key ?? ";"
        var lignes: [[String]] = [], ligne: [String] = [], champ = "", guillemets = false
        var i = t.startIndex
        while i < t.endIndex {
            let c = t[i]
            let suivant = t.index(after: i)
            if guillemets {
                if c == "\"" {
                    if suivant < t.endIndex, t[suivant] == "\"" { champ.append(c); i = t.index(after: suivant); continue }
                    guillemets = false
                } else { champ.append(c) }
            } else if c == "\"" { guillemets = true
            } else if c == sep { ligne.append(champ); champ = ""
            } else if c == "\n" {
                ligne.append(champ)
                if ligne.contains(where: { !$0.isEmpty }) { lignes.append(ligne) }
                (ligne, champ) = ([], "")
            } else { champ.append(c) }
            i = suivant
        }
        ligne.append(champ)
        if ligne.contains(where: { !$0.isEmpty }) { lignes.append(ligne) }
        return lignes
    }
}
