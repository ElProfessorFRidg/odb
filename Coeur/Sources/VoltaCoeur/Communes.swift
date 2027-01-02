import Foundation

/// Le nom de la commune la plus proche, cherché dans une liste rangée dans l'app. Aucune position n'est envoyée.
public struct Communes: Sendable {
    private struct Commune: Sendable { var nom: String; var position: Position; var rayon: Double }
    private var cases: [Int: [Commune]] = [:]
    public private(set) var nombre = 0
    private static let pas = 0.1

    /// Une ligne par commune : nom, latitude et longitude en millièmes de degré, habitants, séparés par des tabulations.
    public init(_ d: Data) {
        for l in d.split(separator: 10) {
            let c = l.split(separator: 9, omittingEmptySubsequences: false)
            guard c.count == 4, let la = Self.entier(c[1]), let lo = Self.entier(c[2]), let h = Self.entier(c[3]) else { continue }
            let p = Position(Double(la) / 1000, Double(lo) / 1000)
            // Une grande ville s'étend plus loin de son centre : environ 5 000 habitants par km².
            let r = (Double(max(h, 500)) / 5000 / .pi).squareRoot() * 1000
            cases[Self.cle(Self.indice(p.latitude), Self.indice(p.longitude)), default: []].append(Commune(nom: String(decoding: c[0], as: UTF8.self), position: p, rayon: r))
            nombre += 1
        }
    }

    private static func entier(_ s: Data.SubSequence) -> Int? {
        var n = 0, signe = 1
        for (i, o) in s.enumerated() {
            if i == 0, o == 45 { signe = -1; continue }
            guard (48...57).contains(o) else { return nil }
            n = n * 10 + Int(o - 48)
        }
        return s.isEmpty ? nil : n * signe
    }

    private static func indice(_ v: Double) -> Int { Int(floor(v / pas)) }
    private static func cle(_ a: Int, _ b: Int) -> Int { a * 10_000 + b }

    /// Rien au-delà de 5 km du bord d'une commune connue : mieux vaut pas de nom qu'un nom faux.
    public func nom(_ p: Position?) -> String? {
        guard let p else { return nil }
        let (a, b) = (Self.indice(p.latitude), Self.indice(p.longitude))
        let proches = (a - 1...a + 1).flatMap { i in (b - 1...b + 1).flatMap { cases[Self.cle(i, $0)] ?? [] } }
        return proches.map { ($0.nom, $0.position.distance(p) - $0.rayon) }.filter { $0.1 < 5000 }.min { $0.1 < $1.1 }?.0
    }
}
