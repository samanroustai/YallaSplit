#!/bin/bash
set -e

cd "$(dirname "$0")"

echo "🚀 Vérification d'Xcode (Beta ou standard)..."

# Sélectionne automatiquement Xcode-beta s'il est installé dans /Applications
if [ -d "/Applications/Xcode-beta.app" ]; then
    echo "✅ Ouverture avec Xcode Beta (/Applications/Xcode-beta.app)..."
    open -a "/Applications/Xcode-beta.app" "YallaSplit.xcodeproj"
elif [ -d "/Applications/Xcode.app" ]; then
    echo "✅ Ouverture avec Xcode (/Applications/Xcode.app)..."
    open -a "/Applications/Xcode.app" "YallaSplit.xcodeproj"
else
    open "YallaSplit.xcodeproj"
fi

echo "📱 Projet ouvert ! Appuyez sur Cmd + R dans Xcode pour lancer le simulateur iPhone (ou Cmd + U pour lancer tous les tests)."
