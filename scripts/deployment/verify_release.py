#!/usr/bin/python3
"""Root-installed, stdlib-only artifact validator. Never executes archive content."""
import hashlib
import gzip
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import sys
import tarfile

APP = Path('/opt/fleetops-hardened')
UPLOAD = Path('/var/tmp/fleetops-upload')
STATE = Path('/var/lib/fleetops-deploy')
MAX_ARCHIVE = 256 * 1024 * 1024
MAX_EXPANDED = 512 * 1024 * 1024
FILE = re.compile(r'(?:[A-Za-z0-9_.-]+\.(?:dll|so(?:\.[0-9]+)*)|FleetOps\.Api\.(?:deps|runtimeconfig|staticwebassets\.endpoints)\.json|appsettings\.json|(?:[a-z]{2}(?:-[A-Za-z]+)?/|runtimes/linux[^/]*/(?:native|lib/net[0-9.]+)/)[A-Za-z0-9_.-]+\.(?:dll|so(?:\.[0-9]+)*))\Z')

def require(condition, message):
    if not condition:
        raise ValueError(message)

def pairs(items):
    result = {}
    for key, value in items:
        require(key not in result, 'Duplicate JSON property')
        result[key] = value
    return result

def read_json(path):
    return json.loads(path.read_text(encoding='utf-8-sig'), object_pairs_hook=pairs)

def check_tree(root):
    files = set()
    for path in root.rglob('*'):
        require(not path.is_symlink(), 'Links are forbidden')
        if path.is_file():
            name = path.relative_to(root).as_posix()
            require(FILE.fullmatch(name), 'Unexpected application file')
            files.add(name)
        else:
            require(path.is_dir(), 'Special file is forbidden')
    require({'FleetOps.Api.dll', 'FleetOps.Api.deps.json', 'FleetOps.Api.runtimeconfig.json', 'appsettings.json'} <= files, 'Incomplete release')
    settings_path = root / 'appsettings.json'
    settings = read_json(settings_path)
    require(isinstance(settings, dict) and set(settings) <= {'Logging', 'AllowedHosts'}, 'Bundled configuration is unsafe')
    require(not re.search(r'connectionstring|password|secret|certificate|private.key|data.protection|\.rds\.amazonaws\.com', settings_path.read_text(), re.I), 'Sensitive bundled configuration')
    runtime = read_json(root / 'FleetOps.Api.runtimeconfig.json')['runtimeOptions']
    require(runtime.get('tfm') == 'net10.0' and not runtime.get('includedFrameworks'), 'Framework-dependent .NET 10 required')
    require({'Microsoft.NETCore.App', 'Microsoft.AspNetCore.App'} <= {f['name'] for f in runtime.get('frameworks', [])}, 'Shared frameworks missing')
    require(read_json(root / 'FleetOps.Api.deps.json')['runtimeTarget']['name'] == '.NETCoreApp,Version=v10.0/linux-x64', 'Wrong runtime target')
    if (root / 'FleetOps.Api.staticwebassets.endpoints.json').exists():
        manifest = read_json(root / 'FleetOps.Api.staticwebassets.endpoints.json')
        require(manifest.get('ManifestType') == 'Publish' and manifest.get('Endpoints') == [], 'Unexpected static assets')

def trusted_dir(path, uid=0, private=False):
    info = path.lstat()
    require(stat.S_ISDIR(info.st_mode) and info.st_uid == uid and not info.st_mode & (0o077 if private else 0o022), 'Untrusted directory ownership/permissions')

def prepare(upload_id, sha, run, attempt, expected, work, stage):
    require(re.fullmatch(r'[0-9a-f]{32}', upload_id), 'Invalid upload ID')
    require(re.fullmatch(r'[0-9a-f]{40}', sha) and re.fullmatch(r'[0-9a-f]{64}', expected), 'Invalid digest')
    require(re.fullmatch(r'[1-9][0-9]{0,19}', run) and re.fullmatch(r'[1-9][0-9]{0,8}', attempt), 'Invalid run')
    work, stage = Path(work), Path(stage)
    require(work.parent == STATE and work.name.startswith('.work.'), 'Invalid private workspace')
    require(stage.parent == APP / 'releases' and stage.name.startswith('.stage.'), 'Invalid stage')
    trusted_dir(work, private=True)
    trusted_dir(stage, private=True)
    require(shutil.disk_usage(work).free > MAX_ARCHIVE + MAX_EXPANDED + 256 * 1024 * 1024, 'Insufficient private staging disk space')
    parent = UPLOAD.lstat()
    require(stat.S_ISDIR(parent.st_mode) and parent.st_uid == 0 and stat.S_IMODE(parent.st_mode) == 0o1733, 'Upload parent must be root-owned mode 1733')
    # Open relative to a pinned directory fd; NOFOLLOW prevents symlink/rename races.
    parent_fd = os.open(UPLOAD, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        directory_fd = os.open(upload_id, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent_fd)
    finally:
        os.close(parent_fd)
    archive_name = f'fleetops-api-linux-x64-{sha}.tar.gz'
    try:
        info = os.fstat(directory_fd)
        owner = int(os.environ.get('SUDO_UID', os.getuid()))
        require(info.st_uid == owner and not stat.S_IMODE(info.st_mode) & 0o077, 'Upload must belong privately to the sudo caller')
        names = {archive_name, archive_name + '.sha256', 'release-manifest.json'}
        require(set(os.listdir(directory_fd)) == names, 'Unexpected upload files')
        for name in names:
            fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory_fd)
            with os.fdopen(fd, 'rb') as source:
                info = os.fstat(source.fileno())
                limit = MAX_ARCHIVE if name == archive_name else 1024 * 1024
                require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and info.st_uid == owner and not info.st_mode & 0o022 and 0 < info.st_size <= limit, 'Unsafe upload file')
                with (work / name).open('xb') as target:
                    copied = 0
                    while block := source.read(1024 * 1024):
                        copied += len(block)
                        require(copied <= limit, 'Upload grew beyond limit')
                        target.write(block)
    finally:
        os.close(directory_fd)
    digest = hashlib.sha256((work / archive_name).read_bytes()).hexdigest()
    require(digest == expected, 'Archive SHA256 mismatch')
    require((work / (archive_name + '.sha256')).read_text().strip() == f'{expected}  {archive_name}', 'Invalid checksum file')
    manifest = read_json(work / 'release-manifest.json')
    for key, value in {'schemaVersion': 1, 'commitSha': sha, 'runId': run, 'runAttempt': attempt, 'archive': archive_name, 'sha256': expected, 'runtimeIdentifier': 'linux-x64', 'frameworkDependent': True, 'sourceDirty': False}.items():
        require(type(manifest.get(key)) is type(value) and manifest[key] == value, 'Release identity mismatch')
    # Bound decompression before tarfile parses extended headers; accept only plain
    # regular/directory headers, never PAX/GNU extension payloads or sparse formats.
    plain = work / 'payload.tar'
    with gzip.open(work / archive_name, 'rb') as source, plain.open('xb') as target:
        expanded = 0
        while block := source.read(1024 * 1024):
            expanded += len(block)
            require(expanded <= MAX_EXPANDED, 'Compressed archive expands beyond limit')
            target.write(block)
    with plain.open('rb') as raw:
        entries = 0
        while header := raw.read(512):
            if header == bytes(512):
                break
            require(len(header) == 512, 'Truncated tar header')
            info = tarfile.TarInfo.frombuf(header, 'utf-8', 'strict')
            require(info.type in (tarfile.REGTYPE, tarfile.AREGTYPE, tarfile.DIRTYPE) and 0 <= info.size <= 128 * 1024 * 1024, 'Unsupported tar header')
            entries += 1
            require(entries <= 2000 and raw.tell() + ((info.size + 511) // 512) * 512 <= expanded, 'Invalid tar size/count')
            raw.seek(((info.size + 511) // 512) * 512, 1)
    with tarfile.open(plain, 'r:') as archive:
        members, seen, total, directories = [], set(), 0, set()
        for member in archive:
            require(len(members) < 2000, 'Too many archive entries')
            name = member.name
            while name.startswith('./'):
                name = name[2:]
            if name in ('', '.') and member.isdir():
                continue
            path = PurePosixPath(name)
            require(not path.is_absolute() and '..' not in path.parts and '\\' not in name and name not in seen, 'Unsafe/duplicate archive path')
            require(member.isfile() or member.isdir(), 'Archive links/special files forbidden')
            require(not member.mode & 0o7000 and not member.issparse(), 'Unsafe archive mode/type')
            seen.add(name)
            if member.isdir():
                directories.add(name.rstrip('/'))
            else:
                require(FILE.fullmatch(name) and 0 <= member.size <= 128 * 1024 * 1024, 'Unexpected archive file')
                total += member.size
                require(total <= MAX_EXPANDED, 'Expanded archive too large')
            members.append((member, name))
        used_dirs = {p.as_posix() for _, name in members for p in PurePosixPath(name).parents if p.as_posix() != '.'}
        require(directories <= used_dirs, 'Unexpected empty directory')
        require(shutil.disk_usage(stage).free > total + 256 * 1024 * 1024, 'Insufficient release disk space')
        for member, name in members:
            destination = stage / name
            if member.isdir():
                destination.mkdir(parents=True, exist_ok=True)
            else:
                destination.parent.mkdir(parents=True, exist_ok=True)
                with archive.extractfile(member) as source, destination.open('xb') as target:
                    shutil.copyfileobj(source, target)
    check_tree(stage)

if __name__ == '__main__':
    try:
        if len(sys.argv) == 9 and sys.argv[1] == 'prepare':
            prepare(*sys.argv[2:])
        elif len(sys.argv) == 3 and sys.argv[1] == 'baseline':
            root = Path(sys.argv[2])
            require(root.parent == APP / 'releases', 'Invalid baseline')
            trusted_dir(root)
            for path in root.rglob('*'):
                info = path.lstat()
                require(info.st_uid == 0 and not info.st_mode & 0o022, 'Writable/untrusted baseline')
            check_tree(root)
        else:
            raise ValueError('Invalid verifier invocation')
    except Exception:
        # Never print archive contents, configuration values, or uploaded JSON.
        print('Release validation refused: invalid identity, checksum, content, ownership or permissions.', file=sys.stderr)
        sys.exit(1)
