#!/usr/bin/env bash
# Tests de sauvegarde sur HOME temporaire.

set -Eeuo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"

seed_backup_home() {
    mkdir -p \
        "$HOME/.config/environment.d" \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/solid" \
        "$HOME/Documents"

    printf 'original-kdeglobals\n' > "$HOME/.config/kdeglobals"
    chmod 640 -- "$HOME/.config/kdeglobals"

    printf 'QML_XHR_ALLOW_FILE_READ=1\n' > "$HOME/.config/environment.d/99-kwin-qml.conf"
    chmod 644 -- "$HOME/.config/environment.d/99-kwin-qml.conf"

    printf 'external-kwinrc-original\n' > "$CASE_BASE/external-kwinrc"
    ln -s -- "$CASE_BASE/external-kwinrc" "$HOME/.config/kwinrc"

    printf 'theme-metadata\n' \
        > "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json"
    chmod 640 -- "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json"
    printf 'widget-svg\n' \
        > "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/solid/widget.svg"
    chmod 750 -- "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/solid"

    printf 'personal-config\n' > "$HOME/.config/my-personal.conf"
    printf 'personal-note\n' > "$HOME/Documents/notes.txt"
}

case_backup_states_and_preservation() {
    case_env backup
    seed_backup_home

    local before
    before="$(snapshot_home "$HOME")"

    local backup1
    backup1="$(create_backup)"

    case "$backup1" in
        "$HOME/.local/share/debian-desktop-setup/backups/"*) ;;
        *) fail_test "Chemin de sauvegarde hors dossier officiel : $backup1" ;;
    esac

    assert_dir "$backup1"
    assert_file "$backup1/.complete"
    assert_file "$backup1/manifest.tsv"
    assert_file "$backup1/parents.tsv"
    assert_dir "$backup1/restore-data"

    local expected_count
    expected_count="$(
        grep -cvE '^[[:space:]]*(#|$)' "$PROJECT_DIR/config/managed-paths.txt"
    )"
    assert_eq "$(wc -l < "$backup1/manifest.tsv" | tr -d '[:space:]')" \
        "$expected_count" "Nombre d'entrées du manifeste"

    assert_contains "$(cat "$backup1/manifest.tsv")" $'file\t.config/kdeglobals'
    assert_contains "$(cat "$backup1/manifest.tsv")" $'symlink\t.config/kwinrc'
    assert_contains "$(cat "$backup1/manifest.tsv")" \
        $'directory\t.local/share/plasma/desktoptheme/WhiteSurLiquid-dark'
    assert_contains "$(cat "$backup1/manifest.tsv")" \
        $'file\t.config/environment.d/99-kwin-qml.conf'
    assert_contains "$(cat "$backup1/manifest.tsv")" $'absent\t.config/kcminputrc'

    assert_file "$backup1/restore-data/.config/kdeglobals"
    assert_eq "$(cat "$backup1/restore-data/.config/kdeglobals")" \
        "original-kdeglobals" "Copie de kdeglobals"
    assert_link "$backup1/restore-data/.config/kwinrc" "$CASE_BASE/external-kwinrc"
    assert_file \
        "$backup1/restore-data/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json"
    assert_file \
        "$backup1/restore-data/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/solid/widget.svg"
    assert_eq "$(stat -c '%a' -- "$backup1/restore-data/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json")" \
        "640" "Mode copié de metadata.json"
    assert_absent "$backup1/restore-data/.config/kcminputrc"

    assert_contains "$(cat "$backup1/parents.tsv")" $'absent\t.local/lib'

    assert_eq "$(snapshot_home "$HOME")" "$before" "Sauvegarde sans modification du HOME hors sauvegarde"

    local backup2
    backup2="$(create_backup)"

    if [[ "$backup1" == "$backup2" ]]; then
        fail_test "La seconde sauvegarde doit être distincte."
    fi
    assert_dir "$backup1"
    assert_file "$backup2/.complete"
    assert_eq "$(backup_dirs_count)" "2" "Deux sauvegardes conservées"
    assert_eq "$(latest_backup_path)" "$backup2" "Référence latest"
    assert_eq "$(snapshot_home "$HOME")" "$before" "HOME inchangé après deux sauvegardes"
}

run_case "sauvegarde : états, manifeste, conservation et sauvegardes précédentes" \
    case_backup_states_and_preservation

tests_finish
