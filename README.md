# Volta 208

App iPhone qui lit les deux batteries d'une Peugeot e-208 électrique par Bluetooth, et prévient quand la batterie 12 V faiblit. Tout reste sur l'iPhone.

**Testée avec le simulateur, pas encore avec la voiture.**

<p>
<img src="https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/captures/accueil-sombre.png" width="200" alt="Accueil : la voiture, sa 12 V et sa grosse batterie">
<img src="https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/captures/detail12V-sombre.png" width="200" alt="Détail de la 12 V : courbe et tendance">
<img src="https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/captures/detailPack-sombre.png" width="200" alt="Détail de la grosse batterie : santé et garantie">
<img src="https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/captures/direct-sombre.png" width="200" alt="Direct : puissance en kilowatts">
</p>

## Installer

- **AltStore ou KSign** : ajoute la source `https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/source-beta.json`
- **Fichier** : télécharge [Volta208.ipa](https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/Volta208.ipa), toujours la dernière version, et signe-la. L'IPA publiée n'est jamais signée. Les anciennes sont dans les [releases](https://github.com/ElProfessorFRidg/odb/releases).

Le [guide](docs/GUIDE.md) tient sur une page : installation, premier relevé, dépannage.

## Limites du Vgate iCar Pro

Le boîtier s'endort après 30 minutes et son réveil automatique n'est pas garanti sur une voiture électrique. Avec lui, l'app fait des relevés quand tu es près de la voiture, pas une surveillance permanente. Un rappel chaque semaine t'évite d'oublier.

## Sécurité

L'app ne fait que lire. Une liste blanche refuse toute commande non prévue, et un test essaie les 256 services et les 65 536 identifiants pour le prouver. Rien ne quitte l'iPhone, sauf un export que tu lances.

## Pour développer

`Coeur/` contient les calculs et le protocole, testés sur Linux avec `swift test --package-path Coeur`. `App/` contient l'interface SwiftUI, compilée par GitHub Actions. [Publier une version](docs/PUBLICATION.md).

## Crédits

Formules de lecture : EscoEvObdScanner, par Esa Pelttari, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
