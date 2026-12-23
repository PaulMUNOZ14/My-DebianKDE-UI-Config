#!/usr/bin/env bash

set -Eeuo pipefail

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP_ROOT="$HOME/.local/share/debian-desktop-setup/backups"
mkdir -p "$BACKUP_ROOT"
BACKUP_DIR="$(mktemp -d "$BACKUP_ROOT/$TIMESTAMP-XXXXXX")"

mkdir -p "$BACKUP_DIR/config"
mkdir -p "$BACKUP_DIR/local-share"
mkdir -p "$BACKUP_DIR/local-config"
mkdir -p "$BACKUP_DIR/local-lib"

echo "=========================================="
echo "       SAUVEGARDE KDE PLASMA"
echo "=========================================="
echo

backup_file() {
    local source="$1"
    local destination="$2"

    if [[ -f "$source" ]]; then
        mkdir -p "$(dirname "$destination")"
        cp -a "$source" "$destination"
        echo "[OK] $source"
    fi
}

backup_directory() {
    local source="$1"
    local destination="$2"

    if [[ -d "$source" ]]; then
        mkdir -p "$(dirname "$destination")"
        cp -a "$source" "$destination"
        echo "[OK] $source"
    fi
}

echo "[INFO] Sauvegarde des configurations KDE"

for file in \
    kdeglobals \
    kwinrc \
    kwinrulesrc \
    plasmarc \
    plasmashellrc \
    plasma-org.kde.plasma.desktop-appletsrc \
    kglobalshortcutsrc \
    kscreenlockerrc \
    dolphinrc \
    konsolerc \
    plasma-localerc \
    kcminputrc \
    kded5rc \
    kded6rc
do
    backup_file "$HOME/.config/$file" \
        "$BACKUP_DIR/config/$file"
done

echo
echo "[INFO] Sauvegarde des thèmes et composants personnels"

for directory in \
    "$HOME/.local/share/plasma/plasmoids" \
    "$HOME/.local/share/plasma/desktoptheme" \
    "$HOME/.local/share/aurorae/themes" \
    "$HOME/.local/share/icons" \
    "$HOME/.local/share/wallpapers" \
    "$HOME/.local/share/kwin/scripts"
do
    if [[ -d "$directory" ]]; then
        relative="${directory#"$HOME/.local/share/"}"
        backup_directory "$directory" \
            "$BACKUP_DIR/local-share/$relative"
    fi
done

echo
echo "[INFO] Sauvegarde du plugin Liquid Glass"

if command -v dpkg-architecture >/dev/null 2>&1; then
    MULTIARCH="$(dpkg-architecture -qDEB_HOST_MULTIARCH)"
else
    echo "[ERREUR] dpkg-architecture est nécessaire." >&2
    exit 1
fi
QML_DIR="$HOME/.local/lib/$MULTIARCH/qt6/qml/com/github/mattanis/macosdock/blur"

backup_directory "$QML_DIR" \
    "$BACKUP_DIR/local-lib/$MULTIARCH/qt6/qml/com/github/mattanis/macosdock/blur"

echo
echo "[INFO] Sauvegarde des configurations complémentaires"

for file in \
    "$HOME/.config/environment.d/99-kwin-qml.conf" \
    "$HOME/.config/plasma-workspace/env/macosdock-qml-path.sh"
do
    if [[ -f "$file" ]]; then
        relative="${file#"$HOME/"}"
        backup_file "$file" \
            "$BACKUP_DIR/local-config/$relative"
    fi
done

echo
echo "[INFO] Sauvegarde terminée"

printf '%s\n' "$BACKUP_DIR" > \
    "$BACKUP_ROOT/latest"

echo "[OK] Emplacement : $BACKUP_DIR"
echo "[OK] Référence : $BACKUP_ROOT/latest"
echo
echo "Aucune configuration originale n'a été modifiée."
