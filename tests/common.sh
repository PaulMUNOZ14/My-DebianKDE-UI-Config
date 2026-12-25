#!/usr/bin/env bash
# Helpers partagés par les tests isolés de My-DebianKDE-UI-Config.
# Toutes les opérations écrivent uniquement dans des dossiers temporaires.

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
REAL_HOME="${HOME:-}"
ORIGINAL_PATH="${PATH:-/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin}"
BASE_TMP_PARENT="${TMPDIR:-/tmp/opencode}"

if [[ -z "$REAL_HOME" || "$REAL_HOME" != /* || ! -d "$REAL_HOME" ]]; then
    echo "[ERREUR TEST] HOME réel invalide : $REAL_HOME" >&2
    exit 1
fi

if [[ -z "${TEST_TMP_ROOT:-}" ]]; then
    TEST_TMP_ROOT="$(mktemp -d "$BASE_TMP_PARENT/debian-ui-tests.XXXXXX")"
    COMMON_OWNS_TMP_ROOT=1
else
    COMMON_OWNS_TMP_ROOT=0
    mkdir -p -- "$TEST_TMP_ROOT"
fi

PASS_COUNT=0
FAIL_COUNT=0

fail_test() {
    printf '  [ÉCHEC] %s\n' "$*" >&2
    exit 1
}

cleanup_case() {
    local status=$?

    trap - EXIT

    if [[ -n "${CASE_BASE:-}" && -d "$CASE_BASE" ]]; then
        case "$CASE_BASE" in
            "$TEST_TMP_ROOT"/case-*)
                if [[ "$CASE_BASE" != "$REAL_HOME" ]]; then
                    rm -rf -- "$CASE_BASE" || {
                        echo "[ERREUR TEST] Nettoyage impossible : $CASE_BASE" >&2
                        status=1
                    }
                fi
                ;;
            *)
                echo "[ERREUR TEST] Refus de nettoyer un chemin inattendu : $CASE_BASE" >&2
                status=1
                ;;
        esac
    fi

    exit "$status"
}

cleanup_common_tmp() {
    if [[ "${COMMON_OWNS_TMP_ROOT:-0}" == "1" &&
          -n "${TEST_TMP_ROOT:-}" &&
          "$TEST_TMP_ROOT" == "$BASE_TMP_PARENT"/debian-ui-tests.* ]]; then
        rm -rf -- "$TEST_TMP_ROOT"
    fi
}

if [[ "$COMMON_OWNS_TMP_ROOT" == "1" ]]; then
    trap cleanup_common_tmp EXIT
fi

case_env() {
    local label="${1:-cas}"
    local stub

    CASE_BASE="$(mktemp -d "$TEST_TMP_ROOT/case-${label}.XXXXXX")"
    mkdir -p -- "$CASE_BASE/home" "$CASE_BASE/stub" "$CASE_BASE/tmp"
    chmod 700 -- "$CASE_BASE" "$CASE_BASE/home"

    if [[ "$CASE_BASE/home" == "$REAL_HOME" ]]; then
        fail_test "Le faux HOME ne doit pas être le HOME réel."
    fi

    export HOME="$CASE_BASE/home"
    export TMPDIR="$CASE_BASE/tmp"
    export PATH="$CASE_BASE/stub:$ORIGINAL_PATH"
    export XDG_DATA_DIRS="/usr/local/share:/usr/share"

    unset DEBIAN_UI_TEST_MODE
    unset DEBIAN_UI_TEST_FAIL_DEPLOY_AFTER
    unset DEBIAN_UI_TEST_FAIL_RESTORE_AFTER
    unset DEBIAN_UI_TEST_FAIL_BEFORE_DEPLOY
    unset DEBIAN_UI_BACKUP
    unset DEBIAN_UI_OFFLINE_TRANSACTION
    unset XDG_DATA_HOME
    unset XDG_CONFIG_HOME
    unset XDG_CACHE_HOME
    unset XDG_STATE_HOME

    cat > "$CASE_BASE/stub/pgrep" <<'EOF'
#!/bin/sh
exit 1
EOF

    cat > "$CASE_BASE/stub/busctl" <<'EOF'
#!/bin/sh
exit 1
EOF

    chmod 755 -- "$CASE_BASE/stub/pgrep" "$CASE_BASE/stub/busctl"

    for stub in pgrep busctl; do
        if [[ ! -x "$CASE_BASE/stub/$stub" ]]; then
            fail_test "Stub inaccessible : $stub"
        fi
    done

    trap cleanup_case EXIT
}

run_case() {
    local name="$1"
    local had_errexit=0

    shift

    case "$-" in
        *e*) had_errexit=1 ;;
    esac

    printf '\n--- CAS : %s\n' "$name"

    set +e
    (
        set -Eeuo pipefail
        "$@"
    )
    local rc=$?

    if [[ "$had_errexit" -eq 1 ]]; then
        set -e
    else
        set +e
    fi

    if [[ "$rc" -eq 0 ]]; then
        printf '[PASS] %s\n' "$name"
        PASS_COUNT=$((PASS_COUNT + 1))
    else
        printf '[FAIL] %s (code %s)\n' "$name" "$rc"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
}

run_cmd() {
    local expected="$1"
    local log="$CASE_BASE/cmd.log"
    local rc=0

    shift

    set +e
    "$@" >"$log" 2>&1
    rc=$?
    set -e

    LAST_OUTPUT="$(cat -- "$log")"

    if [[ "$rc" -ne "$expected" ]]; then
        printf '  Commande : %s\n' "$*" >&2
        printf '  Code obtenu : %s ; code attendu : %s\n' "$rc" "$expected" >&2
        printf '%s\n' "$LAST_OUTPUT" >&2
        fail_test "Code de retour inattendu."
    fi
}

assert_eq() {
    local actual="$1"
    local expected="$2"
    local label="$3"

    if [[ "$actual" != "$expected" ]]; then
        fail_test "$label : obtenu '$actual', attendu '$expected'."
    fi
}

assert_contains() {
    local haystack="$1"
    local needle="$2"
    local label="${3:-texte attendu}"

    case "$haystack" in
        *"$needle"*) ;;
        *)
            printf '%s\n' "$haystack" >&2
            fail_test "$label absent : $needle"
            ;;
    esac
}

assert_not_contains() {
    local haystack="$1"
    local needle="$2"
    local label="${3:-texte interdit}"

    case "$haystack" in
        *"$needle"*)
            printf '%s\n' "$haystack" >&2
            fail_test "$label présent : $needle"
            ;;
    esac
}

assert_file() {
    local path="$1"

    if [[ -L "$path" || ! -f "$path" ]]; then
        fail_test "Fichier régulier attendu : $path"
    fi
}

assert_dir() {
    local path="$1"

    if [[ -L "$path" || ! -d "$path" ]]; then
        fail_test "Dossier attendu : $path"
    fi
}

assert_link() {
    local path="$1"
    local target="$2"

    if [[ ! -L "$path" ]]; then
        fail_test "Lien symbolique attendu : $path"
    fi
    if [[ -n "$target" ]]; then
        assert_eq "$(readlink -- "$path")" "$target" "Cible du lien $path"
    fi
}

assert_absent() {
    local path="$1"

    if [[ -e "$path" || -L "$path" ]]; then
        fail_test "Chemin devant être absent : $path"
    fi
}

assert_mode() {
    local path="$1"
    local expected="$2"
    local actual

    actual="$(stat -c '%a' -- "$path")"
    assert_eq "$actual" "$expected" "Mode de $path"
}

snapshot_home() {
    local root="$1"

    (
        cd -- "$root"
        find . -path './.local/share/debian-desktop-setup' -prune \
            -o -printf '%y %m %P -> %l\n' | LC_ALL=C sort
        find . -path './.local/share/debian-desktop-setup' -prune \
            -o -type f -exec sha256sum -- {} + | LC_ALL=C sort
    )
}

assert_snapshots_equal() {
    local before="$1"
    local after="$2"
    local label="$3"
    local before_file="$CASE_BASE/snapshot-before.txt"
    local after_file="$CASE_BASE/snapshot-after.txt"

    printf '%s\n' "$before" > "$before_file"
    printf '%s\n' "$after" > "$after_file"

    if ! cmp -s -- "$before_file" "$after_file"; then
        set +e
        diff -u -- "$before_file" "$after_file" >&2
        set -e
        fail_test "$label"
    fi
}

create_backup() {
    local out="$CASE_BASE/backup-path.out"
    local err="$CASE_BASE/backup-path.err"
    local rc=0

    set +e
    bash "$PROJECT_DIR/scripts/backup.sh" --print-path >"$out" 2>"$err"
    rc=$?
    set -e

    if [[ "$rc" -ne 0 ]]; then
        cat -- "$err" >&2
        fail_test "Création de la sauvegarde impossible (code $rc)."
    fi

    if [[ "$(wc -l < "$out")" -ne 1 ]]; then
        cat -- "$out" >&2
        fail_test "La sauvegarde n'a pas retourné un chemin unique."
    fi

    cat -- "$out"
}

backup_dirs_count() {
    local root="$HOME/.local/share/debian-desktop-setup/backups"

    if [[ ! -d "$root" ]]; then
        printf '0\n'
        return 0
    fi

    find "$root" -mindepth 1 -maxdepth 1 -type d -print | wc -l | tr -d '[:space:]'
}

latest_backup_path() {
    local latest="$HOME/.local/share/debian-desktop-setup/backups/latest"

    assert_file "$latest"
    cat -- "$latest"
}

assert_no_install_leftovers() {
    local leftovers

    leftovers="$(find "$HOME" \
        \( -name '.component-*' -o -name '.debian-ui-*' -o -name '*.tmp.*' \) \
        -print 2>/dev/null)"

    if [[ -n "$leftovers" ]]; then
        printf '%s\n' "$leftovers" >&2
        fail_test "Fichiers temporaires d'installation restants."
    fi
}

install_busctl_stub() {
    cat > "$CASE_BASE/stub/busctl" <<'EOF'
#!/bin/sh
set -u
if [ "${1:-}" = "--user" ]; then
    shift
fi
cmd="${1:-}"
shift || true

case "$cmd" in
    status)
        [ "${FAKE_BUSCTL_ACTIVE:-0}" = "1" ] && exit 0
        exit 1
        ;;
    tree)
        printf '%s\n' /org/kde/KWin/InputDevice
        printf '%s\n' /org/kde/KWin/InputDevice/event3
        ;;
    get-property)
        prop="${4:-}"
        case "$prop" in
            pointer|supportsScrollOnButtonDown) printf 'b true\n' ;;
            name) printf 's "Test Mouse"\n' ;;
            vendor) printf 'u 1234\n' ;;
            product) printf 'u 5678\n' ;;
            scrollOnButtonDown)
                if [ -f "${FAKE_BUSCTL_STATE:?}" ]; then
                    cat -- "$FAKE_BUSCTL_STATE"
                else
                    exit 1
                fi
                ;;
            *) exit 1 ;;
        esac
        ;;
    set-property)
        prop="${4:-}"
        value="${6:-}"
        if [ "$prop" != "scrollOnButtonDown" ]; then
            exit 1
        fi
        if [ "${FAKE_BUSCTL_FAIL_SET_TRUE:-0}" = "1" ] && [ "$value" = "true" ]; then
            exit 1
        fi
        if [ "${FAKE_BUSCTL_FAIL_SET_FALSE:-0}" = "1" ] && [ "$value" = "false" ]; then
            exit 1
        fi
        printf 'b %s\n' "$value" > "${FAKE_BUSCTL_STATE:?}"
        ;;
    *)
        exit 1
        ;;
esac
EOF

    chmod 755 -- "$CASE_BASE/stub/busctl"
}

tests_finish() {
    printf '\nRésultat %s : %s réussite(s), %s échec(s)\n' \
        "$(basename -- "$0")" "$PASS_COUNT" "$FAIL_COUNT"

    if [[ "$FAIL_COUNT" -ne 0 ]]; then
        exit 1
    fi

    exit 0
}
