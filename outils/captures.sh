#!/bin/bash
# Une capture par écran et par état, sur un iPhone 15, en clair et en sombre.
set -euo pipefail
ID=com.elprofessorfridg.volta208
S=build/captures
mkdir -p "$S"
xcodebuild build -project Volta208.xcodeproj -scheme Volta208 -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/sim ARCHS=arm64 CODE_SIGNING_ALLOWED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO > build/xcodebuild.log 2>&1 || { grep -E "error:" build/xcodebuild.log | sort -u | head -60; exit 1; }
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
T=$(xcrun simctl create "Volta iPhone 15" com.apple.CoreSimulator.SimDeviceType.iPhone-15)
xcrun simctl bootstatus "$T" -b > /dev/null
xcrun simctl spawn "$T" defaults write -g AppleLanguages -array fr-FR
xcrun simctl spawn "$T" defaults write -g AppleLocale -string fr_FR
xcrun simctl status_bar "$T" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$T" build/sim/Build/Products/Debug-iphonesimulator/Volta208.app

capture() { # nom, puis arguments de l'app
  local nom=$1; shift
  xcrun simctl launch --terminate-running-process "$T" $ID -AppleLanguages "(fr-FR)" -AppleLocale fr_FR "$@" > /dev/null
  sleep "${ATTENTE:-3}"
  xcrun simctl io "$T" screenshot "$S/$nom.png" > /dev/null 2>&1
  xcrun simctl spawn "$T" launchctl list | grep -q "$ID" || { echo "L'app s'est fermée sur $nom"; exit 1; }
}

ATTENTE=13 capture prechauffage
rm "$S/prechauffage.png"
for A in clair sombre; do
  xcrun simctl ui "$T" appearance "$([ $A = clair ] && echo light || echo dark)"
  for E in accueil detail12V detailPack historique historiquePack saisie reglages seuils diagnostic; do capture "$E-$A" -ecran $E; done
  for D in surveiller faible urgent enCharge aConfirmer anciennes partielle vide; do capture "etat-$D-$A" -demo $D; done
  for B in recherche lecture horsDePortee endormi bluetoothCoupe autorisationRefusee voitureMuette; do capture "boitier-$B-$A" -etat $B; done
  capture "alertes-$A" -demo faible -ecran alertes
  capture "detail12V-faible-$A" -demo faible -ecran detail12V
done
xcrun simctl ui "$T" appearance light
for G in extra-extra-extra-large accessibility-extra-large; do
  xcrun simctl ui "$T" content_size $G
  for E in accueil detail12V detailPack historique saisie reglages; do capture "texte-$G-$E" -ecran $E; done
done
ls "$S" | wc -l
