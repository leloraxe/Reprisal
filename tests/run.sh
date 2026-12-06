#!/bin/sh
# Syntax check and every Lua test under both interpreters (lua5.4 and lua, the second is 5.5), one command at a time.
# Usage: tests/run.sh [mod dir]   (default: the folder above tests/).
# REPRISAL_TEST_TMP: scratch folder for the copies the mock boots from (default: a new mktemp folder, removed at the end).
HERE=$(cd "$(dirname "$0")" && pwd)
export REPRISAL_MOD=$(cd "${1:-$HERE/..}" && pwd)
OWN_TMP=
if [ -z "$REPRISAL_TEST_TMP" ]; then REPRISAL_TEST_TMP=$(mktemp -d); OWN_TMP=1; fi
export REPRISAL_TEST_TMP
STATUS=0
for LUAC in luac5.4 luac; do
  N=0
  for F in "$REPRISAL_MOD"/Scripts/*.lua "$REPRISAL_MOD"/src/*.lua "$REPRISAL_MOD"/config.lua "$REPRISAL_MOD"/loot.lua "$HERE"/*.lua "$HERE"/fixtures/*.lua; do
    N=$((N + 1))
    nice -n 19 "$LUAC" -p "$F" || { echo "SYNTAX FAIL $LUAC $F"; STATUS=1; }
  done
  echo "$LUAC -p: $N files checked"
done
for LUA in lua5.4 lua; do
  for T in test_rules test_flow test_fight test_source; do
    OUT=$(nice -n 19 "$LUA" "$HERE/$T.lua" 2>&1); RC=$?
    echo "[$LUA] $OUT"
    [ $RC -eq 0 ] || STATUS=1
  done
done
[ -n "$OWN_TMP" ] && rm -rf "$REPRISAL_TEST_TMP"
exit $STATUS
