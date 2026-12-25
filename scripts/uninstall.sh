#!/usr/bin/env bash
# Désinstallation par restauration vérifiée de l'état pré-installation.
# Aucune suppression aveugle : la restauration s'appuie sur une sauvegarde
# complète et ne touche qu'aux chemins gérés.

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
Usage : uninstall.sh --check [sauvegarde]
        uninstall.sh --apply [sauvegarde]
        uninstall.sh --list
        uninstall.sh --help

--check vérifie la restauration pré-installation sans modifier HOME.
--apply restaure l'état pré-installation des chemins gérés (session KDE
        fermée), sans supprimer les fichiers personnels non gérés ni les
        sauvegardes. Sans argument, la plus ancienne sauvegarde complète
        est utilisée.
--list affiche les sauvegardes présentes dans le dossier officiel.
--help affiche cette aide.
EOF
}

if [[ $# -eq 0 ]]; then
    usage >&2
    exit 2
fi

MODE="$1"
shift

case "$MODE" in
    --check|--apply)
        if [[ $# -gt 1 ]]; then
            echo "[ERREUR] Arguments en trop pour $MODE." >&2
            usage >&2
            exit 2
        fi
        BACKUP_ARG="${1:-}"
        ;;
    --list)
        if [[ $# -ne 0 ]]; then
            echo "[ERREUR] Arguments en trop pour $MODE." >&2
            usage >&2
            exit 2
        fi
        BACKUP_ARG=""
        ;;
    --help|-h)
        if [[ $# -ne 0 ]]; then
            echo "[ERREUR] Arguments en trop pour $MODE." >&2
            usage >&2
            exit 2
        fi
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

BACKUP_ROOT="$HOME/.local/share/debian-desktop-setup/backups"

if ! debian_ui_check_parent_symlinks \
    "$HOME" ".local/share/debian-desktop-setup/backups/placeholder"
then
    exit 1
fi

if [[ -L "$BACKUP_ROOT" ]]; then
    debian_ui_error "Le dossier de sauvegardes ne doit pas être un lien symbolique : $BACKUP_ROOT"
    exit 1
fi

backup_structure_complete() {
    local directory="$1"

    [[ ! -L "$directory" && -d "$directory" ]] || return 1
    [[ ! -L "$directory/.complete" && -f "$directory/.complete" ]] || return 1
    [[ ! -L "$directory/manifest.tsv" && -f "$directory/manifest.tsv" ]] || return 1
    [[ ! -L "$directory/restore-data" && -d "$directory/restore-data" ]] || return 1

    return 0
}

if [[ "$MODE" == "--list" ]]; then
    if [[ ! -d "$BACKUP_ROOT" ]]; then
        debian_ui_info "Aucune sauvegarde dans : $BACKUP_ROOT"
        exit 0
    fi

    found=0
    shopt -s nullglob
    for directory in "$BACKUP_ROOT"/*; do
        if [[ -L "$directory" || ! -d "$directory" ]]; then
            continue
        fi
        found=1
        name="$(basename -- "$directory")"
        if backup_structure_complete "$directory"; then
            echo "[OK] complète   $name"
        else
            echo "[ATTENTION] incomplète $name"
        fi
    done
    shopt -u nullglob

    if [[ "$found" -eq 0 ]]; then
        debian_ui_info "Aucune sauvegarde dans : $BACKUP_ROOT"
    fi
    exit 0
fi

find_oldest_complete_backup() {
    local directory
    local -a found=()
    local line

    if [[ ! -d "$BACKUP_ROOT" ]]; then
        return 1
    fi

    shopt -s nullglob
    for directory in "$BACKUP_ROOT"/*; do
        if [[ -L "$directory" || ! -d "$directory" ]]; then
            continue
        fi
        if ! backup_structure_complete "$directory"; then
            continue
        fi
        found+=("$directory")
    done
    shopt -u nullglob

    if [[ "${#found[@]}" -eq 0 ]]; then
        return 1
    fi

    while IFS= read -r line; do
        printf '%s\n' "$line"
        return 0
    done < <(printf '%s\n' "${found[@]}" | LC_ALL=C sort)

    return 1
}

if [[ -n "$BACKUP_ARG" ]]; then
    debian_ui_validate_backup "$BACKUP_ARG" || exit 1
    SELECTED_BACKUP="$DEBIAN_UI_VALIDATED_BACKUP"
else
    if ! SELECTED_BACKUP="$(find_oldest_complete_backup)"; then
        debian_ui_error "Aucune sauvegarde complète trouvée dans : $BACKUP_ROOT"
        debian_ui_error "La désinstallation refuse toute suppression aveugle."
        debian_ui_info "Restaure manuellement une sauvegarde ou indique son chemin :"
        debian_ui_info "  bash scripts/uninstall.sh --check <sauvegarde>"
        exit 1
    fi
    debian_ui_validate_backup "$SELECTED_BACKUP" || exit 1
    SELECTED_BACKUP="$DEBIAN_UI_VALIDATED_BACKUP"
fi

debian_ui_info "Sauvegarde pré-installation sélectionnée : $SELECTED_BACKUP"
debian_ui_info "Les sauvegardes ne seront pas supprimées."
debian_ui_info "Seuls les chemins gérés par le projet seront restaurés."

if [[ "$MODE" == "--check" ]]; then
    bash "$PROJECT_DIR/scripts/restore.sh" --check "$SELECTED_BACKUP"
    exit $?
fi

if ! debian_ui_require_no_plasma; then
    exit 1
fi

bash "$PROJECT_DIR/scripts/restore.sh" --apply "$SELECTED_BACKUP"
exit $?
