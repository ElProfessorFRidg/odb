# Labo

Un script JavaScript hébergé chez toi décide quoi lire dans la voiture. L'app le télécharge quand tu touches **Lancer**, et envoie le résultat quand tu touches **Envoyer**. On change le script sans refaire l'app.

La liste blanche n'est pas dans le script : elle est dans l'app, en Swift. Un script peut demander les codes documentés et écouter la voiture. Il ne peut ni écrire, ni effacer un défaut, ni essayer un code inconnu, ni lire l'historique, la position ou le réseau.

Il ne marche qu'à l'arrêt. L'app relit la vitesse toutes les 5 secondes au plus : au-dessus de 3 km/h, toutes les fonctions qui touchent au boîtier échouent avec « La voiture roule ».

## Installer

Dans Coolify : nouveau service, **Docker Compose**, puis colle ce qu'imprime `python3 labo/compose.py`. Coolify crée les deux clés.

- `CLE_APP` va dans l'iPhone : elle lit le script et dépose un résultat.
- `CLE_EDITION` change le script et lit les résultats.

Pour relier l'iPhone, ouvre dessus `https://TON-LABO/#CLE_APP`.

## Changer le script

```sh
curl -X PUT "https://TON-LABO/script?nom=Essai" -H "Authorization: Bearer $CLE_EDITION" --data-binary @script.js
curl "https://TON-LABO/resultats" -H "Authorization: Bearer $CLE_EDITION"
curl "https://TON-LABO/resultats/ID" -H "Authorization: Bearer $CLE_EDITION"
```

## Ce qu'un script peut faire

| Fonction | Rend |
| --- | --- |
| `codes` | La liste des codes permis : `id`, `nom`, `calculateur`, `unite` |
| `lecture` | `ecoute`, `traction` ou `freins` : le choix fait dans l'app |
| `await lire('BMS D410')` | `brut`, `valeur`, `unite`, `texte`, ou `null` sans réponse |
| `await ecouter('38D', 2)` | Les octets de cette trame pendant 2 secondes, de `000` à `5FF` |
| `await ecouterGroupe('380', '7F0', 2)` | Les trames de `380` à `38F`, par identifiant |
| `await toutEcouter(1.2)` | Tout ce que la voiture diffuse |
| `await reecouter(1.2)` | Pareil, mais seulement là où `toutEcouter` a entendu quelque chose : bien plus court |
| `await demander('Appuie sur le frein')` | `true` après « C'est fait », `false` après « Passer » |
| `await attendre(1)`, `temps()` | Une pause, les secondes depuis le début |
| `afficher('…')`, `avancer(0.5)` | Le titre et la barre à l'écran |
| `noter('nom', valeur)` | Ajoute au résultat |

Les six trames qui portent le numéro de série (`492`, `4B2`, `4D2`, `2B6`, `336`, `3B6`) sont refusées, et retirées de toute écoute de groupe.

Le script de départ est `Coeur/Sources/VoltaCoeur/Ressources/tout-capter.js`. Tests du serveur : `node --test labo/*.test.mjs`.
