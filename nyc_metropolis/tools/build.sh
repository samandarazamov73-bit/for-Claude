#!/usr/bin/env bash
# Rebuilds every generated asset. SKIP="geo landmarks models" leaves out stages whose scripts have not changed. usage: tools/build.sh <work_dir> [godot_binary]   (work_dir/data is filled by fetch_overture.py)
set -euo pipefail
W=$1; G=${2:-godot}; cd "$(dirname "$0")/.."; PY=${PYTHON:-python3}; P=tools/pipeline
run() { case " ${SKIP:-} " in *" $1 "*) ;; *) $PY $P/$1.py "${@:2}";; esac; }
run geo "$W/data" "$W/out"
$PY $P/signs.py "$W/out" assets/textures
run buildings "$W/data" "$W/out" & a=$!; run landmarks "$W/out" & b=$!; run models "$W/out" & c=$!; wait $a; wait $b; wait $c
run maps "$W/out" "$W/data" & a=$!; run life "$W/out" & b=$!; wait $a; wait $b
$PY -c "import sys;from PIL import Image;Image.open(sys.argv[1]).save(sys.argv[2],quality=90)" "$W/out/ground_far.png" assets/textures/ground_far.jpg
$PY tools/pipeline/check.py "$W/out"
$G --headless --path . --script res://bake/bake_city.gd -- "$W/out"
