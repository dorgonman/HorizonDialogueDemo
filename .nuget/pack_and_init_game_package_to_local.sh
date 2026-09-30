#!/usr/bin/env bash
set +x
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
project_root="$(cd "${script_dir}/.." && pwd)"
build_base_dir="${project_root}/Build/Base"

usage() {
    cat <<'EOF'
Usage: pack_and_init_game_package_to_local.sh [--publish]

Packages the validated UGS staging directory through the maintained Build/Base
Pixi task. Publication is disabled by default and requires --publish plus an
externally supplied NuGet source and API key.

Publish sources must be absolute HTTPS URLs without user credentials, queries,
or fragments. Local paths and named feeds are unsupported. UGS_NUGET_SOURCE,
NUGET_SOURCE, and FEED_NAME are environment aliases for that URL; the maintained
publisher validates it. API keys are accepted only through UGS_NUGET_API_KEY or
NUGET_API_KEY, never command arguments.
EOF
}

publish=false
if [[ $# -gt 1 ]]; then
    echo "Only one option is supported." >&2
    usage >&2
    exit 2
fi

case "${1:-}" in
    "")
        ;;
    --publish)
        publish=true
        ;;
    -h|--help)
        usage
        exit 0
        ;;
    *)
        echo "Unknown argument." >&2
        usage >&2
        exit 2
        ;;
esac

if [[ "${publish}" == "true" ]]; then
    resolved_nuget_source="${UGS_NUGET_SOURCE:-${NUGET_SOURCE:-${FEED_NAME:-}}}"
    resolved_nuget_api_key="${UGS_NUGET_API_KEY:-${NUGET_API_KEY:-}}"

    if [[ -z "${resolved_nuget_source}" ]]; then
        echo "Publishing requires UGS_NUGET_SOURCE, NUGET_SOURCE, or FEED_NAME." >&2
        exit 2
    fi
    if [[ -z "${resolved_nuget_api_key}" ]]; then
        echo "Publishing requires UGS_NUGET_API_KEY or NUGET_API_KEY from an approved secret provider." >&2
        exit 2
    fi

    # Normalize supported legacy aliases before the maintained publisher applies
    # its own defaults so the preflighted destination is the destination used.
    export UGS_NUGET_SOURCE="${resolved_nuget_source}"
    export UGS_NUGET_API_KEY="${resolved_nuget_api_key}"
fi

if [[ ! -f "${build_base_dir}/pixi.toml" ]]; then
    echo "Build/Base is not initialized. Run git submodule update --init Build/Base." >&2
    exit 2
fi

if ! command -v pixi >/dev/null 2>&1; then
    echo "pixi is required. Install it separately, then retry." >&2
    exit 2
fi

# Preserve the supported legacy output override while routing all work through
# the maintained staging-only UGS implementation.
if [[ -n "${OUTPUT_DIRECTORY:-}" && -z "${UGS_NUGET_OUTPUT_DIR:-}" ]]; then
    export UGS_NUGET_OUTPUT_DIR="${OUTPUT_DIRECTORY}"
fi

(
    cd "${build_base_dir}"
    echo "[legacy-nuget] Packaging via the maintained staged UGS task."
    pixi run package-ugs-nuget

    if [[ "${publish}" == "true" ]]; then
        echo "[legacy-nuget] Publishing via the maintained UGS task."
        pixi run publish-ugs-nuget
    fi
)
