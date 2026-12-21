#!/usr/bin/env bash
# Assemble DFProbe for the game: vendor the library Lua into Scripts/Libs and generate
# the UTF-16LE format files. Then copy this DFProbe folder into
#   <Allods>/data/Mods/Addons/
# and enable it from the Дополнения menu (press "Перезагрузить" after edits — Allods has
# no /reload).
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
lib="$(cd "$here/../.." && pwd)"          # probe/DFProbe -> probe -> DetailsFramework-Allods
dst="$here/Scripts/Libs/DetailsFramework-Allods"

mkdir -p "$dst"
for f in fw.lua anchor.lua mixins.lua backend_allods.lua scrollbox.lua widgets.lua; do
	cp "$lib/$f" "$dst/$f"
done

bash "$here/Widgets/DF/gen-formats.sh"

echo "DFProbe assembled:"
echo "  vendored lib  -> $dst"
echo "  formats       -> $here/Widgets/DF/{DFText,DFBtn}.txt"
echo "Copy '$here' into <Allods>/data/Mods/Addons/ and enable DFProbe."
