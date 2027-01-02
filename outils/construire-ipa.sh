#!/bin/bash
# Compile une seule fois pour l'iPhone, sans signature, puis emballe l'IPA.
# infos.json est lu dans l'IPA finale : la source AltStore n'utilise que lui.
set -euo pipefail
VERSION=${TAG:-$(cat VERSION)}
VERSION=${VERSION#v}
VERSION=${VERSION%%-*}
# Année, jour de l'année, heure et minute : le numéro de build augmente toujours, quel que soit le workflow.
BUILD=$(date -u +%y%j%H%M)
mkdir -p build
xcodebuild build -project Volta208.xcodeproj -scheme Volta208 -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/dd ARCHS=arm64 \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" \
  CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO > build/xcodebuild.log 2>&1 || {
    grep -nE "error:|fatal" build/xcodebuild.log | sort -u | head -60
    tail -20 build/xcodebuild.log
    exit 1
  }
grep -E "warning:" build/xcodebuild.log | sort -u | head -20 || true
rm -rf build/Payload build/Volta208.ipa
mkdir build/Payload
cp -R build/dd/Build/Products/Release-iphoneos/Volta208.app build/Payload/
(cd build && zip -qry Volta208.ipa Payload)
python3 outils/source_altstore.py infos build/Volta208.ipa > build/infos.json
cat build/infos.json
