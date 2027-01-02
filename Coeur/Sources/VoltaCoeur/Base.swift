import Foundation
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif

public struct ErreurBase: Error, CustomStringConvertible {
    public let description: String
}

/// La base locale. Chaque migration s'applique une seule fois, dans une transaction : si elle échoue,
/// la base reste comme avant. Une migration publiée ne change plus jamais, on en ajoute une.
public final class Base: @unchecked Sendable {
    public static let migrations = [
        """
        CREATE TABLE mesures (
            id TEXT PRIMARY KEY, date REAL NOT NULL, source TEXT NOT NULL, grandeur TEXT NOT NULL,
            brute TEXT NOT NULL, valeur REAL NOT NULL, releve TEXT, contexte TEXT
        ) WITHOUT ROWID;
        CREATE INDEX mesures_date ON mesures (grandeur, date);
        CREATE TABLE alertes (id TEXT PRIMARY KEY, date REAL NOT NULL, type TEXT NOT NULL, valeur REAL) WITHOUT ROWID;
        CREATE TABLE reglages (cle TEXT PRIMARY KEY, valeur TEXT NOT NULL) WITHOUT ROWID;
        """,
        // Le carnet de trajets. Les positions sont en dix-millionièmes de degré, l'heure en millisecondes, le reste en centimètres :
        // des entiers prennent deux fois moins de place, et une heure de route fait 3 600 points.
        """
        CREATE TABLE trajets (
            num INTEGER PRIMARY KEY, id TEXT NOT NULL UNIQUE, debut REAL NOT NULL, etat TEXT NOT NULL, fiche TEXT NOT NULL
        );
        CREATE INDEX trajets_debut ON trajets (debut);
        CREATE TABLE points (
            trajet INTEGER NOT NULL, t INTEGER NOT NULL, latitude INTEGER NOT NULL, longitude INTEGER NOT NULL,
            vitesse INTEGER, altitude INTEGER, precision INTEGER NOT NULL, coupure INTEGER NOT NULL, PRIMARY KEY (trajet, t)
        ) WITHOUT ROWID;
        CREATE TABLE energies (
            trajet INTEGER NOT NULL, t INTEGER NOT NULL, puissance REAL, charge REAL, energie REAL, temperature REAL, tension REAL,
            PRIMARY KEY (trajet, t)
        ) WITHOUT ROWID;
        CREATE TABLE lieux (id TEXT PRIMARY KEY, fiche TEXT NOT NULL) WITHOUT ROWID;
        """,
    ]

    let verrou = NSLock()
    private var db: OpaquePointer?

    /// `chemin` absent : base en mémoire, pour la démo et les tests.
    public init(_ chemin: String? = nil, migrations: [String] = Base.migrations) throws {
        guard sqlite3_open_v2(chemin ?? ":memory:", &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            defer { sqlite3_close(db) }
            throw erreur("ouverture")
        }
        do {
            sqlite3_busy_timeout(db, 3000)
            _ = try lignes("PRAGMA journal_mode = WAL")
            let version = Int(try lignes("PRAGMA user_version").first?[0].nombre ?? 0)
            guard version <= migrations.count else { throw ErreurBase(description: "Base créée par une version plus récente de l’app") }
            for (i, m) in migrations.enumerated().dropFirst(version) {
                try transaction { try script(m + "; PRAGMA user_version = \(i + 1)") }
            }
        } catch {
            sqlite3_close(db)
            db = nil
            throw error
        }
    }

    deinit { sqlite3_close(db) }

    // MARK: Mesures

    public func enregistrer(_ mesures: [Mesure]) throws {
        try verrou.withLock {
            try transaction {
                for m in mesures {
                    _ = try lignes("INSERT OR REPLACE INTO mesures VALUES (?, ?, ?, ?, ?, ?, ?, ?)", [
                        .texte(m.id.uuidString), .nombre(m.date.timeIntervalSinceReferenceDate), .texte(m.source.rawValue), .texte(m.grandeur.rawValue),
                        .texte(m.brute), .nombre(m.valeur), m.releve.map { .texte($0.uuidString) } ?? .vide, m.contexte.map { .texte($0.rawValue) } ?? .vide,
                    ])
                }
            }
        }
    }

    public func supprimer(_ id: UUID) throws {
        try verrou.withLock { _ = try lignes("DELETE FROM mesures WHERE id = ?", [.texte(id.uuidString)]) }
    }

    /// Tout l'historique, pour l'export.
    public func toutes() throws -> [Mesure] {
        try verrou.withLock { try lignes("SELECT * FROM mesures ORDER BY date").compactMap(mesure) }
    }

    /// Ce que l'app garde en mémoire : toute la 12 V, et pour la grosse batterie un relevé par heure au-delà de
    /// `detail`. Les relevés écartés restent dans la base et dans l'export.
    public func aAfficher(maintenant: Date = Date(), detail: TimeInterval = 7 * 86400) throws -> [Mesure] {
        let limite = Valeur.nombre(maintenant.addingTimeInterval(-detail).timeIntervalSinceReferenceDate)
        return try verrou.withLock {
            try lignes("""
                SELECT * FROM mesures WHERE grandeur = 'tension12V' OR date > ?1 OR releve IS NULL OR releve IN (
                    SELECT releve FROM (SELECT releve, MIN(date) FROM mesures
                    WHERE releve IS NOT NULL AND grandeur <> 'tension12V' AND date <= ?1 GROUP BY CAST(date / 3600 AS INTEGER)))
                ORDER BY date
                """, [limite]).compactMap(mesure)
        }
    }

    private func mesure(_ l: [Valeur]) -> Mesure? {
        guard let id = l[0].texte.flatMap(UUID.init(uuidString:)), let date = l[1].nombre, let source = l[2].texte.flatMap(Source.init),
              let grandeur = l[3].texte.flatMap(Grandeur.init), let brute = l[4].texte, let valeur = l[5].nombre else { return nil }
        return Mesure(id: id, date: Date(timeIntervalSinceReferenceDate: date), source: source, grandeur: grandeur, brute: brute, valeur: valeur,
                      releve: l[6].texte.flatMap(UUID.init(uuidString:)), contexte: l[7].texte.flatMap(Contexte.init))
    }

    // MARK: Alertes

    public func enregistrer(_ alertes: [Alerte]) throws {
        try verrou.withLock {
            try transaction {
                for a in alertes {
                    _ = try lignes("INSERT OR REPLACE INTO alertes VALUES (?, ?, ?, ?)", [
                        .texte(a.id.uuidString), .nombre(a.date.timeIntervalSinceReferenceDate), .texte(a.type.rawValue), a.valeur.map { .nombre($0) } ?? .vide,
                    ])
                }
            }
        }
    }

    /// La plus récente en premier.
    public func alertes() throws -> [Alerte] {
        try verrou.withLock {
            try lignes("SELECT * FROM alertes ORDER BY date DESC").compactMap { l in
                guard let id = l[0].texte.flatMap(UUID.init(uuidString:)), let d = l[1].nombre, let t = l[2].texte.flatMap(TypeAlerte.init) else { return nil }
                return Alerte(id: id, date: Date(timeIntervalSinceReferenceDate: d), type: t, valeur: l[3].nombre)
            }
        }
    }

    // MARK: Réglages

    public func lire<T: Decodable>(_ cle: String, _ type: T.Type = T.self) -> T? {
        let t = verrou.withLock { (try? lignes("SELECT valeur FROM reglages WHERE cle = ?", [.texte(cle)]))?.first?[0].texte }
        return t.flatMap { try? JSONDecoder().decode(T.self, from: Data($0.utf8)) }
    }

    public func ecrire(_ cle: String, _ valeur: some Encodable) throws {
        let t = String(decoding: try JSONEncoder().encode(valeur), as: UTF8.self)
        try verrou.withLock { _ = try lignes("INSERT OR REPLACE INTO reglages VALUES (?, ?)", [.texte(cle), .texte(t)]) }
    }

    public func oublier(_ cle: String) throws { try verrou.withLock { _ = try lignes("DELETE FROM reglages WHERE cle = ?", [.texte(cle)]) } }

    // MARK: SQLite

    enum Valeur {
        case texte(String), nombre(Double), vide
        var texte: String? { if case .texte(let t) = self { t } else { nil } }
        var nombre: Double? { if case .nombre(let n) = self { n } else { nil } }
    }

    private func erreur(_ ou: String) -> ErreurBase { ErreurBase(description: "\(ou) : \(String(cString: sqlite3_errmsg(db)))") }

    private func script(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw erreur("script") }
    }

    func transaction(_ f: () throws -> Void) throws {
        try script("BEGIN IMMEDIATE")
        do { try f(); try script("COMMIT") } catch { try? script("ROLLBACK"); throw error }
    }

    func lignes(_ sql: String, _ valeurs: [Valeur] = []) throws -> [[Valeur]] {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK else { throw erreur("requête") }
        defer { sqlite3_finalize(s) }
        let copier = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, v) in valeurs.enumerated() {
            let n = Int32(i + 1)
            switch v {
            case .texte(let t): sqlite3_bind_text(s, n, t, -1, copier)
            case .nombre(let d): sqlite3_bind_double(s, n, d)
            case .vide: sqlite3_bind_null(s, n)
            }
        }
        var r: [[Valeur]] = []
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW:
                r.append((0..<sqlite3_column_count(s)).map { c in
                    switch sqlite3_column_type(s, c) {
                    case SQLITE_TEXT: .texte(String(cString: sqlite3_column_text(s, c)))
                    case SQLITE_NULL: .vide
                    default: .nombre(sqlite3_column_double(s, c))
                    }
                })
            case SQLITE_DONE: return r
            default: throw erreur("lecture")
            }
        }
    }
}
