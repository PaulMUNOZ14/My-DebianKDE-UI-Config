#!/usr/bin/env bash
# Défilement central natif KDE : activation via l'API D-Bus de KWin
# et persistance dans kcminputrc lorsque les outils KDE sont disponibles.
# --check vérifie sans modifier.
# --apply active et persiste le défilement sur les souris compatibles détectées.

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
Usage : configure-scroll.sh [--check|--apply|--help]

--check vérifie la configuration de défilement sans rien modifier.
--apply active le défilement natif par maintien du bouton central sur les
        souris compatibles via KWin (D-Bus) et persiste le réglage dans
        kcminputrc lorsque kwriteconfig6 et kreadconfig6 sont disponibles.
--help affiche cette aide.

Ce réglage utilise le défilement natif KDE (libinput ScrollMethod=4) :
maintien du bouton du milieu puis déplacement de la souris. Il ne s'agit
pas de l'autoscroll continu de Windows, que KDE ne fournit pas.
EOF
}

if [[ $# -gt 1 ]]; then
    echo "[ERREUR] Arguments en trop : $*" >&2
    usage >&2
    exit 2
fi

MODE="${1:---check}"

case "$MODE" in
    --check|--apply) ;;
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

if ! debian_ui_path_is_managed ".config/kcminputrc"; then
    debian_ui_error ".config/kcminputrc absent de config/managed-paths.txt."
    exit 1
fi

if ! debian_ui_check_parent_symlinks "$HOME" ".config/kcminputrc"; then
    exit 1
fi

if ! debian_ui_missing_tools \
    busctl awk sed head cp mv rm mkdir chmod mktemp date realpath stat \
    dpkg-architecture bash
then
    exit 1
fi

SOURCE="$PROJECT_DIR/config/input/scroll.conf"

if [[ ! -f "$SOURCE" ]]; then
    debian_ui_error "Configuration absente : $SOURCE"
    exit 1
fi

VALUE="$(sed -n 's/^ScrollMethod=//p' "$SOURCE" | head -n 1)"

if [[ "$VALUE" != "4" ]]; then
    debian_ui_error "Méthode de défilement invalide dans config/input/scroll.conf."
    exit 1
fi

SERVICE="org.kde.KWin"
INTERFACE="org.kde.KWin.InputDevice"
BASE="/org/kde/KWin/InputDevice"
TARGET="$HOME/.config/kcminputrc"

if [[ -d "$TARGET" ]]; then
    debian_ui_error "La cible kcminputrc est un dossier ou un lien vers un dossier : $TARGET"
    exit 1
fi

kwin_is_active() {
    busctl --user status "$SERVICE" >/dev/null 2>&1
}

if ! kwin_is_active; then
    debian_ui_warn "KWin n'est pas actif : réglage du défilement central non appliqué."
    if [[ "$MODE" == "--apply" ]]; then
        debian_ui_info "Après reconnexion à KDE, exécute :"
        debian_ui_info "  bash \"$PROJECT_DIR/scripts/configure-scroll.sh\" --apply"
        debian_ui_info "Cela active le maintien du bouton central sur les souris compatibles."
    fi
    exit 0
fi

if [[ "$MODE" == "--apply" &&
      "${DEBIAN_UI_OFFLINE_TRANSACTION:-}" == "1" ]]; then
    debian_ui_error "KWin est actif pendant une transaction hors session."
    debian_ui_error "Réglage D-Bus refusé pour ne pas modifier une session active."
    exit 1
fi

if ! TREE="$(busctl --user tree --list "$SERVICE")"; then
    debian_ui_error "Impossible d'interroger les périphériques d'entrée KWin."
    exit 1
fi

mapfile -t DEVICES < <(
    awk -v base="$BASE/" '
        index($0, base) == 1 &&
        substr($0, length(base) + 1) ~ /^event[0-9]+$/ {
            print
        }
    ' <<< "$TREE"
)

get_property() {
    local device="$1"
    local property="$2"

    busctl --user get-property \
        "$SERVICE" "$device" "$INTERFACE" "$property"
}

decode_string() {
    local value="$1"

    if [[ "$value" == s\ \"*\"* ]]; then
        value="${value#s \"}"
        value="${value%\"}"
    fi

    printf '%s' "$value"
}

decode_uint() {
    local value="$1"

    if [[ "$value" == u\ * ]]; then
        value="${value#u }"
    fi

    printf '%s' "$value"
}

describe_bool() {
    case "$1" in
        "b true") printf 'activé' ;;
        "b false") printf 'désactivé' ;;
        *) printf '%s' "$1" ;;
    esac
}

name_is_safe() {
    local value="$1"

    if [[ -z "$value" ]]; then
        return 1
    fi

    case "$value" in
        *$'\n'*|*$'\t'*|*$'\r'*|*'['*|*']'*)
            return 1
            ;;
    esac

    return 0
}

declare -a COMPAT_DEVICES=()
declare -a COMPAT_NAMES=()
declare -a COMPAT_VENDORS=()
declare -a COMPAT_PRODUCTS=()
declare -a COMPAT_CURRENT=()

for device in "${DEVICES[@]}"; do
    if ! pointer="$(get_property "$device" pointer 2>/dev/null)"; then
        continue
    fi
    [[ "$pointer" == "b true" ]] || continue

    if ! supported="$(get_property "$device" supportsScrollOnButtonDown 2>/dev/null)"; then
        continue
    fi
    [[ "$supported" == "b true" ]] || continue

    if ! name_raw="$(get_property "$device" name)"; then
        debian_ui_error "Impossible de lire le nom du périphérique : $device"
        exit 1
    fi
    if ! current="$(get_property "$device" scrollOnButtonDown)"; then
        debian_ui_error "Impossible de lire le défilement actuel : $device"
        exit 1
    fi

    name="$(decode_string "$name_raw")"
    vendor_raw=""
    product_raw=""
    if ! vendor_raw="$(get_property "$device" vendor 2>/dev/null)"; then
        vendor_raw=""
    fi
    if ! product_raw="$(get_property "$device" product 2>/dev/null)"; then
        product_raw=""
    fi
    vendor="$(decode_uint "$vendor_raw")"
    product="$(decode_uint "$product_raw")"

    COMPAT_DEVICES+=("$device")
    COMPAT_NAMES+=("$name")
    COMPAT_VENDORS+=("$vendor")
    COMPAT_PRODUCTS+=("$product")
    COMPAT_CURRENT+=("$current")

    echo "[INFO] Périphérique : $name"
    echo "[INFO] Défilement par maintien du bouton central : $(describe_bool "$current")"
done

COUNT="${#COMPAT_DEVICES[@]}"

if [[ "$COUNT" -eq 0 ]]; then
    debian_ui_warn "Aucune souris compatible détectée."
    exit 0
fi

debian_ui_success "$COUNT périphérique(s) compatible(s)."

NEEDS_RUNTIME=0
for current in "${COMPAT_CURRENT[@]}"; do
    if [[ "$current" != "b true" ]]; then
        NEEDS_RUNTIME=1
        break
    fi
done

KWRITECONFIG=""
KREADCONFIG=""
if command -v kwriteconfig6 >/dev/null 2>&1; then
    KWRITECONFIG="$(command -v kwriteconfig6)"
fi
if command -v kreadconfig6 >/dev/null 2>&1; then
    KREADCONFIG="$(command -v kreadconfig6)"
fi

PERSISTENCE_AVAILABLE=true
if [[ -z "$KWRITECONFIG" || -z "$KREADCONFIG" ]]; then
    PERSISTENCE_AVAILABLE=false
    debian_ui_warn "kwriteconfig6 et/ou kreadconfig6 absents : persistance automatique ignorée."
fi

declare -a PERSIST_INDICES=()
NEEDS_PERSIST=0

if [[ "$PERSISTENCE_AVAILABLE" == true ]]; then
    index=0
    while [[ "$index" -lt "$COUNT" ]]; do
        name="${COMPAT_NAMES[$index]}"
        vendor="${COMPAT_VENDORS[$index]}"
        product="${COMPAT_PRODUCTS[$index]}"

        if [[ ! "$vendor" =~ ^[0-9]+$ || ! "$product" =~ ^[0-9]+$ ]]; then
            debian_ui_warn "Persistance ignorée pour un périphérique aux identifiants non exploitables : $name"
            index=$((index + 1))
            continue
        fi

        if ! name_is_safe "$name"; then
            debian_ui_warn "Persistance ignorée pour un nom de périphérique non sûr : $name"
            index=$((index + 1))
            continue
        fi

        persisted=""
        if ! persisted="$("$KREADCONFIG" \
            --file "$TARGET" \
            --group Libinput \
            --group "$vendor" \
            --group "$product" \
            --group "$name" \
            --key ScrollMethod 2>/dev/null)"; then
            persisted=""
        fi
        persisted="${persisted%$'\r'}"

        if [[ "$persisted" != "4" ]]; then
            PERSIST_INDICES+=("$index")
            NEEDS_PERSIST=1
        fi

        index=$((index + 1))
    done
fi

if [[ "$NEEDS_RUNTIME" -eq 0 && "$NEEDS_PERSIST" -eq 0 ]]; then
    if [[ "$PERSISTENCE_AVAILABLE" == true ]]; then
        debian_ui_success "Défilement central natif déjà actif et persistant."
    else
        debian_ui_success "Défilement central natif déjà actif."
        debian_ui_warn "Persistance kcminputrc non vérifiée : kwriteconfig6 ou kreadconfig6 absent."
    fi
    exit 0
fi

if [[ "$MODE" == "--check" ]]; then
    if [[ "$NEEDS_RUNTIME" -eq 1 ]]; then
        debian_ui_info "Activation D-Bus nécessaire sur au moins un périphérique."
    else
        debian_ui_info "Défilement déjà actif côté KWin."
    fi
    if [[ "$NEEDS_PERSIST" -eq 1 ]]; then
        debian_ui_info "Persistance kcminputrc nécessaire pour ${#PERSIST_INDICES[@]} périphérique(s)."
    elif [[ "$PERSISTENCE_AVAILABLE" == true ]]; then
        debian_ui_info "Persistance kcminputrc déjà présente."
    else
        debian_ui_info "Persistance automatique indisponible."
    fi
    echo "[INFO] Aucune modification effectuée."
    exit 0
fi

WORK_DIR=""
SNAPSHOT_DIR=""
NEW_TEMP=""
BACKUP_DIR=""
ROLLBACK_ARMED=false
OLD_MOVED=false
NEW_INSTALLED=false
declare -a ORIGINAL_DEVICES=()
declare -a ORIGINAL_VALUES=()

rollback_on_failure() {
    local status=$?
    local rollback_failed=0
    local index

    trap - EXIT

    if [[ "$status" -ne 0 && "$ROLLBACK_ARMED" == true ]]; then
        debian_ui_warn "Échec du réglage du défilement : annulation..."
        set +e

        for ((index = ${#ORIGINAL_DEVICES[@]} - 1; index >= 0; index--)); do
            if busctl --user set-property \
                "$SERVICE" "${ORIGINAL_DEVICES[$index]}" "$INTERFACE" \
                scrollOnButtonDown b "${ORIGINAL_VALUES[$index]}" >/dev/null 2>&1
            then
                echo "[OK] Réglage D-Bus rétabli : ${ORIGINAL_DEVICES[$index]}"
            else
                rollback_failed=1
                debian_ui_warn "Impossible de rétablir le défilement D-Bus : ${ORIGINAL_DEVICES[$index]}"
            fi
        done

        # Restaurer le fichier local indépendamment du rollback D-Bus.
        if [[ "$OLD_MOVED" == true ]]; then
            if [[ -e "$SNAPSHOT_DIR/original" || -L "$SNAPSHOT_DIR/original" ]]; then
                if mv -fT -- "$SNAPSHOT_DIR/original" "$TARGET"; then
                    OLD_MOVED=false
                    NEW_INSTALLED=false
                    echo "[OK] kcminputrc précédent rétabli."
                else
                    rollback_failed=1
                    debian_ui_error "Impossible de rétablir l'ancien kcminputrc."
                fi
            else
                rollback_failed=1
                debian_ui_error "Copie de l'ancien kcminputrc absente : $SNAPSHOT_DIR/original"
            fi
        elif [[ "$NEW_INSTALLED" == true ]]; then
            if rm -f -- "$TARGET"; then
                NEW_INSTALLED=false
            else
                rollback_failed=1
                debian_ui_error "Impossible de retirer le kcminputrc installé : $TARGET"
            fi
        fi

        if [[ "$rollback_failed" -eq 0 ]]; then
            if [[ -n "$NEW_TEMP" && ( -e "$NEW_TEMP" || -L "$NEW_TEMP" ) ]]; then
                if ! rm -f -- "$NEW_TEMP"; then
                    rollback_failed=1
                    debian_ui_warn "Fichier temporaire non supprimé : $NEW_TEMP"
                fi
            fi

            if [[ -n "$SNAPSHOT_DIR" && -d "$SNAPSHOT_DIR" && "$OLD_MOVED" == false ]]; then
                if ! rm -rf -- "$SNAPSHOT_DIR"; then
                    debian_ui_warn "Dossier de sauvegarde locale non supprimé : $SNAPSHOT_DIR"
                fi
            fi
        fi

        if [[ "$rollback_failed" -eq 0 ]]; then
            debian_ui_success "Annulation terminée."
        else
            debian_ui_error "Annulation partielle ou impossible."
            if [[ -n "$SNAPSHOT_DIR" && -d "$SNAPSHOT_DIR" ]]; then
                debian_ui_info "Copie locale conservée : $SNAPSHOT_DIR"
            fi
            if [[ -n "$BACKUP_DIR" ]]; then
                debian_ui_info "Sauvegarde complète conservée : $BACKUP_DIR"
            fi
        fi
    fi

    set +e
    if [[ -n "$NEW_TEMP" && ( -e "$NEW_TEMP" || -L "$NEW_TEMP" ) ]]; then
        rm -f -- "$NEW_TEMP"
    fi
    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" && ! -L "$WORK_DIR" ]]; then
        if ! rm -rf -- "$WORK_DIR"; then
            debian_ui_warn "Dossier de travail non supprimé : $WORK_DIR"
        fi
    fi

    exit "$status"
}
trap rollback_on_failure EXIT

WORK_DIR="$(mktemp -d)"
STAGED="$WORK_DIR/kcminputrc"

if [[ "$NEEDS_PERSIST" -eq 1 ]]; then
    if [[ -f "$TARGET" ]]; then
        if ! cp -- "$TARGET" "$STAGED"; then
            debian_ui_error "Copie de kcminputrc impossible : $TARGET"
            exit 1
        fi
    else
        : > "$STAGED"
    fi

    for index in "${PERSIST_INDICES[@]}"; do
        name="${COMPAT_NAMES[$index]}"
        vendor="${COMPAT_VENDORS[$index]}"
        product="${COMPAT_PRODUCTS[$index]}"

        if ! "$KWRITECONFIG" \
            --file "$STAGED" \
            --group Libinput \
            --group "$vendor" \
            --group "$product" \
            --group "$name" \
            --key ScrollMethod 4
        then
            debian_ui_error "Écriture de la configuration de défilement impossible : $name"
            exit 1
        fi

        staged_value=""
        if ! staged_value="$("$KREADCONFIG" \
            --file "$STAGED" \
            --group Libinput \
            --group "$vendor" \
            --group "$product" \
            --group "$name" \
            --key ScrollMethod 2>/dev/null)" || [[ "$staged_value" != "4" ]]; then
            debian_ui_error "Vérification de la configuration préparée impossible : $name"
            exit 1
        fi
    done

    echo "[OK] Configuration kcminputrc préparée."
fi

debian_ui_check_parent_symlinks "$HOME" ".config/kcminputrc" || exit 1
debian_ui_acquire_backup "$PROJECT_DIR" || exit 1
BACKUP_DIR="$DEBIAN_UI_ACQUIRED_BACKUP"

if [[ "$DEBIAN_UI_ACQUIRED_BACKUP_SOURCE" == "created" ]]; then
    debian_ui_info "Sauvegarde complète créée : $BACKUP_DIR"
else
    debian_ui_info "Utilisation de la sauvegarde existante : $BACKUP_DIR"
fi

ROLLBACK_ARMED=true

index=0
while [[ "$index" -lt "$COUNT" ]]; do
    current="${COMPAT_CURRENT[$index]}"
    if [[ "$current" != "b true" ]]; then
        device="${COMPAT_DEVICES[$index]}"
        name="${COMPAT_NAMES[$index]}"
        original_value="${current#b }"

        ORIGINAL_DEVICES+=("$device")
        ORIGINAL_VALUES+=("$original_value")

        if ! busctl --user set-property \
            "$SERVICE" "$device" "$INTERFACE" \
            scrollOnButtonDown b true; then
            debian_ui_error "Activation impossible : $name"
            exit 1
        fi

        if ! after="$(get_property "$device" scrollOnButtonDown)"; then
            debian_ui_error "Vérification impossible après activation : $name"
            exit 1
        fi

        if [[ "$after" != "b true" ]]; then
            debian_ui_error "Activation non confirmée : $name"
            exit 1
        fi

        echo "[OK] Défilement activé : $name"
    else
        echo "[OK] Défilement déjà actif : $name"
    fi

    index=$((index + 1))
done

if [[ "$NEEDS_PERSIST" -eq 1 ]]; then
    if [[ ! -d "$HOME/.config" ]]; then
        if ! mkdir -p -- "$HOME/.config"; then
            debian_ui_error "Impossible de créer le dossier de configuration : $HOME/.config"
            exit 1
        fi
    fi

    if ! NEW_TEMP="$(mktemp "$HOME/.config/.kcminputrc.new.XXXXXX")"; then
        debian_ui_error "Impossible de créer le fichier temporaire kcminputrc."
        exit 1
    fi

    if ! cp -- "$STAGED" "$NEW_TEMP" || ! chmod 600 -- "$NEW_TEMP"; then
        debian_ui_error "Préparation de kcminputrc impossible."
        exit 1
    fi

    if ! SNAPSHOT_DIR="$(mktemp -d "$HOME/.config/.debian-ui-scroll.XXXXXX")"; then
        debian_ui_error "Impossible de créer le dossier de sauvegarde locale kcminputrc."
        exit 1
    fi
    if ! chmod 700 -- "$SNAPSHOT_DIR"; then
        debian_ui_error "Permissions du dossier de sauvegarde locale invalides."
        exit 1
    fi

    if [[ -e "$TARGET" || -L "$TARGET" ]]; then
        if ! mv -T -- "$TARGET" "$SNAPSHOT_DIR/original"; then
            debian_ui_error "Déplacement de l'ancien kcminputrc impossible."
            exit 1
        fi
        OLD_MOVED=true
    fi

    if ! mv -T -- "$NEW_TEMP" "$TARGET"; then
        debian_ui_error "Remplacement atomique de kcminputrc impossible."
        exit 1
    fi
    NEW_TEMP=""
    NEW_INSTALLED=true

    for index in "${PERSIST_INDICES[@]}"; do
        name="${COMPAT_NAMES[$index]}"
        vendor="${COMPAT_VENDORS[$index]}"
        product="${COMPAT_PRODUCTS[$index]}"

        persisted=""
        if ! persisted="$("$KREADCONFIG" \
            --file "$TARGET" \
            --group Libinput \
            --group "$vendor" \
            --group "$product" \
            --group "$name" \
            --key ScrollMethod 2>/dev/null)" || [[ "$persisted" != "4" ]]; then
            debian_ui_error "Persistance non confirmée dans kcminputrc : $name"
            exit 1
        fi

        echo "[OK] Réglage persistant dans kcminputrc : $name"
    done
fi

ROLLBACK_ARMED=false

if [[ -n "$SNAPSHOT_DIR" && -d "$SNAPSHOT_DIR" ]]; then
    if ! rm -rf -- "$SNAPSHOT_DIR"; then
        debian_ui_warn "Ancienne copie kcminputrc non supprimée : $SNAPSHOT_DIR"
    fi
    SNAPSHOT_DIR=""
fi

if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
    if ! rm -rf -- "$WORK_DIR"; then
        debian_ui_warn "Dossier de travail non supprimé : $WORK_DIR"
    fi
    WORK_DIR=""
fi

trap - EXIT

echo "[OK] Défilement central natif KDE configuré."
echo "[OK] Sauvegarde conservée : $BACKUP_DIR"
