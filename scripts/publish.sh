#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

. "$SCRIPT_DIR/load-env.sh"
. "$SCRIPT_DIR/output-style.sh"
load_project_env "$REPO_ROOT"

exec perl "$SCRIPT_DIR/publish.pl" "$@"
