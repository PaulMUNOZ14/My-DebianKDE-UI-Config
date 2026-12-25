#!/usr/bin/env bash
# Vérifie les modes sans modification, les erreurs d'arguments et les refus
# de validation de HOME et des chemins.

set -Eeuo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"

case_help_without_arguments() {
    case_env help

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 0 bash "$PROJECT_DIR/install.sh"
    assert_contains "$LAST_OUTPUT" "Usage : install.sh --check"
    assert_contains "$LAST_OUTPUT" "Sans argument, affiche cette aide et ne modifie rien."

    assert_eq "$(snapshot_home "$HOME")" "$before" "HOME inchangé après aide"
}

case_invalid_arguments() {
    case_env args

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 2 bash "$PROJECT_DIR/install.sh" --option-inconnue
    assert_contains "$LAST_OUTPUT" "Option inconnue"

    run_cmd 2 bash "$PROJECT_DIR/scripts/install-offline.sh"
    assert_contains "$LAST_OUTPUT" "Aucun mode indiqué"

    run_cmd 2 bash "$PROJECT_DIR/scripts/install-offline.sh" --option-inconnue
    assert_contains "$LAST_OUTPUT" "Option inconnue"

    run_cmd 0 bash "$PROJECT_DIR/scripts/install-offline.sh" --help
    assert_contains "$LAST_OUTPUT" "Le point d'entrée officiel est : bash install.sh --install"

    run_cmd 2 bash "$PROJECT_DIR/scripts/backup.sh" --option-inconnue
    assert_contains "$LAST_OUTPUT" "Option inconnue"

    run_cmd 1 bash "$PROJECT_DIR/dock/plasmoid/install.sh"
    assert_contains "$LAST_OUTPUT" "désactivé dans ce dépôt"

    assert_eq "$(snapshot_home "$HOME")" "$before" "HOME inchangé après arguments invalides"
}

case_check_without_modification() {
    case_env check

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 0 bash "$PROJECT_DIR/install.sh" --check
    assert_contains "$LAST_OUTPUT" "Compilation et préparation réussies"
    assert_contains "$LAST_OUTPUT" "Widgets UI validés"
    assert_contains "$LAST_OUTPUT" "Métadonnées des thèmes validées"
    assert_contains "$LAST_OUTPUT" "Vérification terminée avec succès"
    assert_contains "$LAST_OUTPUT" "Aucune modification effectuée"

    assert_eq "$(snapshot_home "$HOME")" "$before" "HOME inchangé après --check"
    assert_absent "$HOME/.local/share/debian-desktop-setup"

    run_cmd 0 bash "$PROJECT_DIR/scripts/install-offline.sh" --check
    assert_contains "$LAST_OUTPUT" "Vérification terminée avec succès"
    assert_eq "$(snapshot_home "$HOME")" "$before" "HOME inchangé après install-offline --check"
    assert_absent "$HOME/.local/share/debian-desktop-setup"
}

case_dry_run_without_modification() {
    case_env dryrun

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 0 bash "$PROJECT_DIR/install.sh" --dry-run
    assert_contains "$LAST_OUTPUT" "Compilation et préparation réussies"
    assert_contains "$LAST_OUTPUT" "Widgets UI validés"
    assert_contains "$LAST_OUTPUT" "Métadonnées des thèmes validées"
    assert_contains "$LAST_OUTPUT" "Sauvegarde complète unique"
    assert_contains "$LAST_OUTPUT" "config/managed-paths.txt"
    assert_contains "$LAST_OUTPUT" "Simulation terminée. Aucune modification effectuée."

    assert_eq "$(snapshot_home "$HOME")" "$before" "HOME inchangé après --dry-run"
    assert_absent "$HOME/.local/share/debian-desktop-setup"

    run_cmd 0 bash "$PROJECT_DIR/scripts/install-offline.sh" --dry-run
    assert_contains "$LAST_OUTPUT" "Simulation terminée. Aucune modification effectuée."
    assert_eq "$(snapshot_home "$HOME")" "$before" "HOME inchangé après install-offline --dry-run"
    assert_absent "$HOME/.local/share/debian-desktop-setup"
}

case_check_missing_dependency_fails() {
    case_env missingdep

    local before
    before="$(snapshot_home "$HOME")"

    cat > "$CASE_BASE/stub/dpkg-query" <<'EOF'
#!/bin/sh
if [ "${1:-}" = "-W" ]; then
    printf 'not-installed'
    exit 0
fi
exec /usr/bin/dpkg-query "$@"
EOF
    chmod 755 -- "$CASE_BASE/stub/dpkg-query"

    run_cmd 1 bash "$PROJECT_DIR/install.sh" --check
    assert_contains "$LAST_OUTPUT" "Paquet manquant"
    assert_contains "$LAST_OUTPUT" "Vérification terminée en échec"

    run_cmd 1 bash "$PROJECT_DIR/install.sh" --dry-run
    assert_contains "$LAST_OUTPUT" "Paquet manquant"
    assert_contains "$LAST_OUTPUT" "Simulation impossible"

    assert_eq "$(snapshot_home "$HOME")" "$before" "HOME inchangé après échec --check"
    assert_absent "$HOME/.local/share/debian-desktop-setup"
}

case_home_and_symlink_refusals() {
    case_env refus

    mkdir -p -- "$CASE_BASE/realhome" "$CASE_BASE/external"
    chmod 700 -- "$CASE_BASE/realhome"
    ln -s -- "$CASE_BASE/realhome" "$CASE_BASE/linkhome"

    run_cmd 1 env HOME="$CASE_BASE/linkhome" bash "$PROJECT_DIR/scripts/backup.sh"
    assert_contains "$LAST_OUTPUT" "HOME ne doit pas être un lien symbolique"

    mkdir -p -- "$CASE_BASE/ancestor-real/home"
    chmod 700 -- "$CASE_BASE/ancestor-real/home"
    ln -s -- "$CASE_BASE/ancestor-real" "$CASE_BASE/ancestor-link"

    run_cmd 1 env HOME="$CASE_BASE/ancestor-link/home" \
        bash "$PROJECT_DIR/scripts/backup.sh"
    assert_contains "$LAST_OUTPUT" "Composant symbolique interdit dans HOME"

    run_cmd 1 env HOME="$CASE_BASE/realhome/" bash "$PROJECT_DIR/scripts/backup.sh"
    assert_contains "$LAST_OUTPUT" "HOME ne doit pas se terminer par /"

    run_cmd 1 env HOME="$CASE_BASE/realhome/../realhome" bash "$PROJECT_DIR/scripts/backup.sh"
    assert_contains "$LAST_OUTPUT" "HOME doit être un chemin canonique"

    run_cmd 1 env HOME="/" bash "$PROJECT_DIR/scripts/backup.sh"
    assert_contains "$LAST_OUTPUT" "HOME ne peut pas être la racine"

    ln -s -- "$CASE_BASE/external" "$HOME/.config"

    run_cmd 1 bash "$PROJECT_DIR/scripts/backup.sh"
    assert_contains "$LAST_OUTPUT" "Dossier parent symbolique interdit"
    if [[ -n "$(find "$CASE_BASE/external" -mindepth 1 -print -quit)" ]]; then
        fail_test "Le dossier externe a été modifié via le lien parent."
    fi

    run_cmd 1 bash "$PROJECT_DIR/install.sh" --install
    assert_contains "$LAST_OUTPUT" "Dossier parent symbolique interdit"
    if [[ -n "$(find "$CASE_BASE/external" -mindepth 1 -print -quit)" ]]; then
        fail_test "L'installation a modifié le dossier externe via le lien parent."
    fi
    assert_absent "$HOME/.local/share/debian-desktop-setup"

    cat > "$CASE_BASE/stub/id" <<'EOF'
#!/bin/sh
printf '0\n'
EOF
    chmod 755 -- "$CASE_BASE/stub/id"

    run_cmd 1 bash "$PROJECT_DIR/install.sh" --help
    assert_contains "$LAST_OUTPUT" "Ne lance pas ce script avec sudo ou en root"
}

run_case "aide sans argument, aucune modification" case_help_without_arguments
run_case "arguments invalides refusés" case_invalid_arguments
run_case "--check sans modification et compilation du dock" case_check_without_modification
run_case "--dry-run et install-offline --dry-run sans modification" case_dry_run_without_modification
run_case "--check échoue si une dépendance obligatoire manque" case_check_missing_dependency_fails
run_case "HOME invalide, racine, liens parents et sudo refusés" case_home_and_symlink_refusals

tests_finish
