#!/bin/sh
# One-time setup: copy API keys from the repo-root .env into the
# gitignored FreeTV/Config/Local.xcconfig so local builds get bundled
# keys. Only TMDB is required; the rest enable extra adapters.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
read_key() {
    grep -E "^$1=" "$root/.env" 2>/dev/null | tail -n 1 \
        | cut -d= -f2- | tr -d " \t\r\n\"'" || true
}
tmdb="$(read_key TMDB_API_KEY)"
if [ -z "$tmdb" ]; then
    echo "TMDB_API_KEY not found in $root/.env" >&2
    exit 1
fi
watchmode="$(read_key WATCHMODE_API_KEY)"
trakt="$(read_key TRAKT_CLIENT_ID)"
mkdir -p "$root/FreeTV/Config"
{
    echo "// Local overrides. DO NOT COMMIT."
    printf 'TMDB_API_KEY = %s\n' "$tmdb"
    printf 'WATCHMODE_API_KEY = %s\n' "$watchmode"
    printf 'TRAKT_CLIENT_ID = %s\n' "$trakt"
} > "$root/FreeTV/Config/Local.xcconfig"
echo "Wrote FreeTV/Config/Local.xcconfig"
