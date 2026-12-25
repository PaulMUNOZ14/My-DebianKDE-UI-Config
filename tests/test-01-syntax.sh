#!/usr/bin/env bash
# Teste la syntaxe des scripts et la propreté du diff Git.

set -Eeuo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"

case_syntax() {
    case_env syntax

    local script
    local checked=0

    for script in "$PROJECT_DIR"/install.sh "$PROJECT_DIR"/scripts/*.sh; do
        run_cmd 0 bash -n "$script"
        checked=$((checked + 1))
    done

    for script in "$PROJECT_DIR"/tests/*.sh; do
        run_cmd 0 bash -n "$script"
        checked=$((checked + 1))
    done

    if [[ "$checked" -lt 10 ]]; then
        fail_test "Trop peu de scripts vérifiés : $checked"
    fi

    run_cmd 0 sh -n \
        "$PROJECT_DIR/config/plasma-workspace/env/macosdock-qml-path.sh"
}

case_git_diff_check() {
    case_env git

    run_cmd 0 git -C "$PROJECT_DIR" diff --check
}

run_case "syntaxe Bash et sh" case_syntax
run_case "git diff --check" case_git_diff_check

tests_finish
