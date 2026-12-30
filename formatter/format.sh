#!/usr/bin/env bash
set -euo pipefail

# Cross-environment JuliaFormatter launcher for macOS and Linux (and Git Bash / WSL).
# Delegates to formatter/format.jl, which loads formatter/.JuliaFormatter.toml.
#
# Usage:
#   ./formatter/format.sh                        # Format all Julia files in the repository
#   ./formatter/format.sh --check                # Check formatting without modifying files
#   ./formatter/format.sh --verbose src/ test/   # Format specific paths with verbose output

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FORMAT_SCRIPT="${SCRIPT_DIR}/format.jl"

if [[ ! -f "${FORMAT_SCRIPT}" ]]; then
    echo "Error: formatter script not found: ${FORMAT_SCRIPT}" >&2
    exit 2
fi

resolve_julia() {
    if [[ -n "${JULIA_BIN:-}" ]]; then
        if [[ -x "${JULIA_BIN}" ]]; then
            printf '%s\n' "${JULIA_BIN}"
            return 0
        fi
        echo "Error: JULIA_BIN is set but not executable: ${JULIA_BIN}" >&2
        exit 2
    fi

    if command -v julia >/dev/null 2>&1; then
        command -v julia
        return 0
    fi

    local candidate
    for candidate in \
        "${HOME}/.juliaup/bin/julia" \
        "/opt/homebrew/bin/julia" \
        "/usr/local/bin/julia"
    do
        if [[ -x "${candidate}" ]]; then
            printf '%s\n' "${candidate}"
            return 0
        fi
    done

    # macOS .app bundle fallback (pick latest version if multiple exist)
    local app_julia
    app_julia="$(ls -1d /Applications/Julia-*.app/Contents/Resources/julia/bin/julia 2>/dev/null | sort -V | tail -n 1 || true)"
    if [[ -n "${app_julia}" && -x "${app_julia}" ]]; then
        printf '%s\n' "${app_julia}"
        return 0
    fi

    return 1
}

if ! JULIA_CMD="$(resolve_julia)"; then
    echo "Error: 'julia' executable not found in PATH or standard install locations." >&2
    echo "Tip: Install Julia or set JULIA_BIN=/path/to/julia." >&2
    exit 127
fi

exec "${JULIA_CMD}" "${FORMAT_SCRIPT}" "$@"
