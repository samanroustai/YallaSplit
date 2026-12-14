#!/bin/bash

cd "$(dirname "$0")" || exit 1

find_xcode_app() {
    # Cherche d'abord toute version d'Xcode Beta dans /Applications ou ~/Downloads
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

    # Sinon cherche n'importe quel Xcode*.app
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

XCODE_APP="$(find_xcode_app || true)"

if [ -n "$XCODE_APP" ]; then
    echo "✅ Ouverture de YallaSplit.xcodeproj avec : $XCODE_APP"
    open -a "$XCODE_APP" "YallaSplit.xcodeproj"
else
    echo "✅ Ouverture de YallaSplit.xcodeproj..."
    open "YallaSplit.xcodeproj"
fi

echo ""
echo "👉 Dans Xcode :"
echo "   1. Choisissez un simulateur iPhone (ou votre vrai iPhone branché en haut au centre)."
echo "   2. Si aucun simulateur n'apparaît : allez dans le menu Xcode > Settings > Components (ou Platforms) et cliquez sur 'Get' en face de iOS."
echo "   3. Appuyez sur Cmd + R pour lancer l'application !"
