#!/bin/bash
set -eu

cd "$(dirname "$0")/.."

python3 -m py_compile tools/support_bot/*.py

python3 -m unittest discover -s tools/support_bot

python3 -m py_compile .github/scripts/*.py

python3 -m unittest discover -s .github/scripts -p 'test_*.py'

find tools/support_bot .github/scripts -name __pycache__ -type d -prune -exec rm -r {} +

echo "All bot checks passed"
