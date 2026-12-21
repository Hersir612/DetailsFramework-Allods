# DetailsFramework-Allods — Design

Port of [Details-Framework](https://github.com/Tercioo/Details-Framework) (DF) to
Allods Online. DF is a WoW UI widget toolkit (~63K lines) that **4587** call sites in
Details! depend on; porting it is the prerequisite for `ModernDamageMeter`. Read
alongside `ModernDamageMeter/docs/PORTING_PLAN.md` and `LibAce-Allods/docs/ACEGUI_FEASIBILITY.md`
(the proven precedent this port mirrors).

## The three walls (why a 1:1 port is impossible)

| DF relies on | Volume in DF | Allods reality |
|---|---|---|
| Sibling-relative anchoring `:SetPoint(...)` | **1127** | only absolute `SetPlacementPlain` (parent-relative, y-down) |
| Frame/script model `CreateFrame`/`SetScript` | 293 / 471 | one `RegisterFrameHandler` + `RegisterReactionHandler` |
| Synchronous text measurement `GetStringWidth` | 27 (+274 `GetWidth/Height`) | `GetTextRect` valid only a frame later |

DF already centralises frame ops through mixins (`SetPointMixin`/`FrameMixin`/
`ScriptHookMixin`) and `DF:CheckPoints` — so we reimplement a handful of mixin tables +
a `CreateFrame` shim, not 1127 call sites.

## Architecture (three-file split, mirrors AceGUI-Allods)

```
fw.lua            floor: LibStub reg, DF:Mixin/Dispatch, DF:CheckPoints (arg normaliser).  [pure Lua, headless]
anchor.lua        the keystone: anchor-graph -> absolute rect -> parent-relative placement. [pure Lua, headless]
mixins.lua        SetPointMixin/FrameMixin/ScriptHookMixin built on anchor.lua.             [pure Lua, headless]
backend_allods.lua  CreateFrame shim + deferred materialisation + SetPlacementPlain writer
                    + reaction routing. The ONLY in-game / on-hardware file.                [planned]
```

The engine + mixins are pure Lua and fully headless-tested; only the backend touches
the live widget API (same split that let AceGUI-Allods validate offline then on hardware).

## The keystone: `anchor.lua` (DONE, validated headless)

Blizzard's C engine resolves a frame's `SetPoint` graph into an absolute rect every
frame. Allods has no such thing. `anchor.lua` does that job in Lua:

- **State.** `SetPoint` stores `{point, relativeTo, relativePoint, x, y}` keyed by the
  frame's own anchor name (so a repeated point replaces; distinct points stack). Lives on
  the wrapper as `_df_points`; size as `_df_w/_df_h`.
- **Resolve.** `ResolveRect(frame)` walks the points, recursively resolving each
  `relativeTo` (memoised per pass, cycle-guarded), turns each into an absolute target,
  and solves per axis: 1 constraint + declared size → position; ≥2 distinct-fraction
  constraints → position **and** size (this is how `SetAllPoints`/2-point frames get
  their size). The root host carries a fixed `_df_rect` (the screen).
- **Coordinate flip.** Work is done in **y-down** (Allods native); every incoming WoW
  y-offset is negated (`ty = ... - p.y`). Proven both directions in the test.
- **Write.** `ResolveLocal(frame)` returns `{posX,posY,highPosX,highPosY,sizeX,sizeY}`
  **relative to the frame's real Allods parent** (absolute child minus absolute parent) —
  so sibling/cross-frame anchors still produce correct parent-relative coords for
  `SetPlacementPlain`.

Validated by `tests/test_anchor.lua` (34/34): 1-point+size, y-flip both ways, sibling
anchor through absolute space, `SetAllPoints` sizing, center, parent-relative conversion.

## Backend (`backend_allods.lua`, DONE, validated headless) — deferred materialisation

Allods cannot reparent after creation, but DF acquires a frame before its parent is
known. So (per AceGUI-Allods): `DF:CreateFrame` returns a lightweight wrapper buffering
points/size/text/scripts; the real XDB widget is created (`parent:CreateChildByDesc(tplDesc)`)
on first `Show()` under a materialised parent (or `Backend:Open()` for a top-level under
the host), then buffered state is flushed — placement from **`Anchor.ResolveLocal`** →
`SetPlacementPlain`, text slots via a `SLOTS` map, `SetBackgroundColor` for pickability —
and shown children cascade-materialise. Reactions route via a weak `realToWrapper` map →
named global handlers (`DFBackend_OnClick`…) → the wrapper's stored `OnClick`/`OnEnter`
script; one `RegisterFrameHandler` drives every `OnUpdate`. One hidden XDB template per
widget type lives under a host `WidgetPanel` (`PickChildrenOnly=true`).

Validated by `tests/test_backend.lua` (23/23) against a widget mock (`tests/widget_mock.lua`):
deferred materialise, resolver-driven placement (incl. the y-flip + sibling-anchor numbers
flowing into `SetPlacementPlain`), parent-relative child placement, text→Caption slot,
reaction routing, single-tick `OnUpdate`, background colour, and live re-placement on
`SetPoint`. Only actual pixels/input need the client — that is the in-game probe (`DFProbe`).

## ScrollBox (`scrollbox.lua` + backend scroll primitives, DONE, validated headless)

DF's ScrollBox maps onto the engine-native `WidgetScrollableContainer` — the same widget
UniverseMeter scrolls its meter rows with (`PushBack` / `At` / `GetElementCount` /
`RemoveItems` / `SetContainerOffset` / `ForceReposition` / `EnsureVisible`). The backend
adds a **free-widget materialise** (`CreateWidgetByDesc` — cloning a row straight into the
container loses the engine's arrangement) plus scroll primitives on the wrapper
(`PushRow` / `ClearRows` / `GetRowCount` / `EnsureVisible` / `SetScrollOffset`).
`DF:CreateScrollBox` sits on top: `SetData(data)` builds one materialised row per item,
fills it via a `fill(row,item,i)` callback, and PushBacks it; `Clear`/`Refresh`/`GetRow`/
`EnsureVisibleRow`. For the bounded lists a meter shows (≤~40 actors, an actor's spells) we
push one widget per row — no offset virtualisation; DF's offset/refresh-func virtualisation
(for huge lists) can be layered on later.

Validated by `tests/test_scrollbox.lua`: rows materialise as free widgets, reparent
into the container on PushBack, fill their Caption, a scrolled row routes its click, and
Clear goes through RemoveItems + destroy.

**Row lifetime (v2).** A row the scrollbox destroys is let go of in full: `Backend:Destroy`
calls `Backend:Forget`, which drops the wrapper (and its subtree, which the engine destroyed
with it) from `realToWrapper`, from the `materialised` set and from the per-frame subscriber
set, clears the engine-state guards, and unlinks it from its parent's children list. Without
that, `realToWrapper`'s weak keys never collected (the wrapper holds its own key through
`_df_real`) and every rebuilt row lived on in `materialised` — a consumer that rebuilds its
rows on every resize step kept every row it ever had. `sb:Clear()` destroys the WHOLE pool,
the hidden tail of a shrunken list included. `Backend:MaterialisedCount()` is the gauge: a
redraw or a resize leaves it where it found it (`tests/test_scrollbox.lua`, the meter-shaped
list).

**A size that moves several times a second (v6).** `SetSize` re-resolves the frame's whole
anchor chain — itself, its parent, the parent's parent — before it writes. For a widget that
hangs by its TOP-LEFT corner that work arrives at the corner it already had: the position does
not depend on the size. `BackendMixin.SetPlacedSize(w, h)` writes only the size, reusing the
placement the engine was last told (`_df_placed`), and asks the engine nothing. A status bar's
fill takes it: in the AOUIEditor emulator's profile of a raid pull (ModernDamageMeter,
`tests/emu`) the resolve behind the fills was 44 % of everything the meter did, and a redraw
went from 14 202 to 9 192 ticks. Not for a widget anchored by another corner or by its
centre — there the position moves with the size — and not for a pushed row or a dragged
panel, whose position is not the anchor graph's (`SetRealSize`, below).

**Resize in place (v3b).** A pushed row is ARRANGED by the container, so it must never be
`SetSize`/`SetPoint`'d while pushed: it takes `row:SetRealWidth(w)` (a read-modify-write of
the engine's own placement — `BackendMixin.SetRealSize/SetRealWidth`, which also serve a
panel the player drags, whose position lives in the engine and not in the anchor graph). A
composite row's parts are anchored off the row and are the consumer's to restretch:
`sb:SetRowWidth(w, resizeRow)` runs `resizeRow(row, w)` over the WHOLE pool, hidden tail
included, and remembers the width for rows built later; `sb:SetViewportHeight(h)` only
re-tests the scrollbar's overflow. A resize drag thus costs a few writes per row instead of
`Clear()` + a rebuild of every row on every mouse move.

In-game wiring (the part needing the client): a real `WidgetScrollableContainer` template
(`DFScroll`) with a `GlideScrollBar` subtree + border — reuse UniverseMeter's proven
`Widgets/.../ScrollableContainer.(WidgetPanel).xdb` + `GlideScrollBar/` assets, supplied via
a `<widgetGroups>` resource (cloning an interactive scroll widget from a host-child snapshot
loses the scrollbar wiring — the AceGUI-Allods lesson). Pairs with the DFProbe hardware run.

## Tier-1 widgets (`widgets.lua`, DONE, validated headless)

DF widget constructors on the backend, faithful to DF's public signatures so Details!'s
`frames/` port maps cleanly. Label / Button / Panel reuse the host's panel/button/label
templates; **Bar** (the meter-row primitive) is a background panel + a fill panel whose width
tracks the value — no new XDB:

- `DF:CreateLabel(parent, text, name)` — text via the label slot; `GetText`.
- `DF:CreateButton(parent, callback, w, h, text, p1, p2)` — `callback(self, mouseButton, p1, p2)`
  routed through the backend's reaction handler; `SetClickFunction` rebinds.
- `DF:CreatePanel(parent, w, h, name)`.
- `DF:CreateBar(parent, name, w, h)` — `SetMinMaxValues`/`SetValue` clamp to [min,max] and size
  the fill panel to `pct * width`; `SetStatusBarColor` / `GetFill` / `GetPercent`.

**The split bar (v7).** A meter sometimes has to show one bar as two segments — a player's own
damage and the part a support's buff added to it, or a support's own damage and what its buff
gave the others. `bar:SetMinMaxAndValue(mn, mx, v, own)` (or `bar:SetSplit(own)`) draws the
value's first `own` units in the bar's colour and the rest of the fill in the same colour at half
the light. The second segment is not a second fill beside the first: it is an **overlay** panel
over the fill's left end, so both layers hang by the bar's top-left corner and a refill writes
sizes only (`SetPlacedSize`, no anchor resolved). The overlay is born on the FIRST split of a bar
— a bar never split costs exactly what it cost before — and is hidden, not destroyed, when the
split goes. Both layers are DFPanel clones (template priority 4), and of two siblings the higher
priority draws on top, so at that first split the fill steps down to 3 (`BackendMixin.SetPriority`,
buffered like the colour so a re-materialise re-applies it): over the bar's own track, under the
overlay, under the row's labels at 5. `GetOverlay()` (nil until the first split), `GetOwnPercent()`,
`GetSplit()`. The fourth argument of `SetMinMaxAndValue` exists so a pooled row refilled with
another entry sizes the overlay once, to the new entry's share, not first to the old one's.

Validated by `tests/test_widgets.lua` (16/16): label text, button callback + param passthrough
+ rebind, panel size, and the Bar value→fill-width math (incl. clamping). DFProbe now also
shows a demo Bar at 62%.

Remaining Tier-1 (next): Slider (`WidgetDiscreteSlider`), Dropdown (floating popup), TextEntry
(`WidgetEditLine`), Switch/CheckBox, Image (texture), TabContainer — these need new XDB
templates (and the widget-group treatment for the interactive ones), so they pair with the
in-game probe iteration.

## Allods rules carried over (from the ecosystem gotchas)

- Anchor/resolve at the **wrapper** level; write only the resolved rect to the engine
  widget (so we never need engine-side relative anchoring).
- `FormatFileRef` `.txt` must be UTF-16LE+BOM (generate with iconv, as AceGUI-Allods).
- `SetBackgroundColor` is required to make an interactive widget's BackLayer pickable.
- Esc-managed popups must answer every CLOSE (`NotifyEscSequence`) or risk a zombie/relog
  ban — route through ModernUI's `Esc.lua` pattern.
- One `RegisterFrameHandler` per addon → all DF `OnUpdate` scripts driven from a single
  tick in the backend.

## Open questions (Phase 0 spikes)

- Cost of the per-frame resolve at Details!'s scale (hundreds of frames) — memoise per
  tick; only re-resolve dirty subtrees.
- Native `WidgetScrollableContainer` as the ScrollBox backend (PushBack/At/offset).
- Exact `EVENT_UNIT_DAMAGE_RECEIVED`/`HEALING_RECEIVED` field schema (data-ingest spike).
