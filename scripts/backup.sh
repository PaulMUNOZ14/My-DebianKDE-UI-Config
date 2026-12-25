#!/usr/bin/env bash
# Sauvegarde complète des chemins réellement gérés par l'installateur.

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
Usage : backup.sh [--print-path|--help]

Sans option, crée une sauvegarde horodatée des chemins gérés.
--print-path affiche uniquement le chemin de la sauvegarde sur la sortie
standard et redirige les journaux vers la sortie d'erreur.
--help affiche cette aide et ne modifie rien.
EOF
}

PRINT_PATH=false
if [[ $# -eq 0 ]]; then
    :
elif [[ $# -eq 1 && "$1" == "--print-path" ]]; then
    PRINT_PATH=true
elif [[ $# -eq 1 && ( "$1" == "--help" || "$1" == "-h" ) ]]; then
    usage
    exit 0
else
    echo "[ERREUR] Option inconnue ou arguments en trop : $*" >&2
    usage >&2
    exit 2
fi

debian_ui_validate_home || exit 1
MULTIARCH="$(debian_ui_multiarch)" || exit 1
debian_ui_load_managed_paths "$PROJECT_DIR" "$MULTIARCH" || exit 1

BACKUP_PARENT_REL=".local/share/debian-desktop-setup"
debian_ui_check_all_parent_symlinks "$HOME" || exit 1
debian_ui_check_parent_symlinks "$HOME" "$BACKUP_PARENT_REL/backups" || exit 1

BACKUP_ROOT="$HOME/$BACKUP_PARENT_REL/backups"
if [[ -L "$BACKUP_ROOT" ]]; then
    debian_ui_error "Le dossier de sauvegardes ne doit pas être un lien symbolique : $BACKUP_ROOT"
    exit 1
fi

# Identifier, avant toute création de dossier de sauvegarde, les dossiers
# parents des chemins gérés qui sont absents. Ils pourront être retirés lors
# d'une restauration s'ils sont restés vides, afin de retrouver l'état initial.
declare -a MISSING_PARENT_DIRS=()
declare -A MISSING_PARENT_SEEN=()

for relative in "${DEBIAN_UI_MANAGED_PATHS[@]}"; do
    IFS='/' read -r -a segments <<< "$relative"
    parent_relative=""
    last_index=$(( ${#segments[@]} - 1 ))

    for ((index = 0; index < last_index; index++)); do
        part="${segments[$index]}"
        [[ -z "$part" ]] && continue

        if [[ -z "$parent_relative" ]]; then
            parent_relative="$part"
        else
            parent_relative="$parent_relative/$part"
        fi

        if [[ -L "$HOME/$parent_relative" ]]; then
            debian_ui_error "Dossier parent symbolique interdit : $HOME/$parent_relative"
            exit 1
        fi

        if [[ ! -e "$HOME/$parent_relative" &&
              -z "${MISSING_PARENT_SEEN[$parent_relative]:-}" ]]; then
            MISSING_PARENT_SEEN["$parent_relative"]=1
            MISSING_PARENT_DIRS+=("$parent_relative")
        fi
    done
done

exec 3>&1
if [[ "$PRINT_PATH" == true ]]; then
    exec 1>&2
fi

umask 077

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
mkdir -p -- "$BACKUP_ROOT"
chmod 700 -- "$BACKUP_ROOT"

BACKUP_DIR="$(mktemp -d "$BACKUP_ROOT/$TIMESTAMP-XXXXXX")"
BACKUP_COMPLETE=false
LATEST_TMP=""

cleanup_partial_backup() {
    local status=$?
    trap - EXIT

    if [[ -n "$LATEST_TMP" && -e "$LATEST_TMP" ]]; then
        rm -f -- "$LATEST_TMP"
    fi

    if [[ "$BACKUP_COMPLETE" != true && -n "${BACKUP_DIR:-}" &&
          "$(dirname -- "$BACKUP_DIR")" == "$BACKUP_ROOT" ]]; then
        echo "[ATTENTION] Sauvegarde incomplète supprimée : $BACKUP_DIR" >&2
        rm -rf -- "$BACKUP_DIR"
    fi

    exit "$status"
}
trap cleanup_partial_backup EXIT

MANIFEST="$BACKUP_DIR/manifest.tsv"
MANIFEST_TMP="$BACKUP_DIR/manifest.tsv.tmp"
PARENTS_FILE="$BACKUP_DIR/parents.tsv"
PARENTS_TMP="$BACKUP_DIR/parents.tsv.tmp"
RESTORE_DATA="$BACKUP_DIR/restore-data"

mkdir -p -- "$RESTORE_DATA"

echo "=========================================="
echo "       SAUVEGARDE KDE PLASMA"
echo "=========================================="
echo
echo "[INFO] Source unique : config/managed-paths.txt"
echo "[INFO] Architecture : $MULTIARCH"
echo

: > "$MANIFEST_TMP"

for relative in "${DEBIAN_UI_MANAGED_PATHS[@]}"; do
    target="$HOME/$relative"
    state="absent"

    if [[ -L "$target" ]]; then
        state="symlink"
    elif [[ -f "$target" ]]; then
        state="file"
    elif [[ -d "$target" ]]; then
        state="directory"
    elif [[ -e "$target" ]]; then
        debian_ui_error "Type de fichier non géré : $target"
        exit 1
    fi

    printf '%s\t%s\n' "$state" "$relative" >> "$MANIFEST_TMP"

    if [[ "$state" == "absent" ]]; then
        continue
    fi

    destination="$RESTORE_DATA/$relative"
    mkdir -p -- "$(dirname -- "$destination")"
    cp -a -- "$target" "$destination"

    case "$state" in
        symlink)
            if [[ ! -L "$destination" ]]; then
                debian_ui_error "Copie de lien invalide : $destination"
                exit 1
            fi
            ;;
        file)
            if [[ ! -f "$destination" || -L "$destination" ]]; then
                debian_ui_error "Copie de fichier invalide : $destination"
                exit 1
            fi
            ;;
        directory)
            if [[ ! -d "$destination" || -L "$destination" ]]; then
                debian_ui_error "Copie de dossier invalide : $destination"
                exit 1
            fi
            ;;
    esac

    echo "[OK] $relative ($state)"
done

mv -f -- "$MANIFEST_TMP" "$MANIFEST"

: > "$PARENTS_TMP"
for relative in "${MISSING_PARENT_DIRS[@]}"; do
    printf 'absent\t%s\n' "$relative" >> "$PARENTS_TMP"
done
if [[ "${#MISSING_PARENT_DIRS[@]}" -gt 0 ]]; then
    LC_ALL=C sort -o "$PARENTS_TMP" "$PARENTS_TMP"
fi
mv -f -- "$PARENTS_TMP" "$PARENTS_FILE"

echo
echo "[OK] Manifeste de restauration créé"
echo "[OK] Données de restauration : $RESTORE_DATA"

if ! LATEST_TMP="$(mktemp "$BACKUP_ROOT/.latest.tmp.XXXXXX")"; then
    debian_ui_error "Impossible de créer le fichier temporaire de référence latest."
    exit 1
fi
printf '%s\n' "$BACKUP_DIR" > "$LATEST_TMP"
chmod 600 -- "$LATEST_TMP"

# Marquer complète uniquement après la préparation de latest ; en cas
# d'échec de mv, le trap supprime la sauvegarde et le temporaire.
touch "$BACKUP_DIR/.complete"
mv -T -f -- "$LATEST_TMP" "$BACKUP_ROOT/latest"
LATEST_TMP=""
BACKUP_COMPLETE=true

trap - EXIT

echo "[INFO] Sauvegarde terminée"
echo "[OK] Emplacement : $BACKUP_DIR"
echo "[OK] Référence : $BACKUP_ROOT/latest"
echo
echo "Aucune configuration originale n'a été modifiée."

if [[ "$PRINT_PATH" == true ]]; then
    printf '%s\n' "$BACKUP_DIR" >&3
fi
