#!/usr/bin/env python3
"""Validate the exact Dialogue archive/stage before either binary root is copied."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import sys
import xml.etree.ElementTree as ET
import zipfile

METADATA = 'Build/Metadata/Win64_Editor.json'
ROOTS = ('Binaries/Win64/', 'Plugins/HorizonDialoguePlugin/Binaries/Win64/')
# Windows reserves these device stems even with extensions or spaces before a dot.
# Keep the predicate portable; os.path.isreserved is unavailable on older/non-Windows Python.
RESERVED_DEVICE_STEMS = {'CON', 'PRN', 'AUX', 'NUL', 'CONIN$', 'CONOUT$'} | {
    prefix + digit for prefix in ('COM', 'LPT') for digit in '123456789\u00b9\u00b2\u00b3'
}
PARENTS = {'Binaries', 'Binaries/Win64', 'Plugins', 'Plugins/HorizonDialoguePlugin',
           'Plugins/HorizonDialoguePlugin/Binaries', 'Plugins/HorizonDialoguePlugin/Binaries/Win64',
           'Build', 'Build/Metadata'}
ENVELOPE_DIRS = {'_rels', 'package', 'package/services', 'package/services/metadata',
                 'package/services/metadata/core-properties'}


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def regular(path: Path, directory: bool) -> None:
    info = path.lstat()
    require(not stat.S_ISLNK(info.st_mode) and not
            (getattr(info, 'st_file_attributes', 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT),
            f'Linked package path: {path}')
    require(stat.S_ISDIR(info.st_mode) if directory else stat.S_ISREG(info.st_mode),
            f'Incorrect package path type: {path}')
    if not directory:
        require(info.st_nlink == 1, f'Hard-linked package file: {path}')


def safe_path(path: str) -> None:
    require(bool(path) and not path.startswith('/') and '\\' not in path, f'Unsafe package path: {path}')
    for part in path.split('/'):
        require(bool(part) and part not in ('.', '..') and not
                re.search(r'[\x00-\x1f<>:"\\|?*]', part) and not part.endswith(('.', ' ')) and
                part.partition('.')[0].rstrip(' ').upper() not in RESERVED_DEVICE_STEMS,
                f'Unsafe package path: {path}')


def binary(path: str) -> bool:
    return path.startswith(ROOTS)


def digest(stream) -> str:
    value = hashlib.sha256()
    for block in iter(lambda: stream.read(1024 * 1024), b''):
        value.update(block)
    return value.hexdigest()


def unique_fields(pairs):
    result, names = {}, set()
    for key, value in pairs:
        require(key.casefold() not in names, f'Duplicate/case-colliding metadata field: {key}')
        names.add(key.casefold())
        result[key] = value
    return result


def reject_constant(value):
    raise ValueError(f'Invalid JSON constant: {value}')


def metadata(data: bytes, version: str, producer_revision: str) -> None:
    require(len(data) <= 1048576, 'Package metadata is too large.')
    value = json.loads(data.decode('utf-8-sig'), object_pairs_hook=unique_fields, parse_constant=reject_constant)
    require(isinstance(value, dict), 'Metadata must be a JSON object.')
    for name in ('BuildConfig', 'GameVersion', 'BranchName', 'RevisionHash', 'Platform', 'ArtifactKind'):
        require(isinstance(value.get(name), str) and bool(value[name].strip()), f'Missing/invalid metadata field: {name}')
    require(type(value.get('Revision')) is int and value['Revision'] >= 0, 'Missing/invalid metadata field: Revision')
    require(value['GameVersion'] == version and value['Platform'] == 'Win64' and value['ArtifactKind'] == 'Editor',
            'Metadata identity does not match the exact Win64 Editor package.')
    require(bool(re.fullmatch(r'[0-9a-fA-F]{40}', producer_revision)) and
            bool(re.fullmatch(r'[0-9a-fA-F]{7,40}', value['RevisionHash'])) and
            producer_revision.lower().startswith(value['RevisionHash'].lower()),
            'Metadata RevisionHash must match the explicit producer Demo revision from its receipt.')


def validate(stage: Path, version: str, producer_revision: str) -> dict:
    stage = Path(os.path.abspath(stage))
    for ancestor in (stage, *stage.parents):
        regular(ancestor, True)
    archive_name = f'HorizonDialogueDemo.{version}.nupkg'
    files, seen = {}, set()

    def walk(directory: Path):
        for item in directory.iterdir():
            is_directory = stat.S_ISDIR(item.lstat().st_mode)
            regular(item, is_directory)
            relative = item.relative_to(stage).as_posix()
            safe_path(relative)
            require(relative.casefold() not in seen, f'Duplicate/case-colliding stage path: {relative}')
            seen.add(relative.casefold())
            if is_directory:
                require(relative in PARENTS or binary(relative), f'Unexpected stage directory: {relative}')
                walk(item)
            else:
                require(binary(relative) or relative in
                        {METADATA, 'HorizonDialogueDemo.nuspec', archive_name, '.horizondialogue-bootstrap-stage-v1'},
                        f'Unexpected stage file: {relative}')
                files[relative] = item

    walk(stage)
    require(archive_name in files, 'The exact original nupkg is required to check archive paths and identity.')
    entries, nodes, payload = set(), {}, set()
    counts, has_metadata, has_identity, core_properties = [0, 0], False, False, 0
    with zipfile.ZipFile(files[archive_name]) as archive:
        for entry in archive.infolist():
            require(entry.orig_filename == entry.filename, 'NUL/truncated archive entry name.')
            directory = entry.is_dir()
            path = entry.filename[:-1] if directory else entry.filename
            safe_path(path)
            require(path.casefold() not in entries, f'Duplicate/case-colliding archive entry: {path}')
            entries.add(path.casefold())
            parts = path.split('/')
            for index in range(len(parts)):
                node = '/'.join(parts[:index + 1])
                kind = 'directory' if directory or index < len(parts) - 1 else 'file'
                key = node.casefold()
                require(key not in nodes or nodes[key] == (node, kind), f'Case/type-colliding archive path: {node}')
                nodes[key] = (node, kind)
            unix_type = stat.S_IFMT(entry.external_attr >> 16)
            require(not (entry.external_attr & stat.FILE_ATTRIBUTE_REPARSE_POINT) and
                    unix_type in (0, stat.S_IFREG, stat.S_IFDIR) and
                    not (unix_type == stat.S_IFDIR and not directory) and
                    not (unix_type == stat.S_IFREG and directory), f'Linked/special archive path: {path}')
            if directory:
                require(path in PARENTS or binary(path) or path in ENVELOPE_DIRS,
                        f'Unexpected archive directory: {path}')
                continue
            is_binary, is_metadata = binary(path), path == METADATA
            is_core = bool(re.fullmatch(r'package/services/metadata/core-properties/[0-9a-fA-F]+\.psmdcp', path))
            envelope = path in {'[Content_Types].xml', '_rels/.rels', 'HorizonDialogueDemo.nuspec'} or is_core
            require(is_binary or is_metadata or envelope, f'Unexpected archive payload: {path}')
            if is_core:
                core_properties += 1
                require(core_properties == 1, 'Extra NuGet envelope payload.')
            if path == 'HorizonDialogueDemo.nuspec':
                require(entry.file_size <= 1048576, 'Package nuspec is too large.')
                content = archive.read(entry)
                require(not re.search(br'<!DOCTYPE|<!ENTITY', content, re.I), 'Nuspec entities/DOCTYPE are forbidden.')
                document = ET.fromstring(content)
                def local(element):
                    return element.tag.rsplit('}', 1)[-1]
                require(local(document) == 'package', 'Invalid nuspec root.')
                sections = [child for child in document if local(child) == 'metadata']
                require(len(sections) == 1, 'Nuspec requires one metadata section.')
                ids = [child.text for child in sections[0] if local(child) == 'id']
                versions = [child.text for child in sections[0] if local(child) == 'version']
                require(ids == ['HorizonDialogueDemo'] and versions == [version], 'Archive package identity/version mismatch.')
                has_identity = True
            if is_binary or is_metadata:
                require(path in files, f'Missing staged payload: {path}')
                payload.add(path)
                with archive.open(entry) as packed, files[path].open('rb') as staged:
                    require(digest(packed) == digest(staged), f'Stage differs from original archive: {path}')
                if is_metadata:
                    require(entry.file_size <= 1048576, 'Package metadata is too large.')
                    metadata(archive.read(entry), version, producer_revision)
                    has_metadata = True
                else:
                    counts[0 if path.startswith(ROOTS[0]) else 1] += 1
    for path in files:
        if binary(path) or path == METADATA:
            require(path in payload, f'Extra staged payload absent from original archive: {path}')
    require(has_metadata or ('build' not in seen and 'build' not in nodes),
            'Build directories require the exact approved metadata.')
    require(has_identity and all(counts), 'Exact identity and both nonempty binary roots are required.')
    return {'project_files': counts[0], 'plugin_files': counts[1], 'package_only_metadata': has_metadata}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--stage-root', required=True, type=Path)
    parser.add_argument('--package-version', required=True)
    parser.add_argument('--producer-revision', default='')
    args = parser.parse_args()
    try:
        result = validate(args.stage_root, args.package_version, args.producer_revision)
    except (OSError, ValueError, zipfile.BadZipFile, ET.ParseError) as error:
        print(f'Package validation failed: {error}', file=sys.stderr)
        return 1
    print('Validated exact package archive, payload and package-only metadata: ' + json.dumps(result, sort_keys=True))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
