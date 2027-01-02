#!/bin/bash
# Installe la version fixée de XcodeGen, puis génère Volta208.xcodeproj.
set -euo pipefail
V=2.49.1
SOMME=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
T=$(mktemp -d)
curl -fsSL --retry 3 -o "$T/x.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/$V/xcodegen.zip"
echo "$SOMME  $T/x.zip" | shasum -a 256 -c -
unzip -q "$T/x.zip" -d "$T"
VOLTA_VERSION=$(cut -d- -f1 VERSION) "$T/xcodegen/bin/xcodegen" generate --quiet
