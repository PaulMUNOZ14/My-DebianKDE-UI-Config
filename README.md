# My Debian KDE UI Config

Configuration automatisée de Debian 13 KDE Plasma 6 avec un dock inspiré de macOS.

## Fonctionnalités

- Dock personnalisé avec effet Liquid Glass.
- Grossissement des icônes au survol.
- Applications ouvertes visibles sur tous les écrans.
- Panneau supérieur et widgets personnalisés.
- Thèmes, icônes et polices KDE.
- Sauvegarde et restauration de la configuration.

## Installation

Cloner le dépôt :

```bash
git clone git@github.com:PaulMUNOZ14/My-DebianKDE-UI-Config.git
cd My-DebianKDE-UI-Config
```

Vérifier les prérequis :

```bash
bash install.sh --check
```

Simuler l'installation :

```bash
bash install.sh --dry-run
```

Fermer la session graphique KDE, puis exécuter depuis un terminal TTY ou SSH :

```bash
bash install.sh --install
```

Une sauvegarde est créée automatiquement avant toute modification.

## Restauration

Afficher les sauvegardes :

```bash
bash scripts/uninstall.sh --list
```

Fermer la session graphique KDE, puis restaurer la sauvegarde depuis un TTY ou SSH :

```bash
bash scripts/uninstall.sh --apply
```

## Configuration validée

- Debian 13 Trixie
- KDE Plasma 6
- Session Wayland
- Dock multi-écrans
- Blast radius : 4
