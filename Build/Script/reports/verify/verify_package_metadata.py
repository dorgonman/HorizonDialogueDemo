#!/usr/bin/env python3
"""Focused offline metadata/archive regressions for HD-BUG-0009."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import runpy
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile

VERSION = '5.8.0.320'
REVISION = '7e70271358afc453389d6212d532cfc0a3f1bf1c'
META = 'Build/Metadata/Win64_Editor.json'
PROJECT = 'Binaries/Win64/UnrealEditor-HorizonDialogueDemo.dll'
PLUGIN = 'Plugins/HorizonDialoguePlugin/Binaries/Win64/UnrealEditor-HorizonDialogue.dll'
DEFAULT_METADATA = dict(BuildConfig='Development', GameVersion=VERSION, Revision=345,
                        BranchName='main', RevisionHash=REVISION[:7], Platform='Win64', ArtifactKind='Editor')


def run_path_cases(validator: Path) -> dict:
    """Check device aliases without creating names Windows cannot safely materialize."""
    safe_path = runpy.run_path(str(validator))['safe_path']
    cases = []
    devices = ('CON', 'PRN', 'AUX', 'NUL', 'CONIN$', 'CONOUT$') + tuple(
        prefix + digit for prefix in ('COM', 'LPT') for digit in '123456789\u00b9\u00b2\u00b3')
    for device in devices:
        for spelling in (device, device.lower()):
            for suffix in ('', '.dll', '.DLL.config', ' .dll'):
                for trailing in ('', '/nested.dll'):
                    path = 'Binaries/Win64/' + spelling + suffix + trailing
                    try:
                        safe_path(path)
                    except ValueError as error:
                        if 'Unsafe package path:' not in str(error):
                            raise
                    else:
                        raise AssertionError('Reserved device path was accepted: ' + path)
                    cases.append(dict(name='reserved-device-' + str(len(cases)), path=path, result='PASS'))
    ordinary = ('UnrealEditor-HorizonDialogueDemo.dll', 'UnrealEditor-HorizonDialogue.dll',
                'COM0.dll', 'COM10.dll', 'COM1x.dll', 'COM\u00b9x.dll', 'LPT0.dll', 'LPT10.dll',
                'LPT2data.dll', 'LPT\u00b2data.dll', 'CONIN.dll', 'CONOUT.dll', 'CONIN$x.dll',
                'CONOUT$x.dll', 'Console.dll', 'Auxiliary.dll', 'Nulled.dll', 'Printer.dll',
                'My File.dll', '.settings', 'composure.dll', '\u00b9ordinary.dll')
    for filename in ordinary:
        path = 'Binaries/Win64/' + filename
        safe_path(path)
        cases.append(dict(name='ordinary-path-' + str(len(cases)), path=path, result='PASS'))
    safe_path(META)
    cases.append(dict(name='exact-package-only-metadata-path', path=META, result='PASS'))
    return dict(result='PASS', count=len(cases), cases=cases)


def run(repo: Path) -> dict:
    validator = repo / '.nuget/validate_game_package.py'
    cases = run_path_cases(validator)['cases']
    with tempfile.TemporaryDirectory(prefix='hd0009-metadata-') as temporary:
        root = Path(temporary)

        def check(name, changes=None, metadata=None, extra=(), remove=(), omit=(), revision=REVISION, accepted=False):
            stage = root / name
            stage.mkdir()
            values = dict(DEFAULT_METADATA)
            values.update(changes or {})
            for key in omit:
                values.pop(key)
            meta = json.dumps(values).encode() if metadata is None else metadata
            entries = [(PROJECT, b'project'), (PLUGIN, b'plugin'), (META, meta),
                       ('HorizonDialogueDemo.nuspec', ('<package><metadata><id>HorizonDialogueDemo</id><version>' +
                        VERSION + '</version></metadata></package>').encode())]
            entries = [(p, b) for p, b in entries if p not in remove] + list(extra)
            archive_path = stage / f'HorizonDialogueDemo.{VERSION}.nupkg'
            with zipfile.ZipFile(archive_path, 'w') as archive:
                for path, content in entries:
                    archive.writestr(path, content)
                    # Materialize only canonical fixture paths; inspect malicious entries in the retained archive.
                    if path in (PROJECT, PLUGIN, META, 'HorizonDialogueDemo.nuspec'):
                        file = stage / path
                        file.parent.mkdir(parents=True, exist_ok=True)
                        file.write_bytes(content)
            before = archive_path.read_bytes()
            result = subprocess.run([sys.executable, str(validator), '--stage-root', str(stage),
                                     '--package-version', VERSION, '--producer-revision', revision],
                                    capture_output=True, text=True)
            if (result.returncode == 0) != accepted:
                raise AssertionError(f'{name}: unexpected exit {result.returncode}: {result.stdout}{result.stderr}')
            if before != archive_path.read_bytes():
                raise AssertionError(f'{name}: validator mutated original archive')
            cases.append(dict(name=name, exit=result.returncode, result='PASS'))
            return stage

        check('valid-metadata', accepted=True)
        check('valid-legacy-two-roots', remove=(META,), accepted=True)
        check('malformed-json', metadata=b'{')
        check('json-array', metadata=b'[]')
        check('duplicate-json-key', metadata=json.dumps(DEFAULT_METADATA).replace('"Platform": "Win64"',
              '"Platform": "Win64", "Platform": "Win64"').encode())
        check('nonfinite-json', metadata=json.dumps(DEFAULT_METADATA).replace('345', 'NaN').encode())
        check('trailing-json', metadata=json.dumps(DEFAULT_METADATA).encode() + b'{}')
        for field in DEFAULT_METADATA:
            check('missing-' + field, omit=(field,))
        for field, value in [('GameVersion', '5.8.0.321'), ('Platform', 'Linux'), ('ArtifactKind', 'Client'),
                             ('RevisionHash', '1234567'), ('Revision', True), ('Revision', -1),
                             ('BuildConfig', ''), ('BranchName', 123)]:
            check('mismatch-' + field + '-' + str(value), changes={field: value})
        check('missing-producer-receipt-sha', revision='')
        check('short-producer-sha', revision=REVISION[:7])
        check('empty-project-root', remove=(PROJECT,))
        check('empty-plugin-root', remove=(PLUGIN,))
        check('unknown-build-path', extra=(('Build/Metadata/Other.json', b'{}'),))
        check('extra-product-payload', extra=(('Config/Unknown.ini', b'no'),))
        check('duplicate-entry', extra=((PROJECT, b'project'),))
        check('case-collision-entry', extra=((PROJECT.lower(), b'project'),))
        check('case-collision-parent', extra=(('binaries/Win64/other.dll', b'other'),))
        check('file-directory-collision', extra=(('Binaries', b'file'),))
        for name, path in [('traversal', '../outside.dll'), ('absolute', '/outside.dll'),
                           ('drive', 'C:/outside.dll'), ('backslash', 'Binaries\\Win64\\other.dll'),
                           ('windows-alias', 'Binaries/Win64/other.dll.'),
                           ('windows-reserved', 'Binaries/Win64/NUL.dll')]:
            check(name, extra=((path, b'bad'),))
        linked = zipfile.ZipInfo('Binaries/Win64/link.dll')
        linked.create_system = 3
        linked.external_attr = (0o120777 << 16)
        check('archive-symlink', extra=((linked, b'../outside'),))
        linked = zipfile.ZipInfo(META)
        linked.external_attr = 0x400
        check('archive-reparse-metadata', remove=(META,), extra=((linked, json.dumps(DEFAULT_METADATA).encode()),))
        stage = check('stage-tamper-before', accepted=True)
        (stage / META).write_text('{}')
        tamper = subprocess.run([sys.executable, str(validator), '--stage-root', str(stage),
                                '--package-version', VERSION, '--producer-revision', REVISION],
                               capture_output=True, text=True)
        if tamper.returncode == 0:
            raise AssertionError('Stage metadata tampering must fail')
        cases.append(dict(name='stage-metadata-tampering', exit=tamper.returncode, result='PASS'))
        stage = check('stage-hardlink-before', accepted=True)
        (stage / META).unlink()
        outside = root / 'outside-metadata.json'
        outside.write_text(json.dumps(DEFAULT_METADATA))
        os.link(outside, stage / META)
        linked_result = subprocess.run([sys.executable, str(validator), '--stage-root', str(stage),
                                       '--package-version', VERSION, '--producer-revision', REVISION],
                                      capture_output=True, text=True)
        if linked_result.returncode == 0:
            raise AssertionError('Linked metadata must fail')
        cases.append(dict(name='stage-hardlinked-metadata', exit=linked_result.returncode, result='PASS'))

        # Exercise the actual installer at default-stage and explicit-apply boundaries.
        project = root / 'isolated project with spaces'
        tools = root / 'tools'
        source = root / 'source'
        for directory in (project / '.nuget', tools, source):
            directory.mkdir(parents=True)
        for name in ('install_game_package.sh', 'validate_game_package.py'):
            shutil.copyfile(repo / '.nuget' / name, project / '.nuget' / name)
        fixture = check('shell-package-before', accepted=True)
        shutil.copyfile(fixture / f'HorizonDialogueDemo.{VERSION}.nupkg', source / f'HorizonDialogueDemo.{VERSION}.nupkg')
        adapter = tools / 'offline-fixture.py'
        adapter.write_text('''import pathlib,shutil,sys,zipfile
args=sys.argv[1:]
source=pathlib.Path(args[args.index('-Source')+1])
output=pathlib.Path(args[args.index('-OutputDirectory')+1])
version=args[args.index('-Version')+1]
stage=output/('HorizonDialogueDemo.'+version)
stage.mkdir()
archive=source/('HorizonDialogueDemo.'+version+'.nupkg')
with zipfile.ZipFile(archive) as packed: packed.extractall(stage)
shutil.copyfile(archive,stage/archive.name)
''', encoding='utf-8')
        (tools / 'nuget').write_text('#!/usr/bin/env bash\nexec "$HD_FIXTURE_PYTHON" "$HD_FIXTURE_ADAPTER" "$@"\n')
        (tools / 'nuget').chmod(0o755)
        sentinels = {'UserWork.txt': b'preserve-source', 'Binaries/Win64/UserKeep.dll': b'preserve-project',
                     'Plugins/HorizonDialoguePlugin/Binaries/Win64/UserKeep.dll': b'preserve-plugin',
                     META: b'preserve-target-metadata'}
        for path, content in sentinels.items():
            file = project / path
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(content)
        env = os.environ.copy()
        env.update(PATH=str(tools) + os.pathsep + env['PATH'], PACKAGE_NAME='HorizonDialogueDemo',
                   PACKAGE_VERSION=VERSION, PACKAGE_SOURCE=str(source), PACKAGE_PRODUCER_REVISION=REVISION,
                   HD_FIXTURE_PYTHON=sys.executable, HD_FIXTURE_ADAPTER=str(adapter), PYTHONDONTWRITEBYTECODE='1')
        bash = shutil.which('bash')
        if not bash:
            raise AssertionError('Existing repository Bash runtime is required.')
        env['PATH'] = str(tools) + os.pathsep + str(Path(bash).parent) + os.pathsep + os.environ['PATH']
        command = [bash, str(project / '.nuget/install_game_package.sh')]
        def shell(arguments, success):
            result = subprocess.run(command + arguments, env=env, capture_output=True, text=True)
            if (result.returncode == 0) != success:
                raise AssertionError(f'Installer {arguments}: {result.stdout}{result.stderr}')
            for path, content in sentinels.items():
                if (project / path).read_bytes() != content:
                    raise AssertionError(f'Installer changed sentinel {path}')
            return result
        shell([], True)
        if (project / PROJECT).exists() or (project / PLUGIN).exists():
            raise AssertionError('Default staging copied binaries.')
        cases.append(dict(name='shell-default-stage-only', result='PASS'))
        stage = project / 'Intermediate/NuGetCache' / f'HorizonDialogueDemo.{VERSION}'
        stored_metadata = (stage / META).read_bytes()
        (stage / META).write_bytes(b'{}')
        shell(['--apply'], False)
        if (project / PROJECT).exists() or (project / PLUGIN).exists():
            raise AssertionError('Invalid metadata caused a partial apply.')
        (stage / META).write_bytes(stored_metadata)
        stored_plugin = (stage / PLUGIN).read_bytes()
        (stage / PLUGIN).unlink()
        shell(['--apply'], False)
        if (project / PROJECT).exists() or (project / PLUGIN).exists():
            raise AssertionError('Missing second root caused a partial apply.')
        (stage / PLUGIN).write_bytes(stored_plugin)
        cases.append(dict(name='shell-metadata-and-second-root-no-partial-apply', result='PASS'))
        env.pop('PACKAGE_SOURCE')
        shell(['--apply'], True)
        if (project / PROJECT).read_bytes() != b'project' or (project / PLUGIN).read_bytes() != b'plugin':
            raise AssertionError('Both approved binary roots were not applied.')
        cases.append(dict(name='shell-explicit-apply-both-roots-sentinels-metadata-excluded', result='PASS'))
    return dict(result='PASS', count=len(cases), cases=cases)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--repo', type=Path, default=Path(__file__).resolve().parents[4])
    parser.add_argument('--report', type=Path)
    parser.add_argument('--paths-only', action='store_true', help='Run only stateless path regressions.')
    args = parser.parse_args()
    result = run_path_cases(args.repo / '.nuget/validate_game_package.py') if args.paths_only else run(args.repo)
    if args.report:
        args.report.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(f"[package-metadata-security] {result['result']}: {result['count']} focused checks")
