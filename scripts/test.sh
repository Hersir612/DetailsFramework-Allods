#!/usr/bin/env bash
# Headless test suite (no engine). Runs every tests/test_*.lua under LuaJIT.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root" || exit 2
fail=0
for t in tests/test_*.lua; do
	[ -e "$t" ] || continue
	echo "=== $t ==="
	if ! luajit "$t"; then fail=1; fi
done
exit "$fail"
