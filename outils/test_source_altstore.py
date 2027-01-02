import json
import plistlib
import tempfile
import unittest
import zipfile
from pathlib import Path

import source_altstore as s


WIDGET = "Payload/Volta208.app/PlugIns/VoltaWidgets.appex/"


def ipa(dossier, signee=False, widget_signe=False, version="1.2.3", bundle=s.BUNDLE_ID):
    f = Path(dossier) / "a.ipa"
    with zipfile.ZipFile(f, "w") as z:
        z.writestr("Payload/Volta208.app/Info.plist", plistlib.dumps({
            "CFBundleShortVersionString": version, "CFBundleVersion": "7", "CFBundleIdentifier": bundle,
            "MinimumOSVersion": "17.0", "NSBluetoothAlwaysUsageDescription": "Lire le boîtier"}))
        if signee:
            z.writestr("Payload/Volta208.app/embedded.mobileprovision", "profil")
        z.writestr(WIDGET + "Info.plist", plistlib.dumps({"CFBundleIdentifier": bundle + ".widgets"}))
        if widget_signe:
            z.writestr(WIDGET + "_CodeSignature/CodeResources", "x")
    return f


def release(tag, build, taille=10):
    return {"tag_name": tag, "draft": False, "published_at": "2027-01-01T00:00:00Z", "body": "- Test", "assets": [
        {"name": "Volta208.ipa", "size": taille, "browser_download_url": f"https://exemple.invalid/{tag}.ipa"},
        {"name": "infos.json", "size": 1, "browser_download_url": str(build)}]}


def lire(a):
    return {"version": "1.0.0", "buildVersion": a["browser_download_url"], "size": 10, "minOSVersion": "17.0",
            "privacy": {"NSBluetoothAlwaysUsageDescription": "x"}}


class TestSource(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.d = Path(t.name)

    def controle(self, tag="v1.2.3", **kw):
        f = ipa(self.d, **kw)
        (self.d / "i.json").write_text(json.dumps(s.infos(f)))
        s.verifier(tag, f, self.d / "i.json")

    def test_ipa_conforme(self):
        self.controle()
        self.controle("v1.2.3-beta.4")

    def test_ipa_refusee(self):
        for kw in ({"signee": True}, {"widget_signe": True}, {"version": "1.2.4"}, {"bundle": "com.autre"}):
            with self.subTest(kw), self.assertRaises(SystemExit):
                self.controle(**kw)

    def test_chaque_publication_monte_de_numero(self):
        publiees = [{"tag_name": t} for t in ("v0.1.9-beta.1", "v0.1.10-beta.1", "v0.1.0", "essai")]
        for tag in ("v0.1.11-beta.1", "v0.1.11", "v0.2.0"):
            s.neuve(tag, publiees)
        s.neuve("v0.1.0-beta.1", [])
        for tag in ("v0.1.10-beta.2", "v0.1.10", "v0.1.9", "v0.0.99"):
            with self.subTest(tag), self.assertRaises(SystemExit):
                s.neuve(tag, publiees)

    def test_derniere_ipa_copiee(self):
        f = ipa(self.d)
        v = s.infos(f)
        source = self.d / "s.json"
        for change, refuse in (({}, False), ({"buildVersion": "8"}, True), ({"size": 1}, True)):
            source.write_text(json.dumps({"apps": [{"versions": [
                {**v, "downloadURL": f.as_uri(), **change}]}]}))
            with self.subTest(change):
                if refuse:
                    with self.assertRaises(SystemExit):
                        s.derniere(source, self.d / "c.ipa")
                    self.assertFalse((self.d / "c.ipa").exists())
                else:
                    s.derniere(source, self.d / "c.ipa")
                    self.assertEqual((self.d / "c.ipa").read_bytes(), f.read_bytes())
        signee = ipa(self.d, signee=True)
        source.write_text(json.dumps({"apps": [{"versions": [{**s.infos(signee), "downloadURL": signee.as_uri()}]}]}))
        with self.assertRaises(SystemExit):
            s.derniere(source, self.d / "c.ipa")

    def test_ipa_de_secours_sans_widget(self):
        f = ipa(self.d)
        s.sans_widget(f, self.d / "b.ipa")
        with zipfile.ZipFile(f) as a, zipfile.ZipFile(self.d / "b.ipa") as b:
            self.assertEqual([n for n in a.namelist() if "PlugIns" not in n], b.namelist())
            self.assertTrue(b.namelist())
            self.assertEqual(a.read("Payload/Volta208.app/Info.plist"), b.read("Payload/Volta208.app/Info.plist"))

    def test_beta_seule_ne_touche_pas_la_source_stable(self):
        self.assertEqual(s.ecrire([release("v1.0.0-beta.1", 3)], self.d, lire), ["source-beta.json"])
        self.assertFalse((self.d / "source.json").exists())

    def test_plus_recente_en_premier(self):
        s.ecrire([release("v1.0.0", 9), release("v1.0.0-beta.2", 10), release("v0.9.0", 8)], self.d, lire)
        lues = {n: [v["buildVersion"] for v in json.loads((self.d / n).read_text())["apps"][0]["versions"]]
                for n in ("source.json", "source-beta.json")}
        self.assertEqual(lues, {"source.json": ["9", "8"], "source-beta.json": ["10", "9", "8"]})

    def test_taille_differente_refusee(self):
        with self.assertRaises(SystemExit):
            s.ecrire([release("v1.0.0", 3, taille=11)], self.d, lire)

    def test_notes(self):
        t = "# Nouveautés\n\n## 1.0.0\n\n- Un\n\n## 1.0.0-beta.1\n\n- Deux\n"
        self.assertEqual(s.notes("v1.0.0", t), "- Un")
        self.assertEqual(s.notes("v1.0.0-beta.1", t), "- Deux")
        with self.assertRaises(SystemExit):
            s.notes("v2.0.0", t)


if __name__ == "__main__":
    unittest.main()
