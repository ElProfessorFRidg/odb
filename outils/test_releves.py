"""Relevés inventés, jamais ceux d'une vraie voiture."""
import json
import os
import tempfile
import unittest

import releves as R


def l(c, i, nom, brut, **plus):
    return {"calculateur": c, "identifiant": i, "nom": nom, "brut": brut, "ms": 50, **plus}


A = {"moment": "Prête", "date": "2026-01-01T10:00:00Z", "lectures": [
    l("VCU", "D403", "Frein", "00", etat="Relâché"), l("BMS", "D815", "Tension", "18E0", valeur=398, unite="V"), l("BMS", "D440", "Cellules", "0E74" * 20),
    {"calculateur": "VCU", "identifiant": "D8FF", "nom": "Haute pression", "refus": "refus 31", "ms": 40}]}
B = {"moment": "Frein appuyé", "date": "2026-01-01T10:02:00Z", "lectures": [
    l("VCU", "D403", "Frein", "01", etat="Appuyé"), l("BMS", "D815", "Tension", "18E0", valeur=398, unite="V"), l("BMS", "D440", "Cellules", "0E74" * 19 + "0E75"),
    {"calculateur": "VCU", "identifiant": "D8FF", "nom": "Haute pression", "refus": "refus 31", "ms": 40}]}


class Releves(unittest.TestCase):
    def test_differences(self):
        d = R.differences(A, B)
        self.assertEqual([R.cle(y) for _, y in d], ["VCU D403", "BMS D440"])
        self.assertEqual(R.octets(d[1][0]["brut"], d[1][1]["brut"]), "40")
        self.assertEqual(R.octets("00", "0001"), "longueur")

    def test_rapport(self):
        t = R.rapport([A, B])
        self.assertIn("Prête → Frein appuyé : 2 changements", t)
        self.assertIn("Frein : Relâché → Appuyé", t)
        self.assertIn("Jamais de réponse : 1\nVCU:D8FF", t)
        self.assertIn("Toujours pareils : 1\nBMS:D815", t)

    def test_fichier(self):
        with tempfile.TemporaryDirectory() as d:
            for nom, contenu in (("bon", {"format": R.FORMAT, "version": 1, "releves": [B, A]}), ("mauvais", {"format": "autre"})):
                with open(os.path.join(d, nom), "w", encoding="utf-8") as f:
                    json.dump(contenu, f)
            self.assertEqual([r["moment"] for r in R.charger([os.path.join(d, "bon")])], ["Prête", "Frein appuyé"])
            with self.assertRaises(SystemExit):
                R.charger([os.path.join(d, "mauvais")])


if __name__ == "__main__":
    unittest.main()
