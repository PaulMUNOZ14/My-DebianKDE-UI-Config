#!/usr/bin/env bash
# Tests de restauration et de refus des sauvegardes invalides.

set -Eeuo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"

seed_restore_home() {
    mkdir -p \
        "$HOME/.config/environment.d" \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/solid" \
        "$HOME/Documents"

    printf 'original-kdeglobals\n' > "$HOME/.config/kdeglobals"
    chmod 640 -- "$HOME/.config/kdeglobals"

    printf 'QML_XHR_ALLOW_FILE_READ=1\n' > "$HOME/.config/environment.d/99-kwin-qml.conf"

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

case_restore_roundtrip() {
    case_env roundtrip
    seed_restore_home

    local backup
    backup="$(create_backup)"

    printf 'external-kdeglobals-personal\n' > "$CASE_BASE/external-kdeglobals"
    rm -f -- "$HOME/.config/kdeglobals"
    ln -s -- "$CASE_BASE/external-kdeglobals" "$HOME/.config/kdeglobals"

    rm -f -- "$HOME/.config/kwinrc"
    printf 'remplacement-kwinrc\n' > "$HOME/.config/kwinrc"

    rm -rf -- "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/solid"
    printf 'metadata-modifiee\n' \
        > "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json"
    printf 'extra\n' \
        > "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/extra.txt"

    printf 'nouveau-plasmashellrc\n' > "$HOME/.config/plasmashellrc"
    mkdir -p -- "$HOME/.local/share/applications"
    printf 'launcher\n' > "$HOME/.local/share/applications/dock-trash.desktop"
    mkdir -p \
        "$HOME/.local/lib/x86_64-linux-gnu/qt6/qml/com/github/mattanis/macosdock/blur"
    printf 'plugin\n' \
        > "$HOME/.local/lib/x86_64-linux-gnu/qt6/qml/com/github/mattanis/macosdock/blur/plugin.so"

    printf 'nouveau-personnel\n' > "$HOME/.config/new-personal.conf"

    local before_check
    before_check="$(snapshot_home "$HOME")"

    run_cmd 0 bash "$PROJECT_DIR/scripts/restore.sh" --check "$backup"
    assert_contains "$LAST_OUTPUT" "Sauvegarde valide. Aucune modification effectuée."
    assert_eq "$(snapshot_home "$HOME")" "$before_check" \
        "restore --check ne modifie pas HOME"

    run_cmd 0 bash "$PROJECT_DIR/scripts/restore.sh" --apply "$backup"
    assert_contains "$LAST_OUTPUT" "Restauration terminée."

    assert_file "$HOME/.config/kdeglobals"
    assert_eq "$(cat "$HOME/.config/kdeglobals")" "original-kdeglobals" \
        "Contenu kdeglobals restauré"
    assert_mode "$HOME/.config/kdeglobals" "640"
    assert_eq "$(cat "$CASE_BASE/external-kdeglobals")" \
        "external-kdeglobals-personal" "Cible externe de kdeglobals intacte"

    assert_link "$HOME/.config/kwinrc" "$CASE_BASE/external-kwinrc"
    assert_eq "$(cat "$CASE_BASE/external-kwinrc")" "external-kwinrc-original" \
        "Cible externe de kwinrc intacte"

    assert_file \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json"
    assert_eq \
        "$(cat "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json")" \
        "theme-metadata" "Métadonnées du thème restaurées"
    assert_mode \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json" "640"
    assert_file \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/solid/widget.svg"
    assert_mode \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/solid" "750"
    assert_absent \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/extra.txt"

    assert_absent "$HOME/.config/plasmashellrc"
    assert_absent "$HOME/.local/share/applications/dock-trash.desktop"
    assert_absent \
        "$HOME/.local/lib/x86_64-linux-gnu/qt6/qml/com/github/mattanis/macosdock/blur"
    assert_absent "$HOME/.local/lib"

    assert_eq "$(cat "$HOME/.config/my-personal.conf")" "personal-config" \
        "Fichier personnel existant conservé"
    assert_eq "$(cat "$HOME/Documents/notes.txt")" "personal-note" \
        "Document personnel conservé"
    assert_eq "$(cat "$HOME/.config/new-personal.conf")" "nouveau-personnel" \
        "Nouveau fichier personnel conservé"

    assert_file "$backup/.complete"
    assert_no_install_leftovers
}

case_restore_initially_absent() {
    case_env absent

    mkdir -p -- "$HOME/.config" "$HOME/Documents"
    printf 'personnel\n' > "$HOME/.config/personal.conf"
    printf 'note\n' > "$HOME/Documents/note.txt"

    local backup
    backup="$(create_backup)"

    local expected_count
    expected_count="$(
        grep -cvE '^[[:space:]]*(#|$)' "$PROJECT_DIR/config/managed-paths.txt"
    )"
    assert_eq "$(grep -c $'^absent\t' "$backup/manifest.tsv")" "$expected_count" \
        "Tous les chemins initialement absents"
    assert_contains "$(cat "$backup/parents.tsv")" $'absent\t.local/lib'

    printf 'nouveau-kdeglobals\n' > "$HOME/.config/kdeglobals"
    mkdir -p -- "$HOME/.config/environment.d"
    printf 'QML_XHR_ALLOW_FILE_READ=1\n' > "$HOME/.config/environment.d/99-kwin-qml.conf"
    printf 'target-externe\n' > "$CASE_BASE/personal-target"
    ln -s -- "$CASE_BASE/personal-target" "$HOME/.config/kwinrc"
    mkdir -p \
        "$HOME/.local/share/plasma/plasmoids/com.github.mattanis.macosdock"
    printf 'dock\n' \
        > "$HOME/.local/share/plasma/plasmoids/com.github.mattanis.macosdock/main.qml"
    printf 'nouveau-personnel\n' > "$HOME/.config/new-personal.conf"

    run_cmd 0 bash "$PROJECT_DIR/scripts/restore.sh" --apply "$backup"
    assert_contains "$LAST_OUTPUT" "Restauration terminée."

    assert_absent "$HOME/.config/kdeglobals"
    assert_absent "$HOME/.config/kwinrc"
    assert_absent "$HOME/.config/environment.d/99-kwin-qml.conf"
    assert_absent "$HOME/.config/environment.d"
    assert_absent "$HOME/.local/share/plasma/plasmoids/com.github.mattanis.macosdock"
    assert_absent "$HOME/.local/share/plasma"
    assert_absent "$HOME/.local/lib"

    assert_eq "$(cat "$CASE_BASE/personal-target")" "target-externe" \
        "Cible externe du lien supprimé intacte"
    assert_eq "$(cat "$HOME/.config/personal.conf")" "personnel" \
        "Fichier personnel initial conservé"
    assert_eq "$(cat "$HOME/.config/new-personal.conf")" "nouveau-personnel" \
        "Nouveau fichier personnel conservé"
    assert_eq "$(cat "$HOME/Documents/note.txt")" "note" "Document conservé"
    assert_no_install_leftovers
}

case_restore_refuses_incomplete_backups() {
    case_env incomplete

    mkdir -p -- "$HOME/.config"
    printf 'base\n' > "$HOME/.config/kdeglobals"

    local backup
    backup="$(create_backup)"
    local backup_root="$HOME/.local/share/debian-desktop-setup/backups"

    run_cmd 0 bash "$PROJECT_DIR/scripts/restore.sh" --check "$backup"
    assert_contains "$LAST_OUTPUT" "Sauvegarde valide."

    local before
    before="$(snapshot_home "$HOME")"

    local variant

    variant="$backup_root/000-marker"
    cp -a -- "$backup" "$variant"
    rm -f -- "$variant/.complete"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check "$variant"
    assert_contains "$LAST_OUTPUT" "Sauvegarde incomplète"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --apply "$variant"
    assert_contains "$LAST_OUTPUT" "Sauvegarde incomplète"
    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "Sauvegarde incomplète refusée sans modification"

    variant="$backup_root/001-data"
    cp -a -- "$backup" "$variant"
    rm -rf -- "$variant/restore-data"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check "$variant"
    assert_contains "$LAST_OUTPUT" "Données de restauration absentes ou invalides"

    variant="$backup_root/002-missing-entry"
    cp -a -- "$backup" "$variant"
    sed -i '$d' "$variant/manifest.tsv"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check "$variant"
    assert_contains "$LAST_OUTPUT" "ne couvre pas exactement les chemins gérés"

    variant="$backup_root/003-extra-entry"
    cp -a -- "$backup" "$variant"
    printf 'absent\t.bashrc\n' >> "$variant/manifest.tsv"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check "$variant"
    assert_contains "$LAST_OUTPUT" "Destination interdite : .bashrc"

    variant="$backup_root/004-traversal"
    cp -a -- "$backup" "$variant"
    sed -i '1s#\t.*#\t../evil#' "$variant/manifest.tsv"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check "$variant"
    assert_contains "$LAST_OUTPUT" "Chemin relatif interdit : ../evil"

    variant="$backup_root/005-bad-state"
    cp -a -- "$backup" "$variant"
    sed -i '1s#^file\t#directory\t#' "$variant/manifest.tsv"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check "$variant"
    assert_contains "$LAST_OUTPUT" "Copie de sauvegarde invalide : .config/kdeglobals"

    variant="$backup_root/006-parents-missing"
    cp -a -- "$backup" "$variant"
    rm -f -- "$variant/parents.tsv"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check "$variant"
    assert_contains "$LAST_OUTPUT" "Liste des dossiers parents absents invalide"

    variant="$backup_root/007-parent-forbidden"
    cp -a -- "$backup" "$variant"
    printf 'absent\t.bashrc\n' >> "$variant/parents.tsv"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check "$variant"
    assert_contains "$LAST_OUTPUT" "Dossier parent interdit : .bashrc"

    variant="$backup_root/008-extra-data"
    cp -a -- "$backup" "$variant"
    printf 'intrus\n' > "$variant/restore-data/.config/intrus.txt"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check "$variant"
    assert_contains "$LAST_OUTPUT" "Entrée surnuméraire dans les données de restauration"

    run_cmd 0 bash "$PROJECT_DIR/scripts/restore.sh" --check "$backup"
    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "Les validations refusées ne modifient pas HOME"
}

case_restore_refuses_external_paths_and_symlinks() {
    case_env external

    local external="$CASE_BASE/external-backup"
    mkdir -p -- "$external/restore-data"
    : > "$external/.complete"
    : > "$external/manifest.tsv"
    : > "$external/parents.tsv"

    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check "$external"
    assert_contains "$LAST_OUTPUT" "La sauvegarde doit se trouver dans HOME"

    mkdir -p -- "$HOME/.config/not-a-backup"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check \
        "$HOME/.config/not-a-backup"
    assert_contains "$LAST_OUTPUT" "La sauvegarde doit se trouver dans le dossier officiel"

    mkdir -p -- "$HOME/.config"
    printf 'base\n' > "$HOME/.config/kdeglobals"
    local backup
    backup="$(create_backup)"
    local backup_root="$HOME/.local/share/debian-desktop-setup/backups"

    ln -s -- "$backup" "$backup_root/alias"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check "$backup_root/alias"
    assert_contains "$LAST_OUTPUT" "Composant symbolique interdit dans le chemin de sauvegarde"

    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check \
        "$backup_root/../backups/$(basename -- "$backup")"
    assert_contains "$LAST_OUTPUT" "Chemin de sauvegarde invalide"

    mkdir -p -- "$CASE_BASE/external-config"
    printf 'externe\n' > "$CASE_BASE/external-config/garde.txt"
    rm -rf -- "$HOME/.config"
    ln -s -- "$CASE_BASE/external-config" "$HOME/.config"

    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --check "$backup"
    assert_contains "$LAST_OUTPUT" "Dossier parent symbolique interdit"
    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --apply "$backup"
    assert_contains "$LAST_OUTPUT" "Dossier parent symbolique interdit"
    assert_eq "$(cat "$CASE_BASE/external-config/garde.txt")" "externe" \
        "Dossier externe intact via lien parent"
    if [[ -n "$(find "$CASE_BASE/external-config" -mindepth 1 ! -name garde.txt -print -quit)" ]]; then
        fail_test "Le dossier externe a été modifié par la restauration refusée."
    fi
}

case_restore_refuses_active_plasma() {
    case_env plasma

    mkdir -p -- "$HOME/.config"
    printf 'base\n' > "$HOME/.config/kdeglobals"
    local backup
    backup="$(create_backup)"

    printf 'modifie\n' > "$HOME/.config/kdeglobals"
    printf 'personnel\n' > "$HOME/.config/perso.conf"
    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 0 bash "$PROJECT_DIR/scripts/restore.sh" --check "$backup"
    assert_contains "$LAST_OUTPUT" "Sauvegarde valide."

    cat > "$CASE_BASE/stub/pgrep" <<'EOF'
#!/bin/sh
exit 0
EOF
    chmod 755 -- "$CASE_BASE/stub/pgrep"

    run_cmd 1 bash "$PROJECT_DIR/scripts/restore.sh" --apply "$backup"
    assert_contains "$LAST_OUTPUT" "Ferme complètement la session KDE avant la restauration."
    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "Restauration refusée en session Plasma sans modification"
    assert_no_install_leftovers
}

case_restore_failure_rollback() {
    case_env rollback
    seed_restore_home

    local backup
    backup="$(create_backup)"

    printf 'kdeglobals-modifie\n' > "$HOME/.config/kdeglobals"
    rm -f -- "$HOME/.config/kwinrc"
    printf 'kwinrc-remplace\n' > "$HOME/.config/kwinrc"
    rm -rf -- "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark"
    printf 'nouveau\n' > "$HOME/.config/plasmarc"
    printf 'nouveau\n' > "$HOME/.config/plasmashellrc"
    printf 'nouveau-personnel\n' > "$HOME/.config/extra-perso.conf"

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 1 env \
        DEBIAN_UI_TEST_MODE=1 \
        DEBIAN_UI_TEST_FAIL_RESTORE_AFTER=3 \
        bash "$PROJECT_DIR/scripts/restore.sh" --apply "$backup"
    assert_contains "$LAST_OUTPUT" "Échec simulé pendant la restauration."
    assert_contains "$LAST_OUTPUT" "Annulation des modifications"
    assert_contains "$LAST_OUTPUT" "Annulé :"

    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "Rollback après échec de restauration"
    assert_eq "$(cat "$HOME/.config/kdeglobals")" "kdeglobals-modifie" \
        "État précédent la restauration conservé"
    assert_file "$backup/.complete"
    assert_no_install_leftovers
}

run_case "restauration complète : fichier, dossier, liens et fichiers personnels" \
    case_restore_roundtrip
run_case "restauration de chemins initialement absents" case_restore_initially_absent
run_case "refus des sauvegardes incomplètes ou invalides" \
    case_restore_refuses_incomplete_backups
run_case "refus des chemins externes, liens et parents symboliques" \
    case_restore_refuses_external_paths_and_symlinks
run_case "refus de restauration pendant une session Plasma active" \
    case_restore_refuses_active_plasma
run_case "échec simulé pendant la restauration et rollback" \
    case_restore_failure_rollback

tests_finish
