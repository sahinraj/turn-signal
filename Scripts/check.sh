#!/bin/bash
# Catches what shouldn't be committed, and versions that don't match.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/.*static let version = "\(.*\)"/\1/p' Sources/TurnSignalCore/Version.swift)
grep -q "^## $version" CHANGELOG.md || { echo "CHANGELOG.md has no entry for $version." >&2; exit 1; }

# A webhook address works like a password. Real ones carry a long signature.
if git grep -nIE 'sig=[A-Za-z0-9_%-]{20,}|webhook\.office\.com/webhookb2/[0-9a-f]{8}-' -- . ':!Scripts/check.sh'; then
    echo "That looks like a real webhook address." >&2
    exit 1
fi
# Every file the website and the README point at has to be there.
for page in site/index.html README.md; do
    folder=$(dirname "$page")
    while read -r file; do
        [ -e "$folder/$file" ] || { echo "$page points at $file, which isn't there." >&2; exit 1; }
    done < <(grep -oE '(src|href|srcset)="[^"#:]+"|\]\([^)#:]+' "$page" | sed -E 's/^[a-z]+="|"$|^\]\(//g' | grep -v '^http')
done
echo "Checked version $version."
