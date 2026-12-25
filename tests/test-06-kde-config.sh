#!/usr/bin/env bash
# Tests de validation et d'application des configurations KDE, du repli du
# thème d'icônes, du nettoyage de l'ancien réglage QML et des métadonnées.

set -Eeuo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"

MULTIARCH="$(dpkg-architecture -qDEB_HOST_MULTIARCH)"

seed_kde_home() {
    mkdir -p \
        "$HOME/.config/environment.d" \
        "$HOME/.config" \
        "$HOME/.local/share" \
        "$HOME/Documents"
    printf 'ancien-kdeglobals\n' > "$HOME/.config/kdeglobals"
    chmod 640 -- "$HOME/.config/kdeglobals"
    printf 'QML_XHR_ALLOW_FILE_READ=1\n' \
        > "$HOME/.config/environment.d/99-kwin-qml.conf"
    printf 'config-personnelle\n' > "$HOME/.config/personal.conf"
    printf 'note-personnelle\n' > "$HOME/Documents/note.txt"
}

assert_kde_configs_deployed() {
    local file

    for file in \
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
            fail_test "Configuration KDE déployée différente de la source : $file"
        fi
    done

    assert_file "$HOME/.config/kdeglobals"
    assert_mode "$HOME/.config/kdeglobals" "600"

    assert_file "$HOME/.config/plasma-workspace/env/macosdock-qml-path.sh"
    assert_mode "$HOME/.config/plasma-workspace/env/macosdock-qml-path.sh" "755"
    assert_contains \
        "$(cat "$HOME/.config/plasma-workspace/env/macosdock-qml-path.sh")" \
        '.local/lib/'"$MULTIARCH"'/qt6/qml' "architecture dans le script QML"
}

case_check_no_modification_and_fallback() {
    case_env kdecheck
    seed_kde_home

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 0 bash "$PROJECT_DIR/scripts/configure-kde.sh" --check
    assert_contains "$LAST_OUTPUT" "Widgets UI validés"
    assert_contains "$LAST_OUTPUT" "Métadonnées des thèmes validées"
    assert_contains "$LAST_OUTPUT" "Thème d'icônes 'WhiteSur-dark' absent."
    assert_contains "$LAST_OUTPUT" "Utilisation du thème disponible : 'breeze'."
    assert_contains "$LAST_OUTPUT" "Aucune configuration active n'a été modifiée."

    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "configure-kde --check ne modifie pas HOME"
    assert_absent "$HOME/.local/share/debian-desktop-setup"
}

case_apply_fallback_and_legacy_cleanup() {
    case_env kdeapply
    seed_kde_home

    run_cmd 0 bash "$PROJECT_DIR/scripts/configure-kde.sh" --apply
    assert_contains "$LAST_OUTPUT" "Configurations installées."
    assert_contains "$LAST_OUTPUT" "Ancien fichier QML_XHR_ALLOW_FILE_READ retiré"

    assert_kde_configs_deployed
    assert_contains "$(cat "$HOME/.config/kdeglobals")" "Theme=breeze" \
        "Repli du thème d'icônes vers breeze"
    if ! diff -u \
        <(grep -v '^Theme=' "$PROJECT_DIR/config/kde/kdeglobals") \
        <(grep -v '^Theme=' "$HOME/.config/kdeglobals")
    then
        fail_test "Le contenu de kdeglobals hors thème d'icônes diffère."
    fi

    assert_absent "$HOME/.config/environment.d/99-kwin-qml.conf"
    assert_eq "$(cat "$HOME/.config/personal.conf")" "config-personnelle" \
        "Configuration personnelle conservée"
    assert_eq "$(cat "$HOME/Documents/note.txt")" "note-personnelle" \
        "Document personnel conservé"

    assert_eq "$(backup_dirs_count)" "1" "Sauvegarde complète créée"
    local backup
    backup="$(latest_backup_path)"
    assert_eq "$(cat "$backup/restore-data/.config/kdeglobals")" \
        "ancien-kdeglobals" "Ancien kdeglobals sauvegardé"
    assert_file "$backup/restore-data/.config/environment.d/99-kwin-qml.conf"
    assert_no_install_leftovers
}

case_requested_theme_available_in_user_data() {
    case_env kdetheus
    seed_kde_home
    mkdir -p "$CASE_BASE/user-data/icons/WhiteSur-dark"
    printf 'theme-utilisateur\n' > "$CASE_BASE/user-data/icons/WhiteSur-dark/index.theme"

    run_cmd 0 env XDG_DATA_HOME="$CASE_BASE/user-data" \
        bash "$PROJECT_DIR/scripts/configure-kde.sh" --apply
    assert_contains "$LAST_OUTPUT" "Thème d'icônes disponible : WhiteSur-dark"
    assert_contains "$(cat "$HOME/.config/kdeglobals")" "Theme=WhiteSur-dark" \
        "Thème d'icônes utilisateur conservé"
    if ! cmp -s -- "$PROJECT_DIR/config/kde/kdeglobals" "$HOME/.config/kdeglobals"; then
        fail_test "kdeglobals devrait être identique à la source lorsque le thème existe."
    fi
    assert_no_install_leftovers
}

case_legacy_nonstandard_preserved() {
    case_env kdelegacy
    seed_kde_home
    printf 'AUTRE_VARIABLE=1\n' > "$HOME/.config/environment.d/99-kwin-qml.conf"
    chmod 600 -- "$HOME/.config/environment.d/99-kwin-qml.conf"

    run_cmd 0 bash "$PROJECT_DIR/scripts/configure-kde.sh" --apply
    assert_contains "$LAST_OUTPUT" "Fichier hérité non standard conservé"
    assert_file "$HOME/.config/environment.d/99-kwin-qml.conf"
    assert_eq "$(cat "$HOME/.config/environment.d/99-kwin-qml.conf")" \
        "AUTRE_VARIABLE=1" "Contenu hérité non standard conservé"
    assert_mode "$HOME/.config/environment.d/99-kwin-qml.conf" "600"
    assert_no_install_leftovers
}

case_apply_rollback_on_failure() {
    case_env kderollback
    seed_kde_home

    # Une cible gérée sous forme de dossier provoque un échec contrôlé
    # après le déploiement des premières configurations.
    mkdir -p "$HOME/.config/plasmarc"
    printf 'controle\n' > "$HOME/.config/plasmarc/marker.txt"
    chmod 700 -- "$HOME/.config/plasmarc"

    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 1 bash "$PROJECT_DIR/scripts/configure-kde.sh" --apply
    assert_contains "$LAST_OUTPUT" "La cible est un dossier, remplacement refusé"
    assert_contains "$LAST_OUTPUT" "Restauration automatique terminée"

    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "Rollback complet après échec d'application des configurations KDE"
    assert_eq "$(backup_dirs_count)" "1" "Sauvegarde conservée après rollback"
    assert_no_install_leftovers
}

case_apply_rollback_with_external_backup() {
    case_env kdeexternal
    seed_kde_home

    mkdir -p "$HOME/.config/plasmarc"
    printf 'controle\n' > "$HOME/.config/plasmarc/marker.txt"
    chmod 700 -- "$HOME/.config/plasmarc"

    local backup
    backup="$(create_backup)"
    local before
    before="$(snapshot_home "$HOME")"

    run_cmd 1 env DEBIAN_UI_BACKUP="$backup" \
        bash "$PROJECT_DIR/scripts/configure-kde.sh" --apply
    assert_contains "$LAST_OUTPUT" "La cible est un dossier, remplacement refusé"
    assert_contains "$LAST_OUTPUT" "Restauration automatique terminée"

    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "Rollback complet avec sauvegarde externe"
    assert_eq "$(backup_dirs_count)" "1" "Sauvegarde externe conservée"
    assert_no_install_leftovers
}

case_refuses_active_plasma() {
    case_env kdeplasma
    seed_kde_home

    local before
    before="$(snapshot_home "$HOME")"

    cat > "$CASE_BASE/stub/pgrep" <<'EOF'
#!/bin/sh
exit 0
EOF
    chmod 755 -- "$CASE_BASE/stub/pgrep"

    run_cmd 1 bash "$PROJECT_DIR/scripts/configure-kde.sh" --apply
    assert_contains "$LAST_OUTPUT" "Une session Plasma ou KWin est encore active"
    assert_eq "$(snapshot_home "$HOME")" "$before" \
        "configure-kde --apply refusé en session Plasma active"
    assert_eq "$(backup_dirs_count)" "0" "Aucune sauvegarde créée en cas de refus"
}

case_static_component_checks() {
    case_env static

    run_cmd 0 python3 - "$PROJECT_DIR" <<'PY'
import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

project = Path(sys.argv[1])

dock_config = project / "dock/plasmoid/contents/config/main.xml"
tree = ET.parse(dock_config)
namespace = "{http://www.kde.org/standards/kcfg/1.0}"
entries = {
    entry.attrib["name"]: entry
    for entry in tree.getroot().iter(namespace + "entry")
}
for name, expected_default in (
    ("showOnlyCurrentScreen", "true"),
    ("debugLogging", "false"),
):
    entry = entries.get(name)
    if entry is None:
        raise SystemExit(f"Entrée de configuration absente : {name}")
    default = entry.find(namespace + "default")
    if default is None or (default.text or "").strip() != expected_default:
        raise SystemExit(f"Valeur par défaut incorrecte pour {name}")

main_qml = (project / "dock/plasmoid/contents/ui/main.qml").read_text(encoding="utf-8")
if "Plasmoid.configuration.debugLogging" not in main_qml:
    raise SystemExit("debugLogging non lu depuis la configuration du dock.")
if "running: tasks.debugLogging" not in main_qml:
    raise SystemExit("Minuterie de diagnostic non conditionnée par debugLogging.")
if "filterByScreen: Plasmoid.configuration.showOnlyCurrentScreen" not in main_qml:
    raise SystemExit("Multi-écran non configurable dans le dock.")

mouse_qml = (
    project / "dock/plasmoid/contents/ui/MouseHandler.qml"
).read_text(encoding="utf-8")
if "property bool debugLogging" not in mouse_qml:
    raise SystemExit("Propriété debugLogging absente de MouseHandler.qml.")
if "if (debugLogging)" not in mouse_qml:
    raise SystemExit("Journal de volume non conditionné par debugLogging.")

osd_qml = (
    project / "kwin/osd-reposition/contents/ui/main.qml"
).read_text(encoding="utf-8")
if "KWin.readConfig(\"OsdX\"" not in osd_qml or "KWin.readConfig(\"OsdY\"" not in osd_qml:
    raise SystemExit("L'OSD doit lire sa configuration via KWin.readConfig.")
osd_code = "\n".join(
    line for line in osd_qml.splitlines()
    if not line.lstrip().startswith("//")
)
if "XMLHttpRequest" in osd_code or "QML_XHR" in osd_code:
    raise SystemExit("L'OSD ne doit plus utiliser XHR ni QML_XHR.")

for metadata_path, expected_id in (
    ("dock/plasmoid/metadata.json", "com.github.mattanis.macosdock"),
    ("kwin/osd-reposition/metadata.json", "osd-reposition"),
    ("themes/plasma/WhiteSurLiquid-dark/metadata.json", "WhiteSurLiquid-dark"),
):
    data = json.loads((project / metadata_path).read_text(encoding="utf-8"))
    plugin = data.get("KPlugin", {})
    if plugin.get("Id") != expected_id:
        raise SystemExit(f"Identifiant inattendu dans {metadata_path}")
    if metadata_path.endswith("WhiteSurLiquid-dark/metadata.json"):
        if plugin.get("Name") != "WhiteSur Liquid Dark":
            raise SystemExit("Nom du thème Plasma incorrect.")

layout = (
    project / "config/kde/plasma-org.kde.plasma.desktop-appletsrc"
).read_text(encoding="utf-8")
for plugin in (
    "com.github.mattanis.macosdock",
    "org.kde.plasma.mediacontroller",
):
    if f"plugin={plugin}" not in layout:
        raise SystemExit(f"Widget UI requis absent : {plugin}")
if "applications:dock-trash.desktop" not in layout:
    raise SystemExit("Lanceur Corbeille absent du dock.")
for plugin in (
    "org.kde.plasma.printmanager",
    "org.kde.plasma.vault",
    "org.kde.kdeconnect",
):
    if plugin in layout:
        raise SystemExit(f"Widget non souhaité présent : {plugin}")

# Vérification de la cohérence entre les sources de configuration et les
# chemins gérés.
import subprocess  # noqa: E402

managed_text = (project / "config/managed-paths.txt").read_text(encoding="utf-8")
managed = [
    line.strip().replace("@MULTIARCH@", subprocess.check_output(
        ["dpkg-architecture", "-qDEB_HOST_MULTIARCH"], text=True
    ).strip())
    for line in managed_text.splitlines()
    if line.strip() and not line.lstrip().startswith("#")
]
required = {
    ".config/kdeglobals",
    ".config/kcminputrc",
    ".config/kwinrc",
    ".config/environment.d/99-kwin-qml.conf",
    ".local/share/applications/dock-trash.desktop",
}
missing = required - set(managed)
if missing:
    raise SystemExit(f"Chemins gérés manquants : {sorted(missing)}")
print("[OK] Contrôles statiques des composants validés.")
PY
    assert_contains "$LAST_OUTPUT" "Contrôles statiques des composants validés."
}

run_case "configure-kde --check sans modification et repli d'icônes" \
    case_check_no_modification_and_fallback
run_case "configure-kde --apply : configurations, repli et nettoyage QML" \
    case_apply_fallback_and_legacy_cleanup
run_case "thème d'icônes disponible dans XDG_DATA_HOME" \
    case_requested_theme_available_in_user_data
run_case "fichier hérité non standard préservé" \
    case_legacy_nonstandard_preserved
run_case "échec contrôlé de configure-kde --apply et rollback" \
    case_apply_rollback_on_failure
run_case "échec contrôlé avec sauvegarde externe et rollback" \
    case_apply_rollback_with_external_backup
run_case "configure-kde --apply refusé en session Plasma active" \
    case_refuses_active_plasma
run_case "contrôles statiques du dock, de l'OSD et des thèmes" \
    case_static_component_checks

tests_finish
