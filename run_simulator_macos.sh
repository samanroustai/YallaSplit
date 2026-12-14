#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

# Utilise Xcode Beta automatiquement s'il est installé sur le Mac
if [ -d "/Applications/Xcode-beta.app/Contents/Developer" ]; then
    export DEVELOPER_DIR="/Applications/Xcode-beta.app/Contents/Developer"
    echo "🧪 Utilisation de Xcode Beta ($DEVELOPER_DIR)"
elif [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
    echo "🛠 Utilisation de Xcode ($DEVELOPER_DIR)"
fi

echo "📱 Recherche d'un simulateur iPhone disponible..."
SIM_UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
data = json.load(sys.stdin)
candidates = []
for runtime, devices in data.get("devices", {}).items():
    if "iOS" not in runtime:
        continue
    for d in devices:
        if d.get("isAvailable") and "iPhone" in d.get("name", ""):
            candidates.append((runtime, d["name"], d["udid"], d.get("state")))
if not candidates:
    sys.exit(1)
# Priorité à un iPhone déjà démarré, sinon le plus récent iPhone Pro
booted = [c for c in candidates if c[3] == "Booted"]
if booted:
    print(booted[0][2])
else:
    candidates.sort(key=lambda x: (x[0], "Pro" in x[1], x[1]), reverse=True)
    print(candidates[0][2])
')

if [ -z "${SIM_UDID:-}" ]; then
    echo "❌ Aucun simulateur iPhone trouvé. Ouverture directe dans Xcode..."
    ./lancer_xcode.command
    exit 0
fi

echo "🚀 Démarrage du simulateur iPhone ($SIM_UDID)..."
xcrun simctl boot "$SIM_UDID" 2>/dev/null || true
open -a Simulator

echo "✅ Exécution des tests unitaires YallaSplit..."
xcodebuild test \
    -project YallaSplit.xcodeproj \
    -scheme YallaSplit \
    -destination "platform=iOS Simulator,id=$SIM_UDID" \
    -derivedDataPath ./DerivedData \
    CODE_SIGNING_ALLOWED=NO

echo "🔨 Compilation de l'application YallaSplit..."
xcodebuild build \
    -project YallaSplit.xcodeproj \
    -scheme YallaSplit \
    -configuration Debug \
    -destination "platform=iOS Simulator,id=$SIM_UDID" \
    -derivedDataPath ./DerivedData \
    CODE_SIGNING_ALLOWED=NO

APP_PATH="./DerivedData/Build/Products/Debug-iphonesimulator/YallaSplit.app"
echo "📲 Installation et lancement de YallaSplit sur l'iPhone..."
xcrun simctl install "$SIM_UDID" "$APP_PATH"
xcrun simctl launch "$SIM_UDID" com.dubai.yallasplit.app

echo "🎉 YallaSplit est lancé sur votre simulateur iPhone !"
