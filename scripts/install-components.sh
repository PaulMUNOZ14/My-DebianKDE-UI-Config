#!/usr/bin/env bash
# Compilation, validation et déploiement des composants UI.
# --check compile et valide dans un dossier temporaire sans modifier HOME.
# --deploy déploie les composants après sauvegarde.

set -Eeuo pipefail

if [[ "$(id -u)" -eq 0 ]]; then
    echo "[ERREUR] Ne lance pas ce script avec sudo ou en root." >&2
    echo "[INFO] Utilise ton compte utilisateur KDE habituel." >&2
    exit 1
fi

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
# shellcheck source=scripts/common.sh
source "$PROJECT_DIR/scripts/common.sh"

usage() {
    cat <<'EOF'
Usage : install-components.sh [--check|--deploy|--help]

--check compile le dock et valide les composants dans un dossier temporaire
        sans modifier HOME.
--deploy déploie les composants dans ~/.local après sauvegarde complète.
--help affiche cette aide et ne modifie rien.
EOF
}

if [[ $# -gt 1 ]]; then
    echo "[ERREUR] Arguments en trop : $*" >&2
    usage >&2
    exit 2
fi

MODE="${1:---check}"

case "$MODE" in
    --check|--deploy) ;;
    --help|-h)
        usage
        exit 0
        ;;
    *)
        echo "[ERREUR] Option inconnue : $MODE" >&2
        usage >&2
        exit 2
        ;;
esac

debian_ui_validate_home || exit 1
MULTIARCH="$(debian_ui_multiarch)" || exit 1
debian_ui_load_managed_paths "$PROJECT_DIR" "$MULTIARCH" || exit 1

if ! debian_ui_missing_tools \
    cmake g++ make cp mv rm mkdir chmod mktemp find realpath grep python3
then
    exit 1
fi

PLUGIN_TARGET_REL=".local/lib/$MULTIARCH/qt6/qml/com/github/mattanis/macosdock/blur"
PLUGIN_STAGE_REL="${PLUGIN_TARGET_REL#.local/}"
PLASMOID_TARGET_REL=".local/share/plasma/plasmoids/com.github.mattanis.macosdock"
PLASMA_THEME_TARGET_REL=".local/share/plasma/desktoptheme/WhiteSurLiquid-dark"
AURORAE_THEME_TARGET_REL=".local/share/aurorae/themes/WhiteSur-Sharp-dark"
OSD_TARGET_REL=".local/share/kwin/scripts/osd-reposition"
LAUNCHER_TARGET_REL=".local/share/applications/dock-trash.desktop"
ICON_TARGET_REL=".local/share/icons/hicolor/256x256/apps/com.github.mattanis.macosdock.png"

COMPONENT_MANAGED_RELATIVE=(
    "$PLUGIN_TARGET_REL"
    "$PLASMOID_TARGET_REL"
    "$PLASMA_THEME_TARGET_REL"
    "$AURORAE_THEME_TARGET_REL"
    "$OSD_TARGET_REL"
    "$LAUNCHER_TARGET_REL"
    "$ICON_TARGET_REL"
)

for relative in "${COMPONENT_MANAGED_RELATIVE[@]}"; do
    if ! debian_ui_path_is_managed "$relative"; then
        debian_ui_error "Chemin non déclaré dans config/managed-paths.txt : $relative"
        exit 1
    fi
done

TEST_FAIL_DEPLOY_AFTER=""
if [[ "${DEBIAN_UI_TEST_MODE:-}" == "1" &&
      -n "${DEBIAN_UI_TEST_FAIL_DEPLOY_AFTER:-}" ]]; then
    if [[ ! "${DEBIAN_UI_TEST_FAIL_DEPLOY_AFTER}" =~ ^[0-9]+$ ]] ||
       [[ "${DEBIAN_UI_TEST_FAIL_DEPLOY_AFTER}" -lt 1 ]]; then
        debian_ui_error "Valeur invalide pour DEBIAN_UI_TEST_FAIL_DEPLOY_AFTER."
        exit 1
    fi
    TEST_FAIL_DEPLOY_AFTER="$DEBIAN_UI_TEST_FAIL_DEPLOY_AFTER"
fi

if [[ "$MODE" == "--deploy" ]]; then
    debian_ui_require_no_plasma || exit 1
fi

WORK_DIR=""
ROLLBACK_ARMED=false
DEPLOY_ARMED=false
BACKUP_DIR=""

rollback_on_failure() {
    local status=$?
    trap - EXIT

    if [[ "$status" -ne 0 && "$ROLLBACK_ARMED" == true &&
          "${DEBIAN_UI_OFFLINE_TRANSACTION:-}" != "1" ]]; then
        debian_ui_warn "Échec du déploiement : restauration automatique..."
        set +e
        if bash "$PROJECT_DIR/scripts/restore.sh" --apply "$BACKUP_DIR"; then
            debian_ui_success "Restauration automatique terminée."
        else
            debian_ui_error "Restauration automatique impossible."
            debian_ui_warn "Sauvegarde conservée : $BACKUP_DIR"
        fi
    fi

    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
        rm -rf -- "$WORK_DIR"
    fi

    exit "$status"
}
trap rollback_on_failure EXIT

WORK_DIR="$(mktemp -d)"

echo "[INFO] Compilation du plugin Liquid Glass"

cmake \
    -S "$PROJECT_DIR/dock/plasmoid" \
    -B "$WORK_DIR/build" \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DBUILD_PLUGIN_ONLY=ON

cmake --build "$WORK_DIR/build" --parallel 2

echo "[INFO] Installation temporaire"

DESTDIR="$WORK_DIR/stage" cmake --install "$WORK_DIR/build"

PLUGIN_DIR="$WORK_DIR/stage/usr/$PLUGIN_STAGE_REL"

if [[ ! -s "$PLUGIN_DIR/libdockblurplugin.so" ]]; then
    debian_ui_error "Plugin compilé absent : libdockblurplugin.so"
    exit 1
fi
if [[ ! -s "$PLUGIN_DIR/qmldir" ]]; then
    debian_ui_error "Module QML compilé absent : qmldir"
    exit 1
fi

echo "[INFO] Préparation du plasmoid"

PLASMOID_DIR="$WORK_DIR/plasmoid"
mkdir -p "$PLASMOID_DIR"

cp -a "$PROJECT_DIR/dock/plasmoid/contents" "$PLASMOID_DIR/"
cp -a "$PROJECT_DIR/dock/plasmoid/metadata.json" "$PLASMOID_DIR/"

if [[ ! -s "$PLASMOID_DIR/contents/ui/main.qml" ]]; then
    debian_ui_error "Plasmoid préparé incomplet : main.qml"
    exit 1
fi
if [[ ! -s "$PLASMOID_DIR/metadata.json" ]]; then
    debian_ui_error "Plasmoid préparé incomplet : metadata.json"
    exit 1
fi

echo "[INFO] Préparation des thèmes, de l'OSD et des ressources"

for directory in \
    "$PROJECT_DIR/themes/plasma/WhiteSurLiquid-dark" \
    "$PROJECT_DIR/themes/aurorae/WhiteSur-Sharp-dark" \
    "$PROJECT_DIR/kwin/osd-reposition"
do
    if [[ ! -d "$directory" ]]; then
        debian_ui_error "Dossier source absent : $directory"
        exit 1
    fi
done

LAUNCHER_SOURCE="$PROJECT_DIR/launchers/dock-trash.desktop"
ICON_SOURCE="$PROJECT_DIR/dock/plasmoid/contents/icons/com.github.mattanis.macosdock.png"

if [[ ! -s "$LAUNCHER_SOURCE" ]]; then
    debian_ui_error "Lanceur source absent : $LAUNCHER_SOURCE"
    exit 1
fi
if [[ ! -s "$ICON_SOURCE" ]]; then
    debian_ui_error "Icône source absente : $ICON_SOURCE"
    exit 1
fi

if ! python3 - \
    "$PROJECT_DIR/dock/plasmoid/metadata.json" \
    "$PROJECT_DIR/kwin/osd-reposition/metadata.json" \
    "$PROJECT_DIR/themes/plasma/WhiteSurLiquid-dark/metadata.json" <<'PY'
import json
import sys
from pathlib import Path

expected_ids = {
    "com.github.mattanis.macosdock",
    "osd-reposition",
    "WhiteSurLiquid-dark",
}

found = set()
for raw_path in sys.argv[1:]:
    path = Path(raw_path)
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        print(f"[ERREUR] Métadonnées JSON invalides : {path} : {error}", file=sys.stderr)
        sys.exit(1)

    plugin = data.get("KPlugin") if isinstance(data, dict) else None
    if not isinstance(plugin, dict) or not plugin.get("Id"):
        print(f"[ERREUR] KPlugin.Id absent : {path}", file=sys.stderr)
        sys.exit(1)

    found.add(plugin["Id"])

if found != expected_ids:
    print("[ERREUR] Identifiants de composants inattendus.", file=sys.stderr)
    sys.exit(1)
PY
then
    exit 1
fi

echo
echo "[OK] Compilation et préparation réussies."
echo "[OK] Plugin : libdockblurplugin.so"
echo "[OK] Module QML : qmldir"
echo "[OK] Plasmoid préparé"

DEPLOY_COUNT=0

maybe_fail_deploy() {
    DEPLOY_COUNT=$((DEPLOY_COUNT + 1))

    if [[ "$DEPLOY_ARMED" != true ]]; then
        return 0
    fi

    if [[ -n "$TEST_FAIL_DEPLOY_AFTER" &&
          "$DEPLOY_COUNT" -ge "$TEST_FAIL_DEPLOY_AFTER" ]]; then
        debian_ui_error "Échec simulé du déploiement (composant $DEPLOY_COUNT)."
        exit 1
    fi

    return 0
}

deploy_directory() {
    local source="$1"
    local destination="$2"
    local parent
    local staged
    local previous

    if [[ ! -d "$source" || -L "$source" ]]; then
        debian_ui_error "Dossier source invalide : $source"
        return 1
    fi

    if find "$source" -type l -print -quit | grep -q .; then
        debian_ui_error "Lien symbolique non supporté dans un composant source : $source"
        return 1
    fi

    parent="$(dirname -- "$destination")"

    if [[ -L "$parent" ]]; then
        debian_ui_error "Dossier parent symbolique interdit : $parent"
        return 1
    fi

    if ! mkdir -p -- "$parent"; then
        debian_ui_error "Impossible de créer le dossier : $parent"
        return 1
    fi

    if ! staged="$(mktemp -d "$parent/.component-new.XXXXXX")"; then
        debian_ui_error "Impossible de créer le dossier temporaire dans : $parent"
        return 1
    fi

    if ! chmod 755 -- "$staged"; then
        rm -rf -- "$staged"
        return 1
    fi

    if ! previous="$(mktemp -d "$parent/.component-old.XXXXXX")"; then
        rm -rf -- "$staged"
        debian_ui_error "Impossible de créer le dossier de sauvegarde locale."
        return 1
    fi

    if ! cp -a -- "$source/." "$staged/"; then
        rm -rf -- "$staged" "$previous"
        debian_ui_error "Copie impossible : $source"
        return 1
    fi

    if ! chmod -R u+rwX,go+rX,go-w -- "$staged"; then
        rm -rf -- "$staged" "$previous"
        debian_ui_error "Normalisation des permissions impossible : $staged"
        return 1
    fi

    local had_previous=false

    if [[ -e "$destination" || -L "$destination" ]]; then
        if ! mv -T -- "$destination" "$previous/original"; then
            rm -rf -- "$staged" "$previous"
            debian_ui_error "Déplacement de l'ancien composant impossible : $destination"
            return 1
        fi
        had_previous=true
    fi

    if ! mv -T -- "$staged" "$destination"; then
        debian_ui_error "Installation du composant impossible : $destination"
        if [[ "$had_previous" == true ]]; then
            if mv -T -- "$previous/original" "$destination"; then
                if ! rm -rf -- "$previous"; then
                    debian_ui_warn "Dossier temporaire non supprimé : $previous"
                fi
            else
                debian_ui_error "Restauration de l'ancien composant impossible : $destination"
                debian_ui_error "Ancien composant conservé pour récupération : $previous/original"
            fi
        else
            if ! rm -rf -- "$previous"; then
                debian_ui_warn "Dossier temporaire non supprimé : $previous"
            fi
        fi
        if ! rm -rf -- "$staged"; then
            debian_ui_warn "Dossier temporaire non supprimé : $staged"
        fi
        return 1
    fi

    if ! rm -rf -- "$previous"; then
        debian_ui_error "Nettoyage de l'ancienne copie impossible : $previous"
        return 1
    fi

    maybe_fail_deploy
    echo "[OK] $destination"
    return 0
}

deploy_file() {
    local source="$1"
    local destination="$2"
    local mode="$3"

    debian_ui_atomic_install_file "$source" "$destination" "$mode" || return 1
    maybe_fail_deploy
    echo "[OK] $destination"
    return 0
}

deploy_components() {
    deploy_directory "$PLUGIN_DIR" "$HOME/$PLUGIN_TARGET_REL"
    deploy_directory "$PLASMOID_DIR" "$HOME/$PLASMOID_TARGET_REL"
    deploy_directory \
        "$PROJECT_DIR/themes/plasma/WhiteSurLiquid-dark" \
        "$HOME/$PLASMA_THEME_TARGET_REL"
    deploy_directory \
        "$PROJECT_DIR/themes/aurorae/WhiteSur-Sharp-dark" \
        "$HOME/$AURORAE_THEME_TARGET_REL"
    deploy_directory \
        "$PROJECT_DIR/kwin/osd-reposition" \
        "$HOME/$OSD_TARGET_REL"
    deploy_file "$LAUNCHER_SOURCE" "$HOME/$LAUNCHER_TARGET_REL" 644
    deploy_file "$ICON_SOURCE" "$HOME/$ICON_TARGET_REL" 644
}

echo
echo "[INFO] Test du remplacement"

# Les tests internes de deploy_directory ne dépendent pas du mode réel.
DEPLOY_COUNT=0
ROOT_TEST_SOURCE="$WORK_DIR/test-source"
TEST_DEST="$WORK_DIR/test-destination"

mkdir -p "$ROOT_TEST_SOURCE" "$TEST_DEST"
echo "ancienne-version" > "$TEST_DEST/version.txt"
echo "nouvelle-version" > "$ROOT_TEST_SOURCE/version.txt"

TEST_SOURCE="$ROOT_TEST_SOURCE"
deploy_directory "$TEST_SOURCE" "$TEST_DEST"

if [[ "$(cat "$TEST_DEST/version.txt")" != "nouvelle-version" ]]; then
    debian_ui_error "Remplacement du composant de test invalide."
    exit 1
fi

if find "$WORK_DIR" -maxdepth 1 -name '.component-*' | grep -q .; then
    debian_ui_error "Répertoire temporaire non nettoyé."
    exit 1
fi

echo "[OK] Remplacement et nettoyage validés"

echo
echo "[INFO] Test d'une première installation"

TEST_DEST_FRESH="$WORK_DIR/test-fresh"

if [[ -e "$TEST_DEST_FRESH" || -L "$TEST_DEST_FRESH" ]]; then
    debian_ui_error "La cible de test ne doit pas exister."
    exit 1
fi

deploy_directory "$TEST_SOURCE" "$TEST_DEST_FRESH"

if [[ "$(cat "$TEST_DEST_FRESH/version.txt")" != "nouvelle-version" ]]; then
    debian_ui_error "Première installation de test invalide."
    exit 1
fi

if find "$WORK_DIR" -maxdepth 1 -name '.component-*' | grep -q .; then
    debian_ui_error "Répertoire temporaire non nettoyé."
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

if [[ "$(cat "$RESTORE_DEST/version.txt")" != "nouvelle-version" ]]; then
    debian_ui_error "Remplacement de test invalide."
    exit 1
fi

rm -rf -- "$RESTORE_DEST"
mv -- "$RESTORE_BACKUP" "$RESTORE_DEST"

if [[ "$(cat "$RESTORE_DEST/version.txt")" != "ancienne-version" ]]; then
    debian_ui_error "Restauration de test invalide."
    exit 1
fi

echo "[OK] Restauration validée"

DEPLOY_COUNT=0

if [[ "$MODE" == "--deploy" ]]; then
    echo
    debian_ui_check_all_parent_symlinks "$HOME" || exit 1

    debian_ui_acquire_backup "$PROJECT_DIR" || exit 1
    BACKUP_DIR="$DEBIAN_UI_ACQUIRED_BACKUP"

    if [[ "$DEBIAN_UI_ACQUIRED_BACKUP_SOURCE" == "created" ]]; then
        debian_ui_info "Sauvegarde complète créée : $BACKUP_DIR"
    else
        debian_ui_info "Utilisation de la sauvegarde existante : $BACKUP_DIR"
    fi

    ROLLBACK_ARMED=true
    DEPLOY_ARMED=true

    echo
    echo "[INFO] Déploiement des composants"
    deploy_components

    ROLLBACK_ARMED=false
    DEPLOY_ARMED=false
    echo
    echo "[OK] Composants UI installés dans ~/.local."
    echo "[OK] Sauvegarde conservée : $BACKUP_DIR"
else
    echo
    echo "[INFO] Aucun fichier du bureau actif n'a été modifié."
    echo "[INFO] Déploiement disponible avec --deploy."
fi
