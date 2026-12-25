#!/usr/bin/env bash
# Tests d'installation complète, de réinstallation, de rollback et de
# désinstallation sur HOME temporaire.

set -Eeuo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"

MULTIARCH="$(dpkg-architecture -qDEB_HOST_MULTIARCH)"

seed_install_home() {
    mkdir -p \
        "$HOME/.config/environment.d" \
        "$HOME/.config/plasma-workspace/env" \
        "$HOME/.local/share/icons/WhiteSur-dark" \
        "$HOME/.local/share/personal" \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark" \
        "$HOME/Documents"

    printf 'theme-white-sur-dark\n' > "$HOME/.local/share/icons/WhiteSur-dark/index.theme"

    printf 'ancien-kdeglobals\n' > "$HOME/.config/kdeglobals"
    chmod 640 -- "$HOME/.config/kdeglobals"

    printf 'QML_XHR_ALLOW_FILE_READ=1\n' \
        > "$HOME/.config/environment.d/99-kwin-qml.conf"

    printf 'ancien-env-plasma\n' \
        > "$HOME/.config/plasma-workspace/env/macosdock-qml-path.sh"

    printf 'external-kwinrc-contenu\n' > "$CASE_BASE/external-kwinrc"
    ln -s -- "$CASE_BASE/external-kwinrc" "$HOME/.config/kwinrc"

    printf 'ancien-theme-metadata\n' \
        > "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json"
    printf 'ancien-fichier-theme\n' \
        > "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/old-file.txt"
    chmod 750 -- "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/old-file.txt"

    printf 'config-personnelle\n' > "$HOME/.config/personal.conf"
    printf 'note-personnelle\n' > "$HOME/Documents/note.txt"
    printf 'donnees-personnelles\n' > "$HOME/.local/share/personal/data.txt"
}

assert_installation_present() {
    local file

    for file in \
        kdeglobals \
        kglobalshortcutsrc \
        kscreenlockerrc \
        kwinrc \
        plasma-org.kde.plasma.desktop-appletsrc \
        plasmarc \
        plasmashellrc
    do
        assert_file "$HOME/.config/$file"
        assert_mode "$HOME/.config/$file" "600"
        if ! cmp -s -- "$PROJECT_DIR/config/kde/$file" "$HOME/.config/$file"; then
            fail_test "Configuration installée différente de la source : $file"
        fi
    done

    assert_file "$HOME/.config/plasma-workspace/env/macosdock-qml-path.sh"
    assert_mode "$HOME/.config/plasma-workspace/env/macosdock-qml-path.sh" "755"
    assert_contains \
        "$(cat "$HOME/.config/plasma-workspace/env/macosdock-qml-path.sh")" \
        '.local/lib/'"$MULTIARCH"'/qt6/qml' "multiarch dans le script d'environnement"

    assert_absent "$HOME/.config/environment.d/99-kwin-qml.conf"

    assert_file \
        "$HOME/.local/lib/$MULTIARCH/qt6/qml/com/github/mattanis/macosdock/blur/libdockblurplugin.so"
    assert_file \
        "$HOME/.local/lib/$MULTIARCH/qt6/qml/com/github/mattanis/macosdock/blur/qmldir"

    assert_file \
        "$HOME/.local/share/plasma/plasmoids/com.github.mattanis.macosdock/metadata.json"
    assert_file \
        "$HOME/.local/share/plasma/plasmoids/com.github.mattanis.macosdock/contents/ui/main.qml"

    assert_file \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json"
    if ! cmp -s -- \
        "$PROJECT_DIR/themes/plasma/WhiteSurLiquid-dark/metadata.json" \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json"
    then
        fail_test "Thème Plasma installé différent de la source."
    fi
    assert_absent \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/old-file.txt"

    assert_file \
        "$HOME/.local/share/aurorae/themes/WhiteSur-Sharp-dark/metadata.desktop"
    assert_file \
        "$HOME/.local/share/kwin/scripts/osd-reposition/contents/ui/main.qml"

    assert_file "$HOME/.local/share/applications/dock-trash.desktop"
    assert_mode "$HOME/.local/share/applications/dock-trash.desktop" "644"
    if ! cmp -s -- \
        "$PROJECT_DIR/launchers/dock-trash.desktop" \
        "$HOME/.local/share/applications/dock-trash.desktop"
    then
        fail_test "Lanceur dock-trash installé différent de la source."
    fi

    assert_file \
        "$HOME/.local/share/icons/hicolor/256x256/apps/com.github.mattanis.macosdock.png"
    assert_mode \
        "$HOME/.local/share/icons/hicolor/256x256/apps/com.github.mattanis.macosdock.png" "644"

    assert_contains "$(cat "$HOME/.config/kdeglobals")" "Theme=WhiteSur-dark" \
        "Thème d'icônes demandé conservé lorsqu'il est présent"
}

case_full_install() {
    case_env fullinstall
    seed_install_home

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 0 bash "$PROJECT_DIR/install.sh" --install
    assert_contains "$LAST_OUTPUT" "Installation UI terminée."
    assert_contains "$LAST_OUTPUT" "Sauvegarde unique conservée"
    assert_contains "$LAST_OUTPUT" "Aucun paquet n'a été installé"

    assert_installation_present
    assert_absent "$HOME/.config/kcminputrc"

    assert_eq "$(cat "$HOME/.config/personal.conf")" "config-personnelle" \
        "Configuration personnelle conservée"
    assert_eq "$(cat "$HOME/Documents/note.txt")" "note-personnelle" \
        "Document personnel conservé"
    assert_eq "$(cat "$HOME/.local/share/personal/data.txt")" "donnees-personnelles" \
        "Données personnelles conservées"
    assert_eq "$(cat "$CASE_BASE/external-kwinrc")" "external-kwinrc-contenu" \
        "Cible du lien kwinrc non modifiée pendant l'installation"
    assert_file "$HOME/.config/kwinrc"

    assert_eq "$(backup_dirs_count)" "1" "Une seule sauvegarde complète"
    local backup
    backup="$(latest_backup_path)"
    assert_file "$backup/.complete"
    assert_eq \
        "$(cat "$backup/restore-data/.config/kdeglobals")" \
        "ancien-kdeglobals" "Sauvegarde de l'ancien kdeglobals"
    assert_file "$backup/restore-data/.config/environment.d/99-kwin-qml.conf"
    assert_link "$backup/restore-data/.config/kwinrc" "$CASE_BASE/external-kwinrc"
    assert_file \
        "$backup/restore-data/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/old-file.txt"

    assert_no_install_leftovers
}

case_reinstall_and_uninstall() {
    case_env reinstall
    seed_install_home

    run_cmd 0 bash "$PROJECT_DIR/install.sh" --install
    local first_backup
    first_backup="$(latest_backup_path)"

    printf 'ajout-apres-installation\n' > "$HOME/.config/personal-after.conf"
    printf 'donnee-apres-installation\n' > "$HOME/.local/share/personal/after.txt"

    run_cmd 0 bash "$PROJECT_DIR/install.sh" --install
    assert_contains "$LAST_OUTPUT" "Installation UI terminée."

    assert_installation_present
    assert_eq "$(backup_dirs_count)" "2" "Deux sauvegardes conservées après réinstallation"
    local second_backup
    second_backup="$(latest_backup_path)"
    if [[ "$first_backup" == "$second_backup" ]]; then
        fail_test "La réinstallation doit créer une nouvelle sauvegarde."
    fi
    assert_dir "$first_backup"
    assert_file "$first_backup/.complete"

    assert_eq "$(cat "$HOME/.config/personal.conf")" "config-personnelle" \
        "Configuration personnelle conservée après réinstallation"
    assert_eq "$(cat "$HOME/.config/personal-after.conf")" "ajout-apres-installation" \
        "Ajout personnel conservé après réinstallation"

    run_cmd 0 bash "$PROJECT_DIR/scripts/uninstall.sh" --list
    assert_contains "$LAST_OUTPUT" "complète" "Liste des sauvegardes"
    assert_eq "$(grep -c 'complète' <<< "$LAST_OUTPUT")" "2" \
        "Deux sauvegardes complètes listées"

    local before_check
    before_check="$(snapshot_home "$HOME")"

    run_cmd 0 bash "$PROJECT_DIR/scripts/uninstall.sh" --check
    assert_contains "$LAST_OUTPUT" "Sauvegarde valide."
    assert_eq "$(snapshot_home "$HOME")" "$before_check" \
        "uninstall --check ne modifie pas HOME"

    run_cmd 0 bash "$PROJECT_DIR/scripts/uninstall.sh" --apply
    assert_contains "$LAST_OUTPUT" "Restauration terminée."

    assert_file "$HOME/.config/kdeglobals"
    assert_eq "$(cat "$HOME/.config/kdeglobals")" "ancien-kdeglobals" \
        "Ancien kdeglobals restauré par la désinstallation"
    assert_mode "$HOME/.config/kdeglobals" "640"
    assert_link "$HOME/.config/kwinrc" "$CASE_BASE/external-kwinrc"
    assert_eq "$(cat "$CASE_BASE/external-kwinrc")" "external-kwinrc-contenu" \
        "Cible externe du lien restauré intacte"
    assert_eq \
        "$(cat "$HOME/.config/plasma-workspace/env/macosdock-qml-path.sh")" \
        "ancien-env-plasma" "Ancien script d'environnement Plasma restauré"
    assert_eq \
        "$(cat "$HOME/.config/environment.d/99-kwin-qml.conf")" \
        "QML_XHR_ALLOW_FILE_READ=1" "Ancien fichier d'environnement QML restauré"
    assert_eq \
        "$(cat "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json")" \
        "ancien-theme-metadata" "Ancien thème Plasma restauré"
    assert_eq \
        "$(cat "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/old-file.txt")" \
        "ancien-fichier-theme" "Ancien fichier du thème restauré"
    assert_mode \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/old-file.txt" "750"

    assert_absent "$HOME/.local/share/plasma/plasmoids/com.github.mattanis.macosdock"
    assert_absent "$HOME/.local/share/plasma/plasmoids"
    assert_absent "$HOME/.local/share/aurorae"
    assert_absent "$HOME/.local/share/kwin"
    assert_absent "$HOME/.local/share/applications"
    assert_absent "$HOME/.local/share/icons/hicolor"
    assert_absent "$HOME/.local/lib"

    assert_eq "$(cat "$HOME/.config/personal.conf")" "config-personnelle" \
        "Fichier personnel conservé après désinstallation"
    assert_eq "$(cat "$HOME/.config/personal-after.conf")" "ajout-apres-installation" \
        "Fichier personnel ajouté conservé après désinstallation"
    assert_eq "$(cat "$HOME/.local/share/personal/after.txt")" \
        "donnee-apres-installation" "Donnée personnelle ajoutée conservée"
    assert_eq "$(cat "$HOME/Documents/note.txt")" "note-personnelle" \
        "Document personnel conservé après désinstallation"

    assert_eq "$(backup_dirs_count)" "2" "Sauvegardes préservées après désinstallation"
    assert_dir "$first_backup"
    assert_dir "$second_backup"
    assert_no_install_leftovers
}

case_failure_before_deploy() {
    case_env beforedeploy
    seed_install_home

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 1 env \
        DEBIAN_UI_TEST_MODE=1 \
        DEBIAN_UI_TEST_FAIL_BEFORE_DEPLOY=1 \
        bash "$PROJECT_DIR/install.sh" --install
    assert_contains "$LAST_OUTPUT" "Échec simulé avant déploiement"
    assert_contains "$LAST_OUTPUT" "Rollback automatique terminé"

    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "État pré-installation rétabli après échec avant déploiement"
    assert_eq "$(backup_dirs_count)" "1" "Sauvegarde conservée après échec"
    assert_absent "$HOME/.local/lib"
    assert_no_install_leftovers
}

case_failure_during_deploy() {
    case_env duringdeploy
    seed_install_home

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 1 env \
        DEBIAN_UI_TEST_MODE=1 \
        DEBIAN_UI_TEST_FAIL_DEPLOY_AFTER=2 \
        bash "$PROJECT_DIR/install.sh" --install
    assert_contains "$LAST_OUTPUT" "Échec simulé du déploiement"
    assert_contains "$LAST_OUTPUT" "Rollback automatique terminé"

    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "État pré-installation rétabli après échec pendant le déploiement"
    assert_eq "$(backup_dirs_count)" "1" "Sauvegarde conservée après échec"
    assert_absent "$HOME/.local/lib"
    assert_no_install_leftovers

    # Déploiement direct : le script crée sa propre sauvegarde et annule.
    local before_direct
    before_direct="$(snapshot_home "$HOME")"

    run_cmd 1 env \
        DEBIAN_UI_TEST_MODE=1 \
        DEBIAN_UI_TEST_FAIL_DEPLOY_AFTER=2 \
        bash "$PROJECT_DIR/scripts/install-components.sh" --deploy
    assert_contains "$LAST_OUTPUT" "Échec simulé du déploiement"
    assert_contains "$LAST_OUTPUT" "Restauration automatique terminée"

    assert_eq "$(snapshot_home "$HOME")" "$before_direct" \
        "Déploiement direct annulé après échec"
    assert_eq "$(backup_dirs_count)" "2" "Sauvegarde directe conservée"
    assert_no_install_leftovers

    # Déploiement direct avec sauvegarde externe fournie par l'appelant.
    local external_backup
    external_backup="$(latest_backup_path)"
    local before_external
    before_external="$(snapshot_home "$HOME")"

    run_cmd 1 env \
        DEBIAN_UI_BACKUP="$external_backup" \
        DEBIAN_UI_TEST_MODE=1 \
        DEBIAN_UI_TEST_FAIL_DEPLOY_AFTER=2 \
        bash "$PROJECT_DIR/scripts/install-components.sh" --deploy
    assert_contains "$LAST_OUTPUT" "Échec simulé du déploiement"
    assert_contains "$LAST_OUTPUT" "Restauration automatique terminée"

    assert_eq "$(snapshot_home "$HOME")" "$before_external" \
        "Déploiement direct avec sauvegarde externe annulé après échec"
    assert_eq "$(backup_dirs_count)" "2" \
        "Aucune nouvelle sauvegarde avec sauvegarde externe"
    assert_no_install_leftovers
}

case_component_final_symlink() {
    case_env symlinkcomponent

    mkdir -p \
        "$HOME/.config" \
        "$HOME/.local/share/plasma/desktoptheme" \
        "$CASE_BASE/external-theme"

    printf 'config-personnelle\n' > "$HOME/.config/personal.conf"
    printf 'contenu-externe\n' > "$CASE_BASE/external-theme/keep.txt"
    printf 'metadata-externe\n' > "$CASE_BASE/external-theme/metadata.json"

    ln -s -- \
        "$CASE_BASE/external-theme" \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark"

    run_cmd 0 bash "$PROJECT_DIR/scripts/install-components.sh" --deploy
    assert_contains "$LAST_OUTPUT" "Composants UI installés"

    assert_dir "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark"
    if [[ -L "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark" ]]; then
        fail_test "Le lien symbolique final du composant n'a pas été remplacé."
    fi
    assert_file \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark/metadata.json"
    assert_eq "$(cat "$CASE_BASE/external-theme/keep.txt")" "contenu-externe" \
        "Dossier externe du lien de composant intact"
    assert_eq "$(cat "$CASE_BASE/external-theme/metadata.json")" "metadata-externe" \
        "Métadonnées du dossier externe intactes"
    if [[ -e "$CASE_BASE/external-theme/keep.txt.new" ]]; then
        fail_test "Fichier inattendu créé dans le dossier externe."
    fi

    local backup
    backup="$(latest_backup_path)"
    assert_link \
        "$backup/restore-data/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark" \
        "$CASE_BASE/external-theme"

    run_cmd 0 bash "$PROJECT_DIR/scripts/restore.sh" --apply "$backup"
    assert_link \
        "$HOME/.local/share/plasma/desktoptheme/WhiteSurLiquid-dark" \
        "$CASE_BASE/external-theme"
    assert_eq "$(cat "$CASE_BASE/external-theme/keep.txt")" "contenu-externe" \
        "Dossier externe intact après restauration"
    assert_eq "$(cat "$HOME/.config/personal.conf")" "config-personnelle" \
        "Configuration personnelle conservée"
    assert_no_install_leftovers
}

case_refuses_active_plasma() {
    case_env activeplasma
    seed_install_home

    local before
    before="$(snapshot_home "$HOME")"

    cat > "$CASE_BASE/stub/pgrep" <<'EOF'
#!/bin/sh
exit 0
EOF
    chmod 755 -- "$CASE_BASE/stub/pgrep"

    run_cmd 1 bash "$PROJECT_DIR/install.sh" --install
    assert_contains "$LAST_OUTPUT" "Une session Plasma ou KWin est encore active"
    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "Installation refusée en session Plasma sans modification"
    assert_eq "$(backup_dirs_count)" "0" "Aucune sauvegarde créée en cas de refus"
    assert_no_install_leftovers
}

run_case "installation complète sur HOME temporaire" case_full_install
run_case "réinstallation, fichiers personnels et désinstallation" \
    case_reinstall_and_uninstall
run_case "échec simulé avant déploiement et rollback" case_failure_before_deploy
run_case "échec simulé pendant déploiement et rollback" case_failure_during_deploy
run_case "lien symbolique final d'un composant remplacé puis restauré" \
    case_component_final_symlink
run_case "refus d'installation pendant une session Plasma active" \
    case_refuses_active_plasma

tests_finish
