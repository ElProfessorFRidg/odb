"""La source AltStore de Volta 208, réécrite à partir des releases GitHub (docs/PUBLICATION.md).

  neuve <tag> <releases.json>         refuse un numéro déjà publié, ou plus bas qu'un autre
  infos <ipa>                         ce que contient l'IPA (version, build, Bundle ID, taille, autorisations)
  verifier <tag> <ipa> <infos>        refuse une IPA qui ne correspond pas au tag, ou déjà signée
  notes <tag>                         les nouveautés de cette version, lues dans NOUVEAUTES.md
  ecrire <releases.json> <dossier>    écrit source.json et source-beta.json
  controler <source.json>             télécharge les en-têtes de chaque IPA et compare les tailles
  derniere <source.json> <fichier>    télécharge l'IPA la plus récente de la source
  sans-widget <ipa> <fichier>         la même IPA sans son extension, pour une signature qui la refuse
"""
import json
import os
import plistlib
import re
import sys
import urllib.request
import zipfile
from pathlib import Path

BUNDLE_ID = "com.elprofessorfridg.volta208"
DEPOT = os.environ.get("GITHUB_REPOSITORY", "ElProfessorFRidg/odb")
BRUT = f"https://raw.githubusercontent.com/{DEPOT}/altstore-source"
TAG = re.compile(r"^v(\d+)\.(\d+)\.(\d+)(?:-beta\.(\d+))?$")
# Les écrans montrés dans la source, dans cet ordre. Les autres captures servent à vérifier l'interface.
VITRINE = ["accueil-sombre", "trajet-sombre", "trajets-sombre", "detail12V-sombre", "detailPack-sombre", "direct-sombre", "accueil-clair"]
RACINE = Path(__file__).resolve().parent.parent


def lire_tag(tag):
    """Le numéro inscrit dans l'IPA, sans le suffixe de bêta, et le canal."""
    m = TAG.match(tag)
    if not m:
        raise SystemExit(f"Tag refusé : {tag} (attendu v1.2.3 ou v1.2.3-beta.1)")
    return ".".join(m.group(1, 2, 3)), m.group(4) is not None


def neuve(tag, releases):
    """KSign ne compare que le numéro, pas le build : une bêta 0.1.0 après une autre bêta 0.1.0 passerait inaperçue."""
    def rang(t):
        return [int(n) for n in lire_tag(t)[0].split(".")]
    haut = max((r["tag_name"] for r in releases if TAG.match(r["tag_name"]) and not r.get("draft")), key=rang, default=None)
    if haut and rang(tag) <= rang(haut):
        raise SystemExit(f"{tag} refusé : {haut} est déjà publiée, prends un numéro plus haut")


def infos(ipa):
    with zipfile.ZipFile(ipa) as z:
        noms = z.namelist()
        plist = next(n for n in noms if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n))
        p = plistlib.loads(z.read(plist))
        # Ni l'app, ni son extension.
        signee = any("/_CodeSignature/" in n or n.endswith("/embedded.mobileprovision") for n in noms)
    return {
        "version": p["CFBundleShortVersionString"],
        "buildVersion": p["CFBundleVersion"],
        "bundleIdentifier": p["CFBundleIdentifier"],
        "minOSVersion": p["MinimumOSVersion"],
        "size": Path(ipa).stat().st_size,
        "privacy": {k: v for k, v in sorted(p.items()) if k.endswith("UsageDescription")},
        "signee": signee,
    }


def verifier(tag, ipa, fichier):
    version, _ = lire_tag(tag)
    vu = infos(ipa)
    if vu != json.loads(Path(fichier).read_text()):
        raise SystemExit("infos.json ne correspond pas à l'IPA")
    if vu["version"] != version:
        raise SystemExit(f"Version {vu['version']} dans l'IPA, {version} dans le tag")
    if vu["bundleIdentifier"] != BUNDLE_ID:
        raise SystemExit(f"Bundle ID inattendu : {vu['bundleIdentifier']}")
    if vu["signee"]:
        raise SystemExit("IPA déjà signée : elle contient un profil, elle n'est pas publiée")


def notes(tag, texte=None):
    texte = texte if texte is not None else (RACINE / "NOUVEAUTES.md").read_text()
    m = re.search(rf"^## {re.escape(tag.removeprefix('v'))}\s*\n(.*?)(?=^## |\Z)", texte, re.M | re.S)
    if not m or not m.group(1).strip():
        raise SystemExit(f"Ajoute les nouveautés de {tag} dans NOUVEAUTES.md")
    return m.group(1).strip()


def source(versions, beta, captures):
    recente = versions[0]
    return {
        "name": "Volta 208 (bêta)" if beta else "Volta 208",
        "identifier": BUNDLE_ID + (".source.beta" if beta else ".source"),
        "sourceURL": f"{BRUT}/{'source-beta' if beta else 'source'}.json",
        "iconURL": f"{BRUT}/icone.png",
        "website": f"https://github.com/{DEPOT}",
        "tintColor": "#FF7D1F",
        "apps": [{
            "name": "Volta 208",
            "bundleIdentifier": BUNDLE_ID,
            "developerName": "ElProfessorFRidg",
            "subtitle": "Batteries et trajets de ta e-208",
            "localizedDescription": "Lit la batterie 12 V et la grosse batterie d'une Peugeot e-208 en Bluetooth, "
                                    "prévient quand la 12 V faiblit, et tient seule le carnet des trajets. Tout reste sur l'iPhone.",
            "iconURL": f"{BRUT}/icone.png",
            "tintColor": "#FF7D1F",
            "category": "utilities",
            "screenshots": [f"{BRUT}/captures/{c}" for c in captures],
            "versions": [v["entree"] for v in versions],
            "appPermissions": {"entitlements": [], "privacy": recente["privacy"]},
        }],
        "news": [],
    }


def ecrire(releases, dossier, lire_infos):
    """La bêta contient aussi les versions stables, pour qu'un testeur reçoive la version finale."""
    dossier = Path(dossier)
    versions = []
    for r in releases:
        if r["draft"] or not TAG.match(r["tag_name"]):
            continue
        _, beta = lire_tag(r["tag_name"])
        fichiers = {a["name"]: a for a in r["assets"]}
        if not {"Volta208.ipa", "infos.json"} <= fichiers.keys():
            continue
        i = lire_infos(fichiers["infos.json"])
        ipa = fichiers["Volta208.ipa"]
        if ipa["size"] != i["size"]:
            raise SystemExit(f"{r['tag_name']} : taille publiée {ipa['size']}, taille lue {i['size']}")
        versions.append({"beta": beta, "privacy": i["privacy"], "entree": {
            "version": i["version"],
            "buildVersion": i["buildVersion"],
            "marketingVersion": r["tag_name"].removeprefix("v"),
            "date": r["published_at"],
            "localizedDescription": r["body"],
            "downloadURL": ipa["browser_download_url"],
            "size": i["size"],
            "minOSVersion": i["minOSVersion"],
        }})
    versions.sort(key=lambda v: int(v["entree"]["buildVersion"]), reverse=True)
    captures = [f"{n}.png" for n in VITRINE if (dossier / "captures" / f"{n}.png").exists()]
    ecrits = []
    for nom, beta, liste in (("source.json", False, [v for v in versions if not v["beta"]]),
                             ("source-beta.json", True, versions)):
        if liste:
            (dossier / nom).write_text(json.dumps(source(liste, beta, captures), ensure_ascii=False, indent=2) + "\n")
            ecrits.append(nom)
    return ecrits


def controler(fichier):
    for v in json.loads(Path(fichier).read_text())["apps"][0]["versions"]:
        with urllib.request.urlopen(urllib.request.Request(v["downloadURL"], method="HEAD"), timeout=30) as r:
            taille = int(r.headers["Content-Length"])
        if taille != v["size"]:
            raise SystemExit(f"{v['downloadURL']} : {taille} octets, {v['size']} annoncés")
        print(f"{v['marketingVersion']} (build {v['buildVersion']}) : lien et taille corrects")


def derniere(fichier, sortie):
    """La copie servie à une adresse fixe. Elle est recontrôlée : jamais d'IPA signée."""
    v = json.loads(Path(fichier).read_text())["apps"][0]["versions"][0]
    with urllib.request.urlopen(v["downloadURL"], timeout=60) as r:
        Path(sortie).write_bytes(r.read())
    vu = infos(sortie)
    if vu["signee"] or (vu["bundleIdentifier"], vu["version"], vu["buildVersion"], vu["size"]) != \
            (BUNDLE_ID, v["version"], v["buildVersion"], v["size"]):
        Path(sortie).unlink()
        raise SystemExit(f"{v['downloadURL']} ne correspond pas à la source, ou est signée")


def sans_widget(ipa, sortie):
    with zipfile.ZipFile(ipa) as a, zipfile.ZipFile(sortie, "w", zipfile.ZIP_DEFLATED) as b:
        for e in a.infolist():
            if not re.match(r"Payload/[^/]+\.app/PlugIns/", e.filename):
                b.writestr(e, a.read(e))


if __name__ == "__main__":
    action, *args = sys.argv[1:]
    if action == "neuve":
        neuve(args[0], json.loads(Path(args[1]).read_text()))
    elif action == "infos":
        print(json.dumps(infos(args[0]), ensure_ascii=False, indent=2))
    elif action == "verifier":
        verifier(*args)
    elif action == "notes":
        print(notes(args[0]))
    elif action == "ecrire":
        def telecharger(a):
            with urllib.request.urlopen(a["browser_download_url"], timeout=30) as r:
                return json.load(r)
        print(*ecrire(json.loads(Path(args[0]).read_text()), args[1], telecharger))
    elif action == "controler":
        controler(args[0])
    elif action == "derniere":
        derniere(*args)
    elif action == "sans-widget":
        sans_widget(*args)
    else:
        raise SystemExit(__doc__)
