#!/usr/bin/env python3
"""Offline legacy-wrapper integration with the maintained Base publisher.

Only Pixi packaging, Unreal setup/BuildGraph, and provider lookup are stubbed.
The copied publisher, common URL validator, secret scoping, and final Python
child are real. Synthetic transport uses Base's existing loopback fixture;
HTTPS acceptance uses dry-run mode and never connects to an external feed.
"""

from __future__ import annotations

import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parents[4]
BASE = REPO / "Build/Base"
PUBLISHER = Path("Script/platform/win64/editor/ugs/publish_ugs_nuget.sh")
CONTRACT = BASE / "Script/contracts/nuget_push_secret_contract_test.py"
spec = importlib.util.spec_from_file_location("maintained_nuget_contract", CONTRACT)
if spec is None or spec.loader is None:
    raise SystemExit("Maintained Base NuGet offline contract is required.")
contract = importlib.util.module_from_spec(spec)
spec.loader.exec_module(contract)

PIXI_SHIM = r"""#!/usr/bin/env bash
set +x
set -euo pipefail
[[ $# -eq 2 && "$1" == run ]] || exit 80
printf '%s\n' "$2" >> "${FIXTURE_CALL_LOG:?}"
case "$2" in
    package-ugs-nuget) exit 0 ;;
    publish-ugs-nuget) exec bash "${FIXTURE_PUBLISHER:?}" ;;
    *) exit 81 ;;
esac
"""

COMMON_SHIM = r"""#!/usr/bin/env bash
set +x
set -euo pipefail
source "${FIXTURE_COMMON:?}"
build_prepare_context() { :; }
build_prepare_ugs_project_paths() { :; }
build_require_prebuilt_ugs_staging_dir() { printf '%s' "$FIXTURE_STAGE"; }
build_default_ugs_nuspec_path() { printf '%s' "$FIXTURE_NUSPEC"; }
build_default_ugs_nuget_output_dir() { printf '%s' "$FIXTURE_OUTPUT"; }
# An unresolved candidate must fail without reading global secret configuration.
build_resolve_env_value_with_secret_fallback() { build_resolve_env_value "$@"; }
build_native_path() { printf '%s' "$1"; }
build_to_engine_arg_path() { printf '%s' "$1"; }
resolve_build_editor_and_tools_buildgraph_path() { printf '%s' 'FixtureGraph.xml'; }
build_resolve_editor_target() { printf '%s' 'FixtureEditor'; }
build_run_engine_buildgraph() {
    [[ "$2" == 'Push NuGet' ]] || return 82
    [[ "${UGS_NUGET_PUSH_SOURCE:-}" == "$FIXTURE_EXPECTED_SOURCE" ]] || return 83
    [[ "${UGS_NUGET_PUSH_API_KEY:-}" == "$FIXTURE_EXPECTED_KEY" ]] || return 84
    [[ -z "${UGS_NUGET_API_KEY+x}" && -z "${NUGET_API_KEY+x}" ]] || return 85
    local arg
    for arg in "$@"; do
        [[ "$arg" != *"$FIXTURE_EXPECTED_KEY"* && "$arg" != *NugetApiKey* ]] || return 86
    done
    printf 'validated\n' >> "$FIXTURE_GRAPH_LOG"
    build_python "$(build_script_root)/tools/push_nuget_package.py" --package "$FIXTURE_PACKAGE"
}
"""


class LegacyBaseIntegration(unittest.TestCase):
    def setUp(self) -> None:
        self.bash = shutil.which("bash")
        self.assertIsNotNone(self.bash, "Git Bash is required")
        self.temp = tempfile.TemporaryDirectory(prefix=".legacy-nuget-base-", dir=REPO)
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.fixture = self.root / "project"
        self.fixture_base = self.fixture / "Build/Base"
        (self.fixture / ".nuget").mkdir(parents=True)
        self.publisher = self.fixture_base / PUBLISHER
        self.publisher.parent.mkdir(parents=True)
        shutil.copyfile(BASE / PUBLISHER, self.publisher)
        shutil.copyfile(BASE / "pixi.toml", self.fixture_base / "pixi.toml")
        (self.fixture_base / "Script/common.sh").write_text(COMMON_SHIM, encoding="utf-8", newline="\n")
        self.wrapper = self.fixture / ".nuget/pack_and_init_game_package_to_local.sh"
        shutil.copyfile(REPO / ".nuget/pack_and_init_game_package_to_local.sh", self.wrapper)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        shim = self.bin / "pixi"
        shim.write_text(PIXI_SHIM, encoding="utf-8", newline="\n")
        shim.chmod(0o755)
        self.stage = self.root / "stage"
        self.stage.mkdir()
        self.nuspec = self.root / "fixture.nuspec"
        self.nuspec.write_text("<package />", encoding="utf-8")
        self.package = self.root / "fixture.1.0.0.nupkg"
        with zipfile.ZipFile(self.package, "w") as archive:
            archive.writestr("fixture.nuspec", "<package />")
        self.calls = self.root / "calls.log"
        self.graph = self.root / "graph.log"

    def run_wrapper(self, source: str, **extra: str) -> subprocess.CompletedProcess[str]:
        self.calls.write_text("", encoding="utf-8")
        self.graph.write_text("", encoding="utf-8")
        env = contract.safe_env(
            PATH=str(self.bin) + os.pathsep + os.environ["PATH"],
            KANOBUILD_PIXI_ACTIVATION_DONE="1",
            PYTHONDONTWRITEBYTECODE="1",
            KANOBUILD_DRY_RUN="1",
            UNREAL_ENGINE_ROOT=".",
            REAL_PROJECT_ROOT=".",
            PROJECT_NAME="Fixture",
            FIXTURE_COMMON=(BASE / "Script/common.sh").as_posix(),
            FIXTURE_PUBLISHER=self.publisher.as_posix(),
            FIXTURE_CALL_LOG=self.calls.as_posix(),
            FIXTURE_GRAPH_LOG=self.graph.as_posix(),
            FIXTURE_STAGE=self.stage.as_posix(),
            FIXTURE_NUSPEC=self.nuspec.as_posix(),
            FIXTURE_OUTPUT=(self.root / "output").as_posix(),
            FIXTURE_PACKAGE=self.package.as_posix(),
            FIXTURE_EXPECTED_SOURCE=source,
            FIXTURE_EXPECTED_KEY=contract.FAKE_KEY,
        )
        env.update(extra)
        result = subprocess.run(
            [self.bash, "-x", self.wrapper.as_posix(), "--publish"],
            cwd=self.fixture,
            env=env,
            text=True,
            capture_output=True,
            check=False,
            timeout=30,
        )
        contract.assert_secret_absent(self, result)
        return result

    def assert_routed(self, graph_calls: int = 1) -> None:
        self.assertEqual(self.calls.read_text().splitlines(), ["package-ugs-nuget", "publish-ugs-nuget"])
        self.assertEqual(len(self.graph.read_text().splitlines()), graph_calls)

    def test_https_aliases_reach_real_validator_and_dry_run_child(self) -> None:
        source = "https://publish.example.invalid/v3/index.json"
        for alias in ("UGS_NUGET_SOURCE", "NUGET_SOURCE", "FEED_NAME"):
            with self.subTest(alias=alias):
                result = self.run_wrapper(source, **{alias: source, "NUGET_API_KEY": contract.FAKE_KEY})
                self.assertEqual(result.returncode, 0, "HTTPS alias must pass the real Base validator")
                self.assert_routed()
                self.assertIn("[REDACTED]", result.stdout)
                self.assertIn("package was not sent", result.stdout)

    def test_canonical_values_win_over_legacy_aliases(self) -> None:
        source = "https://canonical.example.invalid/v3/index.json"
        result = self.run_wrapper(
            source,
            UGS_NUGET_SOURCE=source,
            UGS_NUGET_API_KEY=contract.FAKE_KEY,
            NUGET_SOURCE="legacy-named-feed",
            FEED_NAME="other-named-feed",
            NUGET_API_KEY="unused-synthetic-value",
        )
        self.assertEqual(result.returncode, 0, "Canonical values must take precedence")
        self.assert_routed()
        self.assertNotIn("unused-synthetic-value", result.stdout + result.stderr)
        result = self.run_wrapper(
            source, NUGET_SOURCE=source, FEED_NAME="unused-named-feed", NUGET_API_KEY=contract.FAKE_KEY,
        )
        self.assertEqual(result.returncode, 0, "NUGET_SOURCE must take precedence over FEED_NAME")
        self.assert_routed()

    def test_missing_inputs_fail_before_any_pixi_call(self) -> None:
        source = "https://publish.example.invalid/v3/index.json"
        for index, values in enumerate(({}, {"NUGET_SOURCE": source}, {"NUGET_API_KEY": contract.FAKE_KEY})):
            with self.subTest(case=index):
                result = self.run_wrapper(source, **values)
                self.assertEqual(result.returncode, 2, "Missing source or key must fail closed in the legacy wrapper")
                self.assertEqual(self.calls.read_text(), "")
                self.assertEqual(self.graph.read_text(), "")

    def test_local_named_and_unsafe_sources_fail_real_base_policy(self) -> None:
        unsafe = (
            "named-feed", self.stage.as_posix(), "file:///fixture/feed",
            "http://publish.example.invalid/v3/index.json",
            "https://user:" + contract.FAKE_KEY + "@example.invalid/v3/index.json",
            "https://example.invalid/v3/index.json?key=" + contract.FAKE_KEY,
            "https://example.invalid/v3/index.json#fragment",
        )
        for index, source in enumerate(unsafe):
            with self.subTest(case=index):
                result = self.run_wrapper(source, FEED_NAME=source, NUGET_API_KEY=contract.FAKE_KEY)
                self.assertEqual(result.returncode, 1, "Unsafe source must fail the maintained validator")
                self.assert_routed(graph_calls=0)
                self.assertIn("[nuget-push]", result.stderr)

    def test_alias_key_reaches_only_real_loopback_push(self) -> None:
        for alias in ("NUGET_SOURCE", "FEED_NAME"):
            with self.subTest(alias=alias), contract.fake_feed() as (feed, source):
                result = self.run_wrapper(
                    source,
                    **{alias: source, "NUGET_API_KEY": contract.FAKE_KEY,
                       "KANOBUILD_DRY_RUN": "0", "UGS_NUGET_PUSH_ALLOW_HTTP_LOOPBACK": "1"},
                )
                self.assertEqual(result.returncode, 0, "Synthetic loopback child transport must succeed")
                self.assert_routed()
                self.assertEqual((feed.get_count, feed.put_count), (1, 1))
                self.assertTrue(feed.key_matches and feed.protocol_matches and feed.package_present)
                self.assertFalse(feed.index_had_key or feed.redirect_followed)


if __name__ == "__main__":
    unittest.main()
