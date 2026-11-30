#!/bin/bash
# Prints the BigWigsMods packager .pkgmeta YAML for one addon in this monorepo.
# The ignore list keeps the other addons and repo tooling out of the packaged zip.
set -eu

if [ "$#" -ne 1 ]; then
    echo "usage: bash scripts/pkgmeta.sh <Addon>" >&2
    exit 2
fi

addon="$1"

if ! [[ "$addon" =~ ^Mehlo[A-Za-z]+$ ]]; then
    echo "invalid addon name: $addon" >&2
    exit 2
fi

root="$(cd "$(dirname "$0")/.." && pwd)"

if [ ! -d "$root/$addon" ]; then
    echo "not an addon directory: $root/$addon" >&2
    exit 2
fi

printf 'package-as: %s\n' "$addon"
printf 'manual-changelog:\n'
printf '  filename: %s/CHANGELOG.md\n' "$addon"
printf '  markup-type: markdown\n'
printf 'move-folders:\n'
printf '  %s/%s: %s\n' "$addon" "$addon" "$addon"
printf 'ignore:\n'
printf '  - tests\n'
printf '  - scripts\n'
printf '  - .github\n'
printf '  - README.md\n'
printf '  - .gitignore\n'
for dir in "$root"/Mehlo*/; do
    name="$(basename "$dir")"
    if [ "$name" != "$addon" ]; then
        printf '  - %s\n' "$name"
    fi
done | sort
