"""Verify archive bytes and preparation requirements using only the stdlib.

Run from the archive root: python analysis/verify_archive.py

SOURCE_SHA256.json is {"files": {"relative/path": "sha256", ...}}.
Each app-sha256.json is a direct path-to-SHA-256 mapping.
Optional source-manifest.json accepts a "files" mapping or a list of records
with "file" (or "path"), plus "sha256" and/or "git_blob". Mapping values can
also be SHA-256 strings or Git SHA-1 blob IDs. Git IDs hash the Git blob header
and the exact file bytes, without line-ending normalisation or network access.
"""
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import sys


ROOT = Path(__file__).resolve().parent.parent
ORIGINAL_COMMIT = '31e48df21ba12b1d69618417387714e5d897811b'
RELEASE = 'v1.10.0'
RELEASE_DOI = '10.5281/zenodo.24515927'


def require(condition, message):
    # Explicit checks also remain active under python -O.
    if not condition:
        raise ValueError(message)


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, 'Duplicate JSON key: ' + repr(key))
        result[key] = value
    return result


def read_json(path):
    return json.loads(path.read_text(encoding='utf-8-sig'),
                      object_pairs_hook=unique_object)


def relative_file(base, name):
    require(isinstance(name, str) and bool(name), 'Empty or non-string path')
    parts = name.split('/')
    require(not name.startswith('/') and '\\' not in name and ':' not in name
            and '\0' not in name and all(p not in ('', '.', '..') for p in parts),
            'Noncanonical relative path: ' + repr(name))
    require(PurePosixPath(name).as_posix() == name,
            'Noncanonical relative path: ' + repr(name))
    target = base
    for part in parts:
        target = target / part
        require(not target.is_symlink(), 'Symlink is not supported: ' + name)
    require(base.resolve() in target.resolve().parents,
            'Path leaves its manifest directory: ' + name)
    return target


def inventory_files(base, excluded=()):
    require(base.is_dir() and not base.is_symlink(),
            'Missing or linked directory: ' + str(base))
    found = set()

    def walk(directory, prefix=''):
        with os.scandir(directory) as entries:
            for entry in entries:
                name = prefix + entry.name
                # Exclusions are exact paths relative to this inventory root.
                if name in excluded:
                    continue
                require(not entry.is_symlink(), 'Symlink is not supported: ' + name)
                if entry.is_dir(follow_symlinks=False):
                    walk(Path(entry.path), name + '/')
                else:
                    require(entry.is_file(follow_symlinks=False),
                            'Not a regular file: ' + name)
                    relative_file(base, name)
                    found.add(name)

    walk(base)
    return found


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open('rb') as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def valid_hash(value, length):
    return isinstance(value, str) and re.fullmatch(
        '[0-9a-fA-F]{' + str(length) + '}', value) is not None


def check_hash_manifest(base, hashes, excluded, failures, label):
    require(isinstance(hashes, dict) and bool(hashes),
            label + ': empty or malformed hash mapping')
    for name, digest in hashes.items():
        relative_file(base, name)
        require(valid_hash(digest, 64),
                label + ': malformed SHA-256 for ' + name)
    actual = inventory_files(base, excluded)
    listed = set(hashes)
    for name in sorted(listed - actual):
        failures.append(label + ': listed file absent or excluded: ' + name)
    for name in sorted(actual - listed):
        failures.append(label + ': unlisted file: ' + name)
    for name in sorted(actual & listed):
        try:
            observed = sha256_file(relative_file(base, name))
            if not observed == hashes[name].lower():
                failures.append(label + ': SHA-256 mismatch: ' + name)
        except (OSError, ValueError) as error:
            failures.append(label + ': ' + name + ': ' + str(error))


def check_inventory(failures):
    manifest = read_json(ROOT / 'SOURCE_SHA256.json')
    require(isinstance(manifest, dict) and 'files' in manifest,
            'SOURCE_SHA256.json must contain a files mapping')
    check_hash_manifest(ROOT, manifest['files'],
                        {'.git', '.validate-work', 'SOURCE_SHA256.json'},
                        failures, 'SOURCE_SHA256.json')


def check_app(variant, failures):
    base = ROOT / 'app' / variant
    hashes = read_json(base / 'app-sha256.json')
    # These are provenance metadata, not page assets. The archive-wide
    # inventory still covers both metadata files, including their exact bytes.
    excluded = {'app-sha256.json'}
    if isinstance(hashes, dict) and 'source-manifest.json' not in hashes:
        excluded.add('source-manifest.json')
    check_hash_manifest(base, hashes, excluded, failures, 'app/' + variant)


def source_records(manifest):
    require(isinstance(manifest, dict) and 'files' in manifest,
            'Upstream manifest must contain files')
    if 'commit' in manifest:
        require(manifest['commit'] == ORIGINAL_COMMIT,
                'Upstream manifest names an unexpected original commit')
    files = manifest['files']
    records = {}
    if isinstance(files, dict):
        records = files
    elif isinstance(files, list):
        for row in files:
            require(isinstance(row, dict), 'Malformed upstream file record')
            name = row.get('file', row.get('path'))
            require(isinstance(name, str) and name not in records,
                    'Missing or duplicate upstream path: ' + repr(name))
            records[name] = row
    else:
        raise ValueError('Upstream files must be a mapping or a list')
    require(bool(records), 'Empty upstream source manifest')
    return records


def check_upstream_file(base, name, record):
    path = relative_file(base, name)
    if isinstance(record, str):
        if valid_hash(record, 64):
            record = {'sha256': record}
        elif valid_hash(record, 40):
            record = {'git_blob': record}
        else:
            raise ValueError('Malformed upstream digest for ' + name)
    require(isinstance(record, dict), 'Malformed upstream record for ' + name)
    require('sha256' in record or 'git_blob' in record,
            'No upstream SHA-256 or Git blob ID for ' + name)
    raw = path.read_bytes()
    if 'sha256' in record:
        expected = record['sha256']
        require(valid_hash(expected, 64), 'Malformed upstream SHA-256: ' + name)
        require(hashlib.sha256(raw).hexdigest() == expected.lower(),
                'Upstream SHA-256 mismatch: ' + name)
    if 'git_blob' in record:
        expected = record['git_blob']
        require(valid_hash(expected, 40), 'Malformed upstream Git blob ID: ' + name)
        header = b'blob ' + str(len(raw)).encode('ascii') + b'\0'
        require(hashlib.sha1(header + raw).hexdigest() == expected.lower(),
                'Upstream Git blob mismatch: ' + name)
    if 'bytes' in record:
        require(type(record['bytes']) is int and record['bytes'] == len(raw),
                'Upstream byte count mismatch: ' + name)


def check_upstream(failures):
    base = ROOT / 'app' / 'original'
    path = base / 'source-manifest.json'
    require(not path.is_symlink(), 'Upstream source manifest is a symlink')
    if not path.exists():
        print('NOTE: app/original/source-manifest.json absent; '
              'upstream blob verification skipped.')
        return
    for name, record in source_records(read_json(path)).items():
        try:
            check_upstream_file(base, name, record)
        except (OSError, ValueError) as error:
            failures.append('app/original/source-manifest.json: ' + str(error))


def check_amendments(failures):
    text = (ROOT / 'PREREG.md').read_text(encoding='utf-8-sig')
    # Current PREREG uses "- A1 (...)" entries, rather than Markdown # headings.
    # Accept either form, but never a passing mention of A1-A5 in ordinary prose.
    for number in range(1, 6):
        label = 'A' + str(number)
        pattern = r'(?m)^[ \t]*(?:[-*+][ \t]+|#{1,6}[ \t]+)' + label + r'\b'
        if re.search(pattern, text) is None:
            failures.append('PREREG.md: missing amendment header ' + label)


def check_document(name, failures):
    text = (ROOT / name).read_text(encoding='utf-8-sig')
    # Include slash and backslash spellings, other drive letters and common
    # POSIX home paths; URLs such as https://orcid.org are not local paths.
    local_path = r'(?i)(?:^|[^a-z0-9])(?:[a-z]:[\\/]|\\\\[^\s\\]|file:/|/(?:home|Users)/)'
    if re.search(local_path, text):
        failures.append(name + ': absolute local user path')
    if name == 'README.md' and '{{' in text:
        tokens = sorted(set(re.findall(r'\{\{[^}\r\n]*\}\}', text)))
        failures.append('README.md: unfilled {{ tokens: ' +
                        (', '.join(tokens) if tokens else 'malformed token'))
    if name in ('CITATION.cff', '.zenodo.json'):
        if '<ALLMETA' in text:
            failures.append(name + ': unfilled <ALLMETA placeholder')
        for token in ((RELEASE, RELEASE_DOI) if name == 'CITATION.cff' else (RELEASE_DOI,)):
            if token not in text:
                failures.append(name + ': missing release value ' + token)
    if name == '.zenodo.json':
        metadata = read_json(ROOT / name)
        require(isinstance(metadata, dict), '.zenodo.json must be an object')
        relations = metadata.get('related_identifiers')
        require(isinstance(relations, list), '.zenodo.json: missing related_identifiers')
        require(any(isinstance(item, dict)
                    and item.get('identifier') == RELEASE_DOI
                    and item.get('relation') == 'isSupplementTo'
                    and item.get('scheme') == 'doi' for item in relations),
                '.zenodo.json: missing isSupplementTo release DOI ' + RELEASE_DOI)


def main():
    failures = []

    def run(label, operation):
        try:
            operation()
        except Exception as error:
            failures.append(label + ': ' + str(error))

    run('Archive inventory', lambda: check_inventory(failures))
    for variant in ('original', 'fixed'):
        run('App snapshot ' + variant, lambda: check_app(variant, failures))
    run('Upstream blobs', lambda: check_upstream(failures))
    run('Amendments', lambda: check_amendments(failures))
    for name in ('README.md', 'CITATION.cff', '.zenodo.json'):
        run(name, lambda: check_document(name, failures))
    if failures:
        for failure in failures:
            print('FAIL: ' + failure)
        print('ARCHIVE FAIL')
        return 1
    print('ARCHIVE PASS')
    return 0


if __name__ == '__main__':
    sys.exit(main())
