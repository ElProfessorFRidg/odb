import Foundation

/// Nombres, durées et phrases en français, identiques partout dans l'app et les notifications.
public enum Textes {
    public static func nombre(_ v: Double, min: Int = 0, max: Int = 1) -> String {
        var s = String(format: "%.\(max)f", v)
        if max > min {
            while s.hasSuffix("0"), let p = s.firstIndex(of: "."), s.distance(from: p, to: s.endIndex) - 1 > min { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        if s.hasPrefix("-"), !s.contains(where: { ("1"..."9").contains($0) }) { s.removeFirst() }
        let parties = s.split(separator: ".", omittingEmptySubsequences: false)
        let signe = parties[0].hasPrefix("-")
        var entier = String(parties[0].drop { $0 == "-" })
        var i = entier.count - 3
        while i > 0 { entier.insert("\u{202F}", at: entier.index(entier.startIndex, offsetBy: i)); i -= 3 }
        return (signe ? "−" : "") + entier + (parties.count > 1 ? "," + parties[1] : "")
    }

    public static func volts(_ v: Double) -> String { nombre(v, min: 1, max: 2) + "\u{00A0}V" }

    public static func valeur(_ v: Double, _ g: Grandeur) -> String {
        if g == .tension12V || g == .tension12VVoiture { return volts(v) }
        if g == .cableBranche { return v > 0 ? "Branché" : "Débranché" }
        return nombre(v, max: g == .charge || g == .kilometrage ? 0 : 1) + "\u{00A0}" + unite(g)
    }

    public static func unite(_ g: Grandeur) -> String {
        switch g {
        case .tension12V, .tension12VVoiture, .tensionPack: "V"
        case .charge, .sante: "%"
        case .energie: "kWh"
        case .courantPack: "A"
        case .temperature, .temperatureExterieure: "°C"
        case .celluleMin, .celluleMax: "mV"
        case .kilometrage: "km"
        case .cableBranche: ""
        }
    }

    public static func nom(_ g: Grandeur) -> String {
        switch g {
        case .tension12V: "Tension 12 V"
        case .tension12VVoiture: "Tension 12 V lue par la voiture"
        case .charge: "Charge"
        case .sante: "Santé"
        case .energie: "Énergie"
        case .tensionPack: "Tension"
        case .courantPack: "Courant"
        case .temperature: "Température"
        case .celluleMin: "Cellule la plus basse"
        case .celluleMax: "Cellule la plus haute"
        case .kilometrage: "Kilométrage"
        case .temperatureExterieure: "Température extérieure"
        case .cableBranche: "Câble de charge"
        }
    }

    public static func nom(_ s: Source) -> String {
        switch s {
        case .vgate: "Vgate"
        case .manuel: "Saisie"
        case .csv: "Import"
        case .wican: "WiCAN"
        case .demo: "Démo"
        }
    }

    /// « il y a 3 h », ou « il y a 3 heures » pour VoiceOver.
    public static func age(_ date: Date, maintenant: Date = Date(), long: Bool = false) -> String {
        let m = Int(maintenant.timeIntervalSince(date) / 60)
        if m < 1 { return "à l’instant" }
        func t(_ n: Int, _ court: String, _ mot: String) -> String { "il y a \(n)\u{00A0}" + (long ? mot + (n > 1 ? "s" : "") : court) }
        if m < 60 { return t(m, "min", "minute") }
        if m < 48 * 60 { return t(m / 60, "h", "heure") }
        return t(m / 1440, "jours", "jour")
    }

    /// « 1 mesure », « 12 mesures ».
    public static func compte(_ n: Int, _ mot: String, _ pluriel: String? = nil) -> String { "\(n)\u{00A0}\(n > 1 ? pluriel ?? mot + "s" : mot)" }

    // MARK: Trajets

    /// « 850 m », « 12,4 km », « 143 km ».
    public static func distance(_ m: Double) -> String {
        m < 995 ? nombre((m / 10).rounded() * 10, max: 0) + "\u{00A0}m" : nombre(m / 1000, max: m < 99_950 ? 1 : 0) + "\u{00A0}km"
    }

    /// « 33 min », « 1 h 05 ».
    /// Le nombre et son unité : « 93,1 % », « 18,2 kWh/100 km », « – km/h ». « À surveiller » et « 1 h 05 » restent entiers.
    public static func couper(_ t: String) -> (nombre: String, unite: String) {
        func espace(_ c: Character) -> Bool { c == " " || c == "\u{00A0}" }
        for i in t.indices where espace(t[i]) {
            let avant = t[..<i], apres = t[t.index(after: i)...]
            guard avant == "–" || avant.contains(where: { "0"..."9" ~= $0 }) else { continue }
            if apres.split(whereSeparator: espace).allSatisfy({ !"0123456789+−-".contains($0.first!) }) { return (String(avant), String(apres)) }
        }
        return (t, "")
    }

    public static func duree(_ t: TimeInterval) -> String {
        let m = Int((t / 60).rounded())
        return m < 60 ? "\(m)\u{00A0}min" : "\(m / 60)\u{00A0}h\u{00A0}" + String(format: "%02d", m % 60)
    }

    /// « 45 s », « 1 min 19 s », puis « 6 min » et « 1 h 05 ».
    public static func dureeTrajet(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        guard s < 300 else { return duree(t) }
        return [s < 60 ? nil : "\(s / 60)\u{00A0}min", s >= 60 && s % 60 == 0 ? nil : "\(s % 60)\u{00A0}s"].compactMap { $0 }.joined(separator: "\u{00A0}")
    }

    /// Quelques heures rondes et toutes différentes, pour l'axe d'une courbe.
    public static func heuresRondes(_ b: ClosedRange<Date>, _ fuseau: TimeZone = .current) -> [Date] {
        let minutes = b.upperBound.timeIntervalSince(b.lowerBound) / 60
        let pas = Double([1, 2, 5, 10, 15, 20, 30, 60, 120, 180, 360].first { minutes / Double($0) <= 4 } ?? 720) * 60
        let decalage = Double(fuseau.secondsFromGMT(for: b.lowerBound))
        let premiere = ((b.lowerBound.timeIntervalSince1970 + decalage) / pas).rounded(.up) * pas - decalage
        let l = stride(from: premiere, through: b.upperBound.timeIntervalSince1970, by: pas).map { Date(timeIntervalSince1970: $0) }
        return l.isEmpty ? [b.lowerBound] : l
    }

    /// `v` en mètres par seconde.
    public static func vitesse(_ v: Double) -> String { nombre(v * 3.6, max: 0) + "\u{00A0}km/h" }

    /// Une majuscule au début, et seulement là : les mois et les jours n'en prennent pas en français.
    public static func phrase(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    public static func consommation(_ v: Double?) -> String { v.map { nombre($0, min: 1, max: 1) } ?? "–" }

    public static func tendance(_ t: Tendance) -> String {
        switch t {
        case .pasAssez: "Pas assez de données pour la tendance"
        case .mesuree(let v) where abs(v) < 0.05: "Stable sur 30 jours"
        case .mesuree(let v): "\(v > 0 ? "+" : "")\(nombre(v, min: 1, max: 2))\u{00A0}V en 30 jours"
        }
    }

    public static func alerte(_ a: Alerte) -> (titre: String, corps: String) {
        let v = a.valeur.map(volts) ?? ""
        switch a.type {
        case .surveiller: return ("12 V à surveiller", "Batterie 12 V à \(v) au repos. Refais un relevé demain matin.")
        case .faible: return ("12 V faible", "Batterie 12 V à \(v) au repos. Fais‑la tester.")
        case .urgent: return ("12 V très basse", "Batterie 12 V à \(v) au repos. Recharge‑la ou fais‑la tester aujourd’hui.")
        case .aucuneMesure: return ("Aucune mesure récente", "Fais un relevé de la 12 V, voiture à l’arrêt.")
        case .chargeBasse: return ("Charge basse", "Grosse batterie à \(a.valeur.map { valeur($0, .charge) } ?? ""). Pense à la brancher.")
        }
    }

    /// Lit « 12,45 », « 12.45 » ou « 12,45 V ».
    public static func lireTension(_ s: String) -> Double? {
        let n = s.replacingOccurrences(of: ",", with: ".").filter { !$0.isWhitespace && $0 != "V" && $0 != "v" }
        guard let v = Double(n), v >= 5, v <= 17 else { return nil }
        return v
    }
}
