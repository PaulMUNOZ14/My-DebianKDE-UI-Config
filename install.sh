#!/usr/bin/env bash
# Point d'entrée officiel de My-DebianKDE-UI-Config.
# Sans argument, affiche l'aide et ne modifie rien.

set -Eeuo pipefail

if [[ "$(id -u)" -eq 0 ]]; then
    echo "[ERREUR] Ne lance pas ce script avec sudo ou en root." >&2
    echo "[INFO] Utilise ton compte utilisateur KDE habituel." >&2
    exit 1
fi

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=scripts/common.sh
source "$PROJECT_DIR/scripts/common.sh"

usage() {
    cat <<'EOF'
Usage : install.sh --check
        install.sh --dry-run
        install.sh --install
        install.sh --help

Sans argument, affiche cette aide et ne modifie rien.

--check     vérifie les prérequis, les dépendances et la configuration sans
            aucune modification (code non nul si un prérequis obligatoire manque).
--dry-run   effectue les mêmes vérifications que --check puis affiche les
            opérations prévues, sans aucune modification.
--install   effectue l'installation réelle des composants UI et des
            configurations KDE. Une sauvegarde complète unique est créée avant
            toute modification. La session Plasma/KWin doit être complètement
            fermée. Aucun paquet n'est installé et aucun redémarrage n'est lancé.

Modes internes disponibles pour le débogage isolé :
  bash scripts/install-offline.sh --apply
EOF
}

if [[ $# -eq 0 ]]; then
    usage
    exit 0
fi

if [[ $# -gt 1 ]]; then
    echo "[ERREUR] Arguments en trop : $*" >&2
    usage >&2
    exit 2
fi

case "$1" in
    --check)
        MODE="check"
        ;;
    --dry-run)
        MODE="dry-run"
        ;;
    --install)
        MODE="install"
        ;;
    --help|-h)
        usage
        exit 0
        ;;
    *)
        echo "[ERREUR] Option inconnue : $1" >&2
        usage >&2
        exit 2
        ;;
esac

debian_ui_validate_home || exit 1
MULTIARCH="$(debian_ui_multiarch)" || exit 1
debian_ui_load_managed_paths "$PROJECT_DIR" "$MULTIARCH" || exit 1

if [[ "$MODE" == "install" ]]; then
    exec bash "$PROJECT_DIR/scripts/install-offline.sh" --apply
fi

run_validation_checks() {
    local status=0

    if ! debian_ui_preflight "$PROJECT_DIR"; then
        status=1
    fi

    echo
    debian_ui_info "Vérification des composants UI"
    if [[ "$status" -eq 0 ]]; then
        if ! bash "$PROJECT_DIR/scripts/install-components.sh" --check; then
            status=1
        fi
    else
        debian_ui_warn "Compilation ignorée : des prérequis ou dépendances manquent."
    fi

    echo
    debian_ui_info "Vérification des configurations KDE"
    if [[ "$status" -eq 0 ]]; then
        if ! bash "$PROJECT_DIR/scripts/configure-kde.sh" --check; then
            status=1
        fi
    else
        debian_ui_warn "Validation des configurations ignorée après échec préalable."
    fi

    if [[ "$status" -eq 0 ]]; then
        echo
        debian_ui_info "Vérification du défilement natif KDE"
        if ! bash "$PROJECT_DIR/scripts/configure-scroll.sh" --check; then
            status=1
        fi
    fi

    return "$status"
}

echo "=========================================="
echo "       DEBIAN DESKTOP SETUP"
echo "=========================================="
echo
debian_ui_info "Mode : $MODE"
debian_ui_info "Dépôt : $PROJECT_DIR"
echo

if [[ "$MODE" == "check" || "$MODE" == "dry-run" ]]; then
    if ! run_validation_checks; then
        echo
        if [[ "$MODE" == "check" ]]; then
            debian_ui_error "Vérification terminée en échec."
            debian_ui_error "Corrige les prérequis ou dépendances manquants avant l'installation."
        else
            debian_ui_error "Simulation impossible : des prérequis ou dépendances manquent."
        fi
        exit 1
    fi

    echo
    if [[ "$MODE" == "check" ]]; then
        debian_ui_success "Vérification terminée avec succès."
        debian_ui_success "Aucune modification effectuée."
        exit 0
    fi

    debian_ui_success "Vérifications réussies : simulation sans modification."

    if ! debian_ui_check_all_parent_symlinks "$HOME"; then
        debian_ui_error "Simulation impossible : chemins parents symboliques détectés."
        exit 1
    fi
fi

# Mode simulation (--dry-run) : aucune modification de HOME ni du système.
echo
debian_ui_info "Opérations prévues (aucune n'est exécutée)"

echo "  - Sauvegarde complète unique dans :"
echo "      $HOME/.local/share/debian-desktop-setup/backups/<horodatage>-XXXXXX"
echo "  - Chemins gérés (source unique config/managed-paths.txt) :"
for relative in "${DEBIAN_UI_MANAGED_PATHS[@]}"; do
    echo "      $relative"
done
echo "  - Compilation du plugin Liquid Glass et validation des composants UI"
echo "  - Déploiement :"
echo "      ~/.local/lib/$MULTIARCH/qt6/qml/com/github/mattanis/macosdock/blur"
echo "      ~/.local/share/plasma/plasmoids/com.github.mattanis.macosdock"
echo "      ~/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark"
echo "      ~/.local/share/aurorae/themes/WhiteSur-Sharp-dark"
echo "      ~/.local/share/kwin/scripts/osd-reposition"
echo "      ~/.local/share/applications/dock-trash.desktop"
echo "      ~/.local/share/icons/hicolor/256x256/apps/com.github.mattanis.macosdock.png"
echo "  - Application des configurations KDE (avec repli du thème d'icônes si absent)"
echo "  - Nettoyage de l'ancien réglage QML_XHR_ALLOW_FILE_READ s'il correspond"
echo "  - Défilement central natif KDE : réglage différé à la prochaine session"
echo "    KWin (KWin est arrêté pendant l'installation réelle)"
echo "  - Rollback automatique en cas d'échec contrôlé après sauvegarde"
echo "  - Aucun paquet installé, aucun redémarrage automatique"
echo
if command -v pgrep >/dev/null 2>&1; then
    for process in plasmashell kwin_wayland kwin_x11; do
        if pgrep -u "$(id -u)" -x "$process" >/dev/null 2>&1; then
            debian_ui_warn "Processus actif détecté ($process) : l'installation réelle exige une session Plasma/KWin fermée."
        fi
    done
fi
echo
debian_ui_success "Simulation terminée. Aucune modification effectuée."
