#!/usr/bin/env bash
# Préparation, validation et application des configurations KDE Plasma.
# --check valide sans modifier HOME.
# --apply applique les configurations après sauvegarde complète.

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
Usage : configure-kde.sh [--check|--apply|--help]

--check prépare et valide les configurations dans un dossier temporaire
        sans modifier HOME.
--apply applique les configurations KDE après sauvegarde complète.
--help affiche cette aide et ne modifie rien.
EOF
}

if [[ $# -gt 1 ]]; then
    echo "[ERREUR] Arguments en trop : $*" >&2
    usage >&2
    exit 2
fi

MODE="${1:---check}"

case "$MODE" in
    --check|--apply) ;;
    --help|-h)
        usage
        exit 0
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

if ! debian_ui_missing_tools \
    sh grep sed awk cp mv rm mkdir chmod mktemp realpath python3 tr
then
    exit 1
fi

if [[ "$MODE" == "--apply" ]]; then
    debian_ui_require_no_plasma || exit 1
fi

KDE_SOURCE="$PROJECT_DIR/config/kde"
QML_SOURCE="$PROJECT_DIR/config/plasma-workspace/env/macosdock-qml-path.sh"
LAYOUT="$KDE_SOURCE/plasma-org.kde.plasma.desktop-appletsrc"
LEGACY_ENV_REL=".config/environment.d/99-kwin-qml.conf"

KDE_CONFIG_FILES=(
    kdeglobals
    kglobalshortcutsrc
    kscreenlockerrc
    kwinrc
    plasma-org.kde.plasma.desktop-appletsrc
    plasmarc
    plasmashellrc
)

KDE_MANAGED_RELATIVE=(
    .config/kdeglobals
    .config/kglobalshortcutsrc
    .config/kscreenlockerrc
    .config/kwinrc
    .config/plasma-org.kde.plasma.desktop-appletsrc
    .config/plasmarc
    .config/plasmashellrc
    .config/plasma-workspace/env/macosdock-qml-path.sh
    "$LEGACY_ENV_REL"
)

for relative in "${KDE_MANAGED_RELATIVE[@]}"; do
    if ! debian_ui_path_is_managed "$relative"; then
        debian_ui_error "Chemin non déclaré dans config/managed-paths.txt : $relative"
        exit 1
    fi
done

WORK_DIR=""
ROLLBACK_ARMED=false
BACKUP_DIR=""

rollback_on_failure() {
    local status=$?
    trap - EXIT

    if [[ "$status" -ne 0 && "$ROLLBACK_ARMED" == true &&
          "${DEBIAN_UI_OFFLINE_TRANSACTION:-}" != "1" ]]; then
        debian_ui_warn "Échec de l'application : restauration automatique..."
        set +e
        if bash "$PROJECT_DIR/scripts/restore.sh" --apply "$BACKUP_DIR"; then
            debian_ui_success "Restauration automatique terminée."
        else
            debian_ui_error "Restauration automatique impossible."
            debian_ui_warn "Sauvegarde conservée : $BACKUP_DIR"
        fi
    fi

    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
        rm -rf -- "$WORK_DIR"
    fi

    exit "$status"
}
trap rollback_on_failure EXIT

WORK_DIR="$(mktemp -d)"

for plugin in \
    org.kde.plasma.printmanager \
    org.kde.plasma.vault \
    org.kde.kdeconnect
do
    if grep -Fq "$plugin" "$LAYOUT"; then
        debian_ui_error "Widget non souhaité : $plugin"
        exit 1
    fi
done

for plugin in \
    com.github.mattanis.macosdock \
    org.kde.plasma.mediacontroller
do
    if ! grep -Fxq "plugin=$plugin" "$LAYOUT"; then
        debian_ui_error "Widget indispensable absent : $plugin"
        exit 1
    fi
done

if ! grep -Fq "applications:dock-trash.desktop" "$LAYOUT"; then
    debian_ui_error "Lanceur Corbeille absent de la configuration du dock."
    exit 1
fi

if ! grep -Fxq "name=WhiteSurLiquid-dark" "$KDE_SOURCE/plasmarc"; then
    debian_ui_error "Thème Plasma attendu absent de plasmarc : WhiteSurLiquid-dark"
    exit 1
fi

if ! grep -Fxq "osd-repositionEnabled=true" "$KDE_SOURCE/kwinrc"; then
    debian_ui_error "Script KWin osd-reposition non activé dans kwinrc."
    exit 1
fi

if ! grep -Fxq "[Script-osd-reposition]" "$KDE_SOURCE/kwinrc"; then
    debian_ui_error "Section [Script-osd-reposition] absente de kwinrc."
    exit 1
fi

if ! grep -Fxq "theme=__aurorae__svg__WhiteSur-Sharp-dark" "$KDE_SOURCE/kwinrc"; then
    debian_ui_error "Décoration WhiteSur-Sharp-dark absente de kwinrc."
    exit 1
fi

THEME_PLASMA_DIR="$PROJECT_DIR/themes/plasma/WhiteSurLiquid-dark"
THEME_AURORAE_DIR="$PROJECT_DIR/themes/aurorae/WhiteSur-Sharp-dark"

if ! python3 - "$THEME_PLASMA_DIR/metadata.json" "$THEME_PLASMA_DIR/metadata.desktop" <<'PY'
import json
import sys
from pathlib import Path

metadata_json, metadata_desktop = sys.argv[1:3]

try:
    data = json.loads(Path(metadata_json).read_text(encoding="utf-8"))
except (OSError, json.JSONDecodeError) as error:
    print(f"[ERREUR] Métadonnées Plasma invalides : {error}", file=sys.stderr)
    sys.exit(1)

plugin = data.get("KPlugin") if isinstance(data, dict) else None
if not isinstance(plugin, dict):
    print("[ERREUR] Section KPlugin absente de metadata.json.", file=sys.stderr)
    sys.exit(1)

if plugin.get("Id") != "WhiteSurLiquid-dark":
    print("[ERREUR] Identifiant du thème Plasma incorrect dans metadata.json.", file=sys.stderr)
    sys.exit(1)

if not plugin.get("Name"):
    print("[ERREUR] Nom du thème Plasma absent de metadata.json.", file=sys.stderr)
    sys.exit(1)

try:
    desktop_lines = Path(metadata_desktop).read_text(encoding="utf-8").splitlines()
except OSError as error:
    print(f"[ERREUR] Métadonnées desktop illisibles : {error}", file=sys.stderr)
    sys.exit(1)

if "X-KDE-PluginInfo-Name=WhiteSurLiquid-dark" not in desktop_lines:
    print("[ERREUR] X-KDE-PluginInfo-Name incohérent dans metadata.desktop.", file=sys.stderr)
    sys.exit(1)
PY
then
    exit 1
fi

if [[ ! -f "$THEME_AURORAE_DIR/metadata.desktop" ]]; then
    debian_ui_error "Métadonnées du thème Aurorae absentes : $THEME_AURORAE_DIR/metadata.desktop"
    exit 1
fi

echo "[OK] Widgets UI validés"
echo "[OK] Métadonnées des thèmes validées"

echo "[INFO] Préparation des configurations KDE"

for file in "${KDE_CONFIG_FILES[@]}"; do
    if [[ ! -s "$KDE_SOURCE/$file" ]]; then
        debian_ui_error "Configuration absente ou vide : $file"
        exit 1
    fi
    cp -- "$KDE_SOURCE/$file" "$WORK_DIR/$file"
    echo "[OK] $file"
done

echo
echo "[INFO] Résolution du thème d'icônes"

REQUESTED_ICON_THEME="$(
    awk '
        /^\[/ { in_section = ($0 == "[Icons]"); next }
        in_section && index($0, "Theme=") == 1 {
            print substr($0, 7)
            exit
        }
    ' "$KDE_SOURCE/kdeglobals"
)"
REQUESTED_ICON_THEME="${REQUESTED_ICON_THEME%$'\r'}"

if [[ -z "$REQUESTED_ICON_THEME" ]]; then
    debian_ui_error "Thème d'icônes non défini dans [Icons] de kdeglobals."
    exit 1
fi

if ! SELECTED_ICON_THEME="$(debian_ui_select_icon_theme "$REQUESTED_ICON_THEME")"; then
    debian_ui_error "Aucun thème d'icônes disponible (demandé : $REQUESTED_ICON_THEME)."
    debian_ui_error "Installe un thème d'icônes système comme breeze ou Adwaita."
    exit 1
fi

if [[ "$SELECTED_ICON_THEME" == "$REQUESTED_ICON_THEME" ]]; then
    debian_ui_success "Thème d'icônes disponible : $SELECTED_ICON_THEME"
else
    debian_ui_warn "Thème d'icônes '$REQUESTED_ICON_THEME' absent."
    debian_ui_warn "Utilisation du thème disponible : '$SELECTED_ICON_THEME'."
fi

python3 - "$WORK_DIR/kdeglobals" "$WORK_DIR/kdeglobals.tmp" "$SELECTED_ICON_THEME" <<'PY'
import sys

source, destination, theme = sys.argv[1:4]

with open(source, encoding="utf-8") as handle:
    lines = handle.read().splitlines()

output = []
in_icons = False
replaced = False

for line in lines:
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        if in_icons and not replaced:
            output.append(f"Theme={theme}")
            replaced = True
        in_icons = stripped == "[Icons]"
        output.append(line)
        continue

    if in_icons and stripped.startswith("Theme="):
        output.append(f"Theme={theme}")
        replaced = True
    else:
        output.append(line)

if in_icons and not replaced:
    output.append(f"Theme={theme}")
    replaced = True

if not replaced:
    if output and output[-1] != "":
        output.append("")
    output.append("[Icons]")
    output.append(f"Theme={theme}")

with open(destination, "w", encoding="utf-8") as handle:
    handle.write("\n".join(output) + "\n")
PY

if ! grep -Fxq "Theme=$SELECTED_ICON_THEME" "$WORK_DIR/kdeglobals.tmp"; then
    debian_ui_error "Réécriture du thème d'icônes invalide."
    exit 1
fi

mv -f -- "$WORK_DIR/kdeglobals.tmp" "$WORK_DIR/kdeglobals"

echo
echo "[INFO] Préparation des environnements QML"

sed "s/@MULTIARCH@/$MULTIARCH/g" \
    "$QML_SOURCE" \
    > "$WORK_DIR/macosdock-qml-path.sh"

if ! sh -n "$WORK_DIR/macosdock-qml-path.sh"; then
    debian_ui_error "Syntaxe invalide : macosdock-qml-path.sh"
    exit 1
fi

if grep -q '@MULTIARCH@' "$WORK_DIR/macosdock-qml-path.sh"; then
    debian_ui_error "Architecture non remplacée dans macosdock-qml-path.sh."
    exit 1
fi

echo "[OK] Architecture : $MULTIARCH"
echo "[OK] Environnement Plasma"

legacy_env_target="$HOME/$LEGACY_ENV_REL"

if [[ -L "$legacy_env_target" ]]; then
    debian_ui_info "Fichier hérité symbolique conservé : $legacy_env_target"
elif [[ -f "$legacy_env_target" ]]; then
    if ! legacy_content="$(tr -d '[:space:]' < "$legacy_env_target")"; then
        debian_ui_error "Impossible de lire l'ancien fichier : $legacy_env_target"
        exit 1
    fi
    if [[ "$legacy_content" == "QML_XHR_ALLOW_FILE_READ=1" ]]; then
        echo "[INFO] Ancien réglage QML_XHR_ALLOW_FILE_READ détecté : sera retiré."
    else
        debian_ui_warn "Fichier hérité non standard conservé : $legacy_env_target"
    fi
elif [[ -d "$legacy_env_target" ]]; then
    debian_ui_warn "Dossier inattendu à l'emplacement de l'ancien fichier : $legacy_env_target"
fi

echo
echo "[OK] Préparation terminée."

if [[ "$MODE" == "--apply" ]]; then
    debian_ui_check_all_parent_symlinks "$HOME" || exit 1

    debian_ui_acquire_backup "$PROJECT_DIR" || exit 1
    BACKUP_DIR="$DEBIAN_UI_ACQUIRED_BACKUP"

    if [[ "$DEBIAN_UI_ACQUIRED_BACKUP_SOURCE" == "created" ]]; then
        debian_ui_info "Sauvegarde complète créée : $BACKUP_DIR"
    else
        debian_ui_info "Utilisation de la sauvegarde existante : $BACKUP_DIR"
    fi

    ROLLBACK_ARMED=true

    echo
    echo "[INFO] Installation des configurations KDE"

    for file in "${KDE_CONFIG_FILES[@]}"; do
        debian_ui_atomic_install_file \
            "$WORK_DIR/$file" "$HOME/.config/$file" 600 || exit 1
        echo "[OK] $HOME/.config/$file"
    done

    debian_ui_atomic_install_file \
        "$WORK_DIR/macosdock-qml-path.sh" \
        "$HOME/.config/plasma-workspace/env/macosdock-qml-path.sh" 755 || exit 1
    echo "[OK] $HOME/.config/plasma-workspace/env/macosdock-qml-path.sh"

    if [[ -f "$legacy_env_target" && ! -L "$legacy_env_target" ]]; then
        if ! legacy_content="$(tr -d '[:space:]' < "$legacy_env_target")"; then
            debian_ui_error "Impossible de relire l'ancien fichier : $legacy_env_target"
            exit 1
        fi
        if [[ "$legacy_content" == "QML_XHR_ALLOW_FILE_READ=1" ]]; then
            rm -f -- "$legacy_env_target" || exit 1
            echo "[OK] Ancien fichier QML_XHR_ALLOW_FILE_READ retiré : $legacy_env_target"
        fi
    fi

    ROLLBACK_ARMED=false

    echo
    echo "[OK] Configurations installées."
    echo "[OK] Sauvegarde conservée : $BACKUP_DIR"
    echo "[INFO] La session KDE n'a pas été redémarrée."
else
    echo "[INFO] Aucune configuration active n'a été modifiée."
    echo "[INFO] Application disponible avec --apply."
fi
