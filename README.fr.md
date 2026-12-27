<div align="center">

<img src="assets/brand/flutify_logo_1024.png" width="112" alt="Flutify" />

# Flutify

[简体中文](README.md) · [繁體中文](README.zh-Hant.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md) · [فارسی](README.fa.md)

Client Spotify tiers et multiplateforme, développé avec **Flutter + Rust (`flutify_core`)** · Windows (x64 / ARM64) · Android · macOS · iOS · Linux

[Télécharger](https://github.com/is-hp-is-mad/Flutify/releases)

[![Version stable](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?label=Release&color=2ea44f&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases/latest)
[![Beta](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?include_prereleases&sort=date&filter=*-beta&label=Beta&color=1f6feb&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases)
[![Self-Test](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?include_prereleases&sort=date&filter=*-selftest&label=Self-Test&color=d97706&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases)

</div>

---

## ✨ Fonctionnalités principales

### 🎧 Écoute et bibliothèque
- **Une seule connexion pour tout parcourir** : il suffit de se connecter une fois sur la page officielle de Spotify dans l'application, puis la session et les jetons sont maintenus à jour automatiquement. Accueil, découverte (WatchFeed), recherche, playlists, albums, artistes, podcasts et épisodes, ainsi que les pochettes animées Canvas sont pris en charge
- **Lecture intégrale pendant le téléchargement** : prise en charge de Widevine (Windows WebView2 / Android Media3 / Linux Chrome), de FairPlay (macOS / iOS) et du déchiffrement en flux au niveau du protocole, avec normalisation automatique du volume selon les données de sonie de chaque fichier (ReplayGain), fondu entre les titres et reprise au même endroit après un redémarrage
- **File d'attente à deux niveaux** : « À lire ensuite » (file manuelle) et « Depuis la playlist ou l'album » (file de contexte), avec lecture aléatoire, répétition de la liste et répétition d'un titre
- **Sauvegarde des playlists pour plusieurs comptes** : possibilité d'associer plusieurs comptes Spotify et de sauvegarder séparément les titres likés et les playlists enregistrées de chacun. Les fichiers sont écrits de façon atomique, et vous pouvez cocher seulement certains éléments pour les importer et les fusionner dans le compte actuel. À chaque sauvegarde, l'application vérifie sans connexion si chaque playlist est publique et l'indique : les playlists publiques sont importées par leur ID, les autres à partir des titres sauvegardés

### 📝 Paroles
- **Plusieurs sources et traductions alignées** : les paroles synchronisées officielles sont récupérées en priorité et, si elles manquent, complétées automatiquement depuis [LRCLIB](https://lrclib.net). Vous pouvez aussi activer les traductions de la communauté QQ Music / NetEase Music, alignées précisément sur la chronologie, et convertir entre chinois simplifié et traditionnel par groupes de mots
- **Mode immersif et intégration au bureau** : arrière-plan fluide de style Apple avec mise au point ligne par ligne, paroles immersives sur ordinateur (`F11`) et paroles intégrées à la barre des tâches Windows
- **Super lyrics (super paroles)** : tout l'écran est réservé aux paroles, avec un style réglable, et l'affichage peut se faire en même temps sur d'autres écrans et sur l'écran arrière des téléphones Xiaomi (`Shift+F11`, voir les [explications](docs/SUPER_LYRICS.md))

### 📡 Spotify Connect
- **Contrôle dans les deux sens** : basé sur Dealer WebSocket et le protocole `connect-state/v1`, il permet de contrôler d'autres appareils du même compte, mais aussi d'enregistrer cet appareil comme lecteur que les autres peuvent détecter et contrôler. L'état et la progression de la lecture sont synchronisés dans les deux sens
- **Nom d'appareil personnalisé** : le nom sous lequel cet appareil apparaît dans Connect se modifie dans les réglages

### 🎨 Apparence, interactions et réseau
- **Matières et thèmes** : deux matières au choix, MD3E (Material 3 Expressive) et verre à lumière douce (Hyper Glass), avec des arrière-plans sombre, clair et noir pur. La couleur d'accentuation peut suivre automatiquement la pochette de l'album
- **Interface adaptative et raccourcis** : trois colonnes sur ordinateur, puis passage automatique à l'interface mobile avec barre inférieure flottante lorsque la fenêtre devient étroite. Prise en charge des commandes multimédias du système (SMTC / MPRIS / MediaSession / écran de verrouillage), des raccourcis dans l'application et de raccourcis globaux personnalisés
- **Routage réseau et gestion du cache** : prise en charge du proxy système ou d'un proxy HTTP manuel, de pools de connexions HTTP/2 en Rust isolés par tâche et, en option, du proxy inverse HTTPS `FlutifyPS` avec basculement automatique selon le pays ou la région de sortie du réseau. Sur ordinateur, les caches audio, des pochettes et des paroles peuvent être déplacés dans des dossiers distincts et sont nettoyés automatiquement selon la limite fixée
- **Mises à jour dans l'application** : recherche et installation des mises à jour des canaux `self-test` / `beta` / `release`

---

## 🏗️ Architecture

Flutify repose sur une architecture en couches : **couche de présentation Flutter + ports de services métier à forte cohésion + backend principal en Rust** (voir [CODE_STANDARDS.md](docs/CODE_STANDARDS.md) pour le sens des dépendances et les conventions) :

| Couche | Répertoire | Rôle |
|---|---|---|
| **Assemblage et démarrage** | `lib/app/`, `lib/bootstrap/` | La racine de composition crée tous les états et relie les fonctionnalités entre elles ; au démarrage, elle construit les services réels ou ceux d'autotest |
| **Interface et état** | `lib/ui/`, `lib/providers/`, `lib/theme/`, `lib/l10n/` | Interface adaptative, rendu des thèmes et du verre, textes de l'interface et coordination des états de lecture / bibliothèque / Connect |
| **Services et ports** | `lib/services/` | Modules indépendants pour le stockage (`storage/`), le contrôle de la lecture (`playback/`), la sauvegarde (`backup/`), la page hôte EME en boucle locale (`eme/`), Connect, les paroles, etc. |
| **Cœur Rust** | `rust/flutify_core/` | Fournit, via `flutter_rust_bridge`, un client HTTP/2 unifié avec isolation du proxy par requête, le renouvellement single-flight de la session et des jetons TOTP, le protocole AP (DH/Shannon/Mercury/AudioKey), le téléchargement simultané par segments, l'encodage et le décodage Protobuf/Pathfinder/WatchFeed/LRC/OpenCC, ainsi que des opérations atomiques sur les fichiers de cache et de sauvegarde |

---

## 📦 Installation

Téléchargez le paquet correspondant à votre plateforme depuis [Releases](https://github.com/is-hp-is-mad/Flutify/releases) :

| Plateforme | Installateur / archive | Description |
|---|---|---|
| **Windows x64** | `*-windows-x64-setup.exe` ou `*-windows-x64.zip` | Version avec installateur ou version portable à décompresser. Les bibliothèques MSVC sont fournies ; la lecture nécessite WebView2 Runtime (inclus par défaut dans Windows 11) |
| **Windows ARM64** | `*-windows-arm64-setup.exe` ou `*-windows-arm64.zip` | Version ARM64 native, avec installateur ou portable |
| **Android** | `*-android-arm64-v8a.apk` | Convient à la grande majorité des téléphones. Si vous ne connaissez pas l'architecture, vous pouvez choisir `*-android-universal.apk` |
| **macOS** | `*-macos.zip` | Inclut la lecture FairPlay EME. Sans signature Developer ID ni notarisation par Apple, voir les [notes pour macOS](docs/MACOS.md) |
| **iOS 15+ (versions d'autotest uniquement)** | `*-ios-unsigned.ipa` | Non signé : signez-le avec votre propre compte Apple pour l'installer. Pas encore entièrement vérifié sur un appareil réel, voir les [notes pour iOS](docs/IOS.md) |
| **Linux** | `*-linux-x64.deb` ou `*-linux-x64.tar.gz` | Sous Debian/Ubuntu, utilisez le `.deb` (`sudo apt install ./Flutify-*-linux-x64.deb`). `libmpv` est nécessaire, et la lecture intégrale utilise le Chrome/Chromium du système (avec Widevine), voir les [notes pour Linux](docs/LINUX.md) |

**HarmonyOS (prise en charge en test, API 17+)** : la prise en charge de HarmonyOS est en phase de test et peut ne pas fonctionner. Releases ne propose pas de paquet HarmonyOS ; vous devez le compiler et le signer vous-même avant de l'installer. La marche à suivre figure dans les [notes pour HarmonyOS](docs/HARMONYOS.md).

### Prise en main
1. À la première ouverture, allez dans « Settings → Log in » (réglages → connexion) et connectez-vous sur la page officielle de Spotify qui s'affiche.
2. Si votre réseau ne permet pas d'accéder directement à Spotify, configurez le proxy système ou un proxy HTTP manuel dans « Settings → Network » (réglages → réseau), ou activez « Spotify gateway » (proxy inverse pour Spotify) avec la détection automatique de la région (le pays ou la région de sortie est déterminé via `https://cloudflare.com/cdn-cgi/trace`).
3. Sur ordinateur, « Settings → Storage & backup » (réglages → stockage et sauvegarde) permet de modifier séparément les dossiers de cache audio, des pochettes et des paroles (l'ancien cache peut être déplacé automatiquement lors du changement).

---

## 🌐 Service auto-hébergé facultatif

[FlutifyPS](https://github.com/is-hp-is-mad/FlutifyPS) est un proxy inverse HTTPS facultatif pour Flutify, à héberger soi-même. Il couvre l'API Spotify, le téléchargement des médias et les connexions Connect. Si votre réseau accède directement à Spotify, il est inutile de le déployer.

> [!WARNING]
> **Il est établi que l'utilisation de Cloudflare comme proxy inverse entraîne une probabilité extrêmement élevée de bannissement du compte Spotify. Soyez prudent avec le proxy inverse.**

Pour le déploiement, consultez le [guide de déploiement et de connexion de FlutifyPS](https://github.com/is-hp-is-mad/FlutifyPS#部署). Saisissez ensuite l'adresse HTTPS et les identifiants dans « Settings → Network → Spotify gateway ».

---

## 🧪 Limites connues

- **macOS** : l'application n'a ni signature Developer ID ni notarisation ; à la première ouverture, il faut l'autoriser dans « Confidentialité et sécurité » du système.
- **iOS** : le paquet n'est pas signé, l'iPhone ne l'installe donc pas tel quel. Les apps signées avec un compte Apple gratuit doivent être signées à nouveau au bout de 7 jours, voir les [notes pour iOS](docs/IOS.md).
- **Linux** : aucun WebView n'est intégré. La lecture intégrale nécessite que Google Chrome / Chromium (avec Widevine) et `libmpv` soient installés sur la machine, et les fonctions liées à la zone de notification et à la barre des tâches sont limitées sur certains bureaux, voir les [notes pour Linux](docs/LINUX.md).
- **HarmonyOS (prise en charge en test)** : peut ne pas fonctionner. La connexion peut se faire sur la page web de Spotify dans l'application (pas encore essayée sur un appareil réel) ; si elle ne fonctionne pas, saisissez `sp_dc` manuellement. Le mode de lecture par défaut ne peut pas lire les titres chiffrés, seulement l'audio non chiffré (certains podcasts, par exemple), et les super paroles ne peuvent pas encore être affichées séparément sur d'autres écrans, voir les [notes pour HarmonyOS](docs/HARMONYOS.md).

En cas de problème, n'hésitez pas à ouvrir une [Issue](https://github.com/is-hp-is-mad/Flutify/issues).

---

## ⚠️ Avertissement

- Ce projet est un client tiers non officiel, **sans aucun lien avec Spotify AB**. `Spotify` est une marque déposée de Spotify AB.
- Ce projet est destiné uniquement à l'apprentissage, à la recherche et aux échanges. L'utilisation d'un client tiers peut enfreindre les conditions d'utilisation de Spotify. **Votre compte risque d'être restreint ; il est donc conseillé d'utiliser un compte secondaire**. Chaque utilisateur en assume les conséquences.
- Ce projet ne fournit et ne stocke aucun contenu audio ni contenu protégé par le droit d'auteur. Toutes les données proviennent du compte Spotify de l'utilisateur et de sources de paroles publiques.
- Soutenez la musique légale en vous abonnant à Spotify Premium.

---

## 📄 Licence et développement

- Licence : [MIT License](LICENSE). Les mentions relatives aux composants tiers fournis se trouvent dans [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- Guide de développement et de compilation : voir [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## 🙏 Remerciements

Merci à la communauté <a href="https://linux.do">LINUX DO</a> pour ses retours et son soutien.
