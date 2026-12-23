#!/usr/bin/env bash
set -euo pipefail

child=$(cd "$(dirname "$0")/.." && pwd)
flake=${1:-$child}
# Use absolute local selectors because Hjem evaluates its config in a temp dir.
if [[ -d $flake ]]; then flake=$(cd "$flake" && pwd); fi
system=$(nix eval --raw --impure --expr builtins.currentSystem)
case $system in
  *-darwin|*-linux) ;;
  *) echo "unsupported test system: $system" >&2; exit 1 ;;
esac

work=$(mktemp -d)
home=$work/home
state=$work/state
conf=$work/hjem.nix
cleanup() { rm -rf "$work"; }
trap cleanup EXIT
mkdir -p "$home" "$state"

# Test exactly the realized manifest; change only its home prefix. An eval
# of the dirty working tree in a second process can refer to different sources.
manifest=$(nix build --no-link --no-write-lock-file --print-out-paths "${flake}#hjem-manifest")
python3 - "$manifest" "$home" > "$work/manifest.json" <<'PY_CHECK'
import json, pathlib, sys
data = json.loads(pathlib.Path(sys.argv[1]).read_text())
targets = [pathlib.Path(e['target']) for e in data['files']]
(root,) = [p.parent for p in targets if p.name == '.bash_profile']
home = pathlib.Path(sys.argv[2]).resolve()
for entry, target in zip(data['files'], targets):
    rebased = (home / target.relative_to(root)).resolve()
    if home not in rebased.parents:
        raise SystemExit(f'refusing to activate outside temporary home: {rebased}')
    entry['target'] = str(rebased)
print(json.dumps(data))
PY_CHECK
cat > "$conf" <<'EOF_CONFIG'
{ manifest = builtins.fromJSON (builtins.readFile ./manifest.json); }
EOF_CONFIG
hjem=$(nix build --no-link --print-out-paths "${flake}#hjem")/bin/hjem
"$hjem" standalone build --config "$conf" --state-dir "$state"
"$hjem" standalone switch --config "$conf" --state-dir "$state"

expected=34
if [[ $system == *-darwin ]]; then expected=39; fi
python3 - "$work/manifest.json" "$home" "$expected" <<'PY_CHECK'
import filecmp, json, pathlib, stat, sys
entries = json.loads(pathlib.Path(sys.argv[1]).read_text())['files']
expected = {pathlib.Path(e['target']) for e in entries}
actual = {p for p in pathlib.Path(sys.argv[2]).resolve().rglob('*') if p.is_file() or p.is_symlink()}
assert actual == expected and len(actual) == int(sys.argv[3]), actual ^ expected
for e in entries:
    target = pathlib.Path(e['target'])
    assert stat.S_ISREG(target.lstat().st_mode), target
    assert stat.S_IMODE(target.stat().st_mode) == int(e['permissions'], 8), target
    assert filecmp.cmp(target, e['source'], shallow=False), target
PY_CHECK
[[ ! -e "$home/.ssh/id_ed25519" ]]
[[ ! -e "$home/.config/resilio-sync" ]]
grep -q '"type":"external-tool"\|"type": "external-tool"' "$home/.config/restish/restish.json"
if grep -Eiq 'credential|secret|password|cookie|["?]token["?][[:space:]]*:' "$home/.config/restish/restish.json"; then exit 1; fi
[[ -x "$home/.local/bin/resilio-restish" ]]
python3 -c 'import os, sys; assert os.stat(sys.argv[1]).st_mode & 0o777 == 0o600' "$home/.config/restish/restish.json"
[[ -x "$home/.local/libexec/resilio-restish-auth" ]]
search=("$home/.local/bin" "$home/.local/libexec" "$home/.config/restish")
[[ ! -d "$home/SwiftBar" ]] || search+=("$home/SwiftBar")
if grep -IER '@[A-Za-z_][A-Za-z0-9_]*@' "${search[@]}"; then exit 1; fi
if [[ $system == *-darwin ]]; then
  [[ -x "$home/SwiftBar/status.1m.py" ]]
  [[ ! -e "$home/SwiftBar/awsmonthcost.1h.sh" ]]
  [[ ! -e "$home/SwiftBar/timemachine.1m.sh" ]]
  [[ -x "$home/Applications/Amphetamine Helper.app/Contents/MacOS/AmphetamineHelper" ]]
  [[ -f "$home/.copilot/hooks/amphetamine-helper.json" ]]
  [[ ! -e "$home/SwiftBar/copilot-awake.10s.sh" ]]
else
  [[ ! -e "$home/Applications/Amphetamine Helper.app" ]]
  [[ ! -e "$home/.copilot/hooks/amphetamine-helper.json" ]]
fi
"$home/.local/bin/code" --version
[[ $("$home/.local/bin/remoteit-ssh" --help 2>&1) == *"usage: remoteit-ssh"* ]]
if grep -Eq '(^|[[:space:]])eval([[:space:]]|$)' "$home/.local/bin/remoteit-ssh"; then exit 1; fi
[[ $("$home/.local/bin/restish" --version) == "restish version 2.3.0" ]]
"$home/.local/bin/restish" --help >/dev/null
[[ $("$home/.local/bin/thv-patched" version 2>&1) == *"ToolHive v0.51.4-patched"* ]]
"$home/.local/bin/thv-patched" --help >/dev/null
# Check the wrapper default without requiring a running ToolHive Desktop.
grep -q TOOLHIVE_SKIP_DESKTOP_CHECK "$home/.local/bin/thv-patched"
"$home/.local/bin/resilio-restish" --help
[[ ! -e "$home/.local/bin/code-tunnel" ]]
[[ ! -e "$home/.local/bin/resilio-client" ]]
python3 - "$home/.config/starship.toml" <<'PY'
import sys, tomllib
with open(sys.argv[1], 'rb') as stream:
    config = tomllib.load(stream)
assert config['kubernetes']['disabled'] is False
assert 'format' not in config.get('python', {})
assert 'nodejs' in config
PY

first_hash=$(find "$home" -type f -print0 | sort -z | xargs -0 shasum -a 256 | shasum -a 256)
"$hjem" standalone switch --config "$conf" --state-dir "$state"
second_hash=$(find "$home" -type f -print0 | sort -z | xargs -0 shasum -a 256 | shasum -a 256)
[[ $first_hash == "$second_hash" ]]

echo unmanaged > "$home/.config/git/ignore"
"$hjem" standalone switch --config "$conf" --state-dir "$state"
grep -qx unmanaged "$home/.config/git/.backup-ignore"
cmp -s "$home/.config/git/ignore" "$child/shell/gitignore"

echo "Hjem standalone build, switch, idempotence, and unmanaged-conflict backup passed on $system"
