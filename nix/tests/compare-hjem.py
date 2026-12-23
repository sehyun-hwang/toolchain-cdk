#!/usr/bin/env python3
"""Compare Hjem manifests without activation. Pass the old and new flake references.

Native: builds manifests and hashes every file as copied by Hjem.
Other systems: --eval-only hashes available files and compares output paths for unrealized files.
"""
import argparse
import difflib
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys


def nix(*args):
    return subprocess.check_output([os.environ.get('NIX', 'nix'), *args], text=True).strip()


def snapshot(flake, system, eval_only):
    if eval_only:
        # Inspect the build recipe without realizing it. Unlike a plain `eval`,
        # this preserves the store locations actually consumed by Hjem after
        # Nix's path-to-string coercion when serializing the manifest.
        attr = f'packages.{system}.hjem-manifest'
        raw = json.loads(nix('derivation', 'show', '--no-write-lock-file', f'{flake}#{attr}'))
        recipes = raw.get('derivations', raw)
        (drv,) = recipes.values()
        data = json.loads(drv['env']['text'])
    else:
        attr = f'packages.{system}.hjem-manifest'
        manifest = nix('build', '--no-write-lock-file', '--no-link', '--print-out-paths', f'{flake}#{attr}')
        data = json.loads(Path(manifest).read_text())
    by_target = {}
    for entry in data.pop('files'):
        entry = entry.copy()
        target, source = entry.pop('target'), entry.pop('source')
        if target in by_target:
            raise ValueError(f'duplicate target: {target}')
        if eval_only and not Path(source).is_file():
            entry['store_source'] = source
        else:
            digest = hashlib.sha256()
            with open(source, 'rb') as f:
                for block in iter(lambda: f.read(1024 * 1024), b''):
                    digest.update(block)
            entry['sha256'] = digest.hexdigest()
        by_target[target] = entry
    data['files'] = by_target
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('baseline')
    parser.add_argument('candidates', nargs='+')
    parser.add_argument('--system')
    parser.add_argument('--eval-only', action='store_true')
    args = parser.parse_args()
    system = args.system or nix('eval', '--raw', '--impure', '--expr', 'builtins.currentSystem')
    base = snapshot(args.baseline, system, args.eval_only)
    failed = False
    for flake in args.candidates:
        other = snapshot(flake, system, args.eval_only)
        if other != base:
            lines = lambda x: json.dumps(x, sort_keys=True, indent=2).splitlines(keepends=True)
            sys.stderr.writelines(difflib.unified_diff(lines(base), lines(other), args.baseline, flake))
            failed = True
        else:
            hashed = sum('sha256' in e for e in base['files'].values())
            checks = f'targets + policy; {hashed} SHA-256, {len(base["files"]) - hashed} store paths'
            print(f'{flake}: matches {args.baseline}: {len(base["files"])} files ({checks}, {system})')
    return int(failed)


if __name__ == '__main__':
    sys.exit(main())
