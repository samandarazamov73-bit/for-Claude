#!/bin/bash
# Сборка приложения для Mac с Apple Silicon: build_mac.sh GODOT КУДА.zip
# Нужны шаблоны экспорта той же версии Godot; их macos.zip предварительно обработать thin_macos_template.py.
# Проект копируется, в копии включается плагин mac_export: он оставляет в пакете только текстуры для ARM.
set -e
GODOT=$1; OUT=$(realpath -m "$2"); SRC=$(cd "$(dirname "$0")/.." && pwd); TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
tar -C "$SRC" --exclude=./.godot --exclude=./build -cf - . | tar -C "$TMP" -xf -
mkdir -p "$TMP/addons/mac_export"; cp "$SRC/tools/mac_export/plugin.cfg" "$TMP/addons/mac_export/"; cp "$SRC/tools/mac_export/plugin.gd.txt" "$TMP/addons/mac_export/plugin.gd"
printf '\n[editor_plugins]\n\nenabled=PackedStringArray("res://addons/mac_export/plugin.cfg")\n' >> "$TMP/project.godot"
"$GODOT" --headless --path "$TMP" --import
mkdir -p "$(dirname "$OUT")"; rm -f "$OUT"
"$GODOT" --headless --path "$TMP" --export-release macOS "$OUT"
ls -l "$OUT"
