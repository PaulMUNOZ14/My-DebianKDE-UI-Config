#!/usr/bin/env bash
# Restauration vérifiée d'une sauvegarde des chemins gérés.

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
Usage : restore.sh --check [sauvegarde]
        restore.sh --apply [sauvegarde]

--check vérifie la sauvegarde sans modifier HOME.
--apply restaure les chemins gérés après avoir vérifié l'absence de session
Plasma/KWin. Sans argument de sauvegarde, la dernière sauvegarde référencée
par backups/latest est utilisée.
EOF
}

if [[ $# -eq 0 ]]; then
    usage
    exit 0
fi

MODE="$1"
shift

case "$MODE" in
    --check|--apply)
        if [[ $# -gt 1 ]]; then
            echo "[ERREUR] Arguments en trop pour $MODE." >&2
            usage >&2
            exit 2
        fi
        BACKUP_ARG="${1:-}"
        ;;
    --help|-h)
        if [[ $# -ne 0 ]]; then
            echo "[ERREUR] Arguments en trop pour $MODE." >&2
            usage >&2
            exit 2
        fi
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
debian_ui_check_all_parent_symlinks "$HOME" || exit 1
debian_ui_check_parent_symlinks \
    "$HOME" ".local/share/debian-desktop-setup/backups/placeholder" || exit 1

if ! command -v python3 >/dev/null 2>&1; then
    debian_ui_error "Outil manquant : python3"
    exit 1
fi

MANAGED_PATHS_FILE="$PROJECT_DIR/config/managed-paths.txt"
if [[ ! -f "$MANAGED_PATHS_FILE" ]]; then
    debian_ui_error "Liste des chemins gérés absente : $MANAGED_PATHS_FILE"
    exit 1
fi

BACKUP_ROOT="$HOME/.local/share/debian-desktop-setup/backups"

if [[ -L "$BACKUP_ROOT" ]]; then
    debian_ui_error "Le dossier de sauvegardes ne doit pas être un lien symbolique : $BACKUP_ROOT"
    exit 1
fi

if [[ -z "$BACKUP_ARG" ]]; then
    LATEST="$BACKUP_ROOT/latest"
    if [[ ! -f "$LATEST" || -L "$LATEST" ]]; then
        debian_ui_error "Aucune sauvegarde référencée dans $LATEST."
        exit 1
    fi
    BACKUP_ARG="$(< "$LATEST")"
    if [[ -z "$BACKUP_ARG" ]]; then
        debian_ui_error "La référence de sauvegarde est vide : $LATEST"
        exit 1
    fi
fi

python3 - "$MODE" "$HOME" "$BACKUP_ROOT" "$BACKUP_ARG" \
    "$MANAGED_PATHS_FILE" "$MULTIARCH" <<'PY'
import errno
import os
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

mode, home_arg, root_arg, backup_arg, managed_arg, arch = sys.argv[1:]


def fail(message):
    print(f"[ERREUR] {message}", file=sys.stderr)
    sys.exit(1)


def lstat_or_none(path):
    try:
        return os.lstat(path)
    except FileNotFoundError:
        return None
    except OSError as error:
        fail(f"Impossible d'examiner {path} : {error}")


def validate_relative(relative, label):
    if not relative:
        fail(f"{label} vide.")
    if relative.startswith("/"):
        fail(f"Chemin absolu interdit : {relative}")
    if any(character in relative for character in ("\t", "\n", "\r")):
        fail(f"Caractère interdit dans le chemin : {relative}")

    segments = relative.split("/")
    if any(segment in ("", ".", "..") for segment in segments):
        fail(f"Chemin relatif interdit : {relative}")


# Validation de HOME avant toute opération.
if not home_arg or not home_arg.startswith("/") or home_arg == "/":
    fail("HOME invalide.")
if home_arg.endswith("/"):
    fail("HOME ne doit pas se terminer par /.")
if any(character in home_arg for character in ("\n", "\t", "\r")):
    fail("HOME contient un caractère interdit.")
if any(part in ("", ".", "..") for part in home_arg.split("/")[1:]):
    fail("HOME doit être un chemin canonique sans . ni ..")

home_lstat = lstat_or_none(home_arg)
if home_lstat is None:
    fail("HOME introuvable.")
if stat.S_ISLNK(home_lstat.st_mode):
    fail("HOME ne doit pas être un lien symbolique.")
if not stat.S_ISDIR(home_lstat.st_mode):
    fail("HOME doit être un dossier.")
if home_lstat.st_uid != os.getuid():
    fail("HOME n'appartient pas à l'utilisateur courant.")

home_component = Path("/")
for part in home_arg.split("/")[1:]:
    home_component = home_component / part
    component_stat = lstat_or_none(home_component)
    if component_stat is None:
        fail(f"Composant HOME introuvable : {home_component}")
    if stat.S_ISLNK(component_stat.st_mode):
        fail(f"Composant symbolique interdit dans HOME : {home_component}")
    if not stat.S_ISDIR(component_stat.st_mode):
        fail(f"Composant HOME non dossier : {home_component}")

try:
    home = Path(home_arg).resolve(strict=True)
except OSError as error:
    fail(f"Impossible de résoudre HOME : {error}")

if str(home) != home_arg:
    fail("HOME doit être un chemin canonique.")

if not os.access(home, os.W_OK):
    fail("HOME n'est pas accessible en écriture.")


def resolve_existing(path_text, label):
    path = Path(path_text)
    try:
        path_lstat = os.lstat(path)
    except FileNotFoundError:
        fail(f"{label} introuvable : {path_text}")
    except OSError as error:
        fail(f"Impossible d'examiner {label} : {error}")

    if stat.S_ISLNK(path_lstat.st_mode):
        fail(f"{label} ne doit pas être un lien symbolique : {path_text}")

    try:
        return path.resolve(strict=True)
    except OSError as error:
        fail(f"Impossible de résoudre {label} : {error}")


if not backup_arg.startswith("/"):
    fail("La sauvegarde doit être un chemin absolu.")

backup_input = Path(backup_arg)
if any(part in ("..", ".") for part in backup_input.parts):
    fail("Chemin de sauvegarde invalide.")

home_input = Path(home_arg)

try:
    backup_relative = backup_input.relative_to(home_input)
except ValueError:
    fail("La sauvegarde doit se trouver dans HOME.")

official_prefix = (".local", "share", "debian-desktop-setup", "backups")
if (len(backup_relative.parts) != len(official_prefix) + 1
        or backup_relative.parts[:len(official_prefix)] != official_prefix):
    fail("La sauvegarde doit se trouver dans le dossier officiel.")

current = home_input
for part in backup_relative.parts:
    current = current / part
    current_lstat = lstat_or_none(current)
    if current_lstat is None:
        fail(f"Sauvegarde introuvable : {backup_arg}")
    if stat.S_ISLNK(current_lstat.st_mode):
        fail(f"Composant symbolique interdit dans le chemin de sauvegarde : {current}")

root = resolve_existing(root_arg, "Dossier de sauvegardes")
if not root.is_dir():
    fail("Le dossier de sauvegardes n'est pas un dossier.")

backup = resolve_existing(backup_arg, "Sauvegarde")
if backup.parent != root:
    fail("La sauvegarde doit se trouver dans le dossier officiel.")
if backup.name != backup_relative.parts[-1]:
    fail("Chemin de sauvegarde non canonique.")
if not backup.is_dir():
    fail("La sauvegarde n'est pas un dossier.")

complete_stat = lstat_or_none(backup / ".complete")
if complete_stat is None or not stat.S_ISREG(complete_stat.st_mode):
    fail("Sauvegarde incomplète.")

manifest = backup / "manifest.tsv"
manifest_stat = lstat_or_none(manifest)
if manifest_stat is None or not stat.S_ISREG(manifest_stat.st_mode):
    fail("Manifeste absent ou invalide.")

data = backup / "restore-data"
data_stat = lstat_or_none(data)
if data_stat is None or not stat.S_ISDIR(data_stat.st_mode):
    fail("Données de restauration absentes ou invalides.")

# Liste officielle des chemins gérés.
try:
    managed_text = Path(managed_arg).read_text(encoding="utf-8")
except (OSError, UnicodeDecodeError) as error:
    fail(f"Impossible de lire la liste des chemins gérés : {error}")

expected = set()
for line in managed_text.splitlines():
    line = line.strip()
    if not line or line.startswith("#"):
        continue
    relative = line.replace("@MULTIARCH@", arch)
    validate_relative(relative, "Chemin géré")
    if relative in expected:
        fail(f"Chemin géré en double : {relative}")
    expected.add(relative)

if not expected:
    fail("La liste des chemins gérés est vide.")

allowed_parents = set()
for relative in expected:
    segments = relative.split("/")
    for index in range(1, len(segments)):
        allowed_parents.add("/".join(segments[:index]))


def check_data_parents(relative):
    current = data
    for segment in relative.split("/")[:-1]:
        current = current / segment
        current_stat = lstat_or_none(current)
        if current_stat is None:
            return
        if stat.S_ISLNK(current_stat.st_mode):
            fail(f"Composant symbolique interdit dans la sauvegarde : {current}")
        if not stat.S_ISDIR(current_stat.st_mode):
            fail(f"Composant non dossier dans la sauvegarde : {current}")


entries = {}
try:
    manifest_text = manifest.read_text(encoding="utf-8")
except (OSError, UnicodeDecodeError) as error:
    fail(f"Impossible de lire le manifeste : {error}")

for line_number, line in enumerate(manifest_text.splitlines(), start=1):
    if line == "":
        fail(f"Ligne vide dans le manifeste (ligne {line_number}).")

    parts = line.split("\t")
    if len(parts) != 2:
        fail(f"Manifeste mal formé (ligne {line_number}).")

    state, relative = parts
    validate_relative(relative, f"Destination ligne {line_number}")

    if state not in {"absent", "file", "directory", "symlink"}:
        fail(f"État inconnu dans le manifeste (ligne {line_number}) : {state}")

    if relative not in expected:
        fail(f"Destination interdite : {relative}")

    if relative in entries:
        fail(f"Destination en double : {relative}")

    check_data_parents(relative)
    saved = data / relative
    saved_stat = lstat_or_none(saved)

    if state == "absent":
        valid = saved_stat is None
    elif saved_stat is None:
        valid = False
    elif state == "symlink":
        valid = stat.S_ISLNK(saved_stat.st_mode)
    elif state == "file":
        valid = stat.S_ISREG(saved_stat.st_mode)
    else:
        valid = stat.S_ISDIR(saved_stat.st_mode)

    if not valid:
        fail(f"Copie de sauvegarde invalide : {relative}")

    entries[relative] = state

if set(entries) != expected:
    missing = sorted(expected - set(entries))
    extra = sorted(set(entries) - expected)
    details = []
    if missing:
        details.append("manquantes : " + ", ".join(missing))
    if extra:
        details.append("inattendues : " + ", ".join(extra))
    fail(
        "Le manifeste ne couvre pas exactement les chemins gérés"
        + (" (" + " ; ".join(details) + ")" if details else "")
        + "."
    )

saved_entries = {
    relative for relative, state in entries.items() if state != "absent"
}
directory_entries = {
    relative for relative, state in entries.items() if state == "directory"
}


def inside_saved_directory(relative):
    for directory in directory_entries:
        if relative.startswith(directory + "/"):
            return True
    return False


def validate_restore_data_tree():
    def walk(directory, prefix):
        try:
            with os.scandir(directory) as iterator:
                children = list(iterator)
        except OSError as error:
            fail(
                "Impossible de lire les données de restauration : "
                f"{directory} : {error}"
            )

        for child in children:
            relative = f"{prefix}/{child.name}" if prefix else child.name
            child_path = directory / child.name
            child_stat = lstat_or_none(child_path)
            if child_stat is None:
                fail(f"Entrée de sauvegarde introuvable : {relative}")

            if relative in saved_entries:
                if relative in directory_entries:
                    if (stat.S_ISLNK(child_stat.st_mode)
                            or not stat.S_ISDIR(child_stat.st_mode)):
                        fail(f"Copie de sauvegarde invalide : {relative}")
                    walk(child_path, relative)
                continue

            if inside_saved_directory(relative):
                if (stat.S_ISDIR(child_stat.st_mode)
                        and not stat.S_ISLNK(child_stat.st_mode)):
                    walk(child_path, relative)
                continue

            if (relative in allowed_parents
                    and not stat.S_ISLNK(child_stat.st_mode)
                    and stat.S_ISDIR(child_stat.st_mode)):
                walk(child_path, relative)
                continue

            fail(
                "Entrée surnuméraire dans les données de restauration : "
                f"{relative}"
            )

    walk(data, "")


validate_restore_data_tree()

parents_file = backup / "parents.tsv"
parents_stat = lstat_or_none(parents_file)
if parents_stat is None or not stat.S_ISREG(parents_stat.st_mode):
    fail("Liste des dossiers parents absents invalide.")

try:
    parents_text = parents_file.read_text(encoding="utf-8")
except (OSError, UnicodeDecodeError) as error:
    fail(f"Impossible de lire la liste des dossiers parents : {error}")

missing_parents = set()
for line_number, line in enumerate(parents_text.splitlines(), start=1):
    if line == "":
        fail(f"Ligne vide dans la liste des dossiers parents (ligne {line_number}).")

    parts = line.split("\t")
    if len(parts) != 2 or parts[0] != "absent":
        fail(f"Liste des dossiers parents mal formée (ligne {line_number}).")

    relative = parts[1]
    validate_relative(relative, f"Dossier parent ligne {line_number}")

    if relative not in allowed_parents:
        fail(f"Dossier parent interdit : {relative}")

    if relative in missing_parents:
        fail(f"Dossier parent en double : {relative}")

    missing_parents.add(relative)

for relative in sorted(entries):
    print(f"[OK] {entries[relative]:9} {relative}")

if mode == "--check":
    print("\n[OK] Sauvegarde valide. Aucune modification effectuée.")
    sys.exit(0)

# Contrôles avant toute modification en mode --apply.
if shutil.which("pgrep") is None:
    fail("Outil manquant : pgrep")

for process in ("plasmashell", "kwin_wayland", "kwin_x11"):
    try:
        result = subprocess.run(
            ["pgrep", "-u", str(os.getuid()), "-x", process],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except OSError as error:
        fail(f"Impossible de vérifier le processus {process} : {error}")

    if result.returncode == 0:
        fail("Ferme complètement la session KDE avant la restauration.")
    if result.returncode != 1:
        fail(f"Impossible de vérifier le processus {process}.")

if shutil.which("cp") is None:
    fail("Outil manquant : cp")

test_fail_after = None
raw_fail_after = None
if os.environ.get("DEBIAN_UI_TEST_MODE") == "1":
    raw_fail_after = os.environ.get("DEBIAN_UI_TEST_FAIL_RESTORE_AFTER")
if raw_fail_after:
    try:
        test_fail_after = int(raw_fail_after)
        if test_fail_after < 1:
            raise ValueError("valeur inférieure à 1")
    except ValueError:
        fail("Valeur invalide pour DEBIAN_UI_TEST_FAIL_RESTORE_AFTER.")


def check_target_parents(relative):
    current = home
    for segment in relative.split("/")[:-1]:
        current = current / segment
        current_stat = lstat_or_none(current)
        if current_stat is None:
            return
        if stat.S_ISLNK(current_stat.st_mode):
            fail(f"Dossier parent symbolique non autorisé : {current}")
        if not stat.S_ISDIR(current_stat.st_mode):
            fail(f"Composant parent non dossier : {current}")


# Vérifier tous les parents avant de créer quoi que ce soit.
for relative in sorted(entries):
    check_target_parents(relative)

created_dirs = []


def ensure_parent_dirs(relative):
    current = home
    for segment in relative.split("/")[:-1]:
        current = current / segment
        current_stat = lstat_or_none(current)
        if current_stat is None:
            os.mkdir(current, 0o755)
            created_dirs.append(current)
        else:
            if stat.S_ISLNK(current_stat.st_mode):
                fail(f"Dossier parent symbolique non autorisé : {current}")
            if not stat.S_ISDIR(current_stat.st_mode):
                fail(f"Composant parent non dossier : {current}")


staging = []
journal = []
rollback_ok = True
applied = 0

try:
    # Préparer toutes les copies avant toute modification des cibles.
    for relative, state in sorted(entries.items()):
        target = home / relative

        if state == "absent" and not os.path.lexists(target):
            print(f"[INFO] Déjà absent : {relative}")
            continue

        if state != "absent":
            ensure_parent_dirs(relative)
        else:
            check_target_parents(relative)

        temporary = Path(tempfile.mkdtemp(
            prefix=".debian-ui-restore-",
            dir=target.parent,
        ))
        payload = temporary / "payload"
        previous = temporary / "previous"
        staging.append((target, state, temporary, payload, previous))

        if state != "absent":
            saved = data / relative
            try:
                subprocess.run(
                    ["cp", "-a", "--", str(saved), str(payload)],
                    check=True,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.PIPE,
                    text=True,
                )
            except subprocess.CalledProcessError as error:
                detail = (error.stderr or "").strip()
                raise RuntimeError(
                    f"Copie de préparation impossible pour {relative}"
                    + (f" : {detail}" if detail else "")
                ) from error

            payload_stat = lstat_or_none(payload)
            if payload_stat is None:
                raise RuntimeError(f"Préparation incomplète pour {relative}")

    # Remplacer les cibles en conservant l'état précédent dans le journal.
    for target, state, temporary, payload, previous in staging:
        entry = {
            "target": target,
            "previous": previous,
            "old_moved": False,
            "new_installed": False,
        }
        journal.append(entry)

        if os.path.lexists(target):
            os.replace(target, previous)
            entry["old_moved"] = True

        if state != "absent":
            os.replace(payload, target)
            entry["new_installed"] = True
            print(f"[OK] Restauré : {target.relative_to(home)}")
        else:
            print(f"[OK] Supprimé : {target.relative_to(home)}")

        applied += 1
        if test_fail_after is not None and applied >= test_fail_after:
            raise RuntimeError("Échec simulé pendant la restauration.")

except BaseException as error:
    print(f"[ERREUR] Restauration interrompue : {error}", file=sys.stderr)
    print("[INFO] Annulation des modifications...", file=sys.stderr)

    for entry in reversed(journal):
        target = entry["target"]
        previous = entry["previous"]

        try:
            if entry["new_installed"] and os.path.lexists(target):
                target_stat = lstat_or_none(target)
                if (target_stat is not None
                        and stat.S_ISDIR(target_stat.st_mode)
                        and not stat.S_ISLNK(target_stat.st_mode)):
                    shutil.rmtree(target)
                else:
                    os.unlink(target)

            if entry["old_moved"]:
                if not os.path.lexists(previous):
                    raise RuntimeError("copie de l'ancien état absente")
                os.replace(previous, target)

            print(f"[OK] Annulé : {target.relative_to(home)}")

        except Exception as rollback_error:
            rollback_ok = False
            print(
                f"[ERREUR] Annulation impossible : {target}",
                file=sys.stderr,
            )
            print(str(rollback_error), file=sys.stderr)

    if rollback_ok:
        for _, _, temporary, _, _ in staging:
            shutil.rmtree(temporary, ignore_errors=True)
        for directory in sorted(
            created_dirs, key=lambda item: len(item.parts), reverse=True
        ):
            try:
                os.rmdir(directory)
            except OSError:
                pass
    else:
        print(
            "[ATTENTION] Les copies temporaires sont conservées "
            "pour une récupération manuelle :",
            file=sys.stderr,
        )
        for _, _, temporary, _, _ in staging:
            if temporary.exists():
                print(f"  - {temporary}", file=sys.stderr)
        print(f"  - sauvegarde : {backup}", file=sys.stderr)

    sys.exit(1)

cleanup_failed = False
for _, _, temporary, _, _ in staging:
    try:
        shutil.rmtree(temporary)
    except OSError as error:
        cleanup_failed = True
        print(
            f"[ERREUR] Nettoyage impossible : {temporary} : {error}",
            file=sys.stderr,
        )

if cleanup_failed:
    sys.exit(1)

# Retirer uniquement les dossiers parents qui étaient absents avant la
# sauvegarde et qui sont restés vides après restauration.
for relative in sorted(
    missing_parents,
    key=lambda value: (len(value.split("/")), value),
    reverse=True,
):
    path = home / relative
    try:
        path_stat = os.lstat(path)
    except FileNotFoundError:
        continue
    except OSError as error:
        print(
            f"[ATTENTION] Dossier parent non vérifié : {path} : {error}",
            file=sys.stderr,
        )
        continue

    if stat.S_ISLNK(path_stat.st_mode) or not stat.S_ISDIR(path_stat.st_mode):
        continue

    try:
        os.rmdir(path)
    except OSError as error:
        if error.errno not in (errno.ENOTEMPTY, errno.EEXIST):
            print(
                f"[ATTENTION] Dossier parent non retiré : {path} : {error}",
                file=sys.stderr,
            )

print("\n[OK] Restauration terminée.")
PY
