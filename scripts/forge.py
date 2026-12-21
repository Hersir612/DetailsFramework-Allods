"""Generate the Forge library manifest from the probe's load order."""
import argparse
import json
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
NAME = "DetailsFramework-Allods"
PRIORITY = 59


def manifest():
    probe = ROOT / "probe/DFProbe"
    prefix = "Scripts/Libs/" + NAME + "/"
    items = ET.parse(probe / "AddonDesc.(UIAddon).xdb").findall("ScriptFileRefs/Item")
    refs = [item.attrib["href"].removeprefix(prefix) for item in items
            if item.attrib["href"].startswith(prefix)]
    files = sorted(path.name for path in ROOT.glob("*.lua"))
    files.extend(sorted(str(p.relative_to(ROOT)) for p in (probe / "Widgets/DF").iterdir()
                        if p.suffix in {".xdb", ".txt", ".bin"}))
    files.append("LICENSE")
    if len(refs) != 6 or set(refs) != {p for p in files if p.endswith(".lua")}:
        raise ValueError("Check probe script order and library files")
    for path in files:
        if not (ROOT / path).is_file():
            raise FileNotFoundError(path)
    return {
        "version": "v2", "type": "Library", "name": NAME,
        "execute": {"unpack": files},
        "ScriptFileRefs": {name: PRIORITY - i for i, name in enumerate(refs)},
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    output = ROOT / "forge.json"
    data = json.dumps(manifest(), ensure_ascii=False, indent=4) + "\n"
    if args.check:
        if output.read_text(encoding="utf-8") != data:
            raise SystemExit("Run python3 scripts/forge.py to update forge.json")
    else:
        output.write_text(data, encoding="utf-8")
