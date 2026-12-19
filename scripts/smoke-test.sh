#!/usr/bin/env bash
# Launches an app bundle's executable and fails if it exits (crash or otherwise) within the given seconds.
# Usage: scripts/smoke-test.sh build/Montss.app [seconds]
set -euo pipefail

app="$1"
seconds="${2:-15}"
name="$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$app/Contents/Info.plist")"
log="$(mktemp)"

"$app/Contents/MacOS/$name" >"$log" 2>&1 &
pid=$!
for _ in $(seq 1 "$seconds"); do
    if ! kill -0 "$pid" 2>/dev/null; then
        status=0
        wait "$pid" || status=$?
        echo "error: $name exited within $seconds s (status $status). Output:" >&2
        cat "$log" >&2
        exit 1
    fi
    sleep 1
done
kill "$pid"
wait "$pid" 2>/dev/null || true
echo "$name stayed up for $seconds s"
