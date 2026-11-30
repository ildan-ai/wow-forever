#!/bin/bash
# Prints the BigWigsMods packager .pkgmeta YAML for one addon in this monorepo.
# The ignore list is everything tracked at the top level except this addon and LICENSE,
# so a new folder never ships by accident.
set -euo pipefail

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

# List the tree before printing anything, so a failure never leaves a partial file.
if ! entries=$(git -C "$root" ls-tree --name-only HEAD 2>/dev/null | sort); then
    echo "pkgmeta.sh: failed to list git tree at $root" >&2
    exit 1
fi
if [ -z "$entries" ]; then
    echo "pkgmeta.sh: empty git tree at $root" >&2
    exit 1
fi

printf 'package-as: %s\n' "$addon"
printf 'manual-changelog:\n'
printf '  filename: %s/CHANGELOG.md\n' "$addon"
printf '  markup-type: markdown\n'
printf 'move-folders:\n'
printf '  %s/%s: %s\n' "$addon" "$addon" "$addon"
printf 'ignore:\n'
while IFS= read -r entry; do
    if [ "$entry" != "$addon" ] && [ "$entry" != "LICENSE" ]; then
        printf '  - %s\n' "$entry"
    fi
done <<< "$entries"
