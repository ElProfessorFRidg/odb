# Volta 208

App iPhone pour une Peugeot e-208 électrique. Elle lit les deux batteries par Bluetooth, prévient quand la 12 V faiblit, et tient seule le carnet des trajets. Tout reste sur l'iPhone.

**Testée avec le simulateur, pas encore avec la voiture.**

<p>
<img src="https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/captures/accueil-sombre.png" width="200" alt="Accueil : la voiture, sa 12 V et sa grosse batterie">
<img src="https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/captures/detail12V-sombre.png" width="200" alt="Détail de la 12 V : courbe et tendance">
<img src="https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/captures/detailPack-sombre.png" width="200" alt="Détail de la grosse batterie : santé et garantie">
<img src="https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/captures/trajet-sombre.png" width="200" alt="Un trajet inventé : carte et vitesse">
</p>

## Installer

- **AltStore ou KSign** : ajoute la source `https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/source-beta.json`
- **Fichier** : télécharge [Volta208.ipa](https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/Volta208.ipa), toujours la dernière version, et signe-la. L'IPA publiée n'est jamais signée. Si la signature refuse le widget, prends [Volta208-sans-widget.ipa](https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/Volta208-sans-widget.ipa) : même app, même historique. Les anciennes sont dans les [releases](https://github.com/ElProfessorFRidg/odb/releases).

Le [guide](docs/GUIDE.md) tient sur une page : installation, premier relevé, dépannage.

## Trajets

Le carnet est éteint tant que tu ne l'actives pas. Ensuite un trajet commence et finit seul, iPhone verrouillé, avec ou sans boîtier : carte, vitesses, temps à l'arrêt, dénivelé, et l'énergie si le boîtier répond. Sans lui, l'app affiche « – », jamais une estimation.

- Un trajet douteux (bus, train, début incertain) est marqué « Dans la e-208 ? ». Un passage sans GPS reste vide sur la carte, et sa distance n'est pas comptée.
- Le nom des communes vient d'une liste incluse dans l'app. Seul le fond de carte est demandé à Apple Plans.
- Avec le boîtier : kWh utilisés, part récupérée, kWh/100 km. Les freinages forts viennent du GPS.
- Pendant le trajet, une activité en direct montre trois valeurs au choix sur l'écran verrouillé, et un widget donne la charge. iOS 26 peut les afficher dans CarPlay.
- Deux actions Raccourcis, « Démarrer un trajet » et « Terminer le trajet ».
- L'export CSV ou GPX masque le départ et l'arrivée, sauf si tu décides l'inverse.

## Limites du Vgate iCar Pro

Le boîtier s'endort après 30 minutes et son réveil automatique n'est pas garanti sur une voiture électrique. Avec lui, l'app fait des relevés quand tu es près de la voiture, pas une surveillance permanente. Un rappel chaque semaine t'évite d'oublier.

## Sécurité

Avec un boîtier OBD branché, des propriétaires d'e-208 et de voitures jumelles ont vu des voyants s'allumer ou des écrans redémarrer, surtout sur les modèles de 2024 et après. Lis [ce qu'il faut faire avant de rouler](docs/GUIDE.md#avant-de-rouler-avec-le-boîtier-branché).

L'app ne fait que lire. Une liste blanche refuse toute commande non prévue, et un test essaie les 256 services et les 65 536 identifiants pour le prouver. Rien ne quitte l'iPhone, sauf un export que tu lances. La position ne sert qu'aux trajets et n'entre jamais dans le journal Bluetooth.

## Pour développer

`Coeur/` contient les calculs et le protocole, testés sur Linux avec `swift test --package-path Coeur`. `App/` contient l'interface SwiftUI, compilée par GitHub Actions. [Publier une version](docs/PUBLICATION.md).

## Crédits

Formules de lecture : EscoEvObdScanner, par Esa Pelttari, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

Noms des communes : [GeoNames](https://www.geonames.org), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). `outils/communes.py` refait la liste.
