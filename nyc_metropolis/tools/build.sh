#!/usr/bin/env bash
# Rebuilds every generated asset. usage: tools/build.sh <work_dir> [godot_binary]   (work_dir/data is filled by fetch_overture.py)
set -euo pipefail
W=$1; G=${2:-godot}; cd "$(dirname "$0")/.."; PY=${PYTHON:-python3}; P=tools/pipeline
$PY $P/geo.py "$W/data" "$W/out"
$PY $P/buildings.py "$W/data" "$W/out" & a=$!; $PY $P/landmarks.py "$W/out" & b=$!; $PY $P/models.py "$W/out" & c=$!; wait $a; wait $b; wait $c
$PY $P/maps.py "$W/out" & a=$!; $PY $P/life.py "$W/out" & b=$!; wait $a; wait $b
$PY -c "import sys;from PIL import Image;Image.open(sys.argv[1]).save(sys.argv[2],quality=90)" "$W/out/ground_far.png" assets/textures/ground_far.jpg
$G --headless --path . --script res://bake/bake_city.gd -- "$W/out"
