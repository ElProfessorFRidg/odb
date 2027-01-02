import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { randomUUID } from 'node:crypto';
import { demarrer } from './serveur.mjs';

const app = 'a'.repeat(40), edition = 'e'.repeat(40);
let dossier, serveur, base;
before(async () => {
  dossier = await mkdtemp(join(tmpdir(), 'labo-'));
  serveur = await demarrer({ dossier, cleApp: app, cleEdition: edition, port: 0 });
  base = 'http://127.0.0.1:' + serveur.address().port;
});
after(async () => { serveur.close(); await rm(dossier, { recursive: true }); });
const aller = async (methode, chemin, cle, corps) => {
  const r = await fetch(base + chemin, { method: methode, headers: cle ? { authorization: 'Bearer ' + cle } : {}, body: corps });
  return [r.status, await r.json().catch(() => null)];
};

test('sans la bonne clé, rien', async () => {
  for (const c of [null, 'faux', app + 'x']) {
    for (const [m, p] of [['GET', '/script'], ['PUT', '/script'], ['POST', '/resultats'], ['GET', '/resultats']]) assert.equal((await aller(m, p, c, m === 'GET' ? undefined : '{}'))[0], 401);
  }
  assert.deepEqual(await aller('GET', '/sante'), [200, { ok: true }]);
});

test('la clé de l’iPhone ne change pas le script et ne relit rien', async () => {
  assert.equal((await aller('PUT', '/script', app, 'x'))[0], 403);
  assert.equal((await aller('GET', '/resultats', app))[0], 403);
  assert.equal((await aller('GET', '/resultats/' + randomUUID(), app))[0], 403);
});

test('un script publié arrive tel quel, et sa version monte', async () => {
  assert.equal((await aller('GET', '/script', app))[1].version, 0);
  const code = 'noter("é", `${1 + 1}`);\n';
  assert.deepEqual(await aller('PUT', '/script?nom=Essai', edition, code), [200, { version: 1 }]);
  const [, s] = await aller('GET', '/script', app);
  assert.equal(s.code, code); assert.equal(s.nom, 'Essai'); assert.equal(s.version, 1);
  assert.equal((await aller('PUT', '/script', edition, '  '))[0], 400);
});

test('un résultat déposé deux fois n’est gardé qu’une fois', async () => {
  const id = randomUUID(), o = JSON.stringify({ id, date: '2027-01-01T10:00:00Z', script: 'Essai', version: 1, notes: [1] });
  assert.equal((await aller('POST', '/resultats', app, o))[0], 201);
  assert.equal((await aller('POST', '/resultats', app, o))[0], 201);
  const [, l] = await aller('GET', '/resultats', edition);
  assert.equal(l.length, 1); assert.equal(l[0].id, id);
  assert.deepEqual((await aller('GET', '/resultats/' + id, edition))[1].notes, [1]);
  assert.equal((await aller('DELETE', '/resultats/' + id, edition))[0], 200);
  assert.equal((await aller('GET', '/resultats/' + id, edition))[0], 404);
});

test('un identifiant en majuscules, comme ceux de l’iPhone, se relit et s’efface', async () => {
  const id = randomUUID().toUpperCase();
  assert.equal((await aller('POST', '/resultats', app, JSON.stringify({ id, notes: [2] })))[0], 201);
  const [, l] = await aller('GET', '/resultats', edition);
  assert.deepEqual((await aller('GET', '/resultats/' + l[0].id, edition))[1].notes, [2]);
  assert.equal((await aller('DELETE', '/resultats/' + id, edition))[0], 200);
  assert.equal((await aller('GET', '/resultats/' + id.toLowerCase(), edition))[0], 404);
});

test('refuse l’illisible, le trop gros et les chemins tordus', async () => {
  assert.equal((await aller('POST', '/resultats', app, '{'))[0], 400);
  assert.equal((await aller('POST', '/resultats', app, '{"id":"../../script"}'))[0], 400);
  assert.equal((await aller('PUT', '/script', edition, 'x'.repeat(200_001)))[0], 413);
  assert.equal((await aller('GET', '/resultats/..%2f..%2fscript', edition))[0], 404);
});

test('deux clés différentes et assez longues, sinon rien ne démarre', async () => {
  await assert.rejects(demarrer({ dossier, cleApp: 'court', cleEdition: edition, port: 0 }));
  await assert.rejects(demarrer({ dossier, cleApp: app, cleEdition: app, port: 0 }));
});
