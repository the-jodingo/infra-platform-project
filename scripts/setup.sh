#!/usr/bin/env bash
# Creates a virtualenv with the test and lint tools. The service itself needs none.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -d .venv ]; then
  python3 -m venv .venv
  echo "Created .venv"
fi
.venv/bin/pip install --quiet --upgrade pip
.venv/bin/pip install --quiet -r requirements-dev.txt
echo "Ready. Run: make run   (or make test)"
