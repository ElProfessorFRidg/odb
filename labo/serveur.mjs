// Le labo de Volta 208 : donne le script à l'iPhone, garde ce qu'il renvoie.
// Deux clés. CLE_APP lit le script et dépose un résultat. CLE_EDITION change le script et lit les résultats.
import { createServer } from 'node:http';
import { createHash, timingSafeEqual } from 'node:crypto';
import { mkdir, readFile, readdir, rename, unlink, writeFile } from 'node:fs/promises';
import { join } from 'node:path';

const MAX_SCRIPT = 200_000, MAX_RESULTAT = 8_000_000, MAX_FICHIERS = 400;

const page = [
  '<!doctype html><html lang="fr"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">',
  '<meta name="robots" content="noindex"><meta name="referrer" content="no-referrer"><title>Labo Volta 208</title>',
  '<style>html{color-scheme:dark}body{margin:0;min-height:100vh;display:grid;place-content:center;justify-items:center;gap:34px;background:#120D0A;color:#FFF3EA;font:600 21px ui-rounded,system-ui,sans-serif}',
  'h1{font-size:34px;margin:0}a{display:grid;place-items:center;min-height:55px;padding:0 34px;border-radius:55px;background:#FF7A1A;color:#1C0E04;text-decoration:none}</style>',
  '<h1>Labo Volta 208</h1><a id="lien" hidden>Ouvrir dans l’app</a><p id="vide" hidden>Lien incomplet</p>',
  // La clé reste après le #, que le navigateur n'envoie jamais au serveur.
  '<script>const c=location.hash.slice(1);if(/^[\\w-]{32,}$/.test(c)){lien.href="volta208://labo?hote="+encodeURIComponent(location.host)+"&cle="+c;lien.hidden=false}else vide.hidden=false</script></html>',
].join('\n');

const empreinte = (t) => createHash('sha256').update(t).digest();

export async function demarrer({ dossier, cleApp, cleEdition, port }) {
  for (const c of [cleApp, cleEdition]) if (!c || c.length < 32) throw new Error('Clé absente ou trop courte');
  if (cleApp === cleEdition) throw new Error('Les deux clés sont identiques');
  const resultats = join(dossier, 'resultats'), anciens = join(dossier, 'scripts'), fiche = join(dossier, 'script.json');
  await mkdir(resultats, { recursive: true });
  await mkdir(anciens, { recursive: true });

  const droits = (r) => {
    const c = empreinte((r.headers.authorization ?? '').replace(/^Bearer /, ''));
    return { app: timingSafeEqual(c, empreinte(cleApp)), edition: timingSafeEqual(c, empreinte(cleEdition)) };
  };
  const ecrire = async (f, t) => { await writeFile(f + '.tmp', t); await rename(f + '.tmp', f); };
  const actuel = async () => JSON.parse(await readFile(fiche, 'utf8').catch(() => '{"version":0,"nom":"","code":""}'));
  const corps = async (r, max) => {
    const l = [];
    let n = 0;
    for await (const m of r) { n += m.length; if (n > max) throw Object.assign(new Error('Trop gros'), { statut: 413 }); l.push(m); }
    return Buffer.concat(l).toString('utf8');
  };

  const serveur = createServer(async (r, s) => {
    const rendre = (statut, o) => { s.writeHead(statut, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' }); s.end(JSON.stringify(o)); };
    try {
      const u = new URL(r.url, 'http://labo'), quoi = r.method + ' ' + u.pathname;
      if (quoi === 'GET /sante') return rendre(200, { ok: true });
      if (quoi === 'GET /') {
        s.writeHead(200, { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store', 'x-frame-options': 'DENY' });
        return s.end(page);
      }
      const { app, edition } = droits(r);
      if (!app && !edition) return rendre(401, { erreur: 'Clé refusée' });
      if (quoi === 'GET /script') return rendre(200, await actuel());
      if (quoi === 'POST /resultats') {
        const t = await corps(r, MAX_RESULTAT);
        let o;
        try { o = JSON.parse(t); } catch { return rendre(400, { erreur: 'Illisible' }); }
        if (!o || typeof o !== 'object' || !/^[0-9A-Fa-f-]{36}$/.test(o.id ?? '')) return rendre(400, { erreur: 'Sans identifiant' });
        const f = o.id.toLowerCase() + '.json', deja = await readdir(resultats);
        // Renvoyer le même après une coupure ne le double pas.
        if (!deja.includes(f) && deja.length >= MAX_FICHIERS) return rendre(507, { erreur: 'Plein' });
        await ecrire(join(resultats, f), t);
        return rendre(201, { id: o.id });
      }
      if (!edition) return rendre(403, { erreur: 'Réservé à l’édition' });
      if (quoi === 'PUT /script') {
        const code = await corps(r, MAX_SCRIPT), avant = await actuel();
        if (!code.trim()) return rendre(400, { erreur: 'Vide' });
        const o = { version: avant.version + 1, nom: u.searchParams.get('nom') || 'Script', date: new Date().toISOString(), code };
        await writeFile(join(anciens, String(o.version).padStart(5, '0') + '.json'), JSON.stringify(o));
        await ecrire(fiche, JSON.stringify(o));
        return rendre(200, { version: o.version });
      }
      if (quoi === 'GET /resultats') {
        const l = [];
        for (const f of (await readdir(resultats)).filter((f) => f.endsWith('.json'))) {
          const t = await readFile(join(resultats, f), 'utf8'), o = JSON.parse(t);
          l.push({ id: o.id, date: o.date, script: o.script, version: o.version, erreur: o.erreur, octets: t.length });
        }
        return rendre(200, l.sort((a, b) => String(b.date).localeCompare(String(a.date))));
      }
      // Un iPhone écrit les identifiants en majuscules.
      const id = /^\/resultats\/([0-9a-f-]{36})$/i.exec(u.pathname)?.[1].toLowerCase();
      if (id) {
        const f = join(resultats, id + '.json');
        if (r.method === 'DELETE') { await unlink(f).catch(() => {}); return rendre(200, { ok: true }); }
        const t = await readFile(f, 'utf8').catch(() => null);
        if (r.method === 'GET' && t) return rendre(200, JSON.parse(t));
      }
      return rendre(404, { erreur: 'Inconnu' });
    } catch (e) {
      // Ni la clé ni le contenu n'entrent dans le journal.
      if (!e.statut) console.error(r.method, e.code ?? e.name);
      if (!s.headersSent) rendre(e.statut ?? 500, { erreur: e.statut ? e.message : 'Panne' });
    }
  });
  await new Promise((ok) => serveur.listen(port, ok));
  return serveur;
}

if (process.env.LABO_PORT) {
  await demarrer({ dossier: process.env.LABO_DOSSIER, cleApp: process.env.CLE_APP, cleEdition: process.env.CLE_EDITION, port: Number(process.env.LABO_PORT) });
  console.log('Labo prêt');
}
