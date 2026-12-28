#!/bin/bash
# Run on macOS after successful unsigned Xcode archive.
set -euo pipefail
if [ "$#" -ne 2 ]; then
  echo "Usage: $0 Longform.xcarchive output-directory" >&2
  exit 2
fi
cd "$(dirname "$0")/.."
archive="$1"
out="$2"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
app="$archive/Products/Applications/Longform.app"
plan="$PWD/Resources/programme.json"
ipa="$out/Longform-iPhone-and-Watch-UNSIGNED.ipa"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
python3 ci/verify_bundle.py "$app" --programme "$plan" --output "$tmp/archive.json"
mkdir "$tmp/Payload"
# ditto preserves executable modes, bundle layout and nested Watch contents.
ditto "$app" "$tmp/Payload/Longform.app"
rm -f "$ipa"
ditto -c -k --keepParent "$tmp/Payload" "$ipa"
unzip -tq "$ipa"
mkdir "$tmp/extracted"
ditto -x -k "$ipa" "$tmp/extracted"
python3 ci/verify_bundle.py "$tmp/extracted/Payload/Longform.app" --programme "$plan" --output "$tmp/packaged.json"
cmp "$tmp/archive.json" "$tmp/packaged.json"
python3 - "$tmp/packaged.json" "$ipa" "$out/build-manifest.json" <<'PY'
from pathlib import Path
import json,sys,hashlib,os
manifest=json.loads(Path(sys.argv[1]).read_text())
ipa=Path(sys.argv[2])
with ipa.open("rb") as f:
    digest=hashlib.file_digest(f,"sha256").hexdigest()
manifest.update({
    'artifact': ipa.name,
    'artifact_sha256': digest,
    'artifact_size_bytes': ipa.stat().st_size,
    'signing_status': 'unsigned build; both targets require signing and provisioning',
    'source_commit': os.environ.get('GITHUB_SHA'),
    'github_run_id': os.environ.get('GITHUB_RUN_ID'),
    'verification': 'archive and extracted IPA manifests matched',
})
Path(sys.argv[3]).write_text(json.dumps(manifest,indent=2)+'\n')
PY
(cd "$out" && shasum -a 256 "$(basename "$ipa")" > sha256.txt)
printf 'Verified unsigned package: %s\n' "$ipa"
