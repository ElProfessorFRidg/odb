# Guide : installer l'app et faire le premier relevé

Il te faut ton iPhone, le Vgate iCar Pro et la voiture. Compte 10 minutes.

## 1. Installer

**Avec KSign.** Télécharge [`Volta208.ipa`](https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/Volta208.ipa) (toujours la dernière version), ouvre-la dans KSign, signe-la avec ton certificat, installe-la. Garde l'identifiant `com.elprofessorfridg.volta208` : s'il change, l'app s'installe en double et l'historique semble perdu.

**Avec AltStore, ou les sources de KSign.** Dans Sources, ajoute cette adresse, puis installe Volta 208 :

```
https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/source-beta.json
```

Plus rapide : copie ce lien dans Safari, il ouvre AltStore avec la source déjà remplie.

```
altstore://source?url=https://raw.githubusercontent.com/ElProfessorFRidg/odb/altstore-source/source-beta.json
```

Pour une mise à jour, installe la nouvelle version par-dessus l'ancienne. Ne supprime jamais l'app avant : l'historique partirait avec.

## 2. Brancher le boîtier

1. Gare la voiture et coupe le contact.
2. Branche le Vgate sur la prise diagnostic, sous le tableau de bord côté conducteur.
3. Ne l'associe pas dans les réglages Bluetooth de l'iPhone : c'est l'app qui s'en charge.
4. Ferme Car Scanner ou toute autre app qui utilise le boîtier. Il ne parle qu'à une app à la fois.

## 3. Premier relevé

1. Ouvre Volta 208 et touche **Connecter mon boîtier**.
2. Accepte le Bluetooth, puis choisis `IOS-Vlink`. Ce choix se fait une seule fois.
3. Choisis comment lire la voiture. Avant, l'app ne lui demande rien. Lis d'abord [ce qu'il faut savoir](#avant-de-rouler-avec-le-boîtier-branché).
4. Mets le contact (READY) pour lire aussi la grosse batterie. Le relevé part seul et dure quelques secondes.
5. Accepte les notifications : c'est par là qu'arrivent les alertes.
6. Si l'app demande « Éteinte depuis 2 h ? », réponds franchement. Seule une tension au repos dit quelque chose de la batterie.

L'état du boîtier est le même sur tous les écrans. **En veille** veut dire que l'app l'a libéré après le relevé : il se reconnecte seul, ou dès que tu touches le bouton rond. Pour en changer : Réglages, touche le boîtier.

Le meilleur moment pour juger la 12 V est le matin, avant d'ouvrir la voiture. Il faut 14 jours de relevés pour que la tendance apparaisse.

## 4. Activer les trajets

1. Réglages, **Trajets**, active **Trajets automatiques**.
2. À la question d'iOS, choisis « Autoriser lorsque l'app est active », puis « Toujours autoriser ». Sans « Toujours », un trajet ne démarre pas iPhone verrouillé.
3. Accepte l'activité physique : elle écarte le vélo, la marche et le train.

Ensuite, rien à faire. Après un redémarrage, déverrouille l'iPhone une fois. Ne ferme pas l'app en la balayant vers le haut : iOS peut alors cesser de la réveiller.

La page d'un trajet se parcourt au doigt : le point suit la route sur la carte. Chaque freinage fort y est marqué. Le % récupéré, c'est la part de l'énergie utilisée que la voiture a remise dans la batterie.

## 5. CarPlay et Raccourcis

Pour aider l'app à voir le départ : Raccourcis, **Automatisation**, **+**, **CarPlay**, **Se connecte**, **Exécuter immédiatement**, puis l'action **Démarrer un trajet**. Le trajet s'arrête seul.

Cette action fait aussi apparaître l'activité en direct. Quand l'app démarre le trajet sans elle, iPhone verrouillé, iOS interdit d'en ouvrir une : le trajet s'enregistre quand même.

Les trois valeurs affichées se choisissent dans Réglages, Trajets. Pour le widget dans CarPlay, il faut iOS 26 : sur l'iPhone, Réglages, Général, CarPlay, ta voiture, Widgets.

Si l'app ne s'installe pas ou se ferme à l'ouverture, signe plutôt `Volta208-sans-widget.ipa` : l'historique reste.

## Avant de rouler avec le boîtier branché

Sur des e-208 et des voitures jumelles, des propriétaires ont vu un boîtier OBD allumer des voyants ou redémarrer les écrans, parfois en roulant. Les cas connus touchent surtout les voitures de 2024 et après. L'ABS est le calculateur le plus souvent cité. Rien ne prouve que la tienne soit à l'abri.

1. Fais les premiers essais garée, et dans cet ordre : **Écoute seule**, puis **Sans l'ABS**, puis **Avec l'ABS**. Le choix est en bas de **En direct** et dans Réglages, **Mode de lecture**. En roulant, l'app n'accepte que de devenir plus discrète.
2. Au premier voyant inhabituel, arrête-toi dès que possible, puis retire le boîtier.
3. Retire-le aussi quand la voiture reste garée longtemps.

Les trajets marchent sans boîtier, avec le GPS seul.

## Relevé complet, pour comprendre les codes

Voiture arrêtée, contact mis : Réglages, **Relevé complet**.

1. Touche **Prête** et attends la fin du tour, environ 30 secondes.
2. Change une seule chose (frein, feux, chauffage…), puis touche la case du même nom.
3. Ouvre un relevé pour voir ce qui a bougé depuis « Prête ».
4. Exporte le fichier pour le faire analyser. Ne le publie pas : il décrit ta voiture.

## Labo

Pour le relier, une seule fois : dans Coolify, ouvre le service du labo, copie sa clé `SERVICE_PASSWORD_64_APP`, puis ouvre sur l'iPhone `https://ADRESSE-DU-LABO/#LA-CLÉ`. Sans labo relié, **Lancer** marche aussi, et le résultat s'exporte en fichier.

Voiture à l'arrêt, contact mis : Réglages, **Labo**, **Lancer**. L'app écoute tout ce que la voiture diffuse, lit les codes permis, puis demande une action (frein, feux, volant…) et recommence. Compte 12 minutes. Touche **Passer** pour sauter une étape.

À la fin, **Envoyer** dépose le résultat sur ton serveur. Rien ne part avant. Sans réseau, le résultat attend sur l'iPhone.

## Si ça coince

| L'app affiche | À faire |
| --- | --- |
| Rebranche le boîtier | Il dort. Débranche-le, rebranche-le, touche Réessayer. |
| Approche-toi, ou rebranche le boîtier | L'iPhone ne le voit pas. Il dort peut-être : débranche-le, rebranche-le, touche Réessayer. |
| Mets le contact | La voiture ne répond pas quand elle dort. Mets READY, puis Réessayer. |
| Cette voiture ne diffuse rien ici | L'écoute seule n'y marche pas. Essaie **Sans l'ABS**, garée. |
| Ce boîtier refuse l'écoute seule | Il ne sait pas se taire. Choisis **Sans l'ABS**, garée. |
| À l'arrêt seulement | Au-dessus de 3 km/h, l'app refuse les relevés complets et le labo. |
| Trajets non enregistrés | L'iPhone est sans doute plein. Libère de la place : le trajet en cours reprend seul. |
| Bluetooth refusé | Touche Autoriser, active Bluetooth pour Volta 208. |
| Position refusée | Touche Autoriser, puis Position, Toujours. |
| Début manqué | iOS a réveillé l'app trop tard. Le trajet commence au premier point sûr. |
| Aucun relevé automatique | Ouvre l'app une fois. Après une fermeture en la balayant vers le haut, ou un Bluetooth coupé, iOS ne la réveille plus tant que tu ne l'as pas rouverte. |

**Si un écran de la voiture se comporte bizarrement, débrancher le boîtier.** L'app ne fait que lire et ne touche à aucun réglage de la voiture. Ne la consulte pas en conduisant.

Un problème de connexion ? Réglages, Diagnostic, puis le bouton de partage. Ce journal ne contient ni numéro de série ni position.
