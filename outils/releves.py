#!/usr/bin/env python3
"""Lit un fichier « Volta relevés » exporté par l'app et dit quels codes bougent, et avec quoi.

    python3 outils/releves.py fichier.json [autre.json ...]

Les relevés sont comparés deux à deux, puis chaque code est suivi d'un moment à l'autre.
Aucun vrai relevé ne doit entrer dans le dépôt : il est public.
"""
import json
import sys

FORMAT = "volta208-releves-complets"


def charger(chemins):
    releves = []
    for c in chemins:
        with open(c, encoding="utf-8") as f:
            d = json.load(f)
        if d.get("format") != FORMAT or d.get("version") != 1:
            raise SystemExit(f"{c} : ce n'est pas un export de relevés complets")
        releves += d["releves"]
    return sorted(releves, key=lambda r: r["date"])


def cle(l):
    return f'{l["calculateur"]} {l["identifiant"]}'


def texte(l):
    """La valeur lisible, sinon les octets."""
    if l.get("brut") is None:
        return f'({l.get("refus", "rien")})'
    if l.get("etat"):
        return l["etat"]
    if l.get("valeur") is not None:
        return f'{l["valeur"]:g} {l.get("unite", "")}'.strip()
    return l["brut"] if len(l["brut"]) <= 16 else l["brut"][:16] + "…"


def octets(a, b):
    """Les places, à partir de 1, des octets différents."""
    if len(a) != len(b):
        return "longueur"
    return ",".join(str(i // 2 + 1) for i in range(0, len(a), 2) if a[i:i + 2] != b[i:i + 2])


def differences(a, b):
    avant = {cle(l): l for l in a["lectures"] if l.get("brut") is not None}
    return [(avant[cle(l)], l) for l in b["lectures"] if l.get("brut") is not None and cle(l) in avant and avant[cle(l)]["brut"] != l["brut"]]


def stables(releves):
    """Les codes qui ne répondent jamais, et ceux qui ne bougent jamais."""
    vus = {}
    for r in releves:
        for l in r["lectures"]:
            vus.setdefault(cle(l), []).append(l)
    muets = sorted(k for k, l in vus.items() if all(x.get("brut") is None for x in l))
    fixes = sorted(k for k, l in vus.items() if len(l) > 1 and len({x.get("brut") for x in l}) == 1 and l[0].get("brut") is not None)
    return muets, fixes


def rapport(releves):
    lignes = [f'{r["date"]}  {r["moment"]} : {sum(l.get("brut") is not None for l in r["lectures"])}/{len(r["lectures"])} lus' for r in releves]
    for a, b in zip(releves, releves[1:]):
        d = differences(a, b)
        lignes += ["", f'## {a["moment"]} → {b["moment"]} : {len(d)} changement{"s" if len(d) > 1 else ""}']
        lignes += [f'{cle(y):14} {y["nom"]} : {texte(x)} → {texte(y)}  [octets {octets(x["brut"], y["brut"])}]' for x, y in d]
    muets, fixes = stables(releves)
    lignes += ["", f"## Jamais de réponse : {len(muets)}", " ".join(k.replace(" ", ":") for k in muets), "", f"## Toujours pareils : {len(fixes)}", " ".join(k.replace(" ", ":") for k in fixes)]
    return "\n".join(lignes)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    print(rapport(charger(sys.argv[1:])))
