#!/usr/bin/env bash
set +x
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "${script_dir}/../../../.." && pwd)"
source_entrypoint="${repo_root}/.nuget/pack_and_init_game_package_to_local.sh"

fail() {
    echo "[legacy-nuget-security] FAIL: $*" >&2
    exit 1
}

assert_call_count() {
    local expected="$1"
    local call_log="$2"
    local actual
    actual="$(wc -l < "${call_log}" | tr -d '[:space:]')"
    [[ "${actual}" == "${expected}" ]] || fail "expected ${expected} Pixi calls, got ${actual}"
}

assert_call() {
    local expected="$1"
    local line_number="$2"
    local call_log="$3"
    local actual
    actual="$(sed -n "${line_number}p" "${call_log}")"
    [[ "${actual}" == "${expected}" ]] || fail "expected Pixi call '${expected}', got '${actual}'"
}

[[ -f "${source_entrypoint}" ]] || fail "missing legacy entrypoint"
grep -Fqx -- 'package-ugs-nuget = "bash Script/platform/win64/editor/ugs/package_ugs_nuget.sh"' \
    "${repo_root}/Build/Base/pixi.toml" \
    || fail "maintained package-ugs-nuget task is missing or rerouted"
grep -Fqx -- 'publish-ugs-nuget = "bash Script/platform/win64/editor/ugs/publish_ugs_nuget.sh"' \
    "${repo_root}/Build/Base/pixi.toml" \
    || fail "maintained publish-ugs-nuget task is missing or rerouted"
grep -Fq -- 'PrebuiltArchiveStagingDir=$(build_to_engine_arg_path "${prebuilt_stage_dir}")' \
    "${repo_root}/Build/Base/Script/common.sh" \
    || fail "maintained UGS wrapper does not pass the validated staging directory"
grep -Fq -- '-BasePath &quot;$(ResolvedArchiveStagingDir)&quot;' \
    "${repo_root}/Build/Base/Graph/BuildEditorAndTools.xml" \
    || fail "maintained UGS graph is not staging-bound"
if grep -Eq '(^|[[:space:]])eval([[:space:]]|$)' "${source_entrypoint}"; then
    fail "legacy entrypoint must not use eval"
fi
if grep -Eq '(^|[[:space:]])([^#[:space:]]*/)?nuget([.]exe)?[[:space:]]+(pack|push)([[:space:]]|$)' "${source_entrypoint}"; then
    fail "legacy entrypoint must not invoke NuGet pack or push directly"
fi

temp_root="$(mktemp -d)"
trap 'rm -rf -- "${temp_root}"' EXIT

fixture_root="${temp_root}/project"
fake_bin="${temp_root}/bin"
call_log="${temp_root}/pixi-calls.log"
mkdir -p "${fixture_root}/.nuget" "${fixture_root}/Build/Base" "${fake_bin}"
cp "${source_entrypoint}" "${fixture_root}/.nuget/pack_and_init_game_package_to_local.sh"
printf '[workspace]\nname = "fixture"\n' > "${fixture_root}/Build/Base/pixi.toml"
printf '%s\n' \
    '#!/usr/bin/env bash' \
    'set -euo pipefail' \
    'if [[ -n "${EXPECTED_UGS_NUGET_SOURCE:-}" && "${UGS_NUGET_SOURCE:-}" != "${EXPECTED_UGS_NUGET_SOURCE}" ]]; then exit 90; fi' \
    'if [[ -n "${EXPECTED_UGS_NUGET_API_KEY:-}" && "${UGS_NUGET_API_KEY:-}" != "${EXPECTED_UGS_NUGET_API_KEY}" ]]; then exit 91; fi' \
    'if [[ -n "${EXPECTED_UGS_NUGET_OUTPUT_DIR:-}" && "${UGS_NUGET_OUTPUT_DIR:-}" != "${EXPECTED_UGS_NUGET_OUTPUT_DIR}" ]]; then exit 92; fi' \
    'printf "%s\n" "$*" >> "${PIXI_CALL_LOG:?}"' \
    'if [[ "${FAKE_PIXI_FAIL_PACKAGE:-false}" == "true" && "$*" == "run package-ugs-nuget" ]]; then exit 93; fi' \
    > "${fake_bin}/pixi"
chmod +x "${fake_bin}/pixi"

: > "${call_log}"
legacy_output_dir="${fixture_root}/legacy-output"
PATH="${fake_bin}:${PATH}" PIXI_CALL_LOG="${call_log}" \
    EXPECTED_UGS_NUGET_OUTPUT_DIR="${legacy_output_dir}" \
    OUTPUT_DIRECTORY="${legacy_output_dir}" \
    bash "${fixture_root}/.nuget/pack_and_init_game_package_to_local.sh" \
    > "${temp_root}/pack.stdout" 2> "${temp_root}/pack.stderr" \
    || { status=$?; fail "pack-only routing failed with status ${status}"; }
assert_call_count 1 "${call_log}"
assert_call 'run package-ugs-nuget' 1 "${call_log}"

: > "${call_log}"
publish_key='test-placeholder'
publish_source='https://example.invalid/v3/index.json'
PATH="${fake_bin}:${PATH}" PIXI_CALL_LOG="${call_log}" \
    EXPECTED_UGS_NUGET_SOURCE="${publish_source}" \
    EXPECTED_UGS_NUGET_API_KEY="${publish_key}" \
    UGS_NUGET_SOURCE="${publish_source}" \
    UGS_NUGET_API_KEY="${publish_key}" \
    bash -x "${fixture_root}/.nuget/pack_and_init_game_package_to_local.sh" --publish \
    > "${temp_root}/publish.stdout" 2> "${temp_root}/publish.stderr" \
    || { status=$?; fail "explicit publish routing failed with status ${status}"; }
assert_call_count 2 "${call_log}"
assert_call 'run package-ugs-nuget' 1 "${call_log}"
assert_call 'run publish-ugs-nuget' 2 "${call_log}"
if grep -Fq -- "${publish_key}" "${temp_root}/publish.stdout" "${temp_root}/publish.stderr"; then
    fail "publish credential reached command output"
fi

: > "${call_log}"
alias_source='https://alias.example.invalid/v3/index.json'
alias_key='test-alias-placeholder'
(
    unset UGS_NUGET_SOURCE UGS_NUGET_API_KEY FEED_NAME
    PATH="${fake_bin}:${PATH}" PIXI_CALL_LOG="${call_log}" \
        EXPECTED_UGS_NUGET_SOURCE="${alias_source}" \
        EXPECTED_UGS_NUGET_API_KEY="${alias_key}" \
        NUGET_SOURCE="${alias_source}" NUGET_API_KEY="${alias_key}" \
        bash "${fixture_root}/.nuget/pack_and_init_game_package_to_local.sh" --publish
) > "${temp_root}/source-alias.stdout" 2> "${temp_root}/source-alias.stderr" \
    || { status=$?; fail "NUGET_SOURCE alias routing failed with status ${status}"; }
assert_call_count 2 "${call_log}"
assert_call 'run package-ugs-nuget' 1 "${call_log}"
assert_call 'run publish-ugs-nuget' 2 "${call_log}"
if grep -Fq -- "${alias_key}" "${temp_root}/source-alias.stdout" "${temp_root}/source-alias.stderr"; then
    fail "aliased publish credential reached command output"
fi

: > "${call_log}"
feed_source='https://feed.example.invalid/v3/index.json'
(
    unset UGS_NUGET_SOURCE UGS_NUGET_API_KEY NUGET_SOURCE
    PATH="${fake_bin}:${PATH}" PIXI_CALL_LOG="${call_log}" \
        EXPECTED_UGS_NUGET_SOURCE="${feed_source}" \
        EXPECTED_UGS_NUGET_API_KEY="${alias_key}" \
        FEED_NAME="${feed_source}" NUGET_API_KEY="${alias_key}" \
        bash "${fixture_root}/.nuget/pack_and_init_game_package_to_local.sh" --publish
) > "${temp_root}/feed-alias.stdout" 2> "${temp_root}/feed-alias.stderr" \
    || { status=$?; fail "FEED_NAME alias routing failed with status ${status}"; }
assert_call_count 2 "${call_log}"
assert_call 'run package-ugs-nuget' 1 "${call_log}"
assert_call 'run publish-ugs-nuget' 2 "${call_log}"
if grep -Fq -- "${alias_key}" "${temp_root}/feed-alias.stdout" "${temp_root}/feed-alias.stderr"; then
    fail "feed-alias publish credential reached command output"
fi

: > "${call_log}"
if (
    unset UGS_NUGET_SOURCE NUGET_SOURCE FEED_NAME UGS_NUGET_API_KEY NUGET_API_KEY
    PATH="${fake_bin}:${PATH}" PIXI_CALL_LOG="${call_log}" \
        bash "${fixture_root}/.nuget/pack_and_init_game_package_to_local.sh" --publish
) > "${temp_root}/missing-secret.stdout" 2> "${temp_root}/missing-secret.stderr"; then
    fail "publish unexpectedly accepted missing source and credential"
fi
assert_call_count 0 "${call_log}"

: > "${call_log}"
if (
    unset UGS_NUGET_SOURCE NUGET_SOURCE FEED_NAME UGS_NUGET_API_KEY NUGET_API_KEY
    PATH="${fake_bin}:${PATH}" PIXI_CALL_LOG="${call_log}" \
        UGS_NUGET_API_KEY="${publish_key}" \
        bash "${fixture_root}/.nuget/pack_and_init_game_package_to_local.sh" --publish
) > "${temp_root}/missing-source.stdout" 2> "${temp_root}/missing-source.stderr"; then
    fail "publish unexpectedly accepted a missing source"
fi
assert_call_count 0 "${call_log}"

: > "${call_log}"
if (
    unset UGS_NUGET_SOURCE NUGET_SOURCE FEED_NAME UGS_NUGET_API_KEY NUGET_API_KEY
    PATH="${fake_bin}:${PATH}" PIXI_CALL_LOG="${call_log}" \
        UGS_NUGET_SOURCE="${publish_source}" \
        bash "${fixture_root}/.nuget/pack_and_init_game_package_to_local.sh" --publish
) > "${temp_root}/missing-key.stdout" 2> "${temp_root}/missing-key.stderr"; then
    fail "publish unexpectedly accepted a missing credential"
fi
assert_call_count 0 "${call_log}"

: > "${call_log}"
if PATH="${fake_bin}:${PATH}" PIXI_CALL_LOG="${call_log}" \
    UGS_NUGET_SOURCE="${publish_source}" UGS_NUGET_API_KEY="${publish_key}" \
    FAKE_PIXI_FAIL_PACKAGE=true \
    bash "${fixture_root}/.nuget/pack_and_init_game_package_to_local.sh" --publish \
    > "${temp_root}/package-failure.stdout" 2> "${temp_root}/package-failure.stderr"; then
    fail "publish unexpectedly continued after package failure"
fi
assert_call_count 1 "${call_log}"
assert_call 'run package-ugs-nuget' 1 "${call_log}"

: > "${call_log}"
PATH="${fake_bin}:${PATH}" PIXI_CALL_LOG="${call_log}" \
    bash "${fixture_root}/.nuget/pack_and_init_game_package_to_local.sh" --help \
    > "${temp_root}/help.stdout" 2> "${temp_root}/help.stderr" \
    || { status=$?; fail "help routing failed with status ${status}"; }
assert_call_count 0 "${call_log}"

: > "${call_log}"
if PATH="${fake_bin}:${PATH}" PIXI_CALL_LOG="${call_log}" \
    bash "${fixture_root}/.nuget/pack_and_init_game_package_to_local.sh" --unknown \
    > "${temp_root}/unknown.stdout" 2> "${temp_root}/unknown.stderr"; then
    fail "unknown argument unexpectedly succeeded"
fi
assert_call_count 0 "${call_log}"

: > "${call_log}"
if PATH="${fake_bin}:${PATH}" PIXI_CALL_LOG="${call_log}" \
    bash "${fixture_root}/.nuget/pack_and_init_game_package_to_local.sh" --help extra \
    > "${temp_root}/extra.stdout" 2> "${temp_root}/extra.stderr"; then
    fail "multiple arguments unexpectedly succeeded"
fi
assert_call_count 0 "${call_log}"

if command -v python >/dev/null 2>&1; then
    python "${script_dir}/verify_legacy_nuget_base_integration.py"
elif command -v python3 >/dev/null 2>&1; then
    python3 "${script_dir}/verify_legacy_nuget_base_integration.py"
else
    fail "Python is required for the maintained Base offline integration"
fi

echo "[legacy-nuget-security] PASS"
