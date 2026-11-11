# Jenkins Automation for HorizonDialogueDemo

This directory contains the Jenkins Pipeline configuration for the HorizonDialogueDemo project. It uses a shared pipeline library to provide standardized Unreal Engine build and test workflows.

## Entrypoint Overview

The following Jenkinsfiles serve as entrypoints for different CI/CD needs:

- `.jenkins/Jenkinsfile` — Primary all-in-one pipeline (Build + Test).
- `.jenkins/Build/Development.Jenkinsfile` — Development build, test, and report artifact producer.
- `.jenkins/QA/Jenkinsfile` — QA rerun pipeline; consumes `Build/Development` Standalone tar artifacts, optionally unpacks them, then runs Gauntlet Test → Publish HTML without rebuilding.
- `.jenkins/Build/UGSBuild.Jenkinsfile` — UGS artifact and NuGet package producer.
- `.jenkins/Release/Publish.Jenkinsfile` — Release publish pipeline; consumes Development + UGSBuild artifacts, syncs GitHub, pushes NuGet, and publishes curated public GitHub Pages content.

Normal build entrypoints should use the shared project config wrapper instead of owning a root build workspace:

```groovy
unrealPipelineFromProjectConfig(
    projectConfigPath: '.jenkins/config.groovy',
    configOverrides: [
        buildConfiguration: 'Development',
    ]
)
```

This keeps Development, Shipping, and Test Jenkinsfiles as thin copyable templates. The wrapper performs checkout, loads `.jenkins/config.groovy`, infers project metadata where possible, merges job-specific overrides, and delegates to the shared Unreal pipeline.

## Configuration Guide

Global settings are managed in `.jenkins/config.groovy`. Key parameters include:

- `windowsAgentLabel` / `macAgentLabel` / `linuxAgentLabel`: Use Jenkins capability label expressions, for example `windows && unreal` or `mac && unreal`. Avoid physical node names in project Jenkinsfiles.
- `projectRoot`: The path to the project root, currently `.` so the shared library can relocate the workspace safely.
- `unrealHordeServer`: Default Horde URL for UGS-related publishing, default `http://unrealhorde.local/`.
- `bBuildStandalone<Platform>` / `bBuildServer<Platform>`: Target-specific build toggles for the build matrix.
- `bRunTestWin64Standalone`: Runs the Win64 standalone test job.
- QA rerun parameters: `bConsumeUpstreamStandaloneTar` copies/unpacks the upstream Build artifact tar; `bRunTestWin64Standalone` selects the currently implemented rerun platform.
- Coverage is derived internally by the shared library. It is no longer a user-facing Jenkins parameter.
- Consumer Jenkinsfiles should call `unrealPipelineFromProjectConfig(...)` and only pass job-specific overrides. Do not call top-level `load '.jenkins/config.groovy'` from project Jenkinsfiles.

## Editor Automation Validation

The `full` semantic suite runs Dialogue unit and smoke tests in a game context. An editor build
still uses EditorGame for the default project node. The separate `editor` suite includes
Editor-only Dialogue and KDL tests plus Framework consumer acceptance tests. It requires the
project node's `EditorContext` parameter and excludes startup smoke tests that need a game world.
The Editor lane also requires an approved KFG 0.1.0 executable, its verified SHA256, and the
accepted static-choice fixture directory. Supply these through process environment variables;
the tests intentionally fail when prerequisites are absent.
Run the Editor suite entirely through the physical project path. Its 132 selected tests produced
zero screenshot or attachment artifacts in UE 5.9 validation. They do not need the game lane's
cross-drive screenshot workaround, and strict KDL source admission rejects project junctions.
Keep the game lane's existing path strategy separate; do not alter production admission checks
or global Unreal path caches.

Run both lanes from the project root in PowerShell with the UE 5.9 installation selected:

```powershell
$env:UNREAL_ENGINE_ROOT = 'H:/EpicGames/Installed/UE_5.9'
$env:PROJECT_ROOT = (Get-Location).Path
$env:PROJECT_FILE = Join-Path $env:PROJECT_ROOT 'HorizonDialogueDemo.uproject'
$env:PROJECT_NAME = 'HorizonDialogueDemo'
$env:KANOBUILD_ENABLE_GAUNTLET_PROJECT_ROOT_JUNCTION_WORKAROUND = 'auto'
Remove-Item Env:KANOBUILD_INJECTION_SANDBOX -ErrorAction SilentlyContinue
$runId = Get-Date -Format 'yyyyMMdd-HHmmss'
$env:KANOBUILD_GAUNTLET_ADDITIONAL_COMMAND_LINE = '-ini:EditorPerProjectUserSettings:[/Script/ModelContextProtocol.ModelContextProtocolSettings]:bAutoStartServer=False'
$env:KANOBUILD_GAUNTLET_TEST_SUITE = 'full'
$env:KANOBUILD_GAUNTLET_EXTRA_ARGS = ''
$env:KANOBUILD_TEST_REPORT_ROOT_DIRECTORY = Join-Path $env:PROJECT_ROOT "Intermediate/Validation/$runId/EditorGame/Report"
$env:KANOBUILD_GAUNTLET_TEMP_DIR = Join-Path $env:PROJECT_ROOT "Intermediate/Validation/$runId/EditorGame/Temp"
pixi run --manifest-path Build/Base/pixi.toml run-win64-editor-gauntlet-test-no-coverage

$env:KANOBUILD_GAUNTLET_TEST_SUITE = 'editor'
$env:KANOBUILD_GAUNTLET_EXTRA_ARGS = '-testparam:EditorContext -MaxDuration=1800'
$env:KANOBUILD_ENABLE_GAUNTLET_PROJECT_ROOT_JUNCTION_WORKAROUND = '0'
$env:KANOBUILD_PROJECT_ROOT = $env:PROJECT_ROOT
$dialoguePhysicalRoot = $env:PROJECT_ROOT.Replace('\', '/')
$env:KANOBUILD_INJECTION_SANDBOX = "$dialoguePhysicalRoot;$dialoguePhysicalRoot"
Remove-Item Env:KANOBUILD_GAUNTLET_PROJECT_ROOT_JUNCTION,
    Env:KANOBUILD_GAUNTLET_SUBST_PROJECT_ROOT,
    Env:KANOBUILD_REAL_PROJECT_ROOT -ErrorAction SilentlyContinue
$kfgRoot = Join-Path $env:USERPROFILE '.agents/skills/kano/kano-forge-skill'
$env:HORIZON_DIALOGUE_KFG_EXE = Join-Path $kfgRoot 'src/cpp/out/bin/windows-msbuild/release/kfg.exe'
$env:HORIZON_DIALOGUE_KFG_SHA256 = 'c5b506ec197f96d3283a9d71cdf99f80187c8f263eaad21a6798c5694f017dca'
$env:HORIZON_DIALOGUE_KFG_CHOICE_FIXTURES = Join-Path $kfgRoot 'src/cpp/code/tests/fixtures/forge/kdl/static-choice'
$env:KANOBUILD_TEST_REPORT_ROOT_DIRECTORY = Join-Path $env:PROJECT_ROOT "Intermediate/Validation/$runId/Editor/Report"
$env:KANOBUILD_GAUNTLET_TEMP_DIR = Join-Path $env:PROJECT_ROOT "Intermediate/Validation/$runId/Editor/Temp"
if ((Get-FileHash -LiteralPath $env:HORIZON_DIALOGUE_KFG_EXE -Algorithm SHA256).Hash.ToLowerInvariant() -ne $env:HORIZON_DIALOGUE_KFG_SHA256) {
    throw 'KFG artifact hash mismatch'
}
pixi run --manifest-path Build/Base/pixi.toml run-win64-editor-gauntlet-test-no-coverage
```

Keep reports from both lanes. Use their actual discovered, passed, failed, and skipped counts
as evidence; static source registrations do not prove execution in the selected context.
Confirm that the second run reports an Editor role and launches without `-game`.
Its project, report, temporary, and user-directory arguments must all use the physical D: checkout.
Use the explicit forward-slash identity sandbox above. An empty value makes the shared wrapper
restore its engine-relative mapping, which prevented physical-D plugin and target-receipt discovery.

The UE 5.9 validation uses the existing KFG release artifact from the clean accepted source
commit `49db66c7a5fd87c226ca8e7c0c0d2e30a625c743`, documented in
`Plugins/HorizonDialoguePlugin/man/blueprint-kdl-import.md`. The measured executable is
2,264,064 bytes, built November 3, 2026. Select its explicit release path above; the launcher's
older Studio candidate predates static-choice support. The static-choice manifest SHA256 is
`0080792ae4eda9e7873f6811fb7410458d236db6ac6f49610dc47c854e413c62`; its contract SHA256 is
`6e0380e802e153fffc44b9e6bacc45e9b56ab222797e7b4261fc6631f0ec0e81`, with six positive and
60 negative fixtures. These are local prerequisite inputs; no KFG binaries are copied into this repo.

UE 5.9 acceptance evidence from November 11, 2026:

| Lane | Evidence | Result |
|---|---|---|
| EditorGame | `Intermediate/q59/r2/Result/index.json` | 43 clean passes; no failures or skips; wrapper exit 0 |
| Editor | `Intermediate/q59/r6/Result/index.json` | 132 executed: 115 clean, 17 with audio warnings; no failures or skips; wrapper exit 0 |
| Routing contract | `Intermediate/q59/owner-routing-contract.log` | Existing Pixi `gauntlet-test-routing-contract` passed |
| Development package | `Intermediate/q59/package-final.log` | Game build, cook, stage, and archive passed; zero cook errors and one Bink 96 kHz source-audio warning |

The Editor lane recorded 94 WASAPI 48 kHz/44.1 kHz conversion warnings. Its parser and Framework
consumer tests passed. The two lanes overlap in runtime unit cases; do not sum them as 175 unique tests.
Diagnostic runs `r1`, `r3`, `r4`, and `r5` failed and remain preserved; `r5` failed during startup
and produced no authoritative test report. The successful `r2` and `r6` reports are the acceptance evidence.
The Development package is under
`Intermediate/BuildArtifacts/BuildPackage/Win64/dev-5.9/5.9.0.320.306/Development/Standalone`.
The rebuilt, staged, and archived game executables have the same SHA256:
`00d0fe1a5c06c0a4db96cd5e33105809ffb4c2f65e1c7aa008e6741a1dc4777b`.
The local run skipped tar publication because `UNREAL_BUILD_MACHINE=0`; the archive directory
and `Intermediate/q59/artifact-hashes.json` are the validated package evidence.

## Adding a New Platform

Follow these steps to extend the pipeline for a new platform:

1. Create a wrapper script at `Build/Script/platform/<platform>/<flow>/script.sh` to handle the low-level build commands.
2. Add a platform build stage to `unrealBuild.groovy` within your fork of the shared pipeline library.
3. Set the corresponding toggle (e.g., `bBuildStandalone<Platform> = true`) in `config.groovy`.
4. Verify the implementation with a local shell test before running on Jenkins.

## Shared Workspace Layout

Windows Jenkins jobs use the shared workspace owned by the shared library. Consumer Jenkinsfiles should stay thin, call `unrealPipelineFromProjectConfig(...)`, and avoid legacy root aliases such as `buildArchiveRoot`, `buildPackageRoot`, `buildPluginRoot`, and `buildUgsRoot`.

## Report Structure

The pipeline generates and archives reports in the following locations:

- **Standalone test report site**: `Intermediate/BuildPackage/<Platform>/<Branch>/<Revision>/<Configuration>/StandaloneTestReport/index.html`
- **Test XML**: `Intermediate/BuildPackage/<Platform>/<Branch>/<Revision>/<Configuration>/StandaloneTestReport/Result/junit-report.xml`
- **Coverage XML**: `Intermediate/BuildPackage/<Platform>/<Branch>/<Revision>/<Configuration>/StandaloneTestReport/Coverage/<slug>Test/cobertura.xml`
- **Coverage HTML**: `Intermediate/BuildPackage/<Platform>/<Branch>/<Revision>/<Configuration>/StandaloneTestReport/Coverage/<slug>Test/report-html/index.html`
- **Archived report tar**: `Build/StandaloneTestReport.tar`
- **Archived report metadata**: `Build/build_metadata.json`
- **Archived public docs**: `Build/doc/`


## Environment Policy

Do not set OS-specific `PATH` values in project Jenkinsfiles. Jenkinsfiles may run their bootstrap/orchestration stage on any configured bootstrap node, so Windows-only paths must not be injected globally.

Configure tool paths on the matching Jenkins node or in the shared library target-specific execution step instead. For example, Windows Git/Pixi paths belong on Windows nodes, while macOS agents should expose `/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin` through their node environment or launch configuration.

## Jenkins Node Labels

Use capability labels instead of physical node names.

Recommended Windows node labels:

```text
windows unreal autosdk ugs deploy gpu
```

All build agents may also include `lightweight` if they are allowed to run bootstrap/config-loading work. The shared wrapper defaults `bootstrapAgentLabel` to `lightweight`. All real agents that are safe for config-loading/bootstrap work should carry this label. Built-In/Controller executors can eventually be set to `0` once all project Jenkinsfiles use the wrapper.

`autosdk` marks Windows Unreal build agents that can build AutoSDK-managed target platforms such as Android, Linux target, PS5, XSX, and Switch2. `linux` should still mean a Linux host agent, not a Linux target build.

Recommended Mac node labels:

```text
mac unreal deploy
```

The project config should use label expressions such as `windows && unreal && ugs`.
Do not put physical hostnames in reusable Jenkinsfiles.

## Jenkins Admin Setup

The following steps are required before the first run:

1. **Global Pipeline Library**: Configure `kano-jenkins-unreal-pipeline-library` as a Global Trusted Pipeline Library in **Manage Jenkins** → **Configure System**.
2. **Win64 Agent**: Set up Windows Unreal build agents with labels such as `windows unreal autosdk ugs deploy gpu`.
3. **Required Plugins**: Ensure the following plugins are installed:
   - `pipeline`
   - `junit`
   - `cobertura`
   - `htmlpublisher`
   - `git`
   - `copyartifact`

## Release Deploy

`.jenkins/Release/Publish.Jenkinsfile` is intentionally thin and delegates orchestration to `unrealReleaseDeployPipeline()` in the shared Jenkins library.

The deploy job consumes:

- `HorizonPlugin/HorizonDialogueDemo/Build/Development` — `*StandaloneTestReport.tar` and `Intermediate/BuildArchive/doc/` public docs.
- `HorizonPlugin/HorizonDialogueDemo/Build/UGSBuild` — `Intermediate/BuildUGS/NuGet/*.nupkg`.

Before publishing to GitHub Pages, coverage source-code HTML is stripped from `Coverage/*/report-html/files` and `Coverage/*/native-html` so public pages keep summary/report navigation without exposing source listings.

Required Jenkins credentials:

- `NUGET_ORG_API_KEY` by default, or the `NUGET_CREDENTIAL_ID` parameter — String credential used by `nuget push` against `NUGET_FEED_URL`.
- `GITHUB_PAGES_TOKEN` by default, or the `GITHUB_PAGES_CREDENTIAL_ID` parameter — String credential with permission to push the configured Pages branch.

## Out of Scope for v1

The following features are not part of the current implementation:

- **Notification Systems**: Integration with Slack, email, or other messaging services.
- **Live Jenkins Runtime Validation**: The pipeline logic is provided as-is without active validation on a live Jenkins instance.


### Loading `.jenkins/config.groovy`

Do not call top-level `load '.jenkins/config.groovy'` from project Jenkinsfiles. Jenkins `load` requires a workspace (`hudson.FilePath`), while Pipeline-from-SCM may only perform lightweight checkout before execution.

Preferred normal build entrypoint pattern:

```groovy
unrealPipelineFromProjectConfig(
    projectConfigPath: '.jenkins/config.groovy',
    configOverrides: [
        buildConfiguration: 'Development',
    ]
)
```

Preferred UGS entrypoint pattern:

```groovy
unrealUgsBuildPipeline(
    projectConfigPath: '.jenkins/config.groovy',
    configOverrides: [
        bDeployUnrealHordeServer: true,
    ]
)
```

Agent routing belongs in `.jenkins/config.groovy` as capability label expressions, for example:

```groovy
windowsAgentLabel     : 'windows && unreal',
win64UgsAgentLabel    : 'windows && unreal && ugs',
ugsDeployAgentLabel   : 'windows && unreal && deploy',
gpuTestAgentLabel     : 'windows && unreal && gpu',
autoSdkAgentLabel     : 'windows && unreal && autosdk',
linuxTargetAgentLabel : 'windows && unreal && autosdk',
macAgentLabel         : 'mac && unreal',
macDeployAgentLabel   : 'mac && unreal && deploy',
iosAgentLabel         : 'mac && unreal',
```

Use `linuxTargetAgentLabel` for Linux target cross-compilation. Keep `linuxAgentLabel` for Linux host agents only.

If a legacy Declarative job still loads project config directly, do it inside a stage after `checkout scm`, not at Pipeline top level. Prefer migrating it to `unrealPipelineFromProjectConfig(...)` instead.

### Bootstrap agent for thin build entrypoints

`unrealPipelineFromProjectConfig()` currently uses a bootstrap/orchestration node for checkout,
config loading, and root pipeline steps. Set it explicitly in project Jenkinsfiles while
normal build orchestration still requires a workspace context:

```groovy
unrealPipelineFromProjectConfig(
    bootstrapAgentLabel: 'lightweight',
    projectConfigPath: '.jenkins/config.groovy',
    configOverrides: [...]
)
```

Keeping the bootstrap label as `lightweight` intentionally allows bootstrap/config-loading to run on any lightweight-capable agent. This helps expose node environment issues early instead of hiding them behind controller-only routing. Once wrapper-based build entrypoints are stable, the Built-In Node executor can be set to `0`.
