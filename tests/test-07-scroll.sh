#!/usr/bin/env bash
# Tests du défilement central natif KDE avec D-Bus et kcminputrc simulés.

set -Eeuo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"

seed_scroll_home() {
    mkdir -p "$HOME/.config" "$HOME/.local/share" "$HOME/Documents"
    printf '[Personal][Group]\nKeepMe=yes\n' > "$HOME/.config/kcminputrc"
    chmod 644 -- "$HOME/.config/kcminputrc"
    printf 'config-personnelle\n' > "$HOME/.config/personal.conf"
    printf 'note-personnelle\n' > "$HOME/Documents/note.txt"
}

case_inactive_kwin() {
    case_env scrollinactive
    seed_scroll_home

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 0 bash "$PROJECT_DIR/scripts/configure-scroll.sh" --check
    assert_contains "$LAST_OUTPUT" "KWin n'est pas actif"
    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "configure-scroll --check inactif ne modifie pas HOME"

    run_cmd 0 bash "$PROJECT_DIR/scripts/configure-scroll.sh" --apply
    assert_contains "$LAST_OUTPUT" "KWin n'est pas actif"
    assert_contains "$LAST_OUTPUT" "Après reconnexion à KDE"
    assert_contains "$LAST_OUTPUT" "configure-scroll.sh\" --apply"
    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "configure-scroll --apply inactif ne modifie pas HOME"
    assert_absent "$HOME/.local/share/debian-desktop-setup"
}

case_active_check_apply_and_idempotence() {
    case_env scrollactive
    seed_scroll_home
    install_busctl_stub

    export FAKE_BUSCTL_ACTIVE=1
    export FAKE_BUSCTL_STATE="$CASE_BASE/busctl-state"
    printf 'b false\n' > "$FAKE_BUSCTL_STATE"

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 0 bash "$PROJECT_DIR/scripts/configure-scroll.sh" --check
    assert_contains "$LAST_OUTPUT" "Périphérique : Test Mouse"
    assert_contains "$LAST_OUTPUT" "Activation D-Bus nécessaire sur au moins un périphérique."
    assert_contains "$LAST_OUTPUT" "Persistance kcminputrc nécessaire pour 1 périphérique(s)."
    assert_contains "$LAST_OUTPUT" "Aucune modification effectuée."
    assert_eq "$(cat "$FAKE_BUSCTL_STATE")" "b false" \
        "D-Bus inchangé après --check"
    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "configure-scroll --check actif ne modifie pas HOME"
    assert_eq "$(backup_dirs_count)" "0" "Aucune sauvegarde après --check"

    run_cmd 0 bash "$PROJECT_DIR/scripts/configure-scroll.sh" --apply
    assert_contains "$LAST_OUTPUT" "Défilement activé : Test Mouse"
    assert_contains "$LAST_OUTPUT" "Réglage persistant dans kcminputrc : Test Mouse"
    assert_contains "$LAST_OUTPUT" "Défilement central natif KDE configuré."
    assert_contains "$LAST_OUTPUT" "Sauvegarde conservée"

    assert_eq "$(cat "$FAKE_BUSCTL_STATE")" "b true" \
        "D-Bus activé pour le périphérique"
    assert_file "$HOME/.config/kcminputrc"
    assert_mode "$HOME/.config/kcminputrc" "600"
    local config_content
    config_content="$(cat "$HOME/.config/kcminputrc")"
    assert_contains "$config_content" "[Libinput][1234][5678][Test Mouse]" \
        "Groupe libinput kcminputrc"
    assert_contains "$config_content" "ScrollMethod=4" "Méthode de défilement persistée"
    assert_contains "$config_content" "KeepMe=yes" "Contenu personnel kcminputrc conservé"
    assert_eq "$(cat "$HOME/.config/personal.conf")" "config-personnelle" \
        "Configuration personnelle conservée"
    assert_eq "$(cat "$HOME/Documents/note.txt")" "note-personnelle" \
        "Document personnel conservé"
    assert_eq "$(backup_dirs_count)" "1" "Sauvegarde créée par --apply"

    local after_apply
    after_apply="$(snapshot_home "$HOME")"
    local hash_before
    hash_before="$(sha256sum -- "$HOME/.config/kcminputrc")"

    run_cmd 0 bash "$PROJECT_DIR/scripts/configure-scroll.sh" --apply
    assert_contains "$LAST_OUTPUT" "Défilement central natif déjà actif et persistant."
    assert_eq "$(cat "$FAKE_BUSCTL_STATE")" "b true" \
        "D-Bus stable après second --apply"
    assert_eq "$(sha256sum -- "$HOME/.config/kcminputrc")" "$hash_before" \
        "kcminputrc inchangé après second --apply"
    assert_eq "$(snapshot_home "$HOME")" "$after_apply" \
        "Second --apply sans modification supplémentaire"
    assert_eq "$(backup_dirs_count)" "1" \
        "Second --apply idempotent sans nouvelle sauvegarde"
    assert_no_install_leftovers
}

case_final_symlink_and_restore() {
    case_env scrollsymlink
    seed_scroll_home
    install_busctl_stub

    export FAKE_BUSCTL_ACTIVE=1
    export FAKE_BUSCTL_STATE="$CASE_BASE/busctl-state"
    printf 'b false\n' > "$FAKE_BUSCTL_STATE"

    printf '[Personal][Group]\nKeepMe=yes\n' > "$CASE_BASE/external-kcminputrc"
    chmod 644 -- "$CASE_BASE/external-kcminputrc"
    rm -f -- "$HOME/.config/kcminputrc"
    ln -s -- "$CASE_BASE/external-kcminputrc" "$HOME/.config/kcminputrc"

    run_cmd 0 bash "$PROJECT_DIR/scripts/configure-scroll.sh" --apply
    assert_contains "$LAST_OUTPUT" "Défilement central natif KDE configuré."

    assert_file "$HOME/.config/kcminputrc"
    assert_eq "$(cat "$CASE_BASE/external-kcminputrc")" \
        "[Personal][Group]
KeepMe=yes" "Cible externe du lien kcminputrc non modifiée"
    assert_contains "$(cat "$HOME/.config/kcminputrc")" "ScrollMethod=4" \
        "Nouveau kcminputrc déployé"
    assert_contains "$(cat "$HOME/.config/kcminputrc")" "KeepMe=yes" \
        "Ancien contenu du lien repris dans le nouveau fichier"

    local backup
    backup="$(latest_backup_path)"
    assert_link "$backup/restore-data/.config/kcminputrc" \
        "$CASE_BASE/external-kcminputrc"

    run_cmd 0 bash "$PROJECT_DIR/scripts/restore.sh" --apply "$backup"
    assert_link "$HOME/.config/kcminputrc" "$CASE_BASE/external-kcminputrc"
    assert_eq "$(cat "$CASE_BASE/external-kcminputrc")" \
        "[Personal][Group]
KeepMe=yes" "Cible externe toujours intacte après restauration"
    assert_no_install_leftovers
}

case_failure_rollback() {
    case_env scrollrollback
    seed_scroll_home
    install_busctl_stub

    export FAKE_BUSCTL_ACTIVE=1
    export FAKE_BUSCTL_STATE="$CASE_BASE/busctl-state"
    export FAKE_BUSCTL_FAIL_SET_TRUE=1
    printf 'b false\n' > "$FAKE_BUSCTL_STATE"

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 1 bash "$PROJECT_DIR/scripts/configure-scroll.sh" --apply
    assert_contains "$LAST_OUTPUT" "Activation impossible : Test Mouse"
    assert_contains "$LAST_OUTPUT" "Annulation terminée."

    assert_eq "$(cat "$FAKE_BUSCTL_STATE")" "b false" \
        "État D-Bus rétabli après échec"
    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "HOME inchangé après rollback du défilement"
    assert_eq "$(backup_dirs_count)" "1" "Sauvegarde conservée après rollback"
    assert_no_install_leftovers
}

case_double_failure_rollback() {
    case_env scrolldoublefailure
    seed_scroll_home
    install_busctl_stub

    export FAKE_BUSCTL_ACTIVE=1
    export FAKE_BUSCTL_STATE="$CASE_BASE/busctl-state"
    export FAKE_BUSCTL_FAIL_SET_FALSE=1
    printf 'b false\n' > "$FAKE_BUSCTL_STATE"

    cp -p "$HOME/.config/kcminputrc" "$CASE_BASE/original-kcminputrc"

    # Échouer uniquement lors de l'installation du nouveau fichier.
    # Le déplacement de l'ancien fichier et sa restauration restent possibles.
    cat > "$CASE_BASE/stub/mv" <<'EOF'
#!/usr/bin/env bash
for arg in "$@"; do
    case "$arg" in
        */.kcminputrc.new.*)
            exit 1
            ;;
    esac
done
exec /usr/bin/mv "$@"
EOF
    chmod 755 "$CASE_BASE/stub/mv"

    run_cmd 1 bash "$PROJECT_DIR/scripts/configure-scroll.sh" --apply

    assert_contains "$LAST_OUTPUT" "Remplacement atomique de kcminputrc impossible"
    assert_contains "$LAST_OUTPUT" "Impossible de rétablir le défilement D-Bus"
    assert_contains "$LAST_OUTPUT" "kcminputrc précédent rétabli"
    assert_contains "$LAST_OUTPUT" "Annulation partielle ou impossible"

    cmp -s "$CASE_BASE/original-kcminputrc" "$HOME/.config/kcminputrc" ||
        fail "L'ancien kcminputrc n'a pas été restauré à l'identique"

    assert_mode "$HOME/.config/kcminputrc" "644"

    assert_eq "$(cat "$FAKE_BUSCTL_STATE")" "b true" \
        "Échec D-Bus simulé sans empêcher la restauration locale"

    assert_eq "$(cat "$HOME/.config/personal.conf")" "config-personnelle" \
        "Configuration personnelle conservée"

    assert_eq "$(backup_dirs_count)" "1" \
        "Sauvegarde complète conservée après double panne"
}

case_recovery_copy_preserved() {
    case_env scrollrecovery
    seed_scroll_home
    install_busctl_stub

    export FAKE_BUSCTL_ACTIVE=1
    export FAKE_BUSCTL_STATE="$CASE_BASE/busctl-state"
    export FAKE_BUSCTL_FAIL_SET_FALSE=1
    printf 'b false\n' > "$FAKE_BUSCTL_STATE"

    cp -p "$HOME/.config/kcminputrc" "$CASE_BASE/original-kcminputrc"

    # Bloquer l'installation du nouveau fichier ET la restauration
    # de la copie locale. Le premier déplacement reste autorisé.
    cat > "$CASE_BASE/stub/mv" <<'EOF'
#!/usr/bin/env bash
args=("$@")
source="${args[${#args[@]}-2]}"

case "$source" in
    */.kcminputrc.new.*|*/.debian-ui-scroll.*/original)
        exit 1
        ;;
esac

exec /usr/bin/mv "$@"
EOF
    chmod 755 "$CASE_BASE/stub/mv"

    run_cmd 1 bash "$PROJECT_DIR/scripts/configure-scroll.sh" --apply

    assert_contains "$LAST_OUTPUT" "Impossible de rétablir l'ancien kcminputrc"
    assert_contains "$LAST_OUTPUT" "Copie locale conservée"
    assert_contains "$LAST_OUTPUT" "Sauvegarde complète conservée"

    local -a recovery_dirs=(
        "$HOME"/.config/.debian-ui-scroll.*
    )

    assert_eq "${#recovery_dirs[@]}" "1" \
        "Une copie locale de récupération est conservée"

    cmp -s "$CASE_BASE/original-kcminputrc" "${recovery_dirs[0]}/original" ||
        fail "La copie de récupération ne correspond pas au fichier original"

    assert_mode "${recovery_dirs[0]}/original" "644"

    local backup
    backup="$(latest_backup_path)"

    cmp -s "$CASE_BASE/original-kcminputrc" \
        "$backup/restore-data/.config/kcminputrc" ||
        fail "La sauvegarde complète ne contient pas le fichier original"

    assert_eq "$(backup_dirs_count)" "1" \
        "Sauvegarde complète conservée"
}

case_offline_transaction_refusal() {
    case_env scrolloffline
    seed_scroll_home
    install_busctl_stub

    export FAKE_BUSCTL_ACTIVE=1
    export FAKE_BUSCTL_STATE="$CASE_BASE/busctl-state"
    printf 'b false\n' > "$FAKE_BUSCTL_STATE"

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 1 env DEBIAN_UI_OFFLINE_TRANSACTION=1 \
        bash "$PROJECT_DIR/scripts/configure-scroll.sh" --apply
    assert_contains "$LAST_OUTPUT" "KWin est actif pendant une transaction hors session."
    assert_eq "$(cat "$FAKE_BUSCTL_STATE")" "b false" \
        "D-Bus inchangé lors du refus hors session"
    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "HOME inchangé après refus hors session"
    assert_eq "$(backup_dirs_count)" "0" "Aucune sauvegarde après refus hors session"
}

case_target_directory_refused() {
    case_env scrolldir
    seed_scroll_home
    install_busctl_stub

    export FAKE_BUSCTL_ACTIVE=1
    export FAKE_BUSCTL_STATE="$CASE_BASE/busctl-state"
    printf 'b false\n' > "$FAKE_BUSCTL_STATE"

    rm -f -- "$HOME/.config/kcminputrc"
    mkdir -p "$HOME/.config/kcminputrc"
    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 1 bash "$PROJECT_DIR/scripts/configure-scroll.sh" --apply
    assert_contains "$LAST_OUTPUT" "La cible kcminputrc est un dossier"
    assert_eq "$(cat "$FAKE_BUSCTL_STATE")" "b false" \
        "D-Bus inchangé si la cible est un dossier"
    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "HOME inchangé si la cible est un dossier"
    assert_eq "$(backup_dirs_count)" "0" "Aucune sauvegarde si la cible est invalide"
}

run_case "KWin inactif : --check et --apply sans modification" case_inactive_kwin
run_case "KWin actif : --check, --apply, persistance et idempotence" \
    case_active_check_apply_and_idempotence
run_case "lien symbolique final kcminputrc remplacé puis restauré" \
    case_final_symlink_and_restore
run_case "échec D-Bus simulé et rollback du défilement" case_failure_rollback
run_case "double panne D-Bus et locale : restauration indépendante" case_double_failure_rollback
run_case "échec de restauration : copie de récupération conservée" case_recovery_copy_preserved
run_case "KWin actif refusé pendant une transaction hors session" \
    case_offline_transaction_refusal
run_case "cible kcminputrc de type dossier refusée" case_target_directory_refused

tests_finish
