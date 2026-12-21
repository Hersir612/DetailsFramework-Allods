#!/usr/bin/env bash
# Generate the WidgetTextView format files in UTF-16LE-with-BOM (the encoding the
# Allods engine requires for FormatFileRef .txt files). <r name="text"/> is the slot
# the backend fills via SetVal("text", ...).
set -eu
cd "$(dirname "$0")"
emit() { printf '%s' "$2" | iconv -f UTF-8 -t UTF-16LE | { printf '\xff\xfe'; cat; } > "$1"; }
emit DFText.txt '<body alignx="left" aligny="middle" shadow="1" fontsize="13" color="0xffe0e0e0"><r name="text"/></body>'
emit DFBtn.txt  '<body alignx="center" aligny="middle" shadow="1" fontsize="13" color="0xffe8e8e8"><r name="text"/></body>'
echo "generated: DFText.txt DFBtn.txt"
