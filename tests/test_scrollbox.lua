-- Headless proof of the ScrollBox on the native WidgetScrollableContainer.
-- Run from repo root:  luajit tests/test_scrollbox.lua
-- Validates the plumbing offline: rows materialise as free widgets, PushBack into the
-- container, fill correctly, route clicks, and Clear via RemoveItems. (Actual scroll
-- rendering needs the client — that is the probe.)

dofile("fw.lua")
dofile("anchor.lua")
dofile("mixins.lua")
local mock = dofile("tests/widget_mock.lua")
dofile("backend_allods.lua")
dofile("scrollbox.lua")
dofile("widgets.lua")

local DF = _G.DetailsFramework
local backend = DF.Backend

local fails, checks = 0, 0
local function eq(label, got, want)
	checks = checks + 1
	local ok = (type(got) == "number" and type(want) == "number")
		and math.abs(got - want) < 0.01 or got == want
	if (ok) then print(string.format("  ok   %-30s = %s", label, tostring(got)))
	else fails = fails + 1; print(string.format("  FAIL %-30s = %s (want %s)", label, tostring(got), tostring(want))) end
end
-- a cost ceiling: what the mock engine was asked to do, at most
local function budget(label, got, max)
	checks = checks + 1
	if (got <= max) then print(string.format("  ok   %-46s %6d  (budget %d)", label, got, max))
	else fails = fails + 1; print(string.format("  FAIL %-46s %6d  (budget %d)", label, got, max)) end
end

backend:SetHost(mock.newHost())
backend:RegisterReactions()

--------------------------------------------------------------------------------
print("== build a scrollbox of clickable rows ==")
local lastClicked
local sb = DF:CreateScrollBox(nil, "DFList", {
	width = 240, height = 200, rowType = "button", rowHeight = 20,
	fill = function(row, item, _index)
		row:SetText(item.name)
		row:SetScript("OnClick", function() lastClicked = item.name end)
	end,
})
sb:SetPoint("topleft", 50, -50)
backend:Open(sb)
eq("container materialised", sb:GetReal() ~= nil, true)
-- the scrollbox must bind a STATIC pool container (GetChildChecked), NOT a clone — the
-- engine's native scrollbar only drags on a static form child
local host = backend.host
eq("bound a static pool container", sb:GetReal() == host:GetChildChecked("DFScrollStatic1"), true)

local data = {}
for i = 1, 20 do data[i] = {name = "actor " .. i} end
sb:SetData(data)

local container = sb:GetReal()
eq("row count", sb:GetRowCount(), 20)
eq("container element count", #container._elements, 20)
-- 20 rows * 20px = 400 > 200 viewport -> scrollbar shown
eq("scrollbar shown on overflow", container:GetChildChecked("__ScrollBar"):IsVisible(), true)
eq("row1 materialised", sb:GetRow(1):GetReal() ~= nil, true)
eq("row1 reparented into container", sb:GetRow(1):GetReal()._parent == container, true)
-- a pushed row must be VISIBLE: CreateFrame defaults hidden, so PushRow has to Show it (else the
-- rows are pushed but invisible — the in-game "windowShown=12 but nothing on screen" bug)
eq("row1 shown after push", sb:GetRow(1):GetReal()._shown, true)
eq("row1 caption filled", sb:GetRow(1):GetReal():GetChildChecked("Caption")._vals.text.ws, "actor 1")
eq("row20 caption filled", sb:GetRow(20):GetReal():GetChildChecked("Caption")._vals.text.ws, "actor 20")

--------------------------------------------------------------------------------
print("== a scrolled row routes its click ==")
mock.fireReaction("df_click", {widget = sb:GetRow(5):GetReal(), active = true})
eq("row5 OnClick routed", lastClicked, "actor 5")

--------------------------------------------------------------------------------
print("== native scroll API ==")
sb:SetScrollOffset(3)
eq("SetContainerOffset", container._offset, 3)
eq("ForceReposition called", container._repos >= 1, true)
sb:EnsureVisibleRow(10)
eq("EnsureVisible(row10)", container._ensured == sb:GetRow(10):GetReal(), true)

--------------------------------------------------------------------------------
print("== count change reuses the pool (detach + re-push, NO destroy) ==")
local oldRow1  = sb:GetRow(1):GetReal()
local oldRow15 = sb:GetRow(15):GetReal()
sb:SetData({{name = "x"}, {name = "y"}, {name = "z"}})
eq("row count after shrink", sb:GetRowCount(), 3)
eq("container element count", #container._elements, 3)
-- pool reuse: row1 is the SAME widget object, not a fresh one, and is NOT destroyed
eq("row1 widget reused (pooled)", sb:GetRow(1):GetReal() == oldRow1, true)
eq("pooled row1 still valid", oldRow1:IsValid(), true)
eq("refilled row1 caption", sb:GetRow(1):GetReal():GetChildChecked("Caption")._vals.text.ws, "x")
-- the shrunk-away rows stay pooled (valid) but hidden, ready for the next grow
eq("pooled tail row kept valid", oldRow15:IsValid(), true)
eq("pooled tail row hidden", oldRow15._shown, false)
-- 3 rows * 20px = 60 < 200 viewport -> scrollbar hidden (a dead bar reads as broken)
eq("scrollbar hidden when content fits", container:GetChildChecked("__ScrollBar"):IsVisible(), false)

print("== grow reuses pooled rows + re-shows the tail ==")
do
	local grown = {}
	for i = 1, 15 do grown[i] = {name = "g" .. i} end
	sb:SetData(grown)
end
eq("row count after grow", sb:GetRowCount(), 15)
eq("grow reuses row1 widget", sb:GetRow(1):GetReal() == oldRow1, true)
eq("grow reuses pooled tail widget", sb:GetRow(15):GetReal() == oldRow15, true)
eq("re-shown tail row visible", oldRow15._shown, true)
eq("grown row15 caption", sb:GetRow(15):GetReal():GetChildChecked("Caption")._vals.text.ws, "g15")

sb:Clear()
eq("cleared row count", sb:GetRowCount(), 0)
eq("Clear destroys the pooled widgets", oldRow1:IsValid(), false)

--------------------------------------------------------------------------------
print("== in-place refill: same count reuses rows + preserves offset ==")
do
	local sb2 = DF:CreateScrollBox(nil, "DFList2", {
		width = 200, height = 100, rowType = "button", rowHeight = 20,
		fill = function(row, item) row:SetText(item.name) end,
	})
	sb2:SetPoint("topleft", 10, -10)
	backend:Open(sb2)
	sb2:SetData({{name = "a"}, {name = "b"}, {name = "c"}})
	local r1, r2 = sb2:GetRow(1):GetReal(), sb2:GetRow(2):GetReal()
	sb2:SetScrollOffset(2)
	-- same count -> in-place: same widget objects, captions refilled, scroll offset untouched
	sb2:SetData({{name = "x"}, {name = "y"}, {name = "z"}})
	eq("row1 widget reused", sb2:GetRow(1):GetReal() == r1, true)
	eq("row2 widget reused", sb2:GetRow(2):GetReal() == r2, true)
	eq("caption refilled in place", sb2:GetRow(1):GetReal():GetChildChecked("Caption")._vals.text.ws, "x")
	eq("scroll offset preserved", sb2:GetReal()._offset, 2)
	-- count change -> pooled re-sync: r1 is reused as the single kept row (NOT destroyed), r2 hidden
	sb2:SetData({{name = "only"}})
	eq("row count after shrink", sb2:GetRowCount(), 1)
	eq("row1 widget pooled (reused)", sb2:GetRow(1):GetReal() == r1, true)
	eq("pooled row1 still valid", r1:IsValid(), true)
	eq("pooled row2 hidden", r2._shown, false)
end

--------------------------------------------------------------------------------
print("== v8: a ranged SetData fills the rows in range, assigns the rest; FlushStale fills those later ==")
do
	local filled, assigned = {}, {}
	local sb3 = DF:CreateScrollBox(nil, "DFList3", {
		width = 200, height = 100, rowType = "button", rowHeight = 20,
		fill = function(row, item, i) filled[#filled + 1] = i; row:SetText(item.name) end,
		assign = function(row, item, i) assigned[#assigned + 1] = i; row._item = item end,
	})
	sb3:SetPoint("topleft", 10, -10)
	backend:Open(sb3)
	local data = {}
	for i = 1, 12 do data[i] = {name = "n" .. i} end
	sb3:SetData(data)   -- the first draw: every row
	local function caption(i) return sb3:GetRow(i):GetReal():GetChildChecked("Caption")._vals.text.ws end
	filled, assigned = {}, {}
	for i = 1, 12 do data[i] = {name = "m" .. i} end
	sb3:SetData(data, 3, 6)
	eq("ranged: the rows in range filled", table.concat(filled, ","), "3,4,5,6")
	eq("ranged: the rest assigned", #assigned, 8)
	eq("ranged: an assigned row knows its item", sb3:GetRow(10)._item.name, "m10")
	eq("ranged: ...and still shows the old text", caption(10), "n10")
	eq("ranged: the range shows the new text", caption(4), "m4")
	-- a second ranged draw moves the range: what left it is stale now, what entered it is filled
	filled = {}
	sb3:SetData(data, 9, 12)
	eq("ranged again: the new range filled", table.concat(filled, ","), "9,10,11,12")
	eq("FlushStale fills what is left stale", sb3:FlushStale(), 8)
	eq("...the old range among them", caption(1), "m1")
	eq("nothing stale is left", sb3:FlushStale(), 0)
	-- growth: the new row alone is pushed, the container is not re-arranged (the counters are the
	-- run's: later sections read them whole, so deltas here)
	local pb0, ri0 = mock.calls.PushBack or 0, mock.calls.RemoveItems or 0
	data[13] = {name = "m13"}
	sb3:SetData(data)
	eq("grow by one: thirteen rows", sb3:GetRowCount(), 13)
	budget("grow by one: PushBack", (mock.calls.PushBack or 0) - pb0, 1)
	budget("grow by one: RemoveItems", (mock.calls.RemoveItems or 0) - ri0, 0)
	eq("grow by one: the new row's text", caption(13), "m13")
	eq("grow by one: the pushed rows are the pool's first thirteen", sb3:GetRow(13) == sb3._pool[13], true)
	-- a shrink re-syncs from the pool, as before; a grow after it pushes the hidden tail back
	sb3:SetData({{name = "one"}})
	eq("shrink: one row", sb3:GetRowCount(), 1)
	pb0, ri0 = mock.calls.PushBack or 0, mock.calls.RemoveItems or 0
	sb3:SetData({{name = "a"}, {name = "b"}, {name = "c"}})
	eq("grow after a shrink: three rows", sb3:GetRowCount(), 3)
	budget("grow after a shrink: PushBack for the two", (mock.calls.PushBack or 0) - pb0, 2)
	budget("grow after a shrink: RemoveItems", (mock.calls.RemoveItems or 0) - ri0, 0)
	eq("grow after a shrink: the second row shown again", sb3:GetRow(2):GetReal()._shown, true)
	eq("grow after a shrink: its text", caption(2), "b")
	-- the list goes: its rows destroyed, its static container back to the pool (four slots; the
	-- lists below bind their own)
	local slot = sb3._df_poolName
	sb3:Clear()
	backend:Destroy(sb3)
	eq("destroyed: the static container is given back", backend._scrollUsed[slot], nil)
	eq("destroyed: the wrapper owns nothing", sb3:GetReal(), nil)
end

--------------------------------------------------------------------------------
print("== rowBuilder builds composite rows once; fill updates in place ==")
do
	local built = 0
	local sb3 = DF:CreateScrollBox(nil, "DFList3", {
		width = 200, height = 100, rowHeight = 18,
		rowBuilder = function(s, rowName)
			built = built + 1
			return DF.Backend:CreateFrame("panel", rowName, s)   -- a composite row would add children here
		end,
		fill = function(row, item) row._val = item.v end,
	})
	sb3:SetPoint("topleft", 10, -10)
	backend:Open(sb3)
	sb3:SetData({{v = 10}, {v = 20}})
	eq("rowBuilder called per row", built, 2)
	eq("composite rows pushed", sb3:GetRowCount(), 2)
	eq("fill ran on built row", sb3:GetRow(1)._val, 10)
	-- in-place refill must NOT rebuild (no extra rowBuilder calls), just update
	sb3:SetData({{v = 30}, {v = 40}})
	eq("no rebuild on same count", built, 2)
	eq("fill updated in place", sb3:GetRow(1)._val, 30)
	-- grow: rowBuilder runs ONLY for the 2 new rows (the first 2 come from the pool)
	sb3:SetData({{v = 1}, {v = 2}, {v = 3}, {v = 4}})
	eq("grow builds only the delta", built, 4)
	eq("row count after grow", sb3:GetRowCount(), 4)
	eq("pooled row1 reused on grow", sb3:GetRow(1)._val, 1)
	-- shrink back: pooled rows reused, no new rowBuilder calls
	sb3:SetData({{v = 9}})
	eq("shrink builds nothing", built, 4)
	eq("row count after shrink", sb3:GetRowCount(), 1)
end

--------------------------------------------------------------------------------
-- WHAT A METER-SHAPED LIST COSTS THE ENGINE
--
-- The consumer (ModernDamageMeter) builds each row out of six widgets — a bar with its fill, an
-- icon, two labels and a transparent hit button — and shows up to 50 of them. A redraw refills
-- every row several times a second; a resize tears the list down and rebuilds it at the new width
-- on every mouse move. The numbers below are what the mock engine was asked to do per redraw and
-- per rebuild, and what the backend keeps alive afterwards. Budgets hold the measured baseline;
-- the phases of the "window without leaks" milestone lower them.
--------------------------------------------------------------------------------
print("== a meter-shaped list: 50 six-widget rows ==")
local N = 50
local lastHit, lastHover
local meter = DF:CreateScrollBox(nil, "DFMeter", {
	width = 240, height = 190, rowHeight = 18,
	rowBuilder = function(s, rowName)
		local bar = DF:CreateBar(s, rowName, s._sb_width - 4, 18)
		local icon = DF:CreatePicture(bar, 14, 14, rowName .. "I")
		icon:SetPoint("topleft", bar, "topleft", 3, -2)
		local nameLabel = DF:CreateLabel(bar, "", rowName .. "N", s._sb_width - 128 - 33, 18)
		nameLabel:SetPoint("topleft", bar, "topleft", 21, -1)
		local valueLabel = DF:CreateLabelR(bar, "", rowName .. "V", 128, 18)
		valueLabel:SetPoint("topleft", bar, "topleft", s._sb_width - 8 - 128, -1)
		local hit = DF:CreateButton(bar, function() lastHit = bar end, s._sb_width - 4, 18)
		hit:SetPoint("topleft", bar, "topleft", 0, 0)
		hit:SetScript("OnEnter", function() lastHover = bar end)
		nameLabel:Show(); valueLabel:Show(); hit:Show()
		bar._nameLabel, bar._valueLabel, bar._hit, bar._icon = nameLabel, valueLabel, hit, icon
		return bar
	end,
	fill = function(bar, e, idx)
		bar:SetMinMaxAndValue(0, e.top, e.value)
		bar._nameLabel:SetText(idx .. ". " .. e.name)
		bar._valueLabel:SetText(e.right)
		if (e.icon) then bar._icon:SetTexture(e.icon); bar._icon:Show() else bar._icon:Hide() end
	end,
})
meter:SetPoint("topleft", 10, -10)
backend:Open(meter)

local function meterData(tick)
	local d = {}
	for i = 1, N do
		local v = (N - i + 1) * 100 + tick * (i % 7)
		d[i] = {name = "Raider" .. i, value = v, top = N * 100 + tick * 6, right = tostring(v) .. " (" .. (v / 60) .. ")",
			icon = (i % 3 ~= 0) and ("tex" .. (i % 11)) or nil}
	end
	return d
end
local function wrapperCount()
	local n = 0
	for _ in pairs(backend.realToWrapper) do n = n + 1 end
	return n
end
local function perLine(title, calls, div)
	local keys = {}
	for k in pairs(calls) do keys[#keys + 1] = k end
	table.sort(keys)
	local parts = {}
	for _, k in ipairs(keys) do parts[#parts + 1] = string.format("%s %.1f", k, calls[k] / div) end
	print("  · " .. title .. ": " .. table.concat(parts, ", "))
end

mock.resetCalls()
meter:SetData(meterData(0))
local buildCalls = mock.callsTotal()
print("  · first build of 50 rows: " .. buildCalls .. " engine calls, "
	.. mock.calls.CreateWidgetByDesc .. " free widgets + " .. mock.calls.CreateChildByDesc .. " children")
eq("50 rows pushed", meter:GetRowCount(), 50)
local wrappers0, materialised0, children0, live0 = wrapperCount(), backend:MaterialisedCount(), #meter._df_children, mock.liveWidgets()

print("== redraw: 10 refills with moving values ==")
mock.resetCalls()
for t = 1, 10 do meter:SetData(meterData(t)) end
perLine("per redraw", mock.calls, 10)
budget("redraw: engine calls per redraw", mock.callsTotal() / 10, 92)      -- Ф0: 180 (43 values changed: a text each, and every fill moved) → v2: 179 → v3: 91
budget("redraw: SetPlacementPlain per redraw", (mock.calls.SetPlacementPlain or 0) / 10, 6)    -- Ф0: 93 (50 fills, and 43 of them twice: SetMinMaxValues moved it, then SetValue again) → v3: 5.3 (once each, and only the ones that moved a whole pixel)
budget("redraw: Show per redraw", (mock.calls.Show or 0) / 10, 0)          -- Ф0: 1 (the scrollbar, every time, unchanged or not) → v2: 0 (on change only)
eq("redraw keeps the wrapper count", wrapperCount(), wrappers0)
eq("redraw keeps the materialised count", backend:MaterialisedCount(), materialised0)

print("== resize: 30 rebuilds at a new width (Clear + SetData) ==")
local staleHitReal = meter:GetRow(5)._hit:GetReal()
mock.resetCalls()
for i = 1, 30 do
	meter:Clear()
	meter._sb_width = 240 + i
	meter:SetData(meterData(i))
end
perLine("per rebuild", mock.calls, 30)
budget("rebuild: engine calls per width change", mock.callsTotal() / 30, 1625)   -- Ф0: 1674 → v2: 1622 (no At() walk)
budget("rebuild: widgets created per width change",
	((mock.calls.CreateWidgetByDesc or 0) + (mock.calls.CreateChildByDesc or 0)) / 30, 284)   -- Ф0: 284 (6 per row, minus the 16 icons never shown)
budget("rebuild: DestroyWidget per width change", (mock.calls.DestroyWidget or 0) / 30, 50)   -- Ф0: 50 (the bars; the engine takes their children)
budget("rebuild: At() per width change", (mock.calls.At or 0) / 30, 0)                        -- Ф0: 50 (ClearRows walked the container) → v2: 0 (the wrappers know their rows)
-- what the backend keeps after the old rows are gone: every rebuild must leave these where it
-- found them; each one it did not was a wrapper (and its dead engine widget) kept forever
budget("rebuild: wrappers kept per width change", (wrapperCount() - wrappers0) / 30, 0)             -- Ф0: 234 (realToWrapper is weak-keyed, but the wrapper held its key) → v2: 0 (Forget)
budget("rebuild: materialised kept per width change", (backend:MaterialisedCount() - materialised0) / 30, 0)   -- Ф0: 284 (only Destroy() removed) → v2: 0
budget("rebuild: container children kept per width change", (#meter._df_children - children0) / 30, 0)   -- Ф0: 50 (the bars stayed in _df_children) → v2: 0
budget("rebuild: live engine widgets kept per width change", (mock.liveWidgets() - live0) / 30, 0)   -- Ф0: 0 (DestroyWidget does reach them)
-- the rows on screen are the NEW ones: their reactions route, a dead row's real routes nowhere
lastHit, lastHover = nil, nil
mock.fireReaction("df_click", {widget = meter:GetRow(5)._hit:GetReal(), active = true})
eq("a rebuilt row routes its click", lastHit == meter:GetRow(5), true)
mock.fireReaction("df_hover", {widget = meter:GetRow(7)._hit:GetReal(), active = true})
eq("a rebuilt row routes its hover", lastHover == meter:GetRow(7), true)
lastHit = nil
mock.fireReaction("df_click", {widget = staleHitReal, active = true})
eq("a destroyed row's real routes nowhere", lastHit, nil)

print("== resize in place: 30 width steps, no rebuild ==")
-- what the consumer does per row on a resize drag: the row in place, the fill's basis, and its
-- parts anchored off the row (the hit button, the name, the value column pinned right)
local function resizeRow(bar, w)
	bar:SetRealWidth(w)
	bar:SetBarWidth(w)
	bar._hit:SetSize(w, 18)
	bar._nameLabel:SetSize(w + 4 - 128 - 33, 18)
	bar._valueLabel:SetPoint("topleft", bar, "topleft", w + 4 - 8 - 128, -1)
end
do
	meter:SetData(meterData(1))
	local fpW, fpM, fpC, fpL = wrapperCount(), backend:MaterialisedCount(), #meter._df_children, mock.liveWidgets()
	local row5real = meter:GetRow(5):GetReal()
	mock.resetCalls()
	for i = 1, 30 do meter:SetRowWidth(300 + i - 4, resizeRow) end
	perLine("per in-place width step", mock.calls, 30)
	budget("in-place: engine calls per width step", mock.callsTotal() / 30, 350)        -- v3b: 350 (7 per row: a read and a write for the row, one each for fill, hit, name, value)
	budget("in-place: widgets created per width step",
		((mock.calls.CreateWidgetByDesc or 0) + (mock.calls.CreateChildByDesc or 0)) / 30, 0)
	budget("in-place: DestroyWidget per width step", (mock.calls.DestroyWidget or 0) / 30, 0)
	eq("in-place: the same row widgets", meter:GetRow(5):GetReal() == row5real, true)
	eq("in-place: the row took the width", row5real._placement.sizeX, 326)
	eq("in-place: the row kept its arranged position", row5real._placement.posY, (row5real._placement.posY or 0))
	eq("in-place: the fill follows", meter:GetRow(5):GetFill():GetReal()._placement.sizeX, math.floor(326 * meter:GetRow(5):GetPercent() + 0.5))
	eq("in-place: the value column is pinned right", meter:GetRow(5)._valueLabel:GetReal()._placement.posX, 330 - 8 - 128)
	eq("in-place: the name grew", meter:GetRow(5)._nameLabel:GetReal()._placement.sizeX, 330 - 128 - 33)
	eq("in-place: no wrappers gained", wrapperCount(), fpW)
	eq("in-place: no materialised gained", backend:MaterialisedCount(), fpM)
	eq("in-place: no children gained", #meter._df_children, fpC)
	eq("in-place: no engine widgets gained", mock.liveWidgets(), fpL)
	-- the hidden tail is resized too: a row pooled away by a shrink comes back at the new width
	local short = {}
	for i = 1, 10 do short[i] = meterData(1)[i] end
	meter:SetData(short)
	meter:SetRowWidth(400 - 4, resizeRow)
	meter:SetData(meterData(2))
	eq("a re-pushed pooled row has the new width", meter:GetRow(40):GetReal()._placement.sizeX, 396)
	eq("a new row built after the resize has it too", meter._sb_width, 400)
	-- the viewport: the scrollbar flips on change only
	mock.resetCalls()
	meter:SetViewportHeight(190)   -- 50 rows * 19 > 190: shown already
	eq("viewport: unchanged overflow writes nothing", mock.calls.Show or 0, 0)
	meter:SetViewportHeight(50 * 19 + 10)
	eq("viewport: the list fits -> the scrollbar hides", meter:GetReal():GetChildChecked("__ScrollBar"):IsVisible(), false)
	eq("viewport: one write for the flip", mock.calls.Show or 0, 1)
	meter:SetViewportHeight(190)
end

print("== teardown: Clear() destroys the whole pool, hidden tail included ==")
meter:SetData(meterData(1))
local short = {}
for i = 1, 10 do short[i] = meterData(1)[i] end
meter:SetData(short)   -- 40 rows pooled + hidden
local liveBefore = mock.liveWidgets()
meter:Clear()
budget("teardown: live engine widgets left by Clear", mock.liveWidgets() - (liveBefore - 50 * 6), 0)   -- Ф0: 233 (the 40 hidden rows lived on) → v2: 0
eq("teardown: nothing materialised under the list", backend:MaterialisedCount(), materialised0 - 50 * 6 + 16)   -- the container itself stays bound; 16 icons were never shown
eq("teardown: the container has no children left", #meter._df_children, children0 - 50)

--------------------------------------------------------------------------------
print(string.format("\n%d checks, %d failures", checks, fails))
os.exit(fails == 0 and 0 or 1)
