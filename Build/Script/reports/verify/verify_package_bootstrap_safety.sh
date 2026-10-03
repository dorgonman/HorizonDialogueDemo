#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
repo_root="$(cd "${script_dir}/../../../.." && pwd -P)"

fail() {
    echo "[package-bootstrap-security] FAIL: $*" >&2
    exit 1
}

require_file() {
    [[ -f "$1" ]] || fail "missing required file: $1"
}

assert_absent_regex() {
    local file="$1"
    local pattern="$2"
    local description="$3"
    if grep -Eiq -- "${pattern}" "${file}"; then
        fail "${description}: ${file}"
    fi
}

cmd_entrypoint="${repo_root}/install_game_package_from_nuget_org.cmd"
ps_entrypoint="${repo_root}/install_game_package_from_nuget_org.ps1"
root_wrapper="${repo_root}/install_game_package_from_nuget_org.sh"
public_wrapper="${repo_root}/.nuget/install_game_package_from_nuget_org.sh"
local_wrapper="${repo_root}/.nuget/install_game_package_from_local.sh"
installer="${repo_root}/.nuget/install_game_package.sh"
validator="${repo_root}/.nuget/validate_game_package.py"
checkout_helper="${repo_root}/git_checkout_main.sh"

maintained_entrypoints=(
    "${cmd_entrypoint}"
    "${ps_entrypoint}"
    "${root_wrapper}"
    "${public_wrapper}"
    "${local_wrapper}"
    "${installer}"
)
for required in "${maintained_entrypoints[@]}"; do
    require_file "${required}"
done
require_file "${checkout_helper}"
require_file "${validator}"

assert_absent_regex "${cmd_entrypoint}" \
    'RunAs|ExecutionPolicy[[:space:]]+Bypass|%PACKAGE_VERSION%|%~1|SET[[:space:]]+/P' \
    "CMD entrypoint must be a fixed launcher without elevation or input interpolation"
assert_absent_regex "${ps_entrypoint}" \
    'DownloadString|Invoke-WebRequest|Invoke-Expression|(^|[^[:alnum:]_])iex([^[:alnum:]_]|$)|Start-Process|Set-ExecutionPolicy|choco[[:space:]]+(install|upgrade)' \
    "PowerShell entrypoint must not download, evaluate, elevate, or mutate system tools"
for shell_entrypoint in \
    "${root_wrapper}" \
    "${public_wrapper}" \
    "${local_wrapper}" \
    "${installer}"; do
    assert_absent_regex "${shell_entrypoint}" '(^|[^[:alnum:]_])eval([^[:alnum:]_]|$)' \
        "shell entrypoint must not evaluate command strings"
    assert_absent_regex "${shell_entrypoint}" 'git[[:space:]]+(fetch|describe)|tail[[:space:]]+-n[[:space:]]+1' \
        "shell entrypoint must not fetch tags or select an implicit latest package"
done
assert_absent_regex "${installer}" 'cp[[:space:]].*(projectRoot|project_root)' \
    "installer must not recursively copy arbitrary package content to the project root"
assert_absent_regex "${checkout_helper}" 'install_game_package|pack_and_init_game_package' \
    "git checkout must not automatically run the package bootstrap"

grep -Fq -- '-NoCache' "${installer}" || fail "staging must bypass the global NuGet cache"
grep -Fq -- '-DirectDownload' "${installer}" || fail "staging must request a direct download"
assert_absent_regex "${installer}" 'NUGET_BIN|FEED_NAME' \
    "core bootstrap must not keep unsupported executable or source overrides"
grep -Fq -- 'https://api.nuget.org/v3/index.json' "${public_wrapper}" \
    || fail "public wrapper must pin the NuGet v3 source"

test_root="$(mktemp -d "${repo_root}/.package-bootstrap-test.XXXXXX")"
if command -v cygpath >/dev/null 2>&1; then
    test_root="$(cygpath -u "${test_root}")"
fi
created_links=()

remove_directory_link() {
    local link_path="$1"
    [[ -e "${link_path}" || -L "${link_path}" ]] || return 0

    if [[ -L "${link_path}" ]] && /usr/bin/unlink.exe "${link_path}" 2>/dev/null; then
        return 0
    fi

    if command -v powershell.exe >/dev/null 2>&1 && command -v cygpath >/dev/null 2>&1; then
        local link_windows
        link_windows="$(cygpath -w "${link_path}")"
        if HORIZONDIALOGUE_TEST_LINK="${link_windows}" \
            MSYS_NO_PATHCONV=1 powershell.exe -NoProfile -Command \
            '$ErrorActionPreference = "Stop"; $item = Get-Item -LiteralPath $env:HORIZONDIALOGUE_TEST_LINK -Force; if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) { exit 3 }; Remove-Item -LiteralPath $env:HORIZONDIALOGUE_TEST_LINK -Force -ErrorAction Stop' \
            >/dev/null 2>&1; then
            if [[ ! -e "${link_path}" && ! -L "${link_path}" ]]; then
                return 0
            fi
        fi
    fi
    if command -v cmd.exe >/dev/null 2>&1 && command -v cygpath >/dev/null 2>&1; then
        local link_windows
        link_windows="$(cygpath -w "${link_path}")"
        if HORIZONDIALOGUE_TEST_LINK="${link_windows}" \
            MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' \
            cmd.exe /d /s /c 'rmdir "%HORIZONDIALOGUE_TEST_LINK%"' >/dev/null 2>&1; then
            if [[ ! -e "${link_path}" && ! -L "${link_path}" ]]; then
                return 0
            fi
        fi
    fi
    rm -f -- "${link_path}" 2>/dev/null || true
    [[ ! -e "${link_path}" && ! -L "${link_path}" ]] \
        || fail "unable to remove test directory link: ${link_path}"
}

cleanup() {
    local index
    for ((index=${#created_links[@]} - 1; index >= 0; index--)); do
        remove_directory_link "${created_links[index]}"
    done
    local physical_test_root
    physical_test_root="$(cd "${test_root}" && pwd -P)"
    case "${physical_test_root}" in
        "${repo_root}/.package-bootstrap-test."*)
            ;;
        *)
            fail "refusing to remove a test root outside the repository fixture scope"
            ;;
    esac
    rm -rf -- "${test_root}"
}
trap cleanup EXIT

create_directory_link() {
    local link_path="$1"
    local target_path="$2"
    mkdir -p -- "$(dirname "${link_path}")" "${target_path}"

    if command -v powershell.exe >/dev/null 2>&1 && command -v cygpath >/dev/null 2>&1; then
        create_directory_junction "${link_path}" "${target_path}"
        return 0
    fi
    if ln -s "${target_path}" "${link_path}" 2>/dev/null && [[ -L "${link_path}" ]]; then
        created_links+=("${link_path}")
        return 0
    fi

    fail "unable to create a directory link or junction for containment coverage"
}

create_directory_junction() {
    local link_path="$1"
    local target_path="$2"
    mkdir -p -- "$(dirname "${link_path}")" "${target_path}"

    if command -v powershell.exe >/dev/null 2>&1 && command -v cygpath >/dev/null 2>&1; then
        local link_windows target_windows
        link_windows="$(cygpath -w "${link_path}")"
        target_windows="$(cygpath -w "${target_path}")"
        if HORIZONDIALOGUE_TEST_LINK="${link_windows}" \
            HORIZONDIALOGUE_TEST_TARGET="${target_windows}" \
            MSYS_NO_PATHCONV=1 powershell.exe -NoProfile -Command \
            '$ErrorActionPreference = "Stop"; New-Item -ItemType Junction -Path $env:HORIZONDIALOGUE_TEST_LINK -Target $env:HORIZONDIALOGUE_TEST_TARGET | Out-Null' \
            >/dev/null 2>&1; then
            created_links+=("${link_path}")
            return 0
        fi
        fail "unable to create a Windows junction for cache-containment coverage"
    fi

    create_directory_link "${link_path}" "${target_path}"
}

fake_bin="${test_root}/fake tools"
argv_log="${test_root}/nuget.argv"
invocation_log="${test_root}/nuget.invocations"
execution_sentinel="${test_root}/unexpected-command-ran"
bash_bin="$(command -v bash)"
bash_dir="$(cd "$(dirname "${bash_bin}")" && pwd -P)"
fixture_path="${fake_bin}:${bash_dir}:${PATH}"
mkdir -p "${fake_bin}"

cat > "${fake_bin}/nuget" <<'FAKE_NUGET'
#!/usr/bin/env bash
set -euo pipefail

: "${FAKE_NUGET_ARGV_LOG:?}"
: "${FAKE_NUGET_INVOCATION_LOG:?}"
printf '%s\n' "$@" > "${FAKE_NUGET_ARGV_LOG}"
printf '%s\n' invoked >> "${FAKE_NUGET_INVOCATION_LOG}"

[[ "${1:-}" == "install" ]] || exit 41
package_name="${2:-}"
shift 2

package_version=''
output_directory=''
while [[ $# -gt 0 ]]; do
    case "$1" in
        -Version)
            package_version="${2:-}"
            shift 2
            ;;
        -OutputDirectory)
            output_directory="${2:-}"
            shift 2
            ;;
        -Source|-PackageSaveMode)
            shift 2
            ;;
        -NoCache|-DirectDownload|-ForceEnglishOutput|-NonInteractive)
            shift
            ;;
        *)
            exit 42
            ;;
    esac
done

[[ -n "${package_name}" && -n "${package_version}" && -n "${output_directory}" ]] || exit 43
package_root="${output_directory}/${package_name}.${package_version}"
mkdir -p "${package_root}/Binaries/Win64"
printf '%s\n' 'root-editor-binary' > "${package_root}/Binaries/Win64/HorizonDialogueDemoEditor.dll"

case "${FAKE_NUGET_MODE:-complete}" in
    missing-plugin)
        ;;
    empty-plugin)
        mkdir -p "${package_root}/Plugins/HorizonDialoguePlugin/Binaries/Win64"
        ;;
    complete|unexpected)
        mkdir -p "${package_root}/Plugins/HorizonDialoguePlugin/Binaries/Win64"
        printf '%s\n' 'plugin-editor-binary' \
            > "${package_root}/Plugins/HorizonDialoguePlugin/Binaries/Win64/UnrealEditor-HorizonDialogue.dll"
        if [[ "${FAKE_NUGET_MODE:-complete}" == unexpected ]]; then
            mkdir -p "${package_root}/Config"
            printf '%s\n' 'must-not-copy' > "${package_root}/Config/Unexpected.ini"
            printf '%s\n' 'must-not-copy' > "${package_root}/unexpected-script.sh"
        fi
        ;;
    *)
        exit 44
        ;;
esac
# Retain a genuine ZIP/nuspec fixture so archive validation observes collisions.
package_native="${package_root}"
if command -v cygpath >/dev/null 2>&1; then
    package_native="$(cygpath -w "${package_root}")"
fi
python - "${package_native}" "${package_version}" <<'PY_FAKE_ARCHIVE'
import pathlib, sys, zipfile
root = pathlib.Path(sys.argv[1])
version = sys.argv[2]
(root / 'HorizonDialogueDemo.nuspec').write_text(
    '<package><metadata><id>HorizonDialogueDemo</id><version>' + version +
    '</version></metadata></package>', encoding='utf-8')
archive = root / ('HorizonDialogueDemo.' + version + '.nupkg')
with zipfile.ZipFile(archive, 'w', zipfile.ZIP_DEFLATED) as packed:
    for file in sorted(root.rglob('*')):
        if file.is_file() and file != archive:
            packed.write(file, file.relative_to(root).as_posix())
PY_FAKE_ARCHIVE
FAKE_NUGET
chmod +x "${fake_bin}/nuget"

cat > "${fake_bin}/nuget.cmd" <<'FAKE_NUGET_CMD'
@ECHO OFF
EXIT /B 0
FAKE_NUGET_CMD

create_fixture() {
    local fixture_root="$1"
    mkdir -p "${fixture_root}/.nuget"
    cp "${installer}" "${fixture_root}/.nuget/install_game_package.sh"
    cp "${validator}" "${fixture_root}/.nuget/validate_game_package.py"
    cp "${public_wrapper}" "${fixture_root}/.nuget/install_game_package_from_nuget_org.sh"
    cp "${local_wrapper}" "${fixture_root}/.nuget/install_game_package_from_local.sh"
    cp "${root_wrapper}" "${fixture_root}/install_game_package_from_nuget_org.sh"
    cp "${cmd_entrypoint}" "${fixture_root}/install_game_package_from_nuget_org.cmd"
    cp "${ps_entrypoint}" "${fixture_root}/install_game_package_from_nuget_org.ps1"
    printf '%s\n' '{}' > "${fixture_root}/HorizonDialogueDemo.uproject"
    printf '%s\n' 'preserve-user-work' > "${fixture_root}/UserWork.txt"
}

source_value="https://example.invalid/v3/index.json;touch ${execution_sentinel}"

run_core() {
    local fixture_root="$1"
    local version="$2"
    local mode="$3"
    shift 3
    env \
        PATH="${fixture_path}" \
        PACKAGE_NAME='HorizonDialogueDemo' \
        PACKAGE_VERSION="${version}" \
        PACKAGE_SOURCE="${source_value}" \
        FAKE_NUGET_ARGV_LOG="${argv_log}" \
        FAKE_NUGET_INVOCATION_LOG="${invocation_log}" \
        FAKE_NUGET_MODE="${mode}" \
        "${bash_bin}" "${fixture_root}/.nuget/install_game_package.sh" "$@"
}

run_apply_without_nuget() {
    local fixture_root="$1"
    local version="$2"
    env -u PACKAGE_SOURCE -u FEED_NAME \
        PATH="${fixture_path}" \
        PACKAGE_NAME='HorizonDialogueDemo' \
        PACKAGE_VERSION="${version}" \
        "${bash_bin}" "${fixture_root}/.nuget/install_game_package.sh" --apply
}

core_fixture="${test_root}/Core Project With Spaces"
create_fixture "${core_fixture}"
mkdir -p "${core_fixture}/Binaries/Win64"
printf '%s\n' 'preserve-existing-binary' > "${core_fixture}/Binaries/Win64/UserKeep.dll"

: > "${argv_log}"
: > "${invocation_log}"
if env -u PACKAGE_VERSION \
    PATH="${fixture_path}" \
    PACKAGE_NAME='HorizonDialogueDemo' \
    PACKAGE_SOURCE="${source_value}" \
    FAKE_NUGET_ARGV_LOG="${argv_log}" \
    FAKE_NUGET_INVOCATION_LOG="${invocation_log}" \
    "${bash_bin}" "${core_fixture}/.nuget/install_game_package.sh" >/dev/null 2>&1; then
    fail "missing package version must fail"
fi
[[ ! -s "${invocation_log}" ]] || fail "missing version must fail before invoking NuGet"

: > "${invocation_log}"
if env -u PACKAGE_SOURCE -u FEED_NAME \
    PATH="${fixture_path}" \
    PACKAGE_NAME='HorizonDialogueDemo' \
    PACKAGE_VERSION='5.8.0.700' \
    FAKE_NUGET_ARGV_LOG="${argv_log}" \
    FAKE_NUGET_INVOCATION_LOG="${invocation_log}" \
    "${bash_bin}" "${core_fixture}/.nuget/install_game_package.sh" >/dev/null 2>&1; then
    fail "missing package source must fail while staging"
fi
[[ ! -s "${invocation_log}" ]] || fail "missing source must fail before invoking NuGet"

: > "${invocation_log}"
if env \
    PATH="${fixture_path}" \
    PACKAGE_NAME='OtherPackage' \
    PACKAGE_VERSION='5.8.0.700' \
    PACKAGE_SOURCE="${source_value}" \
    FAKE_NUGET_ARGV_LOG="${argv_log}" \
    FAKE_NUGET_INVOCATION_LOG="${invocation_log}" \
    "${bash_bin}" "${core_fixture}/.nuget/install_game_package.sh" >/dev/null 2>&1; then
    fail "unexpected package identity must fail"
fi
[[ ! -s "${invocation_log}" ]] || fail "unexpected package identity must fail before NuGet"

linked_cache_fixture="${test_root}/Linked Cache Project"
linked_cache_outside="${test_root}/outside-cache"
create_fixture "${linked_cache_fixture}"
create_directory_junction "${linked_cache_fixture}/Intermediate" "${linked_cache_outside}"
: > "${invocation_log}"
if run_core "${linked_cache_fixture}" '5.8.0.700' 'complete' >/dev/null 2>&1; then
    fail "linked Intermediate ancestor must fail"
fi
[[ ! -s "${invocation_log}" ]] || fail "linked cache ancestor must fail before NuGet"
[[ -z "$(find "${linked_cache_outside}" -mindepth 1 -print -quit)" ]] \
    || fail "linked cache ancestor was mutated"
remove_directory_link "${linked_cache_fixture}/Intermediate"

: > "${invocation_log}"
if run_core "${core_fixture}" '5.8.0.701' 'missing-plugin' >/dev/null 2>&1; then
    fail "missing plugin binary root must fail staging validation"
fi
[[ ! -e "${core_fixture}/Intermediate/NuGetCache/HorizonDialogueDemo.5.8.0.701" ]] \
    || fail "invalid package must not become an approved stage"
[[ ! -e "${core_fixture}/Binaries/Win64/HorizonDialogueDemoEditor.dll" ]] \
    || fail "failed staging validation must not mutate project binaries"

: > "${invocation_log}"
if run_core "${core_fixture}" '5.8.0.705' 'unexpected' >/dev/null 2>&1; then
    fail "unexpected package files must fail staging validation"
fi
[[ ! -e "${core_fixture}/Intermediate/NuGetCache/HorizonDialogueDemo.5.8.0.705" ]] \
    || fail "unexpected package files became an approved stage"
[[ "$(<"${core_fixture}/Binaries/Win64/UserKeep.dll")" == 'preserve-existing-binary' ]] \
    || fail "unexpected package files changed existing binaries"

: > "${argv_log}"
: > "${invocation_log}"
run_core "${core_fixture}" '5.8.0.702' 'complete' >/dev/null
staged_core="${core_fixture}/Intermediate/NuGetCache/HorizonDialogueDemo.5.8.0.702"
[[ -d "${staged_core}" ]] || fail "default execution must stage the exact package"
[[ -f "${staged_core}/.horizondialogue-bootstrap-stage-v1" ]] \
    || fail "verified stage marker is missing"
[[ ! -e "${core_fixture}/Binaries/Win64/HorizonDialogueDemoEditor.dll" ]] \
    || fail "default execution must not mutate project binaries"
grep -Fxq -- "${source_value}" "${argv_log}" \
    || fail "package source with metacharacters must remain one literal argument"
grep -Fxq -- '-NoCache' "${argv_log}" || fail "NuGet invocation must disable cache reuse"
grep -Fxq -- '-DirectDownload' "${argv_log}" || fail "NuGet invocation must download directly"
grep -Eq 'NuGetCache[/\\]+\.incoming\.[^/\\]+$' "${argv_log}" \
    || fail "NuGet must receive a unique staging directory"
[[ ! -e "${execution_sentinel}" ]] || fail "source metacharacters must not execute"
[[ "$(<"${core_fixture}/Binaries/Win64/UserKeep.dll")" == 'preserve-existing-binary' ]] \
    || fail "default stage changed existing binaries"

: > "${invocation_log}"
if run_core "${core_fixture}" '5.8.0.702' 'complete' >/dev/null 2>&1; then
    fail "pre-existing exact stage must fail instead of reusing stale content"
fi
[[ ! -s "${invocation_log}" ]] || fail "pre-existing exact stage must fail before NuGet"

marker_path="${staged_core}/.horizondialogue-bootstrap-stage-v1"
marker_contents="$(<"${marker_path}")"
printf '%s\n' 'stale-marker' > "${marker_path}"
if run_apply_without_nuget "${core_fixture}" '5.8.0.702' >/dev/null 2>&1; then
    fail "stale stage marker must fail before apply"
fi
[[ ! -e "${core_fixture}/Binaries/Win64/HorizonDialogueDemoEditor.dll" ]] \
    || fail "stale stage marker caused a partial apply"
printf '%s\n' "${marker_contents}" > "${marker_path}"

printf '%s\n' 'unapproved' > "${staged_core}/unexpected-script.sh"
if run_apply_without_nuget "${core_fixture}" '5.8.0.702' >/dev/null 2>&1; then
    fail "tampered stage with unexpected file must fail apply"
fi
[[ ! -e "${core_fixture}/Binaries/Win64/HorizonDialogueDemoEditor.dll" ]] \
    || fail "tampered stage caused a partial apply"
rm -f -- "${staged_core}/unexpected-script.sh"

: > "${invocation_log}"
run_apply_without_nuget "${core_fixture}" '5.8.0.702' >/dev/null
[[ ! -s "${invocation_log}" ]] || fail "apply must not invoke NuGet"
[[ "$(<"${core_fixture}/Binaries/Win64/HorizonDialogueDemoEditor.dll")" == 'root-editor-binary' ]] \
    || fail "approved root binary was not installed"
[[ "$(<"${core_fixture}/Plugins/HorizonDialoguePlugin/Binaries/Win64/UnrealEditor-HorizonDialogue.dll")" == 'plugin-editor-binary' ]] \
    || fail "approved plugin binary was not installed"
[[ ! -e "${core_fixture}/Config/Unexpected.ini" ]] \
    || fail "unexpected package config reached the project"
[[ ! -e "${core_fixture}/unexpected-script.sh" ]] \
    || fail "unexpected package script reached the project"
[[ "$(<"${core_fixture}/Binaries/Win64/UserKeep.dll")" == 'preserve-existing-binary' ]] \
    || fail "existing user binary was not preserved"
[[ "$(<"${core_fixture}/UserWork.txt")" == 'preserve-user-work' ]] \
    || fail "unrelated user work changed"

partial_fixture="${test_root}/Empty Plugin Project"
create_fixture "${partial_fixture}"
run_core "${partial_fixture}" '5.8.0.703' 'complete' >/dev/null
rm -f -- \
    "${partial_fixture}/Intermediate/NuGetCache/HorizonDialogueDemo.5.8.0.703/Plugins/HorizonDialoguePlugin/Binaries/Win64/UnrealEditor-HorizonDialogue.dll"
if run_apply_without_nuget "${partial_fixture}" '5.8.0.703' >/dev/null 2>&1; then
    fail "empty second approved root must fail before apply"
fi
[[ ! -e "${partial_fixture}/Binaries/Win64/HorizonDialogueDemoEditor.dll" ]] \
    || fail "empty second root caused a partial root-binary apply"
[[ ! -e "${partial_fixture}/Plugins/HorizonDialoguePlugin/Binaries/Win64" ]] \
    || fail "empty second root mutated the plugin destination"

missing_root_fixture="${test_root}/Missing Root Project"
create_fixture "${missing_root_fixture}"
run_core "${missing_root_fixture}" '5.8.0.706' 'complete' >/dev/null
rm -f -- \
    "${missing_root_fixture}/Intermediate/NuGetCache/HorizonDialogueDemo.5.8.0.706/Binaries/Win64/HorizonDialogueDemoEditor.dll"
if run_apply_without_nuget "${missing_root_fixture}" '5.8.0.706' >/dev/null 2>&1; then
    fail "empty root binary payload must fail before apply"
fi
[[ ! -e "${missing_root_fixture}/Plugins/HorizonDialoguePlugin/Binaries/Win64" ]] \
    || fail "empty root caused a partial plugin-binary apply"

copy_failure_fixture="${test_root}/Copy Failure Project"
create_fixture "${copy_failure_fixture}"
run_core "${copy_failure_fixture}" '5.8.0.707' 'complete' >/dev/null
cat > "${fake_bin}/cp" <<'FAKE_COPY'
#!/usr/bin/env bash
set -euo pipefail
for argument in "$@"; do
    if [[ "${argument}" == */Plugins/HorizonDialoguePlugin/Binaries/Win64/. ]]; then
        exit 77
    fi
done
exec /usr/bin/cp "$@"
FAKE_COPY
chmod +x "${fake_bin}/cp"
if run_apply_without_nuget "${copy_failure_fixture}" '5.8.0.707' >/dev/null 2>&1; then
    fail "second binary-root copy failure must abort apply"
fi
rm -f -- "${fake_bin}/cp"
[[ ! -e "${copy_failure_fixture}/Binaries/Win64/HorizonDialogueDemoEditor.dll" ]] \
    || fail "second binary-root copy failure caused a partial root apply"
[[ ! -e "${copy_failure_fixture}/Plugins/HorizonDialoguePlugin/Binaries/Win64/UnrealEditor-HorizonDialogue.dll" ]] \
    || fail "second binary-root copy failure caused a partial plugin apply"

swap_failure_fixture="${test_root}/Swap Failure Project"
create_fixture "${swap_failure_fixture}"
mkdir -p \
    "${swap_failure_fixture}/Binaries/Win64" \
    "${swap_failure_fixture}/Plugins/HorizonDialoguePlugin/Binaries/Win64"
printf '%s\n' 'keep-root' > "${swap_failure_fixture}/Binaries/Win64/UserKeep.dll"
printf '%s\n' 'keep-plugin' \
    > "${swap_failure_fixture}/Plugins/HorizonDialoguePlugin/Binaries/Win64/UserKeep.dll"
run_core "${swap_failure_fixture}" '5.8.0.709' 'complete' >/dev/null
cat > "${fake_bin}/mv" <<'FAKE_MOVE'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${2:-}" == */Plugins/HorizonDialoguePlugin/Binaries/.horizondialogue-next.* \
    && "${3:-}" == */Plugins/HorizonDialoguePlugin/Binaries/Win64 ]]; then
    exit 78
fi
exec /usr/bin/mv "$@"
FAKE_MOVE
chmod +x "${fake_bin}/mv"
if run_apply_without_nuget "${swap_failure_fixture}" '5.8.0.709' >/dev/null 2>&1; then
    fail "plugin binary-root swap failure must abort apply"
fi
rm -f -- "${fake_bin}/mv"
[[ "$(<"${swap_failure_fixture}/Binaries/Win64/UserKeep.dll")" == 'keep-root' ]] \
    || fail "swap rollback did not restore the existing root binary"
[[ "$(<"${swap_failure_fixture}/Plugins/HorizonDialoguePlugin/Binaries/Win64/UserKeep.dll")" == 'keep-plugin' ]] \
    || fail "swap rollback did not restore the existing plugin binary"
[[ ! -e "${swap_failure_fixture}/Binaries/Win64/HorizonDialogueDemoEditor.dll" ]] \
    || fail "swap failure left a partial root apply"
[[ ! -e "${swap_failure_fixture}/Plugins/HorizonDialoguePlugin/Binaries/Win64/UnrealEditor-HorizonDialogue.dll" ]] \
    || fail "swap failure left a partial plugin apply"
[[ -z "$(find "${swap_failure_fixture}/Binaries" "${swap_failure_fixture}/Plugins/HorizonDialoguePlugin/Binaries" \
    -name '.horizondialogue-next.*' -o -name '.horizondialogue-backup.*')" ]] \
    || fail "swap rollback left generated staging or backup directories"

linked_source_fixture="${test_root}/Linked Source Project"
linked_source_outside="${test_root}/outside-package-plugins"
create_fixture "${linked_source_fixture}"
run_core "${linked_source_fixture}" '5.8.0.704' 'complete' >/dev/null
linked_package_root="${linked_source_fixture}/Intermediate/NuGetCache/HorizonDialogueDemo.5.8.0.704"
mv -- "${linked_package_root}/Plugins" "${linked_source_outside}"
create_directory_link "${linked_package_root}/Plugins" "${linked_source_outside}"
if run_apply_without_nuget "${linked_source_fixture}" '5.8.0.704' >/dev/null 2>&1; then
    fail "linked package ancestor must fail before apply"
fi
[[ ! -e "${linked_source_fixture}/Binaries/Win64/HorizonDialogueDemoEditor.dll" ]] \
    || fail "linked source ancestor caused a partial apply"
remove_directory_link "${linked_package_root}/Plugins"

linked_target_fixture="${test_root}/Linked Target Project"
linked_target_outside="${test_root}/outside-project-binaries"
create_fixture "${linked_target_fixture}"
run_core "${linked_target_fixture}" '5.8.0.708' 'complete' >/dev/null
create_directory_junction "${linked_target_fixture}/Binaries" "${linked_target_outside}"
if run_apply_without_nuget "${linked_target_fixture}" '5.8.0.708' >/dev/null 2>&1; then
    fail "linked project binary destination must fail before apply"
fi
[[ -z "$(find "${linked_target_outside}" -mindepth 1 -print -quit)" ]] \
    || fail "linked project binary destination was mutated"
remove_directory_link "${linked_target_fixture}/Binaries"

test_wrapper_stage_default() {
    local fixture_root="$1"
    local wrapper_path="$2"
    local version="$3"
    create_fixture "${fixture_root}"
    : > "${invocation_log}"
    env \
        PATH="${fixture_path}" \
        PACKAGE_SOURCE='https://local.example.invalid/v3/index.json' \
        FAKE_NUGET_ARGV_LOG="${argv_log}" \
        FAKE_NUGET_INVOCATION_LOG="${invocation_log}" \
        FAKE_NUGET_MODE='complete' \
        "${bash_bin}" "${fixture_root}/${wrapper_path}" "${version}" >/dev/null
    [[ -d "${fixture_root}/Intermediate/NuGetCache/HorizonDialogueDemo.${version}" ]] \
        || fail "wrapper did not stage exact version: ${wrapper_path}"
    [[ ! -e "${fixture_root}/Binaries/Win64/HorizonDialogueDemoEditor.dll" ]] \
        || fail "wrapper applied without explicit --apply: ${wrapper_path}"
}

root_wrapper_fixture="${test_root}/Root Wrapper Project"
test_wrapper_stage_default "${root_wrapper_fixture}" \
    'install_game_package_from_nuget_org.sh' '5.8.0.710'
env \
    PATH="${fixture_path}" \
    FAKE_NUGET_ARGV_LOG="${argv_log}" \
    FAKE_NUGET_INVOCATION_LOG="${invocation_log}" \
    "${bash_bin}" "${root_wrapper_fixture}/install_game_package_from_nuget_org.sh" \
    '5.8.0.710' --apply >/dev/null
[[ -e "${root_wrapper_fixture}/Binaries/Win64/HorizonDialogueDemoEditor.dll" ]] \
    || fail "root wrapper did not propagate explicit --apply"

test_wrapper_stage_default "${test_root}/Public Wrapper Project" \
    '.nuget/install_game_package_from_nuget_org.sh' '5.8.0.711'
test_wrapper_stage_default "${test_root}/Local Wrapper Project" \
    '.nuget/install_game_package_from_local.sh' '5.8.0.712'

local_missing_source_fixture="${test_root}/Local Missing Source Project"
create_fixture "${local_missing_source_fixture}"
: > "${invocation_log}"
if env -u PACKAGE_SOURCE -u FEED_NAME \
    PATH="${fixture_path}" \
    FAKE_NUGET_ARGV_LOG="${argv_log}" \
    FAKE_NUGET_INVOCATION_LOG="${invocation_log}" \
    "${bash_bin}" "${local_missing_source_fixture}/.nuget/install_game_package_from_local.sh" \
    '5.8.0.713' >/dev/null 2>&1; then
    fail "local wrapper must require an explicit source"
fi
[[ ! -s "${invocation_log}" ]] || fail "local missing source reached NuGet"

if command -v cmd.exe >/dev/null 2>&1 && command -v cygpath >/dev/null 2>&1; then
    cmd_fixture="${test_root}/CMD Wrapper Project"
    create_fixture "${cmd_fixture}"
    cmd_windows="$(cygpath -w "${cmd_fixture}/install_game_package_from_nuget_org.cmd")"
    : > "${invocation_log}"
    env \
        MSYS_NO_PATHCONV=1 \
        MSYS2_ARG_CONV_EXCL='*' \
        PATH="${fixture_path}" \
        PACKAGE_VERSION='5.8.0.720' \
        FAKE_NUGET_ARGV_LOG="${argv_log}" \
        FAKE_NUGET_INVOCATION_LOG="${invocation_log}" \
        FAKE_NUGET_MODE='complete' \
        HORIZONDIALOGUE_TEST_CMD="${cmd_windows}" \
        powershell.exe -NoProfile -Command \
        '& $env:HORIZONDIALOGUE_TEST_CMD; exit $LASTEXITCODE' >/dev/null
    [[ -d "${cmd_fixture}/Intermediate/NuGetCache/HorizonDialogueDemo.5.8.0.720" ]] \
        || fail "CMD entrypoint did not stage the exact package"
    [[ ! -e "${cmd_fixture}/Binaries/Win64/HorizonDialogueDemoEditor.dll" ]] \
        || fail "CMD entrypoint applied without explicit intent"

    injection_sentinel="${test_root}/cmd-injection-sentinel"
    injection_sentinel_windows="$(cygpath -w "${injection_sentinel}")"
    malicious_version="5.8.0.721\" & echo compromised>\"${injection_sentinel_windows}\" & rem \""
    if env \
        MSYS_NO_PATHCONV=1 \
        MSYS2_ARG_CONV_EXCL='*' \
        PATH="${fixture_path}" \
        PACKAGE_VERSION="${malicious_version}" \
        HORIZONDIALOGUE_TEST_CMD="${cmd_windows}" \
        powershell.exe -NoProfile -Command \
        '& $env:HORIZONDIALOGUE_TEST_CMD; exit $LASTEXITCODE' >/dev/null 2>&1; then
        fail "CMD entrypoint accepted a metacharacter-bearing package version"
    fi
    [[ ! -e "${injection_sentinel}" ]] \
        || fail "CMD entrypoint interpolated operator input into a command"
else
    fail "cmd.exe and cygpath are required for CMD injection coverage"
fi

unknown_fixture="${test_root}/Unknown Argument Project"
create_fixture "${unknown_fixture}"
if run_core "${unknown_fixture}" '5.8.0.730' 'complete' --unknown >/dev/null 2>&1; then
    fail "unknown arguments must fail"
fi

echo "[package-bootstrap-security] PASS"
