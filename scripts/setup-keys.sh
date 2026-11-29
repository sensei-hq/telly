#!/bin/sh
# One-time setup: copy the TMDB key from the repo-root .env into the
# gitignored FreeTV/Config/Local.xcconfig so local builds get a bundled key.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
line="$(grep -E '^TMDB_API_KEY=' "$root/.env" 2>/dev/null | tail -n 1 || true)"
key="$(printf '%s' "$line" | cut -d= -f2- | tr -d " \t\r\n\"'")"
if [ -z "$key" ]; then
    echo "TMDB_API_KEY not found in $root/.env" >&2
    exit 1
fi
mkdir -p "$root/FreeTV/Config"
printf '// Local overrides. DO NOT COMMIT.\nTMDB_API_KEY = %s\n' \
    "$key" > "$root/FreeTV/Config/Local.xcconfig"
echo "Wrote FreeTV/Config/Local.xcconfig"
