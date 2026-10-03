#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: install_game_package.sh [--apply]

Required environment:
  PACKAGE_NAME       Must be HorizonDialogueDemo.
  PACKAGE_VERSION    Exact numeric package version.
  PACKAGE_PRODUCER_REVISION  Full producer Demo SHA from its receipt when metadata is present.

Required only while staging:
  PACKAGE_SOURCE     Explicit NuGet source.

The default mode downloads into a unique directory, validates the package, and
moves the exact package into Intermediate/NuGetCache. --apply performs no
download; it revalidates a previously staged package and copies only the two
documented Win64 binary directories.
USAGE
}

apply_package=false
case $# in
    0)
        ;;
    1)
        case "$1" in
            --apply)
                apply_package=true
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                echo "Unknown argument: $1" >&2
                usage >&2
                exit 2
                ;;
        esac
        ;;
    *)
        usage >&2
        exit 2
        ;;
esac

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
project_root="$(cd "${script_dir}/.." && pwd -P)"
project_root_physical="$(cd "${project_root}" && pwd -P)"
package_name="${PACKAGE_NAME:-}"
package_version="${PACKAGE_VERSION:-}"
package_source="${PACKAGE_SOURCE:-}"
intermediate_directory="${project_root}/Intermediate"
output_directory="${intermediate_directory}/NuGetCache"
package_root="${output_directory}/${package_name}.${package_version}"
stage_marker_name='.horizondialogue-bootstrap-stage-v1'

fail() {
    echo "$*" >&2
    exit 1
}

canonical_directory() {
    (cd -- "$1" && pwd -P)
}

require_exact_directory() {
    local candidate="$1"
    local expected_physical="$2"
    local description="$3"

    [[ -d "${candidate}" && ! -L "${candidate}" ]] \
        || fail "${description} is missing, linked, or not a directory: ${candidate}"

    local physical
    physical="$(canonical_directory "${candidate}")"
    [[ "${physical}" == "${expected_physical}" ]] \
        || fail "${description} resolves outside its approved location: ${candidate}"
}

require_contained_tree() {
    local tree_root="$1"
    local containment_root="$2"
    local description="$3"

    local linked_path
    linked_path="$(find "${tree_root}" -type l -print -quit)"
    [[ -z "${linked_path}" ]] \
        || fail "Linked ${description} is not allowed: ${linked_path}"

    local special_path
    special_path="$(find "${tree_root}" ! -type f ! -type d ! -type l -print -quit)"
    [[ -z "${special_path}" ]] \
        || fail "Special ${description} is not allowed: ${special_path}"

    local directory physical
    while IFS= read -r -d '' directory; do
        physical="$(canonical_directory "${directory}")"
        [[ "${physical}" == "${directory}" ]] \
            || fail "Linked ${description} is not allowed: ${directory}"
        case "${physical}/" in
            "${containment_root}/"*)
                ;;
            *)
                fail "${description} resolves outside its approved root: ${directory}"
                ;;
        esac
    done < <(find "${tree_root}" -type d -print0)
}

[[ "${package_name}" == 'HorizonDialogueDemo' ]] \
    || { echo "PACKAGE_NAME must be HorizonDialogueDemo." >&2; exit 2; }
[[ -n "${package_version}" ]] || { echo "PACKAGE_VERSION is required." >&2; exit 2; }

if [[ ! "${package_version}" =~ ^[0-9]+([.][0-9]+){2,3}([.-][0-9A-Za-z]+)*$ ]]; then
    echo "PACKAGE_VERSION must be an exact numeric NuGet version." >&2
    exit 2
fi
if [[ "${apply_package}" != true ]]; then
    [[ -n "${package_source}" ]] \
        || { echo "PACKAGE_SOURCE is required while staging." >&2; exit 2; }
    if [[ "${package_source}" == -* || "${package_source}" == *$'\n'* || "${package_source}" == *$'\r'* ]]; then
        echo "PACKAGE_SOURCE must be a single-line source value." >&2
        exit 2
    fi
    command -v nuget >/dev/null 2>&1 \
        || { echo "NuGet executable not found. Install it separately, then retry." >&2; exit 1; }
fi

if [[ -L "${intermediate_directory}" ]]; then
    fail "Linked staging ancestor is not allowed: ${intermediate_directory}"
fi
if [[ -e "${intermediate_directory}" && ! -d "${intermediate_directory}" ]]; then
    fail "Staging ancestor is not a directory: ${intermediate_directory}"
fi
if [[ ! -d "${intermediate_directory}" ]]; then
    mkdir "${intermediate_directory}"
fi
require_exact_directory \
    "${intermediate_directory}" \
    "${project_root_physical}/Intermediate" \
    "staging ancestor"

if [[ -L "${output_directory}" ]]; then
    fail "Linked package cache is not allowed: ${output_directory}"
fi
if [[ -e "${output_directory}" && ! -d "${output_directory}" ]]; then
    fail "Package cache is not a directory: ${output_directory}"
fi
if [[ ! -d "${output_directory}" ]]; then
    mkdir "${output_directory}"
fi
require_exact_directory \
    "${output_directory}" \
    "${project_root_physical}/Intermediate/NuGetCache" \
    "package cache"
output_directory_physical="$(canonical_directory "${output_directory}")"

if [[ "${apply_package}" != true ]]; then
    if [[ -e "${package_root}" || -L "${package_root}" ]]; then
        fail "Exact package version is already staged; review it or choose a different version: ${package_root}"
    fi

    incoming_directory="$(mktemp -d "${output_directory}/.incoming.XXXXXX")"
    incoming_directory="$(canonical_directory "${incoming_directory}")"
    cleanup_incoming() {
        if [[ -n "${incoming_directory:-}" && -d "${incoming_directory}" ]]; then
            if rmdir -- "${incoming_directory}" 2>/dev/null; then
                return
            fi
            echo "Retained non-empty failed stage for review: ${incoming_directory}" >&2
        fi
    }
    trap cleanup_incoming EXIT

    incoming_physical="${incoming_directory}"
    case "${incoming_physical}/" in
        "${output_directory_physical}/.incoming."*)
            ;;
        *)
            fail "Unique staging directory resolved outside the package cache."
            ;;
    esac

    nuget_args=(
        install "${package_name}"
        -Version "${package_version}"
        -OutputDirectory "${incoming_directory}"
        -PackageSaveMode "nuspec;nupkg"
        -Source "${package_source}"
        -NoCache
        -DirectDownload
        -ForceEnglishOutput
        -NonInteractive
    )
    nuget "${nuget_args[@]}"

    incoming_package_root="${incoming_directory}/${package_name}.${package_version}"
    incoming_package_physical="${incoming_physical}/${package_name}.${package_version}"
    require_exact_directory \
        "${incoming_package_root}" \
        "${incoming_package_physical}" \
        "downloaded package"
    package_root="${incoming_package_root}"
else
    expected_package_physical="${output_directory_physical}/${package_name}.${package_version}"
    require_exact_directory \
        "${package_root}" \
        "${expected_package_physical}" \
        "staged package"

    stage_marker="${package_root}/${stage_marker_name}"
    expected_marker="$(
        printf 'HORIZONDIALOGUE_PACKAGE_STAGE_V1\npackage_name=%s\npackage_version=%s' \
            "${package_name}" "${package_version}"
    )"
    if [[ ! -f "${stage_marker}" || -L "${stage_marker}" ]]; then
        fail "Package is not a verified HorizonDialogue bootstrap stage: ${package_root}"
    fi
    actual_marker="$(<"${stage_marker}")"
    [[ "${actual_marker}" == "${expected_marker}" ]] \
        || fail "Staged package marker does not match the requested identity."
fi

package_root_physical="$(canonical_directory "${package_root}")"
require_contained_tree "${package_root}" "${package_root_physical}" "package stage"

# NuGet metadata stays in the stage. Only these two binary roots can be applied.
while IFS= read -r -d '' staged_path; do
    relative_path="${staged_path#${package_root}/}"
    case "${relative_path}" in
        Binaries|Binaries/Win64|Binaries/Win64/*|\
        Plugins|Plugins/HorizonDialoguePlugin|\
        Plugins/HorizonDialoguePlugin/Binaries|\
        Plugins/HorizonDialoguePlugin/Binaries/Win64|\
        Plugins/HorizonDialoguePlugin/Binaries/Win64/*|\
        Build|Build/Metadata|Build/Metadata/Win64_Editor.json|\
        HorizonDialogueDemo.nuspec|\
        HorizonDialogueDemo."${package_version}".nupkg|\
        "${stage_marker_name}")
            ;;
        *)
            fail "Unexpected staged package path: ${relative_path}"
            ;;
    esac
done < <(find "${package_root}" -mindepth 1 -print0)

# Validate original archive entries before any binary copy; extraction can hide collisions.
# Use the existing repository Python runtime convention without sourcing Build/Base.
python_command=()
if command -v python >/dev/null 2>&1; then
    python_command=(python)
elif command -v python3 >/dev/null 2>&1; then
    python_command=(python3)
elif command -v py >/dev/null 2>&1; then
    python_command=(py -3)
else
    fail "Python is required for package validation; use the approved existing repository runtime."
fi
validator="${script_dir}/validate_game_package.py"
[[ -f "${validator}" && ! -L "${validator}" ]] || fail "Package validator is missing or linked."
validator_path="${validator}"
validator_stage="${package_root}"
if command -v cygpath >/dev/null 2>&1; then
    validator_path="$(cygpath -w "${validator}")"
    validator_stage="$(cygpath -w "${package_root}")"
fi
"${python_command[@]}" "${validator_path}" \
    --stage-root "${validator_stage}" --package-version "${package_version}" \
    --producer-revision "${PACKAGE_PRODUCER_REVISION:-}" \
    || fail "Package archive or metadata validation failed."

root_source="${package_root}/Binaries/Win64"
plugin_source="${package_root}/Plugins/HorizonDialoguePlugin/Binaries/Win64"
root_target="${project_root}/Binaries/Win64"
plugin_target="${project_root}/Plugins/HorizonDialoguePlugin/Binaries/Win64"

for source_path in "${root_source}" "${plugin_source}"; do
    [[ -d "${source_path}" && ! -L "${source_path}" ]] \
        || fail "Required package payload is missing or linked: ${source_path#${package_root}/}"

    source_physical="$(canonical_directory "${source_path}")"
    case "${source_physical}/" in
        "${package_root_physical}/"*)
            ;;
        *)
            fail "Package payload resolves outside the exact package root: ${source_path}"
            ;;
    esac
    require_contained_tree "${source_path}" "${package_root_physical}" "package payload"
done

shopt -s dotglob nullglob
root_entries=("${root_source}"/*)
plugin_entries=("${plugin_source}"/*)
shopt -u dotglob nullglob
[[ ${#root_entries[@]} -gt 0 ]] \
    || fail "Approved package payload is empty: Binaries/Win64"
[[ ${#plugin_entries[@]} -gt 0 ]] \
    || fail "Approved package payload is empty: Plugins/HorizonDialoguePlugin/Binaries/Win64"

target_parents=(
    "${project_root}"
    "${project_root}/Binaries"
    "${project_root}/Plugins"
    "${project_root}/Plugins/HorizonDialoguePlugin"
    "${project_root}/Plugins/HorizonDialoguePlugin/Binaries"
)
for target_parent in "${target_parents[@]}"; do
    if [[ -L "${target_parent}" ]]; then
        fail "Linked project destination is not allowed: ${target_parent}"
    fi
    if [[ -e "${target_parent}" && ! -d "${target_parent}" ]]; then
        fail "Project destination ancestor is not a directory: ${target_parent}"
    fi
    if [[ -d "${target_parent}" ]]; then
        target_parent_physical="$(canonical_directory "${target_parent}")"
        case "${target_parent_physical}/" in
            "${project_root_physical}/"*)
                ;;
            *)
                fail "Project destination ancestor resolves outside the project: ${target_parent}"
                ;;
        esac
        [[ -w "${target_parent}" ]] \
            || fail "Project destination ancestor is not writable: ${target_parent}"
    fi
done

for target_path in "${root_target}" "${plugin_target}"; do
    if [[ -d "${target_path}" ]]; then
        require_contained_tree "${target_path}" "${project_root_physical}" "project destination"
        [[ -w "${target_path}" ]] \
            || fail "Project destination is not writable: ${target_path}"
    elif [[ -e "${target_path}" || -L "${target_path}" ]]; then
        fail "Project destination is not a directory: ${target_path}"
    fi
done

if [[ "${apply_package}" != true ]]; then
    stage_marker="${package_root}/${stage_marker_name}"
    [[ ! -e "${stage_marker}" && ! -L "${stage_marker}" ]] \
        || fail "Package collides with the reserved stage marker: ${stage_marker_name}"
    printf 'HORIZONDIALOGUE_PACKAGE_STAGE_V1\npackage_name=%s\npackage_version=%s\n' \
        "${package_name}" "${package_version}" > "${stage_marker}"

    incoming_package_root="${package_root}"
    package_root="${output_directory}/${package_name}.${package_version}"
    [[ ! -e "${package_root}" && ! -L "${package_root}" ]] \
        || fail "Exact package destination appeared during staging: ${package_root}"
    mv -- "${incoming_package_root}" "${package_root}"
    echo "Staged ${package_name} ${package_version} at ${package_root}"
    echo "Project unchanged. Review the staged payload, then re-run with --apply."
    exit 0
fi

root_parent="${project_root}/Binaries"
plugin_parent="${project_root}/Plugins/HorizonDialoguePlugin/Binaries"
mkdir -p -- "${root_parent}" "${plugin_parent}"
require_exact_directory "${root_parent}" "${project_root_physical}/Binaries" "root binary parent"
require_exact_directory "${plugin_parent}" \
    "${project_root_physical}/Plugins/HorizonDialoguePlugin/Binaries" "plugin binary parent"

# Assemble both merged destinations before replacing either live binary root.
root_shadow="$(mktemp -d "${root_parent}/.horizondialogue-next.XXXXXX")"
plugin_shadow="$(mktemp -d "${plugin_parent}/.horizondialogue-next.XXXXXX")"
root_backup="${root_parent}/.horizondialogue-backup.${root_shadow##*.}"
plugin_backup="${plugin_parent}/.horizondialogue-backup.${plugin_shadow##*.}"
[[ ! -e "${root_backup}" && ! -L "${root_backup}" ]] \
    || fail "Root binary backup path is occupied."
[[ ! -e "${plugin_backup}" && ! -L "${plugin_backup}" ]] \
    || fail "Plugin binary backup path is occupied."

root_backed_up=false
plugin_backed_up=false
root_installed=false
plugin_installed=false

remove_generated_directory() {
    local candidate="$1"
    local parent="$2"
    [[ -d "${candidate}" && ! -L "${candidate}" ]] || return 0
    case "${candidate}" in
        "${parent}/.horizondialogue-next."*|"${parent}/.horizondialogue-backup."*)
            ;;
        *)
            echo "Refusing to remove unexpected apply path: ${candidate}" >&2
            return 1
            ;;
    esac
    [[ "$(canonical_directory "${candidate}")" == "${parent}/"* ]] \
        || { echo "Apply cleanup path escaped its parent: ${candidate}" >&2; return 1; }
    rm -rf -- "${candidate}"
}

rollback_apply() {
    local exit_status=$?
    trap - EXIT
    set +e
    local rollback_ok=true
    if [[ "${plugin_installed}" == true ]]; then
        mv -- "${plugin_target}" "${plugin_shadow}" || rollback_ok=false
    fi
    if [[ "${plugin_backed_up}" == true ]]; then
        mv -- "${plugin_backup}" "${plugin_target}" || rollback_ok=false
    fi
    if [[ "${root_installed}" == true ]]; then
        mv -- "${root_target}" "${root_shadow}" || rollback_ok=false
    fi
    if [[ "${root_backed_up}" == true ]]; then
        mv -- "${root_backup}" "${root_target}" || rollback_ok=false
    fi
    if [[ "${rollback_ok}" == true ]]; then
        remove_generated_directory "${root_shadow}" "${root_parent}"
        remove_generated_directory "${plugin_shadow}" "${plugin_parent}"
    else
        echo "Apply rollback was incomplete; inspect retained backups under both binary parents." >&2
    fi
    exit "${exit_status}"
}
trap rollback_apply EXIT

if [[ -d "${root_target}" ]]; then
    cp -R -P -- "${root_target}/." "${root_shadow}/"
fi
if [[ -d "${plugin_target}" ]]; then
    cp -R -P -- "${plugin_target}/." "${plugin_shadow}/"
fi
cp -R -P -- "${root_source}/." "${root_shadow}/"
cp -R -P -- "${plugin_source}/." "${plugin_shadow}/"
require_contained_tree "${root_shadow}" "${project_root_physical}" "prepared root binaries"
require_contained_tree "${plugin_shadow}" "${project_root_physical}" "prepared plugin binaries"

if [[ -d "${root_target}" ]]; then
    mv -- "${root_target}" "${root_backup}"
    root_backed_up=true
fi
mv -- "${root_shadow}" "${root_target}"
root_installed=true
if [[ -d "${plugin_target}" ]]; then
    mv -- "${plugin_target}" "${plugin_backup}"
    plugin_backed_up=true
fi
mv -- "${plugin_shadow}" "${plugin_target}"
plugin_installed=true

trap - EXIT
remove_generated_directory "${root_backup}" "${root_parent}"
remove_generated_directory "${plugin_backup}" "${plugin_parent}"

echo "Installed approved HorizonDialogue Win64 binary payloads for ${package_version}."
