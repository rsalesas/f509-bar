#!/bin/bash
# Runs all tests against two fake routers with different certificates.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d); pids=()
trap 'kill "${pids[@]}" 2>/dev/null || true; rm -rf "$tmp"' EXIT
for p in 18443 18444; do
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "$tmp/$p.key" -out "$tmp/$p.crt" -days 30 -subj "/CN=tplinkmifi.net" 2>/dev/null
  python3 tools/mock_router.py "$tmp/$p.crt" "$tmp/$p.key" $p >"$tmp/$p.log" 2>&1 & pids+=($!)
done
sleep 1
status=0; F509_MOCK=1 swift test "$@" || status=$?
if grep -h UNEXPECTED "$tmp"/*.log; then echo "The app sent something it should not"; status=1; fi
exit $status
