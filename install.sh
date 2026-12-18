#!/usr/bin/env bash

set -Eeuo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_ROOT="$HOME/.local/share/debian-desktop-setup/backups"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"

MODE="install"

for arg in "$@"; do
    case "$arg" in
        --check) MODE="check" ;;
        --dry-run) MODE="dry-run" ;;
        --help|-h)
            echo "Usage: $0 [--check|--dry-run]"
            exit 0
            ;;
        *)
            echo "Option inconnue : $arg" >&2
            exit 1
            ;;
    esac
done

info() {
    printf '\033[1;36m[INFO]\033[0m %s\n' "$*"
}

success() {
    printf '\033[1;32m[OK]\033[0m %s\n' "$*"
}

warn() {
    printf '\033[1;33m[ATTENTION]\033[0m %s\n' "$*"
}

error() {
    printf '\033[1;31m[ERREUR]\033[0m %s\n' "$*" >&2
}

check_file() {
    if [[ -f "$PROJECT_DIR/$1" ]]; then
        success "Fichier présent : $1"
    else
        error "Fichier manquant : $1"
        return 1
    fi
}

check_directory() {
    if [[ -d "$PROJECT_DIR/$1" ]]; then
        success "Dossier présent : $1"
    else
        error "Dossier manquant : $1"
        return 1
    fi
}

echo "=========================================="
echo "       DEBIAN DESKTOP SETUP"
echo "=========================================="
echo

info "Mode : $MODE"
info "Dépôt : $PROJECT_DIR"

echo
info "Vérification du système"

if [[ ! -f /etc/debian_version ]]; then
    error "Ce programme nécessite Debian."
    exit 1
fi

source /etc/os-release

if [[ "${ID:-}" != "debian" ]]; then
    error "Distribution non prise en charge : ${PRETTY_NAME:-inconnue}"
    exit 1
fi

if [[ "${VERSION_ID:-}" != "13" ]]; then
    warn "Debian 13 est la version ciblée. Version détectée : ${VERSION_ID:-inconnue}"
fi

if ! command -v plasmashell >/dev/null 2>&1; then
    error "KDE Plasma n'est pas installé."
    exit 1
fi

success "Distribution : ${PRETTY_NAME}"
success "Plasma : $(plasmashell --version 2>/dev/null | head -n 1)"

echo
info "Vérification des composants du projet"

check_file "packages/apt-dependencies.txt"
check_file "packages/apt-build-dependencies.txt"
check_file "config/kde/kdeglobals"
check_file "config/kde/kwinrc"
check_file "config/kde/plasmarc"
check_file "config/kde/plasma-org.kde.plasma.desktop-appletsrc"
check_file "dock/plasmoid/metadata.json"
check_file "dock/plasmoid/CMakeLists.txt"
check_file "dock/plasmoid/src/qmldir"
check_file "kwin/osd-reposition/metadata.json"
check_file "kwin/osd-reposition/contents/ui/main.qml"
check_directory "themes/plasma/WhiteSurLiquid-dark"

echo
info "Vérification des outils nécessaires"

for tool in bash find grep sed awk; do
    if command -v "$tool" >/dev/null 2>&1; then
        success "$tool"
    else
        error "Outil manquant : $tool"
        exit 1
    fi
done

if [[ "$MODE" == "check" ]]; then
    echo
    success "Vérification terminée. Aucune modification effectuée."
    exit 0
fi

echo
info "Vérification des dépendances APT"

if [[ ! -f "$PROJECT_DIR/packages/apt-dependencies.txt" ]]; then
    error "Liste de dépendances absente."
    exit 1
fi

if [[ "$MODE" == "dry-run" ]]; then
    echo
    info "Paquets qui seront installés :"
    grep -Ev '^[[:space:]]*(#|$)' \
        "$PROJECT_DIR/packages/apt-dependencies.txt" || true

    echo
    info "Paquets de compilation supplémentaires :"
    grep -Ev '^[[:space:]]*(#|$)' \
        "$PROJECT_DIR/packages/apt-build-dependencies.txt" || true

    echo
    info "Sauvegarde prévue : $BACKUP_ROOT/$TIMESTAMP"
    info "Installation prévue :"
    echo "  - Dépendances KDE et Qt"
    echo "  - Polices Inter et JetBrains Mono"
    echo "  - Thème Plasma WhiteSurLiquid-dark"
    echo "  - Dock personnalisé et plugin Liquid Glass"
    echo "  - Script OSD KWin"
    echo "  - Configuration KDE"
    echo
    success "Simulation terminée. Aucune modification effectuée."
    exit 0
fi

echo
warn "L'installation complète sera implémentée après validation de cette base."
warn "Aucune configuration KDE n'a été modifiée."
warn "Aucun paquet n'a été installé."
