#!/bin/bash
set -eu

# Addons live in the repo root, which is the parent of this script's directory.
root="$(cd "$(dirname "$0")/.." && pwd)"

fail() {
    echo "FAIL $1: $2" >&2
}

usage() {
    echo "usage: bash scripts/check-packages.sh [--verify <Addon> <zip>]" >&2
    exit 2
}

# Prints one "FAIL <addon>: <reason>" line per violated rule; returns non-zero if any rule was violated.
verify_zip() {
    local addon="$1"
    local zip="$2"
    local tmp_all tmp_entries tmp_bad tmp_expected tmp_actual
    tmp_all="$(mktemp)"
    tmp_entries="$(mktemp)"
    tmp_bad="$(mktemp)"
    tmp_expected="$(mktemp)"
    tmp_actual="$(mktemp)"

    local status=0

    if ! unzip -Z1 "$zip" > "$tmp_all"; then
        fail "$addon" "cannot list zip contents: $zip"
        rm -f "$tmp_all" "$tmp_entries" "$tmp_bad" "$tmp_expected" "$tmp_actual"
        return 1
    fi

    # Directory entries end in a slash and are not files, so drop them before any comparison.
    grep -v '/$' "$tmp_all" > "$tmp_entries" || true

    # Rule 1: exactly one top-level folder, named for the addon.
    if grep -qv "^$addon/" "$tmp_entries"; then
        fail "$addon" "entry outside $addon/: $(grep -v "^$addon/" "$tmp_entries" | head -1)"
        status=1
    fi

    # Rule 2: the toc must ship, or the addon will not load.
    if ! grep -q "^$addon/$addon\.toc\$" "$tmp_entries"; then
        fail "$addon" "missing file: $addon/$addon.toc"
        status=1
    fi

    # Rule 3: the shipped license must byte-match the repo root one.
    if grep -q "^$addon/LICENSE\$" "$tmp_entries"; then
        if ! unzip -p "$zip" "$addon/LICENSE" | cmp -s - "$root/LICENSE"; then
            fail "$addon" "LICENSE differs from repo root LICENSE"
            status=1
        fi
    else
        fail "$addon" "missing file: $addon/LICENSE"
        status=1
    fi

    # Rule 4: the shipped changelog must byte-match the tracked one.
    if grep -q "^$addon/CHANGELOG\.md\$" "$tmp_entries"; then
        if ! git -C "$root" ls-files --error-unmatch -- "$addon/CHANGELOG.md" > /dev/null 2>&1; then
            fail "$addon" "$addon/CHANGELOG.md is not tracked in git"
            status=1
        elif ! unzip -p "$zip" "$addon/CHANGELOG.md" | cmp -s - "$root/$addon/CHANGELOG.md"; then
            fail "$addon" "CHANGELOG.md differs from tracked $addon/CHANGELOG.md"
            status=1
        fi
    else
        fail "$addon" "missing file: $addon/CHANGELOG.md"
        status=1
    fi

    # Rule 5: the zip must hold exactly the tracked files plus LICENSE, nothing more and nothing less.
    git -C "$root" ls-files -- "$addon" > "$tmp_expected"
    if [ ! -s "$tmp_expected" ]; then
        fail "$addon" "no tracked files under $addon/"
        status=1
    fi
    printf '%s\n' "$addon/LICENSE" >> "$tmp_expected"
    sort -o "$tmp_expected" "$tmp_expected"
    sort -o "$tmp_actual" "$tmp_entries"
    # comm -23 yields entries the zip has that tracking does not; comm -13 the reverse.
    extras="$(comm -23 "$tmp_actual" "$tmp_expected")"
    missing="$(comm -13 "$tmp_actual" "$tmp_expected")"
    if [ -n "$extras" ]; then
        while IFS= read -r entry; do
            fail "$addon" "unexpected file: $entry"
        done <<< "$extras"
        status=1
    fi
    if [ -n "$missing" ]; then
        while IFS= read -r entry; do
            fail "$addon" "missing file: $entry"
        done <<< "$missing"
        status=1
    fi

    # Rule 5.5: the packager can rewrite line endings, so shipped bytes must be proven equal to HEAD, not assumed.
    while IFS= read -r entry; do
        [ "$entry" = "$addon/LICENSE" ] && continue
        if ! git -C "$root" ls-files --error-unmatch -- "$entry" > /dev/null 2>&1; then
            continue
        fi
        if ! unzip -p "$zip" "$entry" | cmp -s - <(git -C "$root" show "HEAD:$entry"); then
            fail "$addon" "bytes differ from HEAD: $entry"
            status=1
        fi
    done < "$tmp_entries"

    # Rule 6: rule 5 already rules these out, but name excluded paths explicitly so the failure is clear.
    grep -E '(^|/)(tests|scripts|\.github)(/|$)' "$tmp_entries" > "$tmp_bad" || true
    if [ -s "$tmp_bad" ]; then
        while IFS= read -r entry; do
            fail "$addon" "excluded path in package: $entry"
        done < "$tmp_bad"
        status=1
    fi
    if grep -E '^Mehlo[^/]+/' "$tmp_entries" | grep -qv "^$addon/"; then
        fail "$addon" "package contains files of another Mehlo* addon"
        status=1
    fi

    local count
    # Count only real files, never directory entries.
    count="$(wc -l < "$tmp_entries")"
    count="$(printf '%s' "$count" | tr -d '[:space:]')"
    rm -f "$tmp_all" "$tmp_entries" "$tmp_bad" "$tmp_expected" "$tmp_actual"

    if [ "$status" -eq 0 ]; then
        echo "OK $addon: $count files"
        return 0
    fi
    return 1
}

mode="${1:-}"

if [ "$mode" = "--verify" ]; then
    if [ "$#" -ne 3 ]; then
        usage
    fi
    verify_zip "$2" "$3"
    exit $?
fi

if [ -n "$mode" ]; then
    usage
fi

# List the root instead of globbing so an empty result is unambiguous and the order is sorted.
addons=()
while IFS= read -r name; do
    addons+=("$name")
done < <(find "$root" -maxdepth 1 -type d -name 'Mehlo*' -exec basename {} \; | sort)

if [ "${#addons[@]}" -eq 0 ]; then
    echo "FAIL: no addons found in $root" >&2
    exit 1
fi

status=0
for addon in "${addons[@]}"; do
    # Building needs package.sh, which may download the pinned packager on first use.
    if ! bash "$root/scripts/package.sh" "$addon"; then
        fail "$addon" "package.sh failed"
        status=1
        continue
    fi
    # package.sh keeps only the newest zip in dist/<addon>, so pick it up from there.
    zip_path=""
    while IFS= read -r candidate; do
        zip_path="$candidate"
    done < <(find "$root/dist/$addon" -maxdepth 1 -name '*.zip' | sort)
    if [ -z "$zip_path" ]; then
        fail "$addon" "package.sh produced no zip"
        status=1
        continue
    fi
    # Keep verifying the remaining addons even after a failure here.
    if ! verify_zip "$addon" "$zip_path"; then
        status=1
    fi
done

if [ "$status" -ne 0 ]; then
    exit 1
fi

echo "All packages verified"
