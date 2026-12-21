# DFProbe — in-game probe for DetailsFramework-Allods (Phase 0)

The one piece that can't be validated headless: that the materialised widgets actually
**render where the SetPoint resolver says** and that **click/hover reactions route** on
hardware. Everything else (resolver, backend, data-ingest) is already proven offline.

## What it does

On `EVENT_AVATAR_CREATED`, finds `DFHost` on `mainForm`, then via the library:
`DF:CreateFrame` → buffer points/size/text → `Backend:Open`/`Show` → materialise
(`CreateChildByDesc`) → placement from `Anchor.ResolveLocal` → `SetPlacementPlain`.
Builds a dark panel (top-centre) with a title, a status line (anchored to the title's
bottom — a cross-frame anchor), and a **Click me** button (anchored to the status' bottom).
Clicking updates the status text and logs to the *Дополнения* chat; hovering updates it too.

**Pass criteria on hardware:** the three rows stack correctly (proves the anchor resolver
+ y-flip + parent-relative placement) and clicking changes the status (proves reaction
routing through the backend).

## Build & install

```sh
bash build.sh                       # vendors the lib Lua + generates UTF-16LE formats
cp -r .  "<Allods>/data/Mods/Addons/DFProbe"
```
Enable **DFProbe** in the Дополнения menu. After editing source, re-run `build.sh`,
re-copy, and press **Перезагрузить** (Allods has no `/reload`).

## The host contract

The backend resolves widget templates by name from the host form
(`Backend.TEMPLATES`/`SLOTS`). A consumer must provide a host panel (`DFHost`) carrying one
hidden child per frame type: `DFPanel` (panel), `DFButton` (button, with a `Caption` text
child), `DFLabel` (label, text on itself). Reaction strings `df_click` / `df_hover` must
match `Backend:RegisterReactions`. `DFProbe/Widgets/DF/` is the reference set.

## If it doesn't render

- **Nothing appears:** check `mods.txt` for the `[DFProbe]` lines (it logs build success /
  the specific failure). If "DFHost not found", the form didn't load — verify the
  `Widgets/` copy and `AddonDesc` `<Form>`.
- **Panel invisible but logs OK:** the `EmptyScalingLayer` BackLayer path
  (`/Mods/SampleCommon/...`) may differ on your client — swap it in the `DF*` templates.
- **Text missing:** the `DFText.txt`/`DFBtn.txt` must be UTF-16LE+BOM — re-run `gen-formats.sh`.
- **Button not clickable:** confirm `SetBackgroundColor` ran (it makes the BackLayer pickable)
  and the `df_click` reaction string matches.
