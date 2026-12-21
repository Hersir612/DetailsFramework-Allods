# DetailsFramework-Allods

Port of [Details-Framework](https://github.com/Tercioo/Details-Framework) (DF) — the
WoW UI widget toolkit — to **Allods Online**, distributed as a **vendored** LibStub
library (`DetailsFramework-Allods`), in the model of `LibAce-Allods` / `AceGUI-Allods`.

Primary consumer: [`ModernDamageMeter`](https://github.com/Hersir612/ModernDamageMeter) (port of Details! Damage
Meter). Reusable by the wider ecosystem (`ModernUI`, etc.).

## Components

- ✅ **Keystone — anchor resolver** (`anchor.lua`): the pure-Lua engine that replaces
  Blizzard's C-side `SetPoint` resolution with absolute-coordinate translation onto
  Allods' `SetPlacementPlain`. Validated headless (`tests/test_anchor.lua`, 34/34) —
  this is **stena №1** (1127 `:SetPoint` calls in DF), the single biggest porting risk.
- ✅ **CreateFrame shim + deferred-materialisation backend** (`backend_allods.lua`):
  wrapper buffering → materialise on Show/Open → placement from the resolver →
  `SetPlacementPlain`, text slots, reaction routing (click / right-click reactions forward
  their params — `kbFlags` etc. — to the callback as a trailing arg). The single per-addon
  frame handler drives `OnUpdate` to **only the widgets that subscribe one** (a weak-keyed
  set maintained by the `SetScript` hook, not a per-frame scan of every widget) and is
  **owned only while that set is non-empty** — with no subscriber the subscription is handed
  back via `common.UnRegisterFrameHandler`, because an unconditional handler that overruns
  its budget (3 ms per the docs, 5 ms enforced by the live client) a hundred times gets the addon's frame subscription blocked until the
  client restarts. `SetText` / `SetBackgroundColor` / `SetTexture` / `SetPlacementPlain` /
  `Show` / `Hide` all skip redundant engine writes; **nothing may write placement or
  visibility except through the wrapper**, or the skip-guards desync. Validated headless
  (`tests/test_backend.lua`, 48/48) against a widget mock.
- ✅ **ScrollBox on native `WidgetScrollableContainer`** (`scrollbox.lua` + backend scroll
  primitives): `DF:CreateScrollBox` / `SetData` / `PushRow` / `EnsureVisible` / `SetScrollOffset`.
  Validated headless (`tests/test_scrollbox.lua`, 15/15). In-game container template pending — see DESIGN.
- ✅ **Tier-1 widgets** (`widgets.lua`): `DF:CreateLabel` / `CreateLabelR` (right-aligned) /
  `CreateButton` (callback) / `CreatePanel` / `CreateBar` (the meter-row primitive — fill
  width tracks the value; v7: `SetMinMaxAndValue(mn, mx, v, own)` / `SetSplit(own)` show the
  first `own` units in the bar's colour over the rest dimmed, an overlay born on the first
  split) / `CreatePicture` (icon: `frameType "picture"` = `DFIcon`, the
  texture is swapped in at runtime via `SetTexture`/`SetBackgroundTexture`).
- **Tier-1 input widgets** (`widgets.lua` + compose-inner in the backend): `DF:CreateSlider`
  (native WidgetDiscreteSlider cloned INTO a holder panel; value<->pos maps in Lua, the bar
  re-clones on width change — the thumb hit-map bakes at clone width) / `CreateTextEntry`
  (native WidgetEditLine, colour-layer cursors/selection; OnEnterPressed/OnTextChanged) /
  `CreateSwitch` and `CreateDropdown` (composites on the proven button template — no new
  XDB). Headless 31 checks; on-screen validation pending the DFProbe run.
  Validated headless (`tests/test_widgets.lua`, 16/16). More (Slider/Dropdown/TextEntry/
  Switch/Image/Tab) need new XDB templates — next, alongside the probe iteration.
- ✅ **In-game probe `DFProbe`** assembled (panel + labels + button + a demo Bar via the
  resolver/backend); awaits a hardware run — the only place rendering/input is validated.

See [`docs/DESIGN.md`](docs/DESIGN.md). Build: `scripts/check.sh` (LuaJIT parse),
`scripts/lint.sh` (luacheck), `scripts/test.sh` (headless).

## Installing with Allods Addon Studio

Add `https://github.com/Hersir612/DetailsFramework-Allods` at `v0.1.1` in Dependencies.
The six modules work on their own. When using LibAce-Allods, load its LibStub first.
For a root-level form, add this child for the basic panel, button, label and input templates.

```xml
<Item href="Packages/Hersir612/DetailsFramework-Allods/probe/DFProbe/Widgets/DF/DFHost.(WidgetPanel).xdb" />
```

Prefix the path with `../` for a form in Widgets. Set the host and register reactions
as in [DFProbe](probe/DFProbe/Scripts/Probe.lua). For right-aligned labels, icons and static
scroll containers supply the additional templates used by [ModernDamageMeter](https://github.com/Hersir612/ModernDamageMeter/tree/main/Widgets/DF).
No probe scripts are installed. Run `bash probe/DFProbe/Widgets/DF/gen-formats.sh` after format
changes, stage the files and run `python3 scripts/forge.py`. Verify with `python3 scripts/forge.py --check`.

## License

This Allods Online port is licensed under the [GNU LGPL 2.1](LICENSE).
Based on [Details-Framework](https://github.com/Tercioo/Details-Framework) by Terciob.

## ForgePackage

In Addon mode, run `require Hersir612/DetailsFramework-Allods`. Use one copy of each library per addon.
