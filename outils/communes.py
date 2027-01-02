#!/usr/bin/env python3
"""Refait App/Ressources/communes.txt : toutes les localités d'au moins 500 habitants de la France et de ses voisins.

pip download geonamescache --no-deps, puis : outils/communes.py geonamescache-*.whl
Données GeoNames, CC BY 4.0.
"""
import json
import pathlib
import sys
import zipfile

PAYS = {"FR", "MC", "AD", "CH", "LI", "LU", "BE", "NL", "DE", "AT", "IT", "ES", "GB"}


def lignes(villes):
    for v in villes:
        # Les quartiers et lieux-dits sans population connue brouilleraient les vraies communes.
        if v["countrycode"] in PAYS and v["population"] >= 200:
            yield f'{v["name"]}\t{round(v["latitude"] * 1000)}\t{round(v["longitude"] * 1000)}\t{v["population"]}'


if __name__ == "__main__":
    villes = json.loads(zipfile.ZipFile(sys.argv[1]).read("geonamescache/data/cities500.json")).values()
    sortie = pathlib.Path(__file__).parent.parent / "App/Ressources/communes.txt"
    sortie.write_text("\n".join(sorted(lignes(villes))) + "\n")
    print(sortie, sortie.stat().st_size, "octets")
