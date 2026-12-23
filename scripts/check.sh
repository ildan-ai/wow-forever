#!/bin/bash
set -eu

status=0
for file in $(find MehloBags MehloFishing MehloGear MehloMarket MehloQuests MehloSkills MehloThanks tests -name '*.lua' -print | sort); do
    if ! luajit -bl "$file" > /dev/null; then
        echo "compile failed: $file"
        status=1
    fi
done

if [ "$status" -ne 0 ]; then
    exit 1
fi

luajit tests/run.lua

echo "All checks passed"
