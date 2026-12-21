#!/usr/bin/env bash
# The Allods-Lua gate: tools/allods-lua is vendored from allods-lua-guidelines
# (tools/allods-lua/VENDOR.txt), the rules are tools/allods-lua/docs/conventions.md.
exec "$(dirname "$0")/../tools/allods-lua/lint.sh" "$@"
