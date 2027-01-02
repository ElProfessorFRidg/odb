import JavaScriptCore
import Observation
import Security
import SwiftUI
import VoltaCoeur

/// Fait tourner un script du labo. Il ne voit que les fonctions posées ici : ni réseau, ni fichiers, ni historique, ni position.
final class MoteurJS: @unchecked Sendable {
    struct Ecran: Sendable {
        var afficher: @MainActor @Sendable (String) -> Void
        var avancer: @MainActor @Sendable (Double) -> Void
        var demander: @MainActor @Sendable (String) async -> Bool
    }
    typealias Issue = (notes: [ResultatLabo.Note], erreur: String?)

    private static let notesMax = 6_000_000
    /// Le script et son contexte ne vivent que sur cette file. S'il boucle, l'écran ne se fige pas.
    private let file = DispatchQueue(label: "labo")
    private var contexte: JSContext?
    private var poids = 0
    private var debut = Date()
    /// Ce qui suit se touche aussi d'ailleurs : « Arrêter » n'attend pas un script qui ne rend jamais la main.
    private let verrou = NSLock()
    private var fin: CheckedContinuation<Issue, Never>?
    private var taches: [Task<Void, Never>] = []
    private var notes: [ResultatLabo.Note] = []
    private var vivant: Bool { verrou.withLock { fin != nil } }

    func executer(_ code: String, _ hote: HoteLabo, _ ecran: Ecran) async -> Issue {
        await withCheckedContinuation { k in
            file.async {
                self.verrou.withLock { (self.fin, self.notes) = (k, []) }
                (self.poids, self.debut) = (0, Date())
                self.demarrer(code, hote, ecran)
            }
        }
    }

    func arreter() { finir("Arrêté") }

    private func finir(_ erreur: String?) {
        let (k, t, n) = verrou.withLock {
            defer { (fin, taches) = (nil, []) }
            return (fin, taches, notes)
        }
        guard let k else { return }
        t.forEach { $0.cancel() }
        k.resume(returning: (n, erreur))
        file.async { self.contexte = nil }
    }

    private typealias Veille = @convention(c) (JSContextRef?, UnsafeMutableRawPointer?) -> Bool
    private typealias Limite = @convention(c) (JSContextGroupRef?, Double, Veille?, UnsafeMutableRawPointer?) -> Void
    /// JavaScriptCore sait interrompre un script, mais ses en-têtes publics ne le disent pas. Si la fonction disparaît, « Arrêter » rend quand même le boîtier : seul le script tourne encore.
    private static let limite = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit").map { unsafeBitCast($0, to: Limite.self) }

    /// Une fois par seconde, un script qui n'a pas rendu la main est arrêté s'il n'est plus attendu.
    private func surveiller(_ c: JSContext) {
        Self.limite?(JSContextGetGroup(c.jsGlobalContextRef), 1, { _, p in p.map { !Unmanaged<MoteurJS>.fromOpaque($0).takeUnretainedValue().vivant } ?? true }, Unmanaged.passUnretained(self).toOpaque())
    }

    /// Une promesse JavaScript, tenue par du Swift. `faire` rend du JSON.
    private func promesse(_ faire: @escaping @Sendable () async throws -> Data?) -> JSValue? {
        JSValue(newPromiseIn: JSContext.current()) { oui, non in
            let t = Task {
                let r: Result<Data?, Error>
                do { r = .success(try await faire()) } catch { r = .failure(error) }
                self.file.async {
                    guard self.vivant, let c = oui?.context, c === self.contexte else { return }
                    switch r {
                    case .success(let d):
                        let v: Any = d.map { c.objectForKeyedSubscript("JSON").invokeMethod("parse", withArguments: [String(decoding: $0, as: UTF8.self)]) as Any } ?? NSNull()
                        oui?.call(withArguments: [v])
                    case .failure(let e):
                        non?.call(withArguments: [JSValue(newErrorFromMessage: Self.dire(e), in: c) as Any])
                    }
                }
            }
            self.verrou.withLock { self.taches.append(t) }
        }
    }

    private static func dire(_ e: Error) -> String {
        switch e {
        case let r as RefusLabo: r.texte
        case ErreurELM.deconnecte: "Boîtier déconnecté"
        default: "Pas de réponse"
        }
    }

    private func demarrer(_ code: String, _ hote: HoteLabo, _ ecran: Ecran) {
        guard let c = JSContext() else { return finir("Moteur indisponible") }
        contexte = c
        surveiller(c)
        func json(_ v: some Encodable) -> Data? { try? JSONEncoder().encode(v) }
        func poser(_ nom: String, _ f: Any) { c.setObject(f, forKeyedSubscript: nom as NSString) }
        c.exceptionHandler = { [weak self] _, e in self?.finir(Self.ligne(e)) }

        let lire: @convention(block) (String) -> JSValue? = { [unowned self] id in promesse { try await hote.lire(id).flatMap(json) } }
        let ecouter: @convention(block) (String, Double) -> JSValue? = { [unowned self] i, d in promesse { json(try await hote.ecouter(i, d)) } }
        let groupe: @convention(block) (String, String, Double) -> JSValue? = { [unowned self] f, m, d in promesse { json(try await hote.ecouterGroupe(f, m, d)) } }
        let tout: @convention(block) (Double) -> JSValue? = { [unowned self] d in promesse { json(try await hote.toutEcouter(d) { await ecran.avancer($0) }) } }
        let encore: @convention(block) (Double) -> JSValue? = { [unowned self] d in promesse { json(try await hote.reecouter(d) { await ecran.avancer($0) }) } }
        let demander: @convention(block) (String) -> JSValue? = { [unowned self] q in promesse { json(await ecran.demander(q)) } }
        let attendre: @convention(block) (Double) -> JSValue? = { [unowned self] s in promesse { try await Task.sleep(for: .seconds(min(max(s, 0), 600))); return nil } }
        let afficher: @convention(block) (String) -> Void = { t in Task { await ecran.afficher(String(t.prefix(80))) } }
        let avancer: @convention(block) (Double) -> Void = { p in Task { await ecran.avancer(p) } }
        let temps: @convention(block) () -> Double = { [unowned self] in Date().timeIntervalSince(debut) }
        let noter: @convention(block) (String, JSValue) -> Void = { [unowned self] cle, v in
            let t = JSContext.current().objectForKeyedSubscript("JSON").invokeMethod("stringify", withArguments: [v])?.toString() ?? "null"
            poids += t.utf8.count
            guard poids <= Self.notesMax else { return finir("Résultat trop gros") }
            let n = ResultatLabo.Note(t: (Date().timeIntervalSince(debut) * 100).rounded() / 100, cle: cle, valeur: (try? JSONDecoder().decode(JSONLibre.self, from: Data(t.utf8))) ?? .rien)
            verrou.withLock { notes.append(n) }
        }
        poser("lire", lire); poser("ecouter", ecouter); poser("ecouterGroupe", groupe); poser("toutEcouter", tout); poser("reecouter", encore)
        poser("demander", demander); poser("attendre", attendre); poser("afficher", afficher); poser("avancer", avancer); poser("temps", temps); poser("noter", noter)
        poser("lecture", hote.lecture.rawValue)
        let codes = json(hote.codes).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        poser("codes", c.objectForKeyedSubscript("JSON").invokeMethod("parse", withArguments: [codes]) as Any)

        // Le code commence sur la première ligne : un numéro de ligne dans une erreur est le bon.
        let p = c.evaluateScript("(async () => {" + code + "\n})()")
        guard vivant else { return }
        let bien: @convention(block) (JSValue) -> Void = { [unowned self] _ in finir(nil) }
        let mal: @convention(block) (JSValue) -> Void = { [unowned self] e in finir(Self.ligne(e)) }
        _ = p?.invokeMethod("then", withArguments: [bien, mal].map { unsafeBitCast($0, to: AnyObject.self) })
    }

    private static func ligne(_ e: JSValue?) -> String {
        let t = e?.toString() ?? "Erreur", l = e?.objectForKeyedSubscript("line")
        return l?.isNumber == true ? "\(t), ligne \(l!.toInt32())" : t
    }
}

/// La clé du labo, dans le trousseau de l'iPhone. Elle n'entre ni dans l'historique, ni dans ses sauvegardes.
private enum Trousseau {
    private static let quoi: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "labo", kSecAttrAccount: "acces"]

    static func lire() -> AccesLabo? {
        var r: CFTypeRef?
        guard SecItemCopyMatching(quoi.merging([kSecReturnData: true]) { $1 } as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }
        return try? JSONDecoder().decode(AccesLabo.self, from: d)
    }

    static func garder(_ a: AccesLabo?) -> Bool {
        SecItemDelete(quoi as CFDictionary)
        guard let a, let d = try? JSONEncoder().encode(a) else { return a == nil }
        return SecItemAdd(quoi.merging([kSecValueData: d, kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}

/// Le labo : prend le script, le fait tourner sur la voiture, et envoie le résultat quand on appuie.
@MainActor @Observable
final class Labo {
    enum Etat: Equatable { case repos, script, marche, envoi, envoye, rate(String) }

    private let magasin: Magasin
    private let liaison: Liaison
    private(set) var acces: AccesLabo?
    private(set) var script: ScriptLabo?
    private(set) var etat = Etat.repos
    private(set) var ligne = ""
    private(set) var part: Double?
    private(set) var question: String?
    /// Le dernier résultat, gardé jusqu'au suivant, même sans réseau.
    private(set) var resultat: ResultatLabo?

    private var reponse: CheckedContinuation<Bool, Never>?
    private var moteur: MoteurJS?
    private var tache: Task<Void, Never>?
    /// « Arrêter » compte aussi pendant le téléchargement et la connexion.
    private var annule = false

    init(_ magasin: Magasin, _ liaison: Liaison) {
        (self.magasin, self.liaison) = (magasin, liaison)
        acces = magasin.demo ? AccesLabo(URL(string: "volta208://labo?hote=labo.exemple.fr&cle=\(String(repeating: "0", count: 32))")!) : Trousseau.lire()
        script = magasin.options.script.map { ScriptLabo(version: 0, nom: "Essai", code: $0) } ?? magasin.base.lire("labo script")
        resultat = magasin.base.lire("labo resultat")
        if magasin.base.lire("labo envoye", UUID.self) == resultat?.id, resultat != nil { etat = .envoye }
    }

    var occupe: Bool { etat == .script || etat == .marche || etat == .envoi }

    func relier(_ a: AccesLabo) {
        guard !magasin.demo else { return }
        guard Trousseau.garder(a) else { etat = .rate("Clé non enregistrée"); return }
        withAnimation(.snappy) { (acces, script, etat) = (a, nil, .repos) }
    }

    func oublier() {
        _ = Trousseau.garder(nil)
        try? magasin.base.oublier("labo script")
        withAnimation(.snappy) { (acces, script, etat) = (nil, nil, .repos) }
    }

    func lancer() {
        guard !occupe else { return }
        withAnimation(.snappy) { (etat, ligne, part, question) = (.script, "", nil, nil) }
        annule = false
        tache = Task {
            await telecharger()
            guard !annule else { withAnimation(.snappy) { etat = .repos }; return }
            let s = script ?? .integre
            var mode = liaison.lecture
            withAnimation(.snappy) { (script, etat) = (s, .marche) }
            UIApplication.shared.isIdleTimerDisabled = true
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            let m = MoteurJS(), debut = Date()
            moteur = m
            defer { moteur = nil }
            var issue: MoteurJS.Issue?
            let lien = await liaison.preter { b in
                guard !self.annule else { return }
                mode = self.liaison.lecture
                issue = await m.executer(s.code, HoteLabo(b, mode), .init(
                    afficher: { [weak self] t in withAnimation(.snappy) { self?.ligne = t } },
                    avancer: { [weak self] p in self?.part = min(max(p, 0), 1) },
                    demander: { [weak self] q in await self?.demander(q) ?? false }))
            }
            repondre(false)
            guard let issue else {
                withAnimation(.snappy) { etat = annule ? .repos : .rate(Self.raison(lien)) }
                return
            }
            guard !issue.notes.isEmpty else { withAnimation(.snappy) { etat = annule ? .repos : .rate(issue.erreur ?? "Rien n’a été lu") }; return }
            var r = ResultatLabo(date: debut, script: s, app: ReglagesVue.version, lecture: mode)
            (r.notes, r.erreur, r.duree) = (issue.notes, issue.erreur, Date().timeIntervalSince(debut).rounded())
            try? magasin.base.ecrire("labo resultat", r)
            withAnimation(.snappy) { (resultat, etat) = (r, .repos) }
        }
    }

    func arreter() {
        guard etat == .script || etat == .marche else { return }
        annule = true
        repondre(false)
        moteur?.arreter()
        liaison.reprendre()
        if etat == .script { tache?.cancel() }
    }

    private static func raison(_ i: Liaison.Issue) -> String {
        switch i {
        case .horsDePortee: "Boîtier hors de portée"
        case .boitierMuet, .fait: "Le boîtier ne répond pas"
        case .mouvement: "À l’arrêt seulement"
        case .occupe: "Une autre lecture est en cours"
        }
    }

    private func telecharger() async {
        guard !magasin.demo, magasin.options.script == nil, let acces else { return }
        // Sans réseau au fond du garage, le dernier script connu sert encore.
        guard let (d, r) = try? await Self.reseau.data(for: acces.requete("GET", "script")), (r as? HTTPURLResponse)?.statusCode == 200,
              let s = try? JSONDecoder().decode(ScriptLabo.self, from: d), !s.code.isEmpty else { return }
        script = s
        try? magasin.base.ecrire("labo script", s)
    }

    /// Seulement quand on appuie.
    func envoyer() {
        guard !occupe, let r = resultat, let acces else { return }
        withAnimation(.snappy) { etat = .envoi }
        Task {
            if magasin.demo { try? await Task.sleep(for: .seconds(1)) } else {
                guard let d = try? r.json(), let (_, rep) = try? await Self.reseau.data(for: acces.requete("POST", "resultats", d)), let code = (rep as? HTTPURLResponse)?.statusCode else {
                    withAnimation(.snappy) { etat = .rate("Pas de réseau") }
                    return
                }
                guard code == 201 else { withAnimation(.snappy) { etat = .rate(code == 401 ? "Clé refusée" : "Refusé par le labo (\(code))") }; return }
            }
            try? magasin.base.ecrire("labo envoye", r.id)
            withAnimation(.snappy) { etat = .envoye }
        }
    }

    /// Ni témoin, ni cache sur le disque.
    private static let reseau = URLSession(configuration: .ephemeral)

    private func demander(_ q: String) async -> Bool {
        reponse?.resume(returning: false)
        withAnimation(.snappy) { (question, part) = (String(q.prefix(80)), nil) }
        return await withCheckedContinuation { reponse = $0 }
    }

    func repondre(_ oui: Bool) {
        guard let k = reponse else { return }
        reponse = nil
        withAnimation(.snappy) { question = nil }
        k.resume(returning: oui)
    }
}

struct LaboVue: View {
    @Environment(Labo.self) private var labo
    @Environment(Liaison.self) private var liaison
    @State private var fichier: Fichier?
    @State private var oublier = false
    @State private var erreur = false

    var body: some View {
        ScrollView {
            VStack(spacing: F.s) {
                scene
                if let r = labo.resultat, !labo.occupe || labo.etat == .envoi { carte(r) }
                if labo.acces != nil, !labo.occupe {
                    Button("Oublier le labo", role: .destructive) { oublier = true }.font(.body.weight(.semibold)).foregroundStyle(Color(Affichage12V.urgent.encre)).frame(minHeight: F.xl)
                }
            }
            .foregroundStyle(Color(Palette.texte))
            .padding(F.s)
        }
        .ecran("Labo")
        .toolbar { Button("Exporter", systemImage: "square.and.arrow.up") { fichier = (try? labo.resultat?.json()).flatMap { $0 }.map { Fichier(data: $0, type: .json) } }.disabled(labo.resultat == nil) }
        .sensoryFeedback(.success, trigger: labo.etat == .envoye)
        .sensoryFeedback(.warning, trigger: labo.question)
        .confirmationDialog("Oublier le labo ?", isPresented: $oublier, titleVisibility: .visible) { Button("Oublier", role: .destructive) { labo.oublier() } }
        .fileExporter(isPresented: Binding(get: { fichier != nil }, set: { if !$0 { fichier = nil } }), document: fichier, contentType: .json, defaultFilename: "Volta relevés labo") { if case .failure = $0 { erreur = true } }
        .alert("Fichier non enregistré.", isPresented: $erreur) { Button("OK") {} }
        .onDisappear { labo.arreter() }
    }

    private var scene: some View {
        VStack(spacing: F.m) {
            Image(systemName: icone).font(.system(size: 55, weight: .bold)).foregroundStyle(Color(Palette.marque)).contentTransition(.symbolEffect(.replace))
                .symbolEffect(.pulse, isActive: labo.occupe && labo.question == nil).frame(height: F.xxl).accessibilityHidden(true)
            Text(titre).font(.large(.title2)).multilineTextAlignment(.center).contentTransition(.opacity).accessibilityIdentifier("laboTitre")
            if let p = labo.part, labo.question == nil, labo.etat == .marche {
                Avancee(part: p)
            }
            boutons
        }
        .frame(maxWidth: .infinity)
        .carte(F.m)
    }

    private var icone: String {
        if labo.question != nil { return "hand.point.up.left.fill" }
        switch labo.etat {
        case .script: return "icloud.and.arrow.down.fill"
        case .marche: return "waveform"
        case .envoi: return "icloud.and.arrow.up.fill"
        case .envoye: return "checkmark.icloud.fill"
        case .rate: return "exclamationmark.triangle.fill"
        case .repos: return labo.resultat == nil ? "flask.fill" : "checkmark.circle.fill"
        }
    }

    private var titre: String {
        if let q = labo.question { return q }
        switch labo.etat {
        case .rate(let t): return t
        case .marche: return labo.ligne.isEmpty ? liaison.etat == .lecture ? labo.script?.nom ?? "Lecture" : "Connexion" : labo.ligne
        case .script: return "Script"
        case .envoi: return "Envoi"
        case .envoye: return "Envoyé"
        case .repos: return labo.resultat == nil ? "Voiture à l’arrêt" : "Terminé"
        }
    }

    @ViewBuilder private var boutons: some View {
        if labo.question != nil {
            HStack(spacing: F.s) {
                Button("C’est fait") { labo.repondre(true) }.buttonStyle(BoutonPlein())
                Button("Passer") { labo.repondre(false) }.buttonStyle(BoutonDoux())
            }
            Button("Arrêter", role: .destructive) { labo.arreter() }.font(.body.weight(.semibold)).foregroundStyle(Color(Affichage12V.urgent.encre)).frame(minHeight: F.xl)
        } else if labo.etat == .marche || labo.etat == .script {
            Button("Arrêter") { labo.arreter() }.buttonStyle(BoutonDoux())
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let non = liaison.empechement(ecoutePermise: true)
                VStack(spacing: F.s) {
                    if let non, !labo.occupe { Raison(non) }
                    Button("Lancer") { labo.lancer() }.buttonStyle(BoutonPlein()).disabled(labo.occupe || non != nil)
                }
            }
        }
    }

    private func carte(_ r: ResultatLabo) -> some View {
        VStack(alignment: .leading, spacing: F.s) {
            HStack(spacing: F.s) {
                Pictogramme(nom: "doc.text.fill", couleur: Palette.marque)
                VStack(alignment: .leading, spacing: 0) {
                    Text(r.script).fontWeight(.semibold)
                    Text("\(r.date.formatted(.dateTime.day().month(.abbreviated).hour().minute())) · \(Textes.compte(r.notes.count, "mesure"))").font(.footnote).foregroundStyle(Color(Palette.texteDoux))
                }
                Spacer(minLength: 0)
            }
            if let e = r.erreur { Label(e, systemImage: "exclamationmark.triangle.fill").font(.footnote.weight(.semibold)).foregroundStyle(Color(Palette.texteDoux)) }
            if labo.acces != nil, labo.etat != .envoye { Button("Envoyer") { labo.envoyer() }.buttonStyle(BoutonPlein()).disabled(labo.occupe) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .carte(17)
    }
}
