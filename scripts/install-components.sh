#!/usr/bin/env bash

set -Eeuo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
MULTIARCH="$(dpkg-architecture -qDEB_HOST_MULTIARCH)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf -- "$WORK_DIR"' EXIT

QML_REL="lib/$MULTIARCH/qt6/qml/com/github/mattanis/macosdock/blur"
SHARE_REL="share"

echo "[INFO] Compilation du plugin Liquid Glass"

cmake \
    -S "$PROJECT_DIR/dock/plasmoid" \
    -B "$WORK_DIR/build" \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DBUILD_PLUGIN_ONLY=ON

cmake --build "$WORK_DIR/build" --parallel 2

echo "[INFO] Installation temporaire"

DESTDIR="$WORK_DIR/stage" cmake --install "$WORK_DIR/build"

PLUGIN_DIR="$WORK_DIR/stage/usr/$QML_REL"

test -s "$PLUGIN_DIR/libdockblurplugin.so"
test -s "$PLUGIN_DIR/qmldir"

echo "[INFO] Préparation du plasmoid"

PLASMOID_DIR="$WORK_DIR/plasmoid"
mkdir -p "$PLASMOID_DIR"

cp -a "$PROJECT_DIR/dock/plasmoid/contents" "$PLASMOID_DIR/"
cp -a "$PROJECT_DIR/dock/plasmoid/metadata.json" "$PLASMOID_DIR/"

test -s "$PLASMOID_DIR/contents/ui/main.qml"
test -s "$PLASMOID_DIR/metadata.json"

echo "[INFO] Préparation des thèmes et de l'OSD"

for directory in \
    "$PROJECT_DIR/themes/plasma/WhiteSurLiquid-dark" \
    "$PROJECT_DIR/themes/aurorae/WhiteSur-Sharp-dark" \
    "$PROJECT_DIR/kwin/osd-reposition"
do
    test -d "$directory"
done

echo
echo "[OK] Compilation et préparation réussies."
echo "[OK] Plugin : libdockblurplugin.so"
echo "[OK] Module QML : qmldir"
echo "[OK] Plasmoid préparé"

deploy_directory() {
    local source="$1"
    local destination="$2"
    local parent
    local staged
    local previous

    test -d "$source"

    parent="$(dirname "$destination")"
    mkdir -p "$parent"

    staged="$(mktemp -d "$parent/.component-new.XXXXXX")"
    previous="$(mktemp -d "$parent/.component-old.XXXXXX")"

    if ! cp -a "$source/." "$staged/"; then
        rm -rf -- "$staged" "$previous"
        return 1
    fi

    if [ -e "$destination" ] || [ -L "$destination" ]; then
        if ! mv -- "$destination" "$previous/original"; then
            rm -rf -- "$staged" "$previous"
            return 1
        fi
    fi

    if ! mv -- "$staged" "$destination"; then
        if [ -e "$previous/original" ] || [ -L "$previous/original" ]; then
            mv -- "$previous/original" "$destination"
        fi
        rm -rf -- "$staged"
        return 1
    fi

    rm -rf -- "$previous"
    echo "[OK] $destination"
}

deploy_components() {
    local target="$HOME/.local"

    echo "[INFO] Déploiement des composants"

    deploy_directory "$PLUGIN_DIR" \
        "$target/$QML_REL"

    deploy_directory "$PLASMOID_DIR" \
        "$target/share/plasma/plasmoids/com.github.mattanis.macosdock"

    deploy_directory \
        "$PROJECT_DIR/themes/plasma/WhiteSurLiquid-dark" \
        "$target/share/plasma/desktoptheme/WhiteSurLiquid-dark"

    deploy_directory \
        "$PROJECT_DIR/themes/aurorae/WhiteSur-Sharp-dark" \
        "$target/share/aurorae/themes/WhiteSur-Sharp-dark"

    deploy_directory \
        "$PROJECT_DIR/kwin/osd-reposition" \
        "$target/share/kwin/scripts/osd-reposition"
}


echo
echo "[INFO] Test du remplacement"

TEST_SOURCE="$WORK_DIR/test-source"
TEST_DEST="$WORK_DIR/test-destination"

mkdir -p "$TEST_SOURCE" "$TEST_DEST"

echo "ancienne-version" > "$TEST_DEST/version.txt"
echo "nouvelle-version" > "$TEST_SOURCE/version.txt"

deploy_directory "$TEST_SOURCE" "$TEST_DEST"

test "$(cat "$TEST_DEST/version.txt")" = "nouvelle-version"

if find "$WORK_DIR" -maxdepth 1 -name '.component-*' | grep -q .; then
    echo "[ERREUR] Répertoire temporaire non nettoyé"
    exit 1
fi

echo "[OK] Remplacement et nettoyage validés"


echo
echo "[INFO] Test d'une première installation"

TEST_DEST_FRESH="$WORK_DIR/test-fresh"

test ! -e "$TEST_DEST_FRESH"

deploy_directory "$TEST_SOURCE" "$TEST_DEST_FRESH"

test "$(cat "$TEST_DEST_FRESH/version.txt")" = "nouvelle-version"

if find "$WORK_DIR" -maxdepth 1 -name '.component-*' | grep -q .; then
    echo "[ERREUR] Répertoire temporaire non nettoyé"
    exit 1
fi

echo "[OK] Première installation validée"


echo
echo "[INFO] Test de restauration"

RESTORE_DEST="$WORK_DIR/test-restore"
RESTORE_BACKUP="$WORK_DIR/test-backup"

mkdir -p "$RESTORE_DEST"

echo "ancienne-version" > "$RESTORE_DEST/version.txt"

cp -a "$RESTORE_DEST" "$RESTORE_BACKUP"

deploy_directory "$TEST_SOURCE" "$RESTORE_DEST"

test "$(cat "$RESTORE_DEST/version.txt")" = "nouvelle-version"

rm -rf -- "$RESTORE_DEST"
mv -- "$RESTORE_BACKUP" "$RESTORE_DEST"

test "$(cat "$RESTORE_DEST/version.txt")" = "ancienne-version"

echo "[OK] Restauration validée"

echo "[INFO] Aucun fichier du bureau actif n'a été modifié."
echo "[INFO] Le déploiement n'est pas encore implémenté."
