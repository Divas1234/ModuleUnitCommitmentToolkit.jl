#!/bin/sh
set -eu

# Build ModuleUnitCommitmentToolkit.jl documentation (Literate.jl + Documenter.jl).
# POSIX sh compatible: works with `sh docs/build_docs.sh`, `bash docs/build_docs.sh`,
# `zsh docs/build_docs.sh`, or `./docs/build_docs.sh` from any working directory.

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "${SCRIPT_DIR}/.." && pwd)
DOCS_DIR="${REPO_ROOT}/docs"

EXECUTE_LITERATE="${DOCS_EXECUTE_LITERATE:-false}"
BUILD_NOTEBOOKS="${DOCS_BUILD_NOTEBOOKS:-false}"
FORCE_INSTANTIATE="false"
OPEN_BROWSER="false"
SERVE_LOCAL="false"
SERVE_PORT="${DOCS_SERVE_PORT:-8000}"

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Build ModuleUnitCommitmentToolkit.jl Literate.jl + Documenter.jl documentation.

Options:
  --execute      Execute all Literate.jl tutorials and embed solver outputs
  --notebooks    Also generate Jupyter Notebook (.ipynb) files alongside .md
  --instantiate  Re-run Pkg.develop + Pkg.instantiate for the docs/ environment
  --open         Open docs/build/index.html in the default browser after build
  --serve        Start a local preview server at http://127.0.0.1:${SERVE_PORT}
  -h, --help     Show this help message
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --execute)
            EXECUTE_LITERATE="true"
            shift
            ;;
        --notebooks)
            BUILD_NOTEBOOKS="true"
            shift
            ;;
        --instantiate)
            FORCE_INSTANTIATE="true"
            shift
            ;;
        --open)
            OPEN_BROWSER="true"
            shift
            ;;
        --serve)
            SERVE_LOCAL="true"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

cd "${REPO_ROOT}"

if [ "${FORCE_INSTANTIATE}" = "true" ] || [ ! -f "${DOCS_DIR}/Manifest.toml" ]; then
    echo "[docs] Initializing docs/ Julia environment..."
    julia --project="${DOCS_DIR}" -e '
        using Pkg
        Pkg.develop(PackageSpec(path = ARGS[1]))
        Pkg.instantiate()
    ' "${REPO_ROOT}"
fi

echo "[docs] Building documentation (execute=${EXECUTE_LITERATE}, notebooks=${BUILD_NOTEBOOKS})..."
DOCS_EXECUTE_LITERATE="${EXECUTE_LITERATE}" \
DOCS_BUILD_NOTEBOOKS="${BUILD_NOTEBOOKS}" \
    julia --project="${DOCS_DIR}" "${DOCS_DIR}/make.jl"

INDEX_HTML="${DOCS_DIR}/build/index.html"
echo "[docs] Build complete: ${INDEX_HTML}"

if [ "${OPEN_BROWSER}" = "true" ]; then
    if command -v open >/dev/null 2>&1; then
        open "${INDEX_HTML}"
    elif command -v xdg-open >/dev/null 2>&1; then
        xdg-open "${INDEX_HTML}"
    else
        echo "[docs] Open manually: ${INDEX_HTML}"
    fi
fi

if [ "${SERVE_LOCAL}" = "true" ]; then
    echo "[docs] Serving docs at http://127.0.0.1:${SERVE_PORT} (Ctrl+C to stop)..."
    python3 -m http.server "${SERVE_PORT}" --bind 127.0.0.1 --directory "${DOCS_DIR}/build"
fi
