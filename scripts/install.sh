#!/usr/bin/env bash
set -euo pipefail

REPO_URL="https://github.com/TimEvci/redline.git"

command -v bun >/dev/null || { echo "bun is missing. Install it from https://bun.sh" >&2; exit 1; }

here="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || true)"
if [ -n "$here" ] && [ -f "$here/../package.json" ] && grep -q '"name": "redline"' "$here/../package.json"; then
  cd "$here/.."
elif [ -d redline/.git ]; then
  cd redline
  git pull --ff-only
else
  git clone "$REPO_URL"
  cd redline
fi

bun install
bun link
export PATH="$HOME/.bun/bin:$PATH"
redline setup "$@"
