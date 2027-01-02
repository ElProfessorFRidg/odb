# Publier une version

1. Ajoute un titre `## 1.2.3` ou `## 1.2.3-beta.1` dans `NOUVEAUTES.md`, avec les nouveautés.
2. Écris ce numéro dans `VERSION`, puis pousse ces deux fichiers, seuls dans le commit.

`publier.yml` refuse une version déjà publiée, puis appelle `build.yml`, qui teste, compile une fois, crée le tag et la release. Ensuite `source.yml` réécrit la branche `altstore-source` à partir de toutes les releases. Ne modifie jamais cette branche à la main.

- Une bêta ne change que `source-beta.json`.
- Une version stable change `source.json`. Elle apparaît aussi dans `source-beta.json`, sinon un testeur resterait bloqué sur la bêta.
- Version, build, Bundle ID, taille et autorisations viennent de l'IPA finale. Une IPA signée est refusée.
- Le numéro de build est l'heure de compilation (année, jour de l'année, heure, minute) : il augmente toujours.
- Un tag poussé à la main, ou une release créée depuis le site de GitHub, marche aussi.
- Si un contrôle échoue, rien n'est poussé et l'ancienne source reste en ligne.
