import CoreBluetooth
import VoltaCoeur

/// Un boîtier vu pendant la recherche.
struct BoitierTrouve: Identifiable, Equatable {
    let id: UUID
    let nom: String
    var signal: Int
}

/// Ce que l'app retient du boîtier choisi.
struct BoitierConnu: Codable, Equatable {
    var id: UUID
    var nom: String
    /// Le service et les caractéristiques qui ont répondu la dernière fois, essayés en premier.
    var ecriture, lecture: String?
}

/// Le Vgate iCar Pro, et les boîtiers ELM327 Bluetooth LE qui lui ressemblent.
@MainActor
final class Vgate: NSObject, Boitier {
    enum Radio { case prete, eteinte, refusee, inconnue }

    nonisolated let source = Source.vgate
    /// Relevé chez des utilisateurs de ce type de boîtier. Essayé en premier, jamais supposé juste.
    private static let serviceConnu = CBUUID(string: "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2")
    private static let canalConnu = CBUUID(string: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F")
    private static let servicesStandard = ["1800", "1801", "180A", "180F"].map(CBUUID.init(string:))
    /// Le nom sous lequel iOS retrouve ce gestionnaire quand il relance l'app.
    private static let restauration = "volta208.central"
    private static let nomsConnus = ["vlink", "vgate", "obd", "icar", "elm", "v-link"]

    var surRadio: (Radio) -> Void = { _ in }
    var surTrouve: (BoitierTrouve) -> Void = { _ in }
    /// Le lien est établi : un relevé peut commencer.
    var surConnexion: () -> Void = {}
    /// `true` quand l'app a libéré le boîtier elle-même.
    var surDeconnexion: (Bool) -> Void = { _ in }
    var noter: (String) -> Void = { _ in }

    private(set) var connu: BoitierConnu?
    private var central: CBCentralManager?
    private var appareil: CBPeripheral?
    private var aRestaurer: CBPeripheral?
    private var ecriture, lecture: CBCharacteristic?
    private var servicesRestants = 0
    private var enRecherche = false

    private var tampon = TamponELM()
    private var decouverte: CheckedContinuation<Void, Error>?
    private var abonnement: CheckedContinuation<Void, Error>?
    private var reponse: CheckedContinuation<String, Error>?
    private var numero = 0
    /// La trame guettée pendant une écoute.
    private var attendue: Trame?

    var radio: Radio {
        switch central?.state {
        case .poweredOn: .prete
        case .poweredOff: .eteinte
        case .unauthorized: .refusee
        default: .inconnue
        }
    }
    var estConnecte: Bool { appareil?.state == .connected }

    /// Crée le gestionnaire Bluetooth. C'est ici qu'iOS demande l'autorisation, la première fois.
    func demarrer(_ b: BoitierConnu?) {
        connu = b
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restauration])
    }

    // MARK: Recherche et liaison

    func chercher() {
        enRecherche = true
        guard central?.state == .poweredOn else { return }
        central?.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func arreterRecherche() {
        enRecherche = false
        if central?.state == .poweredOn { central?.stopScan() }
    }

    func choisir(_ b: BoitierTrouve) {
        arreterRecherche()
        oublier()
        connu = BoitierConnu(id: b.id, nom: b.nom)
        attendre()
    }

    func oublier() {
        if let appareil { central?.cancelPeripheralConnection(appareil) }
        (appareil, aRestaurer, connu, ecriture, lecture) = (nil, nil, nil, nil, nil)
        echouer(.deconnecte)
    }

    /// Laisse une demande de connexion en attente. iOS la garde, même app suspendue, jusqu'à ce que le boîtier réponde.
    func attendre(delai: TimeInterval = 0) {
        guard let central, central.state == .poweredOn, let connu else { return }
        let p = appareil ?? aRestaurer ?? central.retrievePeripherals(withIdentifiers: [connu.id]).first
        guard let p, p.identifier == connu.id else { return }
        appareil = p
        p.delegate = self
        if p.state == .connected { surConnexion(); return }
        // Un entier : iOS refuse la connexion si le délai est un nombre à virgule.
        central.connect(p, options: delai > 0 ? [CBConnectPeripheralOptionStartDelayKey: NSNumber(value: Int(delai.rounded(.up)))] : nil)
    }

    /// Remplace une connexion différée par une connexion immédiate.
    func attendreMaintenant() {
        reprise = nil
        guard let central, central.state == .poweredOn else { return }
        if let appareil, appareil.state == .connecting { central.cancelPeripheralConnection(appareil) }
        attendre()
    }

    private var reprise: TimeInterval?
    /// La déconnexion demandée n'est pas encore faite, donc la connexion suivante pas encore programmée.
    var enLiberation: Bool { reprise != nil }
    func liberer(reprise: TimeInterval) {
        // Hors connexion, une demande est déjà en attente : l'annuler empêcherait de retrouver le boîtier.
        guard let appareil, let central, appareil.state == .connected else { return }
        self.reprise = reprise
        central.cancelPeripheralConnection(appareil)
    }

    // MARK: Boitier

    /// Retrouve le canal série du boîtier, puis s'y abonne.
    func connecter() async throws {
        guard let appareil, appareil.state == .connected else { throw ErreurELM.deconnecte }
        if lecture?.isNotifying == true, ecriture != nil { return }
        try await attendreReponse(10) { self.decouverte = $0; appareil.discoverServices(nil) }

        let fin = ContinuousClock.now + .seconds(12)
        for (e, l) in canaux(appareil) where ContinuousClock.now < fin {
            (ecriture, lecture) = (e, l)
            do {
                if !l.isNotifying { try await attendreReponse(5) { self.abonnement = $0; appareil.setNotifyValue(true, for: l) } }
                if connu?.ecriture == e.uuid.uuidString, connu?.lecture == l.uuid.uuidString { return }
                // ATRV reste la première commande de chaque connexion, même pour trouver le bon canal.
                _ = try ReponseELM.tension(try await envoyer(.tension))
                connu?.ecriture = e.uuid.uuidString
                connu?.lecture = l.uuid.uuidString
                // Le modèle du boîtier, pour le diagnostic.
                _ = try? await envoyer(.identite)
                return
            } catch ErreurELM.deconnecte { throw ErreurELM.deconnecte } catch { continue }
        }
        (ecriture, lecture) = (nil, nil)
        // Connecté, mais muet : il dort probablement.
        throw ErreurELM.delaiDepasse
    }

    private func canaux(_ p: CBPeripheral) -> [(CBCharacteristic, CBCharacteristic)] {
        var r: [(rang: Int, CBCharacteristic, CBCharacteristic)] = []
        for s in p.services ?? [] where !Self.servicesStandard.contains(s.uuid) {
            let c = s.characteristics ?? []
            for l in c where !l.properties.isDisjoint(with: [.notify, .indicate]) {
                for e in c where !e.properties.isDisjoint(with: [.write, .writeWithoutResponse]) {
                    let rang = connu?.ecriture == e.uuid.uuidString && connu?.lecture == l.uuid.uuidString ? 0
                        : s.uuid == Self.serviceConnu && e.uuid == Self.canalConnu && l.uuid == Self.canalConnu ? 1 : e === l ? 2 : 3
                    r.append((rang, e, l))
                }
            }
        }
        return r.sorted { $0.rang < $1.rang }.map { ($0.1, $0.2) }
    }

    func envoyer(_ c: CommandeELM) async throws -> String {
        guard estConnecte, ecriture != nil else { throw ErreurELM.deconnecte }
        tampon.vider()
        noter("→ \(c.texte)")
        do {
            let r = try await attendreReponse(c == .reset ? 5 : 3) { (k: CheckedContinuation<String, Error>) in
                self.reponse = k
                self.ecrire(c.texte + "\r")
            }
            noter("← \(r)")
            return r
        } catch {
            noter("← \(error)")
            throw error
        }
    }

    /// Le boîtier parle jusqu'à ce qu'on l'interrompe. Une espace suffit : seule, elle ne relance aucune commande, alors qu'un retour à la ligne répète la dernière.
    func ecouter(_ t: Trame?, delai: TimeInterval) async throws -> String {
        guard estConnecte, ecriture != nil else { throw ErreurELM.deconnecte }
        tampon.vider()
        noter("→ \(CommandeELM.ecouter.texte)")
        let arret = Task { [weak self] in
            for (attente, signal) in [(delai, " "), (1, "\r")] {
                try? await Task.sleep(for: .seconds(attente))
                if Task.isCancelled { return }
                self?.ecrire(signal)
            }
        }
        defer { arret.cancel(); attendue = nil }
        do {
            let r = try await attendreReponse(delai + 3) { (k: CheckedContinuation<String, Error>) in
                self.reponse = k
                self.attendue = t
                self.ecrire(CommandeELM.ecouter.texte + "\r")
            }
            noter(t == nil ? "← \(r.utf8.count) octets" : "← \(r)")
            return r
        } catch {
            noter("← \(error)")
            throw error
        }
    }

    private func ecrire(_ texte: String) {
        guard let appareil, let ecriture else { return }
        let mode: CBCharacteristicWriteType = ecriture.properties.contains(.write) ? .withResponse : .withoutResponse
        let octets = Data(texte.utf8)
        let taille = max(1, appareil.maximumWriteValueLength(for: mode))
        for i in stride(from: 0, to: octets.count, by: taille) {
            appareil.writeValue(octets.subdata(in: i..<min(i + taille, octets.count)), for: ecriture, type: mode)
        }
    }

    func deconnecter() async { liberer(reprise: 0) }

    /// Une seule attente à la fois, avec un délai maximum.
    private func attendreReponse<T: Sendable>(_ delai: TimeInterval, _ lancer: @escaping (CheckedContinuation<T, Error>) -> Void) async throws -> T {
        numero += 1
        let n = numero
        let minuteur = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delai))
            if !Task.isCancelled, let self, self.numero == n { self.echouer(.delaiDepasse) }
        }
        defer { minuteur.cancel() }
        return try await withCheckedThrowingContinuation(lancer)
    }

    private func echouer(_ e: ErreurELM) {
        decouverte?.resume(throwing: e)
        abonnement?.resume(throwing: e)
        reponse?.resume(throwing: e)
        (decouverte, abonnement, reponse) = (nil, nil, nil)
    }

    private func perdu() {
        (ecriture, lecture) = (nil, nil)
        tampon.vider()
        echouer(.deconnecte)
        surDeconnexion(reprise != nil)
        attendre(delai: reprise ?? 0)
        reprise = nil
    }
}

// Le gestionnaire appelle toujours sur la file principale, choisie à sa création.
extension Vgate: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        surRadio(radio)
        guard c.state == .poweredOn else {
            // Bluetooth coupé : iOS oublie les appareils et leurs services, il faudra les retrouver.
            (appareil, aRestaurer, ecriture, lecture) = (nil, nil, nil, nil)
            echouer(.deconnecte)
            return
        }
        attendre()
        if enRecherche { chercher() }
    }

    func centralManager(_ c: CBCentralManager, willRestoreState d: [String: Any]) {
        aRestaurer = (d[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first { $0.identifier == connu?.id }
        aRestaurer?.delegate = self
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData a: [String: Any], rssi: NSNumber) {
        guard let nom = p.name ?? a[CBAdvertisementDataLocalNameKey] as? String,
              Self.nomsConnus.contains(where: nom.lowercased().contains) else { return }
        surTrouve(BoitierTrouve(id: p.identifier, nom: nom, signal: rssi.intValue))
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) { surConnexion() }
    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard p === appareil else { return }
        noter("Connexion refusée : \(error?.localizedDescription ?? "")")
        echouer(.deconnecte)
        surDeconnexion(false)
        reprise = nil
        // Une pause : un échec immédiat ne doit pas tourner en boucle.
        Task {
            try? await Task.sleep(for: .seconds(13))
            if p === appareil, p.state == .disconnected { attendre() }
        }
    }
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p === appareil else { return }
        perdu()
    }
}

extension Vgate: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        let s = (p.services ?? []).filter { !Self.servicesStandard.contains($0.uuid) }
        servicesRestants = s.count
        if s.isEmpty { echouer(.delaiDepasse) }
        s.forEach { p.discoverCharacteristics(nil, for: $0) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        servicesRestants -= 1
        if servicesRestants == 0 { decouverte?.resume(); decouverte = nil }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if error == nil { abonnement?.resume() } else { abonnement?.resume(throwing: ErreurELM.illisible) }
        abonnement = nil
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        // Un canal essayé avant peut encore parler.
        guard c.uuid == lecture?.uuid, let d = c.value else { return }
        guard let r = tampon.ajouter(String(decoding: d, as: UTF8.self)) else {
            if let t = attendue, tampon.contient(t) { attendue = nil; ecrire(" ") }
            return
        }
        reponse?.resume(returning: r)
        reponse = nil
    }
}
