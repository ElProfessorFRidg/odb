import Foundation

/// Cache le départ et l'arrivée, et les longs arrêts d'un trajet réuni. Le centre de la zone est celui d'une case fixe de la Terre, pas le vrai lieu :
/// même avec cent trajets, on ne retrouve que la case.
public enum Masque {
    /// En degrés : 440 m du nord au sud, moins d'est en ouest.
    static let case_ = 0.004
    /// Couvre toute la case, et 180 m de plus autour du lieu dans le pire cas.
    static let rayon = 500.0

    static func centre(_ p: Position) -> Position {
        Position((floor(p.latitude / case_) + 0.5) * case_, (floor(p.longitude / case_) + 0.5) * case_)
    }

    /// Au-delà, le trou entre deux points est un vrai arrêt, pas un tunnel : deux trajets ont été réunis.
    static let pause: TimeInterval = 300

    /// Retire tous les points de ces zones, même quand la route y repasse. Chaque retrait laisse un trou visible.
    public static func appliquer(_ points: [PointGPS]) -> [PointGPS] {
        guard let a = points.first?.position, let b = points.last?.position else { return [] }
        let arrets = zip(points, points.dropFirst()).filter { $1.date.timeIntervalSince($0.date) > pause }.flatMap { [$0.position, $1.position] }
        let zones = ([a, b] + arrets).map(centre)
        var trou = false
        return points.compactMap { p in
            if zones.contains(where: { $0.distance(p.position) < rayon }) { trou = true; return nil }
            var q = p
            q.coupure = p.coupure || trou
            trou = false
            return q
        }
    }
}

public enum ExportTrajets {
    /// Une ligne par trajet, pour Excel en français. Une valeur inconnue reste vide.
    public static func csv(_ trajets: [Trajet], masquer: Bool, calendrier: Calendar = .current, nom: (Position?) -> String?) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        (f.calendar, f.timeZone) = (calendrier, calendrier.timeZone)
        func date(_ d: Date?, _ format: String) -> String { f.dateFormat = format; return d.map(f.string) ?? "" }
        func n(_ v: Double?, _ max: Int = 1) -> String { v.map { String(format: "%.\(max)f", $0).replacingOccurrences(of: ".", with: ",") } ?? "" }
        let entete = ["date", "debut", "fin", "depart", "arrivee", "usage", "distance_km", "duree_min", "vitesse_moyenne_kmh", "vitesse_max_kmh", "arret_min", "montee_m", "descente_m",
                      "kwh_utilises", "kwh_recuperes", "recupere_pourcent", "kwh_100km", "charge_depart", "charge_arrivee", "freinages_forts", "remarque"]
        return CSV.fichier([entete] + trajets.sorted { $0.debut < $1.debut }.map { t in
            let b = t.bilan, e = b.energie.flatMap { $0.complete ? $0 : nil }
            let remarques = [t.verdict == .aConfirmer ? "à confirmer" : nil, t.debutManque ? "début manqué" : nil, t.finManquee ? "fin manquée" : nil,
                             b.distanceSansGPS > 0 ? "\(n(b.distanceSansGPS / 1000)) km sans GPS, non comptés" : nil].compactMap { $0 }
            return [date(t.debut, "dd/MM/yyyy"), date(t.debut, "HH:mm"), date(t.fin, "HH:mm"), CSV.champ(masquer ? "" : nom(t.depart) ?? ""), CSV.champ(masquer ? "" : nom(t.arrivee) ?? ""),
                    t.usage.rawValue, n(b.distance / 1000), n(max(1, t.dureeAffichee / 60), 0), n(t.vitesseMoyenne.map { $0 * 3.6 }, 0), n(b.vitesseMax * 3.6, 0), n(b.tempsArret / 60, 0),
                    n(b.montee, 0), n(b.descente, 0), n(e?.utilisee, 2), n(e?.recuperee, 2), n(e?.part.map { $0 * 100 }, 0), n(b.consommation), n(b.energie?.chargeDepart, 0), n(b.energie?.chargeArrivee, 0), b.freinages.map(String.init) ?? "",
                    CSV.champ(remarques.joined(separator: ", "))]
        })
    }

    /// GPX 1.1, une trace par trajet. Un passage sans GPS ouvre un nouveau segment.
    public static func gpx(_ trajets: [TrajetComplet], masquer: Bool, nom: (Position?) -> String?) -> String {
        func xml(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var s = """
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx version="1.1" creator="Volta 208" xmlns="http://www.topografix.com/GPX/1/1" xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v2">

            """
        for c in trajets.sorted(by: { $0.trajet.debut < $1.trajet.debut }) {
            let morceaux = Trace.morceaux(masquer ? Masque.appliquer(c.points) : c.points)
            guard !morceaux.isEmpty else { continue }
            let (a, b) = masquer ? (nil, nil) : (nom(c.trajet.depart), nom(c.trajet.arrivee))
            s += "<trk><name>\(xml(a == nil && b == nil ? "Trajet" : "\(a ?? "…") → \(b ?? "…")"))</name>\n"
            for m in morceaux {
                s += "<trkseg>\n"
                for p in m {
                    s += String(format: "<trkpt lat=\"%.6f\" lon=\"%.6f\">", p.position.latitude, p.position.longitude)
                    if let a = p.altitude { s += String(format: "<ele>%.1f</ele>", a) }
                    s += "<time>\(f.string(from: p.date))</time>"
                    if let v = p.vitesse { s += String(format: "<extensions><gpxtpx:TrackPointExtension><gpxtpx:speed>%.2f</gpxtpx:speed></gpxtpx:TrackPointExtension></extensions>", v) }
                    s += "</trkpt>\n"
                }
                s += "</trkseg>\n"
            }
            s += "</trk>\n"
        }
        return s + "</gpx>\n"
    }
}
