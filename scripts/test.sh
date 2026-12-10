#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
PYTHON="$(command -v python3 || command -v python || true)"
if [ -z "$PYTHON" ]; then
	echo "test.sh: python3 not found" >&2
	exit 1
fi
"$PYTHON" tests/verify_repo.py
