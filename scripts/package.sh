#!/bin/bash
set -eu

# Pinned release.sh of packager v2.7.0; bump the commit and hash together after reading the diff.
PACKAGER_COMMIT=01e8631a69c69d7654c788d152630d5fed9e3812
PACKAGER_SHA256=7790a5ff791ce307a0931b233a4ca0d53553c8583f1f49c19eeb43b95adc773c
PACKAGER_URL=https://raw.githubusercontent.com/BigWigsMods/packager/$PACKAGER_COMMIT/release.sh

usage() {
    echo "usage: bash scripts/package.sh <Addon> [--upload]" >&2
    exit 2
}

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
    usage
fi

addon="${1:-}"
mode="${2:-}"

# Reject anything that is not exactly one addon name plus at most --upload.
[ -n "$addon" ] || usage
[ "$mode" = "" ] || [ "$mode" = "--upload" ] || usage
if ! [[ "$addon" =~ ^Mehlo[A-Za-z]+$ ]]; then
    usage
fi

root="$(cd "$(dirname "$0")/.." && pwd)"

if [ ! -f "$root/$addon/$addon.toc" ]; then
    usage
fi

upload=0
if [ "$mode" = "--upload" ]; then
    upload=1
fi

# The packager uses features from bash 4.3; macOS /bin/bash is too old, so use a newer bash.
if [ "${BASH_VERSINFO[0]:-0}" -lt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]:-0}" -lt 3 ]; }; then
    echo "bash 4.3 or newer is required (the packager needs it; macOS /bin/bash is too old)" >&2
    exit 1
fi

for tool in git zip curl; do
    if ! command -v "$tool" > /dev/null 2>&1; then
        echo "missing tool on PATH: $tool" >&2
        exit 1
    fi
done
if [ "$upload" -eq 1 ] && ! command -v jq > /dev/null 2>&1; then
    echo "missing tool on PATH: jq" >&2
    exit 1
fi

# Pick whichever sha256 tool exists on this system.
if command -v shasum > /dev/null 2>&1; then
    sha256_file() { shasum -a 256 "$1"; }
elif command -v sha256sum > /dev/null 2>&1; then
    sha256_file() { sha256sum "$1"; }
else
    echo "missing sha256 tool: shasum or sha256sum" >&2
    exit 1
fi

# Strip spaces and any CR that Windows line endings leave on the version line.
version=""
while IFS= read -r line; do
    line="${line%%$'\r'*}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    if [[ "$line" == "## Version:"* ]]; then
        version="${line##*: }"
        break
    fi
done < "$root/$addon/$addon.toc"

if [ -z "$version" ]; then
    echo "no version found in $addon/$addon.toc" >&2
    exit 1
fi

# The upload guard must fail closed before anything is downloaded or built.
if [ "$upload" -eq 1 ]; then
    if ! [[ "${CF_PROJECT_ID:-}" =~ ^[0-9]+$ ]]; then
        echo "CF_PROJECT_ID must be set to a numeric CurseForge project id" >&2
        exit 1
    fi
    if [ -z "${CF_API_TOKEN:-}" ]; then
        echo "CF_API_TOKEN must be set to a non-empty CurseForge api token" >&2
        exit 1
    fi
    tag="$addon-v$version"
    if [ "$(git -C "$root" tag --points-at HEAD | grep -Fxc -- "$tag")" -ne 1 ]; then
        echo "HEAD must carry exactly the tag $tag to upload" >&2
        exit 1
    fi
    # Upload mode is the only mode that lets the packager rewrite files from CurseForge
    # localization data, so the verified dry-run zip would differ from the uploaded one.
    if git -C "$root" grep -q -F '@localization' -- "$addon"; then
        echo "$addon uses @localization keywords; the packager would then fetch text from CurseForge and ship bytes the dry run never checked" >&2
        exit 1
    fi
fi

# Cache the pinned packager script; verify its hash before and after reuse.
packager_dir="$root/dist/.packager"
packager="$packager_dir/release-$PACKAGER_COMMIT.sh"
if [ ! -f "$packager" ]; then
    mkdir -p "$packager_dir"
    tmp_fetch="$(mktemp)"
    curl -fsSL "$PACKAGER_URL" -o "$tmp_fetch"
    if [ "$(sha256_file "$tmp_fetch" | cut -d' ' -f1)" != "$PACKAGER_SHA256" ]; then
        echo "sha256 mismatch for the downloaded packager" >&2
        rm -f "$tmp_fetch"
        exit 1
    fi
    mv "$tmp_fetch" "$packager"
else
    if [ "$(sha256_file "$packager" | cut -d' ' -f1)" != "$PACKAGER_SHA256" ]; then
        echo "sha256 mismatch for the cached packager" >&2
        rm -f "$packager"
        exit 1
    fi
fi

# The packager needs a real checkout with a .git directory; a worktree only has a .git file.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git clone -q --no-hardlinks "$root" "$tmp/src"
git -C "$tmp/src" checkout -q --detach "$(git -C "$root" rev-parse HEAD)"

bash "$root/scripts/pkgmeta.sh" "$addon" > "$tmp/pkgmeta.yaml"

# -u keeps the packager from rewriting every text file in the zip to Windows line endings, so the shipped bytes match the repo.
packager_args=(
    -m "$tmp/pkgmeta.yaml"
    -t "$tmp/src"
    -r "$tmp/release"
    -n "$addon-$version:$version"
    -u
)
if [ "$upload" -eq 0 ]; then
    # A dry run must never see credentials, so drop them from the environment.
    env -u CF_API_TOKEN -u CF_API_KEY bash "$packager" -d "${packager_args[@]}"
else
    # The token goes through the environment only, never on a command line.
    bash "$packager" -p "$CF_PROJECT_ID" "${packager_args[@]}"
fi

zip_path="$tmp/release/$addon-$version.zip"
if [ ! -s "$zip_path" ]; then
    echo "the packager produced no zip at $addon-$version.zip" >&2
    exit 1
fi

mkdir -p "$root/dist/$addon"
# Keep only the newest build so stale zips cannot pile up.
find "$root/dist/$addon" -name '*.zip' -exec rm -f {} +
cp "$zip_path" "$root/dist/$addon/"

echo "built dist/$addon/$addon-$version.zip"
