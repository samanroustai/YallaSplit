#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")" || exit 1

find_xcode_app() {
    for dir in "/Applications" "$HOME/Applications" "$HOME/Downloads"; do
        if [ -d "$dir" ]; then
            while IFS= read -r app; do
                if [ -n "$app" ] && [ -d "$app/Contents/Developer" ]; then
                    echo "$app"
                    return 0
                fi
            done < <(find "$dir" -maxdepth 1 -iname "Xcode*beta*.app" 2>/dev/null | sort -r)
        fi
    done

    for dir in "/Applications" "$HOME/Applications" "$HOME/Downloads"; do
        if [ -d "$dir" ]; then
            while IFS= read -r app; do
                if [ -n "$app" ] && [ -d "$app/Contents/Developer" ]; then
                    echo "$app"
                    return 0
                fi
            done < <(find "$dir" -maxdepth 1 -iname "Xcode*.app" 2>/dev/null | sort -r)
        fi
    done
    return 1
}

echo "🔎 Applications Xcode détectées sur ce Mac :"
find /Applications "$HOME/Applications" "$HOME/Downloads" -maxdepth 1 -iname "Xcode*.app" 2>/dev/null || true

XCODE_APP="$(find_xcode_app || true)"
if [ -n "$XCODE_APP" ]; then
    export DEVELOPER_DIR="$XCODE_APP/Contents/Developer"
    echo "🛠 Utilisation de : $XCODE_APP"
else
    echo "❌ Aucune application Xcode trouvée dans /Applications ou ~/Downloads."
    exit 1
fi

xcodebuild -version || {
    echo "⚠️ Xcode nécessite l'acceptation de la licence ou la finalisation du premier lancement."
    echo "Ouverture d'Xcode pour finaliser l'installation..."
    open -a "$XCODE_APP" "YallaSplit.xcodeproj"
    exit 0
}

echo "📱 Recherche d'un simulateur iPhone disponible..."
SIM_JSON="$(xcrun simctl list devices available -j 2>/dev/null || true)"

SIM_UDID="$(printf '%s' "$SIM_JSON" | python3 -c '
import json, sys
raw = sys.stdin.read().strip()
if not raw:
    sys.exit(0)
try:
    data = json.loads(raw)
except Exception:
    sys.exit(0)
candidates = []
for runtime, devices in data.get("devices", {}).items():
    if "iOS" not in runtime:
        continue
    for d in devices:
        if d.get("isAvailable") and "iPhone" in d.get("name", ""):
            candidates.append((runtime, d["name"], d["udid"], d.get("state")))
if not candidates:
    sys.exit(0)
booted = [c for c in candidates if c[3] == "Booted"]
if booted:
    print(booted[0][2])
else:
    candidates.sort(key=lambda x: (x[0], "Pro" in x[1], x[1]), reverse=True)
    print(candidates[0][2])
' 2>/dev/null || true)"

if [ -z "${SIM_UDID:-}" ]; then
    echo ""
    echo "⚠️ Aucun simulateur iOS n'est encore téléchargé dans $XCODE_APP."
    echo "📂 J'ouvre immédiatement YallaSplit.xcodeproj dans Xcode pour toi !"
    open -a "$XCODE_APP" "YallaSplit.xcodeproj"
    echo ""
    echo "👉 Pour lancer sur ton Mac :"
    echo "   • Option A (Simulateur sur Mac) : Dans Xcode qui vient de s'ouvrir, clique sur 'Xcode > Settings > Components' (ou 'Platforms'), clique sur 'Get' à côté de iOS Simulator, puis fais Cmd + R."
    echo "   • Option B (Directement sur ton vrai iPhone sans télécharger de simulateur) : Branche ton iPhone en câble USB, sélectionne-le en haut d'Xcode, choisis ton compte Apple dans 'Signing & Capabilities', et fais Cmd + R !"
    exit 0
fi

echo "🚀 Démarrage du simulateur iPhone ($SIM_UDID)..."
xcrun simctl boot "$SIM_UDID" 2>/dev/null || true
open -a Simulator || true

echo "🔨 Compilation de l'application YallaSplit..."
if ! xcodebuild build \
    -project YallaSplit.xcodeproj \
    -scheme YallaSplit \
    -configuration Debug \
    -destination "platform=iOS Simulator,id=$SIM_UDID" \
    -derivedDataPath ./DerivedData \
    CODE_SIGNING_ALLOWED=NO; then
    echo "⚠️ Échec de compilation CLI — ouverture directe dans Xcode pour inspection..."
    open -a "$XCODE_APP" "YallaSplit.xcodeproj"
    exit 1
fi

APP_PATH="./DerivedData/Build/Products/Debug-iphonesimulator/YallaSplit.app"
echo "📲 Installation et lancement de YallaSplit sur l'iPhone..."
xcrun simctl install "$SIM_UDID" "$APP_PATH"
xcrun simctl launch "$SIM_UDID" com.dubai.yallasplit.app

echo "✅ Exécution des tests unitaires YallaSplit en tâche de vérification..."
xcodebuild test \
    -project YallaSplit.xcodeproj \
    -scheme YallaSplit \
    -destination "platform=iOS Simulator,id=$SIM_UDID" \
    -derivedDataPath ./DerivedData \
    CODE_SIGNING_ALLOWED=NO || true

echo "🎉 YallaSplit tourne maintenant sur ton simulateur iPhone !"
