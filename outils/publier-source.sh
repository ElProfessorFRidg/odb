#!/bin/bash
# Prépare la branche altstore-source à côté, la contrôle, puis la pousse.
# Si un contrôle échoue, rien n'est poussé : l'ancienne source reste en ligne.
set -euo pipefail
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
D=$(mktemp -d)/source
if git ls-remote --exit-code --heads origin altstore-source > /dev/null; then
  git fetch -q --depth 1 origin altstore-source
  git worktree add -q -B altstore-source "$D" FETCH_HEAD
else
  git worktree add -q --orphan -b altstore-source "$D"
fi
cp App/Ressources/Assets.xcassets/AppIcon.appiconset/icone.png "$D/icone.png"
if compgen -G "${CAPTURES:-/inexistant}/*.png" > /dev/null; then
  rm -rf "$D/captures" "$D/apercu"; mkdir "$D/captures"; cp "$CAPTURES"/*.png "$D/captures/"
fi
# Un aperçu ne remplace pas les captures complètes, que la source et le README affichent.
if [ -d "${CAPTURES:-/inexistant}/apercu" ]; then rm -rf "$D/apercu"; cp -R "$CAPTURES/apercu" "$D/apercu"; fi
gh api "repos/$GITHUB_REPOSITORY/releases?per_page=100" > releases.json
for F in $(python3 outils/source_altstore.py ecrire releases.json "$D"); do
  python3 outils/source_altstore.py controler "$D/$F"
done
# Toujours la dernière version, bêta comprise, à une adresse qui ne change pas.
python3 outils/source_altstore.py derniere "$D/source-beta.json" "$D/Volta208.ipa"
python3 outils/source_altstore.py sans-widget "$D/Volta208.ipa" "$D/Volta208-sans-widget.ipa"
cd "$D"
git add -A
if git diff --cached --quiet; then echo "Source déjà à jour."; exit 0; fi
git commit -qm "Source AltStore depuis ${GITHUB_SHA::7}"
git push origin altstore-source
