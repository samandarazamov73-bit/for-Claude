#!/usr/bin/env bash
# Runs the behaviour suites side by side without a window. usage: tests/run.sh [godot_binary]
cd "$(dirname "$0")/.."; G=${1:-godot}; T=$(mktemp -d); bad=0
ALL="walkways city systems streaming people traffic"; for s in $ALL; do timeout 110 "$G" --headless --path . --script res://tests/suite.gd -- "$s" > "$T/$s" 2>&1 & done; wait
for s in $ALL; do grep -E "^(PASS|FAIL|INFO|SUITE|SCRIPT ERROR|ERROR:)|^ +at: .*gd" "$T/$s"; grep -q "^SUITE $s ok" "$T/$s" && ! grep -q "SCRIPT ERROR" "$T/$s" || bad=1; done
rm -r "$T"; [ $bad = 0 ] && echo "ALL SUITES PASSED" || { echo "SOME CHECKS FAILED"; exit 1; }
