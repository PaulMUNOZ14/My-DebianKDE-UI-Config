#!/usr/bin/env bash
# Orchestrateur transactionnel de l'installation hors session graphique.
# Modes explicites uniquement : --apply effectue l'installation réelle.
# --check et --dry-run ne modifient jamais rien.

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
Usage : install-offline.sh --apply
        install-offline.sh --check
        install-offline.sh --dry-run
        install-offline.sh --help

--apply effectue l'installation réelle hors session Plasma/KWin :
        validation, sauvegarde complète unique, déploiement des composants,
        application des configurations KDE et rollback automatique en cas
        d'échec contrôlé.
--check et --dry-run sont strictement non destructifs et ne déclenchent
        jamais d'installation.
--help affiche cette aide.

Le point d'entrée officiel est : bash install.sh --install
EOF
}

if [[ $# -eq 0 ]]; then
    echo "[ERREUR] Aucun mode indiqué : aucune action effectuée." >&2
    usage >&2
    exit 2
fi

if [[ $# -gt 1 ]]; then
    echo "[ERREUR] Arguments en trop : $*" >&2
    usage >&2
    exit 2
fi

MODE="$1"

case "$MODE" in
    --check|--dry-run)
        exec bash "$PROJECT_DIR/install.sh" "$MODE"
        ;;
    --help|-h)
        usage
        exit 0
        ;;
    --apply)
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

debian_ui_require_no_plasma || exit 1
debian_ui_check_all_parent_symlinks "$HOME" || exit 1

TEST_FAIL_BEFORE_DEPLOY=false
if [[ "${DEBIAN_UI_TEST_MODE:-}" == "1" &&
      -n "${DEBIAN_UI_TEST_FAIL_BEFORE_DEPLOY:-}" ]]; then
    if [[ "${DEBIAN_UI_TEST_FAIL_BEFORE_DEPLOY}" != "1" ]]; then
        debian_ui_error "Valeur invalide pour DEBIAN_UI_TEST_FAIL_BEFORE_DEPLOY."
        exit 1
    fi
    TEST_FAIL_BEFORE_DEPLOY=true
fi

TRANSACTION_ACTIVE=false
BACKUP_DIR=""

rollback_on_failure() {
    local status=$?
    trap - EXIT

    if [[ "$status" -ne 0 && "$TRANSACTION_ACTIVE" == true && -n "$BACKUP_DIR" ]]; then
        debian_ui_warn "Installation interrompue : rollback automatique..."
        set +e
        unset DEBIAN_UI_BACKUP

        if bash "$PROJECT_DIR/scripts/restore.sh" --apply "$BACKUP_DIR"; then
            debian_ui_success "Rollback automatique terminé : état pré-installation rétabli."
            debian_ui_info "Sauvegarde conservée : $BACKUP_DIR"
        else
            debian_ui_error "Rollback automatique impossible."
            debian_ui_error "Données de récupération conservées :"
            debian_ui_info "  Sauvegarde : $BACKUP_DIR"
            debian_ui_info "  Vérifie les dossiers temporaires .debian-ui-restore-* dans HOME."
        fi
    fi

    exit "$status"
}
trap rollback_on_failure EXIT

echo "=========================================="
echo "   INSTALLATION UI - MODE TRANSACTIONNEL"
echo "=========================================="
echo
debian_ui_info "Mode : --apply (installation réelle hors session)"

if ! debian_ui_preflight "$PROJECT_DIR"; then
    debian_ui_error "Installation interrompue avant toute sauvegarde ou modification."
    exit 1
fi

echo
debian_ui_info "Validation préalable des composants et configurations (sans modification)"

export DEBIAN_UI_OFFLINE_TRANSACTION=1

bash "$PROJECT_DIR/scripts/install-components.sh" --check
bash "$PROJECT_DIR/scripts/configure-kde.sh" --check
bash "$PROJECT_DIR/scripts/configure-scroll.sh" --check

debian_ui_require_no_plasma || exit 1
debian_ui_check_all_parent_symlinks "$HOME" || exit 1

echo
debian_ui_info "Création de la sauvegarde complète unique"

# Toujours créer une sauvegarde fraîche pour cette transaction.
unset DEBIAN_UI_BACKUP
if ! BACKUP_DIR="$(bash "$PROJECT_DIR/scripts/backup.sh" --print-path)"; then
    debian_ui_error "Création de la sauvegarde impossible."
    exit 1
fi

if ! debian_ui_validate_backup "$BACKUP_DIR"; then
    debian_ui_error "La sauvegarde créée est invalide ou incomplète."
    exit 1
fi

BACKUP_DIR="$DEBIAN_UI_VALIDATED_BACKUP"
if [[ ! -f "$BACKUP_DIR/.complete" ]]; then
    debian_ui_error "Marqueur de sauvegarde complète absent."
    exit 1
fi

export DEBIAN_UI_BACKUP="$BACKUP_DIR"
TRANSACTION_ACTIVE=true

debian_ui_success "Sauvegarde confirmée : $BACKUP_DIR"

if [[ "$TEST_FAIL_BEFORE_DEPLOY" == true ]]; then
    debian_ui_error "Échec simulé avant déploiement (test isolé)."
    exit 1
fi

echo
debian_ui_info "Installation des composants UI"
bash "$PROJECT_DIR/scripts/install-components.sh" --deploy

echo
debian_ui_info "Application des configurations KDE"
bash "$PROJECT_DIR/scripts/configure-kde.sh" --apply

echo
debian_ui_info "Défilement central natif KDE"
bash "$PROJECT_DIR/scripts/configure-scroll.sh" --apply

TRANSACTION_ACTIVE=false
trap - EXIT

echo
debian_ui_success "Installation UI terminée."
debian_ui_success "Sauvegarde unique conservée : $BACKUP_DIR"
debian_ui_info "Aucun paquet n'a été installé et aucun redémarrage automatique n'a été lancé."
debian_ui_info "Pour ouvrir la nouvelle session : déconnecte-toi complètement de KDE"
debian_ui_info "ou redémarre, puis choisis la session Plasma Wayland (prioritaire)."
debian_ui_info "Après reconnexion, pour appliquer le défilement central natif :"
debian_ui_info "  bash \"$PROJECT_DIR/scripts/configure-scroll.sh\" --apply"
debian_ui_info "X11 n'est pas validé automatiquement ; Wayland est la cible prioritaire."
