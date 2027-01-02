#!/bin/bash
# Sur un iPhone 15 simulé. `captures` : une image par écran et par état. `tests` : parcours complet, trajets, mise à jour. `boitier` : direct, labo et connexion. `acces` : accessibilité et refus.
# `mesure` : ce que coûtent les écrans animés. `apercu` : quelques écrans et trois vidéos, pour juger vite une retouche. `trajets` : seulement les tests des trajets.
set -euo pipefail
ID=com.elprofessorfridg.volta208
S=build/captures
PARTIE=${1:?captures, tests, boitier, acces, trajets ou apercu}
P=build/sim/Build/Products
APP=$P/Debug-iphonesimulator/Volta208.app
mkdir -p "$S"
etape() { echo "[$SECONDS s] $*"; }

defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
T=$(xcrun simctl create "Volta iPhone 15" com.apple.CoreSimulator.SimDeviceType.iPhone-15)
# En français dès le premier démarrage, qui dure plusieurs minutes.
PREFS=~/Library/Developer/CoreSimulator/Devices/$T/data/Library/Preferences
mkdir -p "$PREFS"
plutil -create xml1 "$PREFS/.GlobalPreferences.plist"
plutil -insert AppleLanguages -json '["fr-FR"]' "$PREFS/.GlobalPreferences.plist"
plutil -insert AppleLocale -string fr_FR "$PREFS/.GlobalPreferences.plist"

xcodebuild build-for-testing -project Volta208.xcodeproj -scheme Volta208 -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/sim ARCHS=arm64 CODE_SIGNING_ALLOWED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO > build/xcodebuild.log 2>&1 || { grep -E "error:" build/xcodebuild.log | sort -u | head -60; exit 1; }
etape "compilé"
xcrun simctl bootstatus "$T" -b > /dev/null
xcrun simctl status_bar "$T" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
etape "iPhone démarré"

capture() { # nom, puis arguments de l'app
  local nom=$1 DEBUT=$SECONDS; shift
  xcrun simctl launch --terminate-running-process "$T" $ID -AppleLanguages "(fr-FR)" -AppleLocale fr_FR "$@" > /dev/null
  sleep "${ATTENTE:-2.5}"
  [[ "$(xcrun simctl spawn "$T" launchctl list)" == *"$ID"* ]] || { echo "L'app s'est fermée sur $nom"; exit 1; }
  # Un écran encore vide pèse très peu : on attend que l'app soit dessinée.
  for essai in 1 2 3 4 5; do
    xcrun simctl io "$T" screenshot "$S/$nom.png" > /dev/null 2>&1
    [ "$(stat -f %z "$S/$nom.png")" -gt 90000 ] && return
    echo "$nom : écran vide après $((SECONDS - DEBUT)) s"
    [ "$essai" = 2 ] && { sample Volta208 1 -file build/pile.txt > /dev/null 2>&1; sed -n '/Call graph/,/^ *+ *[0-9]* .*Thread_/p' build/pile.txt | cut -c1-200 | head -70; } || true
    sleep 2
  done
  echo "L'app est restée vide sur $nom"; exit 1
}

captures() {
  xcrun simctl install "$T" "$APP"
  ATTENTE=13 capture prechauffage -demo bonne
  rm "$S/prechauffage.png"
  for A in sombre clair; do
    for E in accueil trajets reglagesTrajets detail12V detailPack historique historiquePack saisie reglages seuils releves labo; do capture "$E-$A" -demo bonne -ecran $E -apparence $A; done
    ATTENTE=8 capture "direct-$A" -demo bonne -ecran direct -apparence $A
    for D in faible aConfirmer vide; do capture "etat-$D-$A" -demo $D -apparence $A; done
    for E in trajet couper exportTrajets; do ATTENTE=6 capture "$E-$A" -demo bonne -ecran $E -apparence $A; done
    capture "trajet-enCours-$A" -demo bonne -trajet enCours -apparence $A
    capture "trajet-aConfirmer-$A" -demo bonne -trajet aConfirmer -ecran trajets -apparence $A
    capture "boitier-endormi-$A" -demo bonne -etat endormi -apparence $A
    capture "detail12V-faible-$A" -demo faible -ecran detail12V -apparence $A
    for E in diagnostic etalonnage rapport remplacement boitiers importation; do capture "$E-$A" -demo bonne -ecran $E -apparence $A; done
    capture "alertes-$A" -demo faible -ecran alertes -apparence $A
  done
  for D in surveiller urgent enCharge anciennes partielle; do capture "etat-$D-sombre" -demo $D -apparence sombre; done
  for B in aucun recherche connexion lecture attente horsDePortee bluetoothCoupe autorisationRefusee voitureMuette; do capture "boitier-$B-sombre" -demo bonne -etat $B -apparence sombre; done
  for B in aucun connexion lecture attente horsDePortee endormi; do capture "page-$B-sombre" -demo bonne -etat $B -ecran boitiers -apparence sombre; done
  for G in extra-extra-extra-large accessibility-extra-large; do
    xcrun simctl ui "$T" content_size $G
    for E in accueil trajets trajet reglagesTrajets detail12V detailPack historique saisie reglages direct releves boitiers labo; do ATTENTE=5 capture "texte-$G-$E" -demo bonne -ecran $E -apparence sombre; done
  done
  xcrun simctl ui "$T" content_size large
  etape "$(ls "$S" | wc -l | tr -d ' ') captures"
}

teste() { # nom du test, résultat. `Classe/test`, ou un test de ParcoursTests.
  local C=ParcoursTests; [[ $1 == */* ]] && { C=${1%/*}; set -- "${1#*/}"; }
  xcodebuild test-without-building -xctestrun "$(ls $P/*.xctestrun)" -destination "id=$T" -resultBundlePath "build/$1.xcresult" \
    -only-testing:"TestsInterface/$C/$1" > "build/$1.log" 2>&1 && R=0 || R=1
  grep -E "AUDIT|error:|passed \(|failed \(" "build/$1.log" | sort -u | head -80 || true
  xcrun xcresulttool export attachments --path "build/$1.xcresult" --output-path "build/$1-photos" > /dev/null 2>&1 || true
  python3 - "build/$1-photos" "$S" <<'P' || true
import json, shutil, sys
for t in json.load(open(sys.argv[1] + "/manifest.json")):
    for a in t["attachments"]:
        nom = a["suggestedHumanReadableName"].split("_")[0]
        if a["exportedFileName"].endswith(".png"): shutil.copy(f'{sys.argv[1]}/{a["exportedFileName"]}', f"{sys.argv[2]}/{nom}.png")
P
  etape "$1 : $([ $R = 0 ] && echo réussi || echo échoué)"
  return $R
}

filmer() { # nom de la vidéo, puis commande
  local nom=$1; shift
  xcrun simctl io "$T" recordVideo --codec h264 --force "$S/$nom.mp4" > /dev/null 2>&1 & local film=$!
  sleep 2; "$@" || true; kill -INT $film; wait $film || true
  # De plusieurs dizaines de Mo à moins d'un.
  avconvert --source "$S/$nom.mp4" --output "$S/$nom-leger.mp4" --preset Preset640x480 --replace > /dev/null && mv "$S/$nom-leger.mp4" "$S/$nom.mp4"
}

lancement() { xcrun simctl launch --terminate-running-process "$T" $ID -AppleLanguages "(fr-FR)" -AppleLocale fr_FR -demo bonne -apparence sombre "$@" > /dev/null; sleep 6; }

apercu() {
  S=$S/apercu; mkdir -p "$S"
  xcrun simctl install "$T" "$APP"
  ATTENTE=13 capture accueil-sombre -demo bonne -apparence sombre
  for E in trajets reglagesTrajets detail12V detailPack historique reglages direct releves; do capture "$E-sombre" -demo bonne -ecran $E -apparence sombre; done
  for E in enCours aConfirmer; do capture "trajet-$E-sombre" -demo bonne -trajet $E -apparence sombre; done
  for E in trajet couper exportTrajets; do ATTENTE=6 capture "$E-sombre" -demo bonne -ecran $E -apparence sombre; done
  for E in accueil trajets trajet detail12V direct; do ATTENTE=5 capture "$E-clair" -demo bonne -ecran $E -apparence clair; done
  for D in surveiller faible aConfirmer vide enCharge anciennes; do capture "etat-$D-sombre" -demo $D -apparence sombre; done
  for B in connexion lecture endormi; do capture "boitier-$B-sombre" -demo bonne -etat $B -apparence sombre; done
  for B in aucun connexion attente; do capture "page-$B-sombre" -demo bonne -etat $B -ecran boitiers -apparence sombre; done
  capture labo-sombre -demo bonne -ecran labo -apparence sombre
  xcrun simctl ui "$T" content_size accessibility-extra-large
  for E in accueil trajets trajet direct; do capture texte-$E -demo bonne -ecran $E -apparence sombre; done
  xcrun simctl ui "$T" content_size large
  teste RenduTests/testRendus
  teste test7TableauDeBord
  teste test9Boitier
  filmer lancement lancement
  filmer direct lancement -ecran direct
  filmer visite teste test0Visite
}

# Ce que coûte un écran : la part de processeur, puis là où le fil principal passe son temps.
mesurer() { # nom, puis arguments de l'app
  local nom=$1; shift
  ATTENTE=13 capture "mesure-$nom" -demo bonne -apparence sombre "$@"
  local p; p=$(pgrep -x Volta208)
  echo "MESURE $nom : $(for i in 1 2 3 4 5; do ps -o %cpu= -p "$p"; sleep 1; done | tr '\n' ' ')"
  top -l 2 -n 6 -o cpu -stats command,cpu | tail -6 | tr -s ' ' | tr '\n' '|'; echo
  sample "$p" 5 -file build/pile.txt > /dev/null 2>&1
  sed -n '/Call graph/,/Thread_/p' build/pile.txt | head -3
  grep -m1 -A400 'com.apple.main-thread' build/pile.txt | grep -oE '[0-9]+ [^ ].*in (Volta208|SwiftUI|SwiftUICore|CoreGraphics|RenderBox|QuartzCore|AttributeGraph|libsystem_kernel)[^ ]*' | grep -E 'Volta208|mach_msg|RenderBox' | sort -rn | cut -c1-170 | head -30
  sed -n '/Sort by top of stack/,/Binary Images/p' build/pile.txt | head -24
}
mesures() {
  xcrun simctl install "$T" "$APP"
  ATTENTE=13 capture prechauffage -demo bonne; rm "$S/prechauffage.png"
  mesurer accueil
  mesurer direct -ecran direct
  mesurer trajet -ecran trajet
}

case "$PARTIE" in mesure) S=$S/apercu; mkdir -p "$S"; mesures; exit 0;; captures) captures; exit 0;; apercu) apercu; exit 0;; esac
ECHEC=0
if [ "$PARTIE" = boitier ]; then for N in test7TableauDeBord test8Labo test9Boitier test10Bluetooth; do teste $N || ECHEC=1; done; exit $ECHEC; fi
if [ "$PARTIE" = acces ]; then
  # D'abord sur un iPhone neuf : iOS garde la réponse aux notifications, même après une désinstallation.
  teste test11NotificationsRefusees || ECHEC=1
  teste test5Refus || ECHEC=1
  teste test3Accessibilite || ECHEC=1
  exit $ECHEC
fi
[ "$PARTIE" = trajets ] && { S=$S/apercu; mkdir -p "$S"; }
teste RenduTests/testRendus || ECHEC=1
teste RenduTests/testValeursSansBoitier || ECHEC=1
[ "$PARTIE" = trajets ] || teste test1Parcours || ECHEC=1
teste test4Trajet || ECHEC=1
# L'iPhone redémarre : rien ne doit se perdre.
xcrun simctl shutdown "$T" && xcrun simctl bootstatus "$T" -b > /dev/null
etape "redémarré"
# Une version plus récente s'installe par-dessus : les données doivent rester.
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion 999" "$APP/Info.plist"
if [ "$PARTIE" = trajets ]; then teste test6CarnetMisAJour || ECHEC=1; exit $ECHEC; fi
teste test2MiseAJour || ECHEC=1
teste test6CarnetMisAJour || ECHEC=1
exit $ECHEC
