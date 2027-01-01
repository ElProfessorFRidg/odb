# Publier une version

1. Ajoute un titre `## 1.2.3` ou `## 1.2.3-beta.1` dans `NOUVEAUTES.md`, avec les nouveautés.
2. Pousse le tag `v1.2.3` ou `v1.2.3-beta.1`, ou crée une release avec ce tag depuis le site de GitHub : le build la complète avec l'IPA.

`build.yml` teste, compile une fois, publie la release, puis `source.yml` réécrit la branche `altstore-source` à partir de toutes les releases. Ne modifie jamais cette branche à la main.

- Une bêta ne change que `source-beta.json`.
- Une version stable change `source.json`. Elle apparaît aussi dans `source-beta.json`, sinon un testeur resterait bloqué sur la bêta.
- Version, build, Bundle ID, taille et autorisations viennent de l'IPA finale. Une IPA signée est refusée.
- Le numéro de build est le numéro du run GitHub : il augmente toujours.
- Si un contrôle échoue, rien n'est poussé et l'ancienne source reste en ligne.
