#!/usr/bin/env bash
# Fonctions partagées par les scripts d'installation, de sauvegarde,
# de restauration et de désinstallation.
# Ce fichier est destiné à être sourcé, pas exécuté directement.

if [[ -n "${DEBIAN_UI_COMMON_LOADED:-}" ]]; then
    return 0
fi
DEBIAN_UI_COMMON_LOADED=1

debian_ui_info() {
    printf '\033[1;36m[INFO]\033[0m %s\n' "$*"
}

debian_ui_success() {
    printf '\033[1;32m[OK]\033[0m %s\n' "$*"
}

debian_ui_warn() {
    printf '\033[1;33m[ATTENTION]\033[0m %s\n' "$*" >&2
}

debian_ui_error() {
    printf '\033[1;31m[ERREUR]\033[0m %s\n' "$*" >&2
}

debian_ui_check_no_symlink_path() {
    local absolute="$1"
    local label="$2"
    local current=""
    local -a segments=()
    local segment

    if [[ -z "$absolute" || "$absolute" != /* ]]; then
        debian_ui_error "$label doit être un chemin absolu : $absolute"
        return 1
    fi

    IFS='/' read -r -a segments <<< "$absolute"

    for segment in "${segments[@]}"; do
        [[ -z "$segment" ]] && continue
        current="$current/$segment"

        if [[ -L "$current" ]]; then
            debian_ui_error "Composant symbolique interdit dans $label : $current"
            return 1
        fi

        if [[ -e "$current" && ! -d "$current" ]]; then
            debian_ui_error "Composant non dossier dans $label : $current"
            return 1
        fi
    done

    return 0
}

debian_ui_validate_home() {
    local home="${HOME:-}"
    local owner
    local uid

    if [[ -z "$home" ]]; then
        debian_ui_error "HOME n'est pas défini."
        return 1
    fi

    if [[ "$home" != /* ]]; then
        debian_ui_error "HOME doit être un chemin absolu : $home"
        return 1
    fi

    if [[ "$home" == "/" ]]; then
        debian_ui_error "HOME ne peut pas être la racine /."
        return 1
    fi

    if [[ "$home" == */ ]]; then
        debian_ui_error "HOME ne doit pas se terminer par / : $home"
        return 1
    fi

    case "$home" in
        *$'\n'*|*$'\t'*|*$'\r'*)
            debian_ui_error "HOME contient un caractère interdit."
            return 1
            ;;
        *//*|*/./*|*/../*|*/.|*/..)
            debian_ui_error "HOME doit être un chemin canonique sans . ni .. : $home"
            return 1
            ;;
    esac

    if [[ -L "$home" ]]; then
        debian_ui_error "HOME ne doit pas être un lien symbolique : $home"
        return 1
    fi

    if ! debian_ui_check_no_symlink_path "$home" "HOME"; then
        return 1
    fi

    if [[ ! -d "$home" ]]; then
        debian_ui_error "HOME doit être un dossier existant : $home"
        return 1
    fi

    if [[ ! -w "$home" ]]; then
        debian_ui_error "HOME n'est pas accessible en écriture : $home"
        return 1
    fi

    uid="$(id -u)"
    if ! owner="$(stat -c '%u' -- "$home" 2>/dev/null)"; then
        debian_ui_error "Impossible de vérifier le propriétaire de HOME : $home"
        return 1
    fi

    if [[ "$owner" != "$uid" ]]; then
        debian_ui_error "HOME n'appartient pas à l'utilisateur courant : $home"
        return 1
    fi

    return 0
}

debian_ui_multiarch() {
    local arch

    if ! command -v dpkg-architecture >/dev/null 2>&1; then
        debian_ui_error "Outil manquant : dpkg-architecture"
        return 1
    fi

    if ! arch="$(dpkg-architecture -qDEB_HOST_MULTIARCH 2>/dev/null)" ||
       [[ -z "$arch" ]]; then
        debian_ui_error "Impossible de déterminer l'architecture multiarch."
        return 1
    fi

    if [[ ! "$arch" =~ ^[A-Za-z0-9_-]+$ ]]; then
        debian_ui_error "Architecture multiarch invalide : $arch"
        return 1
    fi

    printf '%s\n' "$arch"
}

debian_ui_validate_relative_path() {
    local relative="$1"

    if [[ -z "$relative" ]]; then
        debian_ui_error "Chemin relatif vide."
        return 1
    fi

    if [[ "$relative" == /* ]]; then
        debian_ui_error "Chemin absolu interdit : $relative"
        return 1
    fi

    case "$relative" in
        *$'\t'*|*$'\n'*|*$'\r'*)
            debian_ui_error "Caractère interdit dans le chemin : $relative"
            return 1
            ;;
        ..|../*|*/..|*/../*|.|./*|*/.|*/./*)
            debian_ui_error "Chemin relatif interdit : $relative"
            return 1
            ;;
        *//*)
            debian_ui_error "Chemin relatif invalide : $relative"
            return 1
            ;;
    esac

    return 0
}

debian_ui_load_managed_paths() {
    local project_dir="$1"
    local arch="$2"
    local file="$project_dir/config/managed-paths.txt"
    local line
    local expanded
    local count=0
    local -A seen=()

    DEBIAN_UI_MANAGED_PATHS=()

    if [[ ! -f "$file" ]]; then
        debian_ui_error "Liste des chemins gérés absente : $file"
        return 1
    fi

    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"

        [[ -z "$line" ]] && continue
        [[ "$line" == \#* ]] && continue

        expanded="${line//@MULTIARCH@/$arch}"

        if ! debian_ui_validate_relative_path "$expanded"; then
            return 1
        fi

        if [[ -n "${seen[$expanded]:-}" ]]; then
            debian_ui_error "Chemin géré en double : $expanded"
            return 1
        fi

        seen["$expanded"]=1
        DEBIAN_UI_MANAGED_PATHS+=("$expanded")
        count=$((count + 1))
    done < "$file"

    if [[ "$count" -eq 0 ]]; then
        debian_ui_error "La liste des chemins gérés est vide."
        return 1
    fi

    return 0
}

debian_ui_path_is_managed() {
    local relative="$1"
    local managed

    for managed in "${DEBIAN_UI_MANAGED_PATHS[@]}"; do
        if [[ "$managed" == "$relative" ]]; then
            return 0
        fi
    done

    return 1
}

debian_ui_check_parent_symlinks() {
    local home="$1"
    local relative="$2"
    local -a parts=()
    local current="$home"
    local index
    local last
    local part

    IFS='/' read -r -a parts <<< "$relative"
    last=$(( ${#parts[@]} - 1 ))

    for ((index = 0; index < last; index++)); do
        part="${parts[$index]}"
        [[ -z "$part" ]] && continue
        current="$current/$part"

        if [[ -L "$current" ]]; then
            debian_ui_error "Dossier parent symbolique interdit : $current"
            return 1
        fi

        if [[ -e "$current" && ! -d "$current" ]]; then
            debian_ui_error "Composant parent non dossier : $current"
            return 1
        fi
    done

    return 0
}

debian_ui_check_all_parent_symlinks() {
    local home="$1"
    local relative

    for relative in "${DEBIAN_UI_MANAGED_PATHS[@]}"; do
        debian_ui_check_parent_symlinks "$home" "$relative" || return 1
    done

    return 0
}

debian_ui_require_no_plasma() {
    local process
    local rc

    if ! command -v pgrep >/dev/null 2>&1; then
        debian_ui_error "Outil manquant : pgrep"
        return 1
    fi

    for process in plasmashell kwin_wayland kwin_x11; do
        rc=0
        pgrep -u "$(id -u)" -x "$process" >/dev/null 2>&1 || rc=$?

        if [[ "$rc" -eq 0 ]]; then
            debian_ui_error "Une session Plasma ou KWin est encore active ($process)."
            debian_ui_info "Déconnecte-toi complètement de KDE avant cette opération."
            return 1
        fi

        if [[ "$rc" -ne 1 ]]; then
            debian_ui_error "Impossible de vérifier le processus $process (code $rc)."
            return 1
        fi
    done

    return 0
}

debian_ui_missing_tools() {
    local missing=0
    local tool

    for tool in "$@"; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            debian_ui_error "Outil manquant : $tool"
            missing=1
        fi
    done

    return "$missing"
}

debian_ui_plasma_version() {
    local tmp
    local version

    if ! tmp="$(mktemp -d "${TMPDIR:-/tmp}/debian-ui-plasma-version.XXXXXX")"; then
        debian_ui_error "Impossible de créer un dossier temporaire pour plasmashell."
        return 1
    fi

    if ! mkdir -p -- \
        "$tmp/home" "$tmp/cache" "$tmp/config" "$tmp/data" "$tmp/state" \
        "$tmp/runtime"
    then
        rm -rf -- "$tmp"
        debian_ui_error "Impossible de préparer l'environnement temporaire de plasmashell."
        return 1
    fi

    if ! chmod 700 -- "$tmp/runtime"; then
        rm -rf -- "$tmp"
        debian_ui_error "Impossible de sécuriser l'environnement temporaire de plasmashell."
        return 1
    fi

    if ! version="$(
        HOME="$tmp/home" \
        XDG_CACHE_HOME="$tmp/cache" \
        XDG_CONFIG_HOME="$tmp/config" \
        XDG_DATA_HOME="$tmp/data" \
        XDG_STATE_HOME="$tmp/state" \
        XDG_RUNTIME_DIR="$tmp/runtime" \
        QT_QPA_PLATFORM=offscreen \
        dpkg-query -W -f='${db:Status-Status} ${Version}' plasma-workspace |
            awk '$1 == "installed" {
                v = $2
                sub(/^[0-9]+:/, "", v)
                sub(/-[^-]+$/, "", v)
                print "plasmashell " v
                found = 1
            } END { if (!found) exit 1 }'
    )"; then
        rm -rf -- "$tmp"
        debian_ui_error "Impossible de déterminer la version de Plasma."
        return 1
    fi

    if [[ -z "$version" ]]; then
        rm -rf -- "$tmp"
        debian_ui_error "Version de Plasma vide ou illisible."
        return 1
    fi

    if ! rm -rf -- "$tmp"; then
        debian_ui_error "Nettoyage du dossier temporaire impossible : $tmp"
        return 1
    fi

    printf '%s\n' "$version"
}

debian_ui_check_packages_file() {
    local file="$1"
    local package
    local status
    local missing=0

    if [[ ! -f "$file" ]]; then
        debian_ui_error "Liste de dépendances absente : $file"
        return 1
    fi

    while IFS= read -r package || [[ -n "$package" ]]; do
        package="${package%$'\r'}"
        package="${package%%#*}"
        package="${package#"${package%%[![:space:]]*}"}"
        package="${package%"${package##*[![:space:]]}"}"

        [[ -z "$package" ]] && continue

        if status="$(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null)"; then
            :
        else
            status=""
        fi

        if [[ "$status" == "installed" ]]; then
            debian_ui_success "$package"
        else
            debian_ui_error "Paquet manquant : $package"
            missing=1
        fi
    done < "$file"

    return "$missing"
}

debian_ui_preflight() {
    local project_dir="$1"
    local status=0
    local file
    local directory
    local plasma_version
    local pretty="${PRETTY_NAME:-Debian}"

    if [[ ! -f /etc/debian_version ]]; then
        debian_ui_error "Ce programme nécessite Debian."
        return 1
    fi

    if [[ -f /etc/os-release ]]; then
        # shellcheck disable=SC1091
        source /etc/os-release
        pretty="${PRETTY_NAME:-Debian}"

        if [[ "${ID:-}" != "debian" ]]; then
            debian_ui_error "Distribution non prise en charge : ${PRETTY_NAME:-inconnue}"
            return 1
        fi

        if [[ "${VERSION_ID:-}" != "13" ]]; then
            debian_ui_warn "Debian 13 est la version ciblée. Version détectée : ${VERSION_ID:-inconnue}"
        fi
    fi

    if ! command -v plasmashell >/dev/null 2>&1; then
        debian_ui_error "KDE Plasma n'est pas installé (plasmashell introuvable)."
        status=1
    else
        debian_ui_success "Distribution : $pretty"
        if plasma_version="$(debian_ui_plasma_version)"; then
            debian_ui_success "Plasma : $plasma_version"
        else
            status=1
        fi
    fi

    debian_ui_info "Vérification des composants du projet"

    for file in \
        packages/apt-dependencies.txt \
        packages/apt-build-dependencies.txt \
        config/managed-paths.txt \
        config/input/scroll.conf \
        config/kde/kdeglobals \
        config/kde/kglobalshortcutsrc \
        config/kde/kscreenlockerrc \
        config/kde/kwinrc \
        config/kde/plasma-org.kde.plasma.desktop-appletsrc \
        config/kde/plasmarc \
        config/kde/plasmashellrc \
        config/plasma-workspace/env/macosdock-qml-path.sh \
        scripts/common.sh \
        scripts/backup.sh \
        scripts/restore.sh \
        scripts/uninstall.sh \
        scripts/install-components.sh \
        scripts/configure-kde.sh \
        scripts/configure-scroll.sh \
        scripts/install-offline.sh \
        dock/plasmoid/metadata.json \
        dock/plasmoid/CMakeLists.txt \
        dock/plasmoid/src/qmldir \
        dock/plasmoid/contents/ui/main.qml \
        dock/plasmoid/contents/icons/com.github.mattanis.macosdock.png \
        kwin/osd-reposition/metadata.json \
        kwin/osd-reposition/contents/ui/main.qml \
        launchers/dock-trash.desktop \
        themes/plasma/WhiteSurLiquid-dark/metadata.json \
        themes/plasma/WhiteSurLiquid-dark/metadata.desktop \
        themes/aurorae/WhiteSur-Sharp-dark/metadata.desktop
    do
        if [[ -f "$project_dir/$file" ]]; then
            debian_ui_success "Fichier présent : $file"
        else
            debian_ui_error "Fichier manquant : $file"
            status=1
        fi
    done

    for directory in \
        themes/plasma/WhiteSurLiquid-dark \
        themes/aurorae/WhiteSur-Sharp-dark \
        kwin/osd-reposition
    do
        if [[ -d "$project_dir/$directory" ]]; then
            debian_ui_success "Dossier présent : $directory"
        else
            debian_ui_error "Dossier manquant : $directory"
            status=1
        fi
    done

    debian_ui_info "Vérification des outils nécessaires"

    if ! debian_ui_missing_tools \
        bash sh find grep sed awk cp mv rm mkdir chmod stat mktemp realpath \
        date touch sort head tr python3 pgrep dpkg-query dpkg-architecture \
        cmake g++ make busctl
    then
        status=1
    fi

    debian_ui_info "Vérification des dépendances APT"

    debian_ui_check_packages_file "$project_dir/packages/apt-dependencies.txt" ||
        status=1
    debian_ui_check_packages_file "$project_dir/packages/apt-build-dependencies.txt" ||
        status=1

    if ! command -v dolphin >/dev/null 2>&1; then
        debian_ui_warn "Application référencée absente : dolphin (lanceur Corbeille)."
        debian_ui_warn "Elle n'est pas installée automatiquement par ce projet."
    fi

    if ! command -v kwriteconfig6 >/dev/null 2>&1; then
        debian_ui_warn "kwriteconfig6 absent : la persistance du défilement central sera manuelle."
    fi

    return "$status"
}

debian_ui_validate_backup() {
    local arg="$1"
    local root_rel=".local/share/debian-desktop-setup/backups"
    local root
    local backup_dir
    local marker
    local suffix
    local expected

    if ! debian_ui_check_parent_symlinks "$HOME" "$root_rel/placeholder"; then
        return 1
    fi

    if [[ -L "$HOME/$root_rel" ]]; then
        debian_ui_error "Le dossier de sauvegardes ne doit pas être un lien symbolique : $HOME/$root_rel"
        return 1
    fi

    if [[ -z "$arg" ]]; then
        debian_ui_error "Chemin de sauvegarde vide."
        return 1
    fi

    if [[ "$arg" != /* ]]; then
        debian_ui_error "La sauvegarde doit être un chemin absolu : $arg"
        return 1
    fi

    if [[ "$arg" == */ ]]; then
        debian_ui_error "Chemin de sauvegarde invalide (slash final) : $arg"
        return 1
    fi

    if [[ "$arg" != "$HOME/$root_rel/"* ]]; then
        debian_ui_error "La sauvegarde doit se trouver dans le dossier officiel : $HOME/$root_rel"
        return 1
    fi

    suffix="${arg#"$HOME/$root_rel/"}"
    if [[ -z "$suffix" || "$suffix" == */* || "$suffix" == "." || "$suffix" == ".." ]]; then
        debian_ui_error "La sauvegarde doit être un dossier direct du dossier officiel : $arg"
        return 1
    fi

    if ! debian_ui_check_parent_symlinks "$HOME" "$root_rel/$suffix"; then
        return 1
    fi

    if [[ -L "$HOME/$root_rel/$suffix" ]]; then
        debian_ui_error "La sauvegarde ne doit pas être un lien symbolique : $arg"
        return 1
    fi

    if [[ ! -d "$HOME/$root_rel/$suffix" ]]; then
        debian_ui_error "La sauvegarde n'est pas un dossier : $arg"
        return 1
    fi

    if ! backup_dir="$(realpath -e -- "$arg" 2>/dev/null)"; then
        debian_ui_error "Sauvegarde introuvable : $arg"
        return 1
    fi

    if ! root="$(realpath -e -- "$HOME/$root_rel" 2>/dev/null)"; then
        debian_ui_error "Dossier de sauvegardes introuvable : $HOME/$root_rel"
        return 1
    fi

    expected="$root/$suffix"
    if [[ "$backup_dir" != "$expected" ]]; then
        debian_ui_error "Chemin de sauvegarde non canonique ou composant symbolique refusé : $arg"
        return 1
    fi

    for marker in "$backup_dir/.complete" "$backup_dir/manifest.tsv"; do
        if [[ -L "$marker" || ! -f "$marker" ]]; then
            debian_ui_error "Sauvegarde incomplète ou invalide : $backup_dir"
            return 1
        fi
    done

    if [[ -L "$backup_dir/restore-data" || ! -d "$backup_dir/restore-data" ]]; then
        debian_ui_error "Données de restauration absentes ou invalides : $backup_dir"
        return 1
    fi

    # Validation stricte en lecture seule : manifeste, chemins gérés,
    # parents.tsv et arborescence restore-data. Une sauvegarde externe corrompue
    # doit être refusée avant tout déploiement ou toute modification.
    if ! bash "$PROJECT_DIR/scripts/restore.sh" --check "$backup_dir" >/dev/null; then
        debian_ui_error "Validation stricte de la sauvegarde impossible : $backup_dir"
        return 1
    fi

    DEBIAN_UI_VALIDATED_BACKUP="$backup_dir"
    return 0
}

debian_ui_acquire_backup() {
    local project_dir="$1"
    local candidate
    local source_kind

    DEBIAN_UI_ACQUIRED_BACKUP=""
    DEBIAN_UI_ACQUIRED_BACKUP_SOURCE=""

    if [[ -n "${DEBIAN_UI_BACKUP:-}" ]]; then
        candidate="$DEBIAN_UI_BACKUP"
        source_kind="existing"
    else
        if ! candidate="$(bash "$project_dir/scripts/backup.sh" --print-path)"; then
            debian_ui_error "Création de la sauvegarde impossible."
            return 1
        fi
        source_kind="created"
    fi

    if ! debian_ui_validate_backup "$candidate"; then
        return 1
    fi

    if [[ -z "${DEBIAN_UI_VALIDATED_BACKUP:-}" ]]; then
        debian_ui_error "Sauvegarde non validée."
        return 1
    fi

    DEBIAN_UI_ACQUIRED_BACKUP="$DEBIAN_UI_VALIDATED_BACKUP"
    DEBIAN_UI_ACQUIRED_BACKUP_SOURCE="$source_kind"
    return 0
}

debian_ui_atomic_install_file() {
    local source="$1"
    local target="$2"
    local mode="$3"
    local parent
    local base
    local temporary

    if [[ ! -f "$source" || -L "$source" ]]; then
        debian_ui_error "Fichier source invalide : $source"
        return 1
    fi

    if [[ -z "$mode" || ! "$mode" =~ ^[0-7]{3,4}$ ]]; then
        debian_ui_error "Mode de fichier invalide : $mode"
        return 1
    fi

    parent="$(dirname -- "$target")"
    base="$(basename -- "$target")"

    if ! debian_ui_check_no_symlink_path "$parent" "le dossier parent"; then
        return 1
    fi

    if ! mkdir -p -- "$parent"; then
        debian_ui_error "Impossible de créer le dossier : $parent"
        return 1
    fi

    if [[ -d "$target" && ! -L "$target" ]]; then
        debian_ui_error "La cible est un dossier, remplacement refusé : $target"
        return 1
    fi

    if ! temporary="$(mktemp "$parent/.${base}.tmp.XXXXXX")"; then
        debian_ui_error "Impossible de créer un fichier temporaire dans : $parent"
        return 1
    fi

    if ! cp -- "$source" "$temporary"; then
        rm -f -- "$temporary"
        debian_ui_error "Copie impossible vers : $temporary"
        return 1
    fi

    if ! chmod "$mode" -- "$temporary"; then
        rm -f -- "$temporary"
        debian_ui_error "Impossible d'appliquer le mode $mode à : $temporary"
        return 1
    fi

    # -T garantit que la cible est remplacée elle-même, même s'il s'agit
    # d'un lien symbolique vers un dossier : aucun écrasement à travers un lien.
    if ! mv -T -f -- "$temporary" "$target"; then
        rm -f -- "$temporary"
        debian_ui_error "Remplacement impossible : $target"
        return 1
    fi

    return 0
}

debian_ui_icon_theme_available() {
    local theme="$1"
    local data_home
    local directory
    local -a search_dirs=()
    local -a extra_dirs=()

    if [[ -z "$theme" ]]; then
        return 1
    fi

    case "$theme" in
        */*|.*)
            return 1
            ;;
    esac

    data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
    search_dirs+=("$data_home" "$HOME/.local/share" "$HOME/.icons")

    if [[ -n "${XDG_DATA_DIRS:-}" ]]; then
        IFS=':' read -r -a extra_dirs <<< "$XDG_DATA_DIRS"
        search_dirs+=("${extra_dirs[@]}")
    else
        search_dirs+=("/usr/local/share" "/usr/share")
    fi

    for directory in "${search_dirs[@]}"; do
        [[ -n "$directory" ]] || continue
        if [[ -f "$directory/icons/$theme/index.theme" ]]; then
            return 0
        fi
    done

    return 1
}

debian_ui_select_icon_theme() {
    local requested="$1"
    local fallback

    if debian_ui_icon_theme_available "$requested"; then
        printf '%s\n' "$requested"
        return 0
    fi

    for fallback in breeze breeze-dark Adwaita hicolor oxygen; do
        if debian_ui_icon_theme_available "$fallback"; then
            printf '%s\n' "$fallback"
            return 0
        fi
    done

    return 1
}
