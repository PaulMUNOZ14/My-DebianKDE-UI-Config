#!/usr/bin/env bash
# Script d'installation amont du dock, désactivé dans ce dépôt.
# L'installation système dans /usr, sudo et le redémarrage de Plasma
# ne respectent pas les règles de My-DebianKDE-UI-Config.

set -Eeuo pipefail

cat >&2 <<'EOF'
[ERREUR] Le script d'installation amont du dock est désactivé dans ce dépôt.
[INFO] Utilise le point d'entrée officiel à la racine du dépôt :
         bash install.sh --check
         bash install.sh --dry-run
         bash install.sh --install
[INFO] L'installation réelle se fait dans ~/.local, hors session Plasma/KWin.
EOF
exit 1
