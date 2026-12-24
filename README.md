# My Debian KDE UI Config

Configuration personnalisée de Debian 13 KDE Plasma 6, inspirée de macOS Sonoma et de Windows, avec un dock Liquid Glass.

## Fonctionnalités

- Dock macOS avec effet Liquid Glass et grossissement des icônes
- Panneau supérieur personnalisé
- Thème Plasma WhiteSur Liquid Dark
- Décorations de fenêtres WhiteSur
- Repositionnement des notifications OSD
- Polices Inter et JetBrains Mono
- Configuration personnalisée de Dolphin et des raccourcis KDE
- Sauvegarde de la configuration du bureau

## Structure du projet

| Dossier | Contenu |
|---|---|
| `config/` | Configuration de KDE et de Plasma |
| `dock/` | Sources du dock et plugin Liquid Glass |
| `kwin/` | Scripts KWin |
| `launchers/` | Lanceurs personnalisés |
| `themes/` | Thèmes Plasma et décorations |
| `packages/` | Dépendances Debian |
| `scripts/` | Scripts de sauvegarde et de préparation |
| `licenses/` | Licences et crédits des projets tiers |

## Installation

L'installation automatique complète est actuellement en développement.

Pour vérifier la compatibilité du système :

    bash install.sh --check

Pour simuler l'installation sans modifier le système :

    bash install.sh --dry-run

## Compatibilité

- Debian 13
- KDE Plasma 6
- Session Wayland
- Configuration actuellement validée sur un seul écran

## Crédits

Ce projet utilise et adapte notamment :

- [macOS Dock](https://github.com/mattanis/macosdock)
- [WhiteSur KDE](https://github.com/vinceliuice/WhiteSur-kde)
- [WhiteSur Liquid](https://github.com/TaqsBlaze/WhiteSur-kde)

Les licences et crédits détaillés sont disponibles dans `licenses/`.
