import Foundation

/// Les trajets dans la base locale.
extension Base {
    private enum Etat: String { case enCours, termine, supprime }

    private static func ms(_ d: Date) -> Valeur { .nombre((d.timeIntervalSinceReferenceDate * 1000).rounded()) }
    private static func cm(_ v: Double?) -> Valeur { v.map { .nombre(($0 * 100).rounded()) } ?? .vide }
    private static func date(_ v: Valeur) -> Date? { v.nombre.map { Date(timeIntervalSinceReferenceDate: $0 / 1000) } }

    private func numero(_ id: UUID) throws -> Valeur? { try lignes("SELECT num FROM trajets WHERE id = ?", [.texte(id.uuidString)]).first?[0] }

    private static func fiche(_ l: [Valeur]) -> Trajet? { l[0].texte.flatMap { try? JSONDecoder().decode(Trajet.self, from: Data($0.utf8)) } }

    private func poser(_ t: Trajet) throws {
        let fiche = String(decoding: try JSONEncoder().encode(t), as: UTF8.self)
        // La ligne garde son numéro : ses points y sont attachés.
        _ = try lignes("""
            INSERT INTO trajets (id, debut, etat, fiche) VALUES (?1, ?2, ?3, ?4)
            ON CONFLICT (id) DO UPDATE SET debut = ?2, etat = ?3, fiche = ?4
            """, [.texte(t.id.uuidString), .nombre(t.debut.timeIntervalSinceReferenceDate), .texte((t.enCours ? Etat.enCours : .termine).rawValue), .texte(fiche)])
    }

    private func poser(_ points: [PointGPS], _ n: Valeur) throws {
        for p in points {
            _ = try lignes("INSERT OR REPLACE INTO points VALUES (?, ?, ?, ?, ?, ?, ?, ?)", [
                n, Self.ms(p.date), .nombre((p.position.latitude * 1e7).rounded()), .nombre((p.position.longitude * 1e7).rounded()),
                Self.cm(p.vitesse), Self.cm(p.altitude), Self.cm(p.precision), .nombre(p.coupure ? 1 : 0),
            ])
        }
    }

    private func poser(_ energies: [PointEnergie], _ n: Valeur) throws {
        for e in energies {
            _ = try lignes("INSERT OR REPLACE INTO energies VALUES (?, ?, ?, ?, ?, ?, ?)",
                           [n, Self.ms(e.date)] + [e.puissance, e.charge, e.energie, e.temperature, e.tension].map { $0.map { .nombre($0) } ?? .vide })
        }
    }

    private func vider(_ n: Valeur) throws {
        for table in ["points", "energies"] { _ = try lignes("DELETE FROM \(table) WHERE trajet = ?", [n]) }
    }

    // MARK: Écrire

    public func enregistrer(_ t: Trajet, points: [PointGPS] = [], energies: [PointEnergie] = []) throws {
        try verrou.withLock {
            try transaction {
                try poser(t)
                guard let n = try numero(t.id) else { return }
                try poser(points, n)
                try poser(energies, n)
            }
        }
    }

    /// Remplace des trajets par d'autres, en une fois : une fusion ou une découpe ne peut pas rester à moitié faite.
    public func remplacer(_ anciens: [UUID], par nouveaux: [(Trajet, [PointGPS], [PointEnergie])]) throws {
        try verrou.withLock {
            try transaction {
                for id in anciens { try effacer(id) }
                for (t, p, e) in nouveaux {
                    try poser(t)
                    guard let n = try numero(t.id) else { continue }
                    try poser(p, n)
                    try poser(e, n)
                }
            }
        }
    }

    private func effacer(_ id: UUID) throws {
        guard let n = try numero(id) else { return }
        try vider(n)
        _ = try lignes("DELETE FROM trajets WHERE num = ?", [n])
    }

    public func effacerTrajet(_ id: UUID) throws { try verrou.withLock { try transaction { try effacer(id) } } }

    /// Met un trajet de côté, ou le remet : rien n'est perdu tant que `purger` n'est pas passé.
    public func supprimerTrajet(_ id: UUID, _ oui: Bool = true) throws {
        try verrou.withLock {
            _ = try lignes("UPDATE trajets SET etat = ? WHERE id = ?", [.texte((oui ? Etat.supprime : .termine).rawValue), .texte(id.uuidString)])
        }
    }

    /// Efface pour de bon les trajets mis de côté, et ceux qui ont commencé avant `limite`.
    public func purgerTrajets(avant limite: Date? = nil) throws {
        try verrou.withLock {
            try transaction {
                let l = try lignes("SELECT id FROM trajets WHERE etat = 'supprime' OR (etat = 'termine' AND debut < ?)",
                                   [limite.map { .nombre($0.timeIntervalSinceReferenceDate) } ?? .vide])
                for id in l.compactMap({ $0[0].texte.flatMap(UUID.init(uuidString:)) }) { try effacer(id) }
            }
        }
    }

    public func effacerTousLesTrajets() throws {
        try verrou.withLock {
            try transaction { for t in ["points", "energies", "trajets", "lieux"] { _ = try lignes("DELETE FROM \(t)") } }
            // Les pages libérées gardent les anciennes positions tant que le fichier n'est pas réécrit.
            _ = try lignes("VACUUM")
            _ = try lignes("PRAGMA wal_checkpoint(TRUNCATE)")
        }
    }

    // MARK: Lire

    /// Le plus récent en premier.
    public func trajets() throws -> [Trajet] {
        try verrou.withLock { try lignes("SELECT fiche FROM trajets WHERE etat = 'termine' ORDER BY debut DESC").compactMap(Self.fiche) }
    }

    /// Complète les trajets enregistrés par une version qui ne comptait pas les freinages. Rien d'autre ne change.
    public func compterFreinages() throws -> Bool {
        let l = try trajets().filter { $0.bilan.freinages == nil }
        for var t in l {
            t.bilan.freinages = Freinage.reperer(try points(t.id)).count
            try enregistrer(t)
        }
        return !l.isEmpty
    }

    public func trajetsEnCours() throws -> [Trajet] {
        try verrou.withLock { try lignes("SELECT fiche FROM trajets WHERE etat = 'enCours' ORDER BY debut").compactMap(Self.fiche) }
    }

    public func points(_ id: UUID) throws -> [PointGPS] {
        try verrou.withLock {
            try lignes("""
                SELECT t, latitude, longitude, vitesse, altitude, precision, coupure FROM points
                WHERE trajet = (SELECT num FROM trajets WHERE id = ?) ORDER BY t
                """, [.texte(id.uuidString)]).compactMap { l in
                guard let d = Self.date(l[0]), let la = l[1].nombre, let lo = l[2].nombre, let p = l[5].nombre else { return nil }
                return PointGPS(date: d, position: Position(la / 1e7, lo / 1e7), vitesse: l[3].nombre.map { $0 / 100 },
                                altitude: l[4].nombre.map { $0 / 100 }, precision: p / 100, coupure: l[6].nombre == 1)
            }
        }
    }

    public func energies(_ id: UUID) throws -> [PointEnergie] {
        try verrou.withLock {
            try lignes("""
                SELECT t, puissance, charge, energie, temperature, tension FROM energies
                WHERE trajet = (SELECT num FROM trajets WHERE id = ?) ORDER BY t
                """, [.texte(id.uuidString)]).compactMap { l in
                Self.date(l[0]).map { PointEnergie(date: $0, puissance: l[1].nombre, charge: l[2].nombre, energie: l[3].nombre, temperature: l[4].nombre, tension: l[5].nombre) }
            }
        }
    }
}

// MARK: Lieux

extension Base {
    public func lieux() throws -> [Lieu] {
        try verrou.withLock { try lignes("SELECT fiche FROM lieux").compactMap { l in l[0].texte.flatMap { try? JSONDecoder().decode(Lieu.self, from: Data($0.utf8)) } } }
    }

    public func enregistrer(_ l: Lieu) throws {
        let fiche = String(decoding: try JSONEncoder().encode(l), as: UTF8.self)
        try verrou.withLock { _ = try lignes("INSERT OR REPLACE INTO lieux VALUES (?, ?)", [.texte(l.id.uuidString), .texte(fiche)]) }
    }

    public func supprimerLieu(_ id: UUID) throws {
        try verrou.withLock { _ = try lignes("DELETE FROM lieux WHERE id = ?", [.texte(id.uuidString)]) }
    }
}
