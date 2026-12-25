#!/usr/bin/env bash
# Vérifie que la documentation couvre les exigences de la mission.

set -Eeuo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"

case_documentation() {
    case_env docs

    local readme="$PROJECT_DIR/README.md"
    local text
    assert_file "$readme"
    text="$(cat -- "$readme")"

    local required
    for required in \
        "Périmètre" \
        "Prérequis" \
        "--check" \
        "--dry-run" \
        "--install" \
        "Sauvegarde" \
        "Restauration" \
        "Désinstallation" \
        "Limitations" \
        "coupure électrique" \
        "Wayland" \
        "X11" \
        "autoscroll" \
        "KWin.readConfig" \
        "debugLogging" \
        "showOnlyCurrentScreen" \
        "Dolphin" \
        "SDDM" \
        "OsaWallpaper" \
        "repli" \
        "config/managed-paths.txt" \
        "scripts/configure-scroll.sh"
    do
        assert_contains "$text" "$required" "section ou terme README"
    done

    assert_contains "$text" "Aucun paquet n'est installé" "aucun paquet installé"
    assert_contains "$text" "rollback automatique" "rollback automatique"
    assert_contains "$text" "conserve toutes les sauvegardes" \
        "sauvegardes conservées"
}

run_case "documentation README complète" case_documentation

tests_finish
