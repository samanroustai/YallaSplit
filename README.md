# YallaSplit 🇦🇪 — Partage d'additions de restaurant à Dubaï (iPhone • SwiftUI • Gemini IA)

Application iOS native en **Swift 6 / SwiftUI** conçue pour **Xcode & Xcode Beta** (`iOS 18.0+`), spécialement pensée pour les restaurants aux Émirats Arabes Unis (Dubaï, DIFC, Jumeirah, Marina, Abu Dhabi).

---

## Fonctionnalités clés

1. **Configuration ultra-rapide de la table (`1` à `30` personnes)**
   - Raccourcis instantanés (`4`, `6`, `8`, `10`, `12` personnes), saisie rapide des prénoms avec passage automatique au champ suivant, favoris d'amis récurrents et sélection de **qui a réglé la carte** au restaurant.
2. **Scan de la facture par IA Google Gemini (`Gemini 3.5 Flash-Lite` / `Gemini 3.8 Flash` / `Gemini 4 Hydrogen`)**
   - Prise de photo en direct via l'appareil photo de l'iPhone ou import depuis la Photothèque (redimensionnement haute lisibilité automatique `2048px`).
   - Extraction structurée (`responseSchema` JSON strict) des plats, quantités, remises et taxes UAE.
   - **3 factures réelles de Dubaï préchargées** (*Il Borro Jumeirah 8 pers.*, *Zuma DIFC Entertainer*, *Marina Lounge TVA incluse*) pour tester immédiatement dans le Simulateur Xcode sans caméra.
3. **Moteur financier UAE exact au fil près (`1 AED = 100 fils`)**
   - **Contrôle n°1 — Somme des items = Total Facture** : chaque ligne affiche son prix menu **et** son prix réel proposé (remises déduites + taxes ajoutées au prorata via la méthode du plus fort reste de Hamilton). La somme des montants proposés par item retombe **toujours à `0.00 AED` près** sur le total de la facture.
   - **Contrôle n°2 — Remises en bas de ticket au prorata** : remises fixes (`AED`, ex. *Entertainer*) ou en `%` (*Careem DineOut*, *Zomato*, *Fazaa*) réparties proportionnellement sur chaque article.
   - **Taxes Émirats intelligentes** : gestion de la *Municipality Fee (7%)*, *Service Charge (10%)*, *Frais DIFC/Tourisme* et *TVA / VAT UAE (5%)*, avec détection automatique **TVA en sus vs TVA déjà incluse** afin de ne jamais facturer deux fois la TVA.
4. **Partage d'articles flexible (Boissons, entrées, desserts)**
   - **1 clic « Toute la table (8) »** pour partager un plat ou les bouteilles d'eau sur les 8 personnes.
   - **Partage sur un sous-groupe** : touchez simplement les 3 personnes sur 8 qui ont bu de l'eau gazeuse — seules ces 3 personnes paient `1/3` chacune.
   - **Portions personnalisées (`+/-`)** : ex. Karim a pris 2 verres (`2/3`) et Sarah 1 verre (`1/3`).
   - **Séparation des lignes multiples** : 1 clic pour découper `4× Mocktail (180 AED)` en 4 lignes unitaires individuelles sans perte d'un seul centime.
5. **Résumé vérifié & Export WhatsApp / iMessage**
   - Badge de validation mathématique (`Écart : 0.00 AED`), détail dépliable par convive (plats solo, parts `1/8` ou `1/3`, économie de remise, part de taxes UAE), pourboire optionnel et bouton de partage direct vers **WhatsApp / Messages**.

---

## Ouvrir et lancer dans Xcode Beta (macOS)

1. Copiez le dossier `YallaSplit` sur votre Mac et double-cliquez sur **`YallaSplit.xcodeproj`**.
2. Dans l'onglet **Signing & Capabilities** de la cible `YallaSplit`, sélectionnez votre **Team** Apple (compte gratuit Personal Team ou Apple Developer).
3. Choisissez un simulateur iPhone (ex. *iPhone 16 Pro* / *iPhone 17 Pro*) ou votre iPhone branché en USB/Wi-Fi, puis appuyez sur **`Cmd + R`**.
4. **Configurer la clé API Gemini** :
   - Dans l'application, touchez l'icône **Engrenage (Réglages)** en haut à droite, collez votre clé API Google Gemini (`AIza...`), puis touchez **« Tester la connexion à Gemini »** (elle est chiffrée dans le Trousseau / Keychain iOS).
   - *Alternative développeur* : dans Xcode → `Product > Scheme > Edit Scheme > Run > Arguments > Environment Variables`, activez `GEMINI_API_KEY`.

---

## Lancer la batterie de tests automatisés

- **Dans Xcode Beta** : appuyez sur **`Cmd + U`** (cible `YallaSplitTests`).
- **En ligne de commande SwiftPM** :
  ```bash
  swift test
  ```
  Exécute les **4 suites de tests** (22 tests unitaires + **500 simulations aléatoires fuzzées** vérifiant à chaque fois l'égalité au fil près entre les plats, les remises au prorata, les taxes UAE, les partages à 8 ou à 3 et le total général).
