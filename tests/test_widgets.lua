-- Headless proof of the Tier-1 widgets (Label / Button / Panel / Bar) on the backend.
-- Run from repo root:  luajit tests/test_widgets.lua
-- Validates the DF widget API + the Bar value->fill-width math against the widget mock.

dofile("fw.lua")
dofile("anchor.lua")
dofile("mixins.lua")
local mock = dofile("tests/widget_mock.lua")
dofile("backend_allods.lua")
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

backend:SetHost(mock.newHost())
backend:RegisterReactions()

-- a container panel, opened under the host
local panel = DF:CreatePanel(nil, 300, 200, "Panel")
panel:SetPoint("topleft", 100, -100)
backend:Open(panel)
eq("panel size", panel:GetReal()._placement.sizeX, 300)

--------------------------------------------------------------------------------
print("== Label ==")
local label = DF:CreateLabel(panel, "Hello", "Lbl")
label:SetPoint("topleft", panel, "topleft", 10, -10)
label:Show()
eq("label text rendered", label:GetReal()._vals.text.ws, "Hello")
eq("label:GetText()", label:GetText(), "Hello")

--------------------------------------------------------------------------------
print("== Button (callback) ==")
local clicked = {}
local btn = DF:CreateButton(panel, function(self, mb, p1, p2) clicked.mb = mb; clicked.p1 = p1; clicked.p2 = p2 end,
	120, 24, "Go", "P1", "P2")
btn:SetPoint("topleft", panel, "topleft", 10, -40)
btn:Show()
eq("button caption", btn:GetReal():GetChildChecked("Caption")._vals.text.ws, "Go")
mock.fireReaction("df_click", {widget = btn:GetReal(), button = "left"})
eq("callback mouseButton", clicked.mb, "left")
eq("callback param1", clicked.p1, "P1")
eq("callback param2", clicked.p2, "P2")
btn:SetClickFunction(function(self, _mb, p1) clicked.p1 = p1 end, "P1b")
mock.fireReaction("df_click", {widget = btn:GetReal(), button = "left"})
eq("SetClickFunction rebinds", clicked.p1, "P1b")

--------------------------------------------------------------------------------
print("== Bar (meter row: value -> fill width) ==")
local bar = DF:CreateBar(panel, "Bar", 200, 20)
bar:SetPoint("topleft", panel, "topleft", 10, -80)
bar:Show()
eq("bar materialised", bar:GetReal() ~= nil, true)
eq("fill materialised (cascade)", bar:GetFill():GetReal() ~= nil, true)

bar:SetMinMaxValues(0, 100)
bar:SetValue(75)
eq("fill width @75%", bar:GetFill():GetReal()._placement.sizeX, 150)   -- 0.75 * 200
eq("percent @75", bar:GetPercent(), 0.75)

bar:SetValue(150)   -- clamps to max
eq("fill width clamps high", bar:GetFill():GetReal()._placement.sizeX, 200)
eq("percent clamps to 1", bar:GetPercent(), 1)

bar:SetValue(-10)   -- clamps to min
eq("fill width clamps low", bar:GetFill():GetReal()._placement.sizeX, 0)

bar:SetStatusBarColor(0, 1, 0, 1)
eq("fill colour set (green)", bar:GetFill():GetReal()._bg.g, 1)

print("== Bar: one placement write per refill, in whole pixels ==")
-- a row refill sets the range and the value together; the fill moves once
bar:SetMinMaxAndValue(0, 100, 50)
mock.resetCalls()
bar:SetMinMaxAndValue(0, 200, 150)   -- range AND value change: SetMinMaxValues + SetValue moved it twice
eq("SetMinMaxAndValue: one placement write", mock.calls.SetPlacementPlain or 0, 1)
eq("fill width @150/200", bar:GetFill():GetReal()._placement.sizeX, 150)
mock.resetCalls()
bar:SetMinMaxValues(0, 400); bar:SetValue(300)   -- the two-call form still works, and still moves twice
eq("the two-call form moves the fill twice", mock.calls.SetPlacementPlain or 0, 2)
eq("fill width @300/400", bar:GetFill():GetReal()._placement.sizeX, 150)
-- the engine places in integers: a share that rounds to the same pixel is not written
bar:SetMinMaxAndValue(0, 1000, 500)
mock.resetCalls()
bar:SetMinMaxAndValue(0, 1000, 501)   -- 100.2 px -> still 100
eq("a sub-pixel move is not written", mock.calls.SetPlacementPlain or 0, 0)
eq("fill width is a whole number", bar:GetFill():GetReal()._placement.sizeX, 100)
bar:SetMinMaxAndValue(0, 1000, 503)   -- 100.6 px -> 101
eq("a whole-pixel move is written", mock.calls.SetPlacementPlain or 0, 1)
eq("fill width rounds", bar:GetFill():GetReal()._placement.sizeX, 101)
-- the bar's full-width basis after a resize re-applies the fill
mock.resetCalls()
bar:SetBarWidth(400)
eq("SetBarWidth re-applies the fill", bar:GetFill():GetReal()._placement.sizeX, 201)   -- 0.503 * 400
eq("GetBarWidth", bar:GetBarWidth(), 400)
-- ...and a refill resolves no anchors at all: the fill hangs by its top-left corner, so only its
-- size goes to the engine (BackendMixin.SetPlacedSize). The resolve of the fill's whole anchor
-- chain on every value was the largest single cost of redrawing a list of bars.
do
	local resolves = 0
	local rawResolve = DF.Anchor.ResolveLocal
	DF.Anchor.ResolveLocal = function(...) resolves = resolves + 1; return rawResolve(...) end
	for v = 1, 100 do bar:SetMinMaxAndValue(0, 100, v) end
	DF.Anchor.ResolveLocal = rawResolve
	eq("a hundred refills: no anchor chain resolved", resolves, 0)
	eq("the last one is on screen", bar:GetFill():GetReal()._placement.sizeX, 400)
	eq("the fill's corner did not move", bar:GetFill():GetReal()._placement.posX, 0)
end

--------------------------------------------------------------------------------
print("== Bar: the split — the own share over a dimmed fill (v7) ==")
-- (the bar is 400 wide here, green, at 100/100 after the loop above)
do
	local before = mock.liveWidgets()
	bar:SetStatusBarColor(0, 1, 0, 1)
	bar:SetMinMaxAndValue(0, 100, 80)             -- the three-argument form: no split
	eq("no split: no overlay", bar:GetOverlay(), nil)
	eq("no split: no widget born", mock.liveWidgets(), before)
	eq("no split: the fill keeps the colour", bar:GetFill():GetReal()._bg.g, 1)
	eq("no split: GetOwnPercent is nil", bar:GetOwnPercent(), nil)

	mock.resetCalls()
	bar:SetMinMaxAndValue(0, 100, 80, 60)         -- 80 of 100, 60 of them own
	local overlay = bar:GetOverlay()
	eq("the first split bears the overlay", overlay ~= nil and overlay:GetReal() ~= nil, true)
	eq("...one widget", mock.liveWidgets(), before + 1)
	eq("...a child of the bar", overlay:GetReal()._parent, bar:GetReal())
	eq("fill width @80%", bar:GetFill():GetReal()._placement.sizeX, 320)
	eq("overlay width @60%", overlay:GetReal()._placement.sizeX, 240)
	eq("overlay at the bar's corner", overlay:GetReal()._placement.posX, 0)
	eq("GetOwnPercent", bar:GetOwnPercent(), 0.6)
	eq("GetSplit", bar:GetSplit(), 60)
	eq("the fill stepped under (priority 3)", bar:GetFill():GetReal()._priority, 3)
	eq("...with one engine call", mock.calls.SetPriority or 0, 1)
	eq("the fill dimmed", bar:GetFill():GetReal()._bg.g, 0.5)
	eq("the overlay carries the colour", overlay:GetReal()._bg.g, 1)
	eq("the overlay is shown", overlay:GetReal()._shown, true)

	mock.resetCalls()
	bar:SetMinMaxAndValue(0, 100, 80, 60)         -- the same again
	eq("same split: no placement write", mock.calls.SetPlacementPlain or 0, 0)
	eq("same split: no Show", mock.calls.Show or 0, 0)
	eq("same split: no colour write", mock.calls.SetBackgroundColor or 0, 0)
	bar:SetMinMaxAndValue(0, 100, 80, 61)         -- 244 px: the overlay alone moves
	eq("own share moved: one placement write", mock.calls.SetPlacementPlain or 0, 1)
	eq("overlay width @61%", overlay:GetReal()._placement.sizeX, 244)
	eq("fill width unchanged", bar:GetFill():GetReal()._placement.sizeX, 320)

	-- own cannot exceed the value: the overlay stops where the fill does
	bar:SetMinMaxAndValue(0, 100, 50, 90)
	eq("own clamps to the value", overlay:GetReal()._placement.sizeX, 200)
	eq("...GetOwnPercent too", bar:GetOwnPercent(), 0.5)

	-- the split goes: the overlay hides, the fill takes the colour back, nothing is destroyed
	mock.resetCalls()
	bar:SetSplit(nil)
	eq("split cleared: overlay hidden", overlay:GetReal()._shown, false)
	eq("split cleared: the fill's colour is back", bar:GetFill():GetReal()._bg.g, 1)
	eq("split cleared: the overlay stays alive", mock.liveWidgets(), before + 1)
	eq("split cleared: GetSplit nil", bar:GetSplit(), nil)
	bar:SetMinMaxAndValue(0, 100, 50)
	eq("no split again: nothing written for the overlay", (mock.calls.SetPlacementPlain or 0), 0)

	-- and back: the same overlay, no new widget
	mock.resetCalls()
	bar:SetSplit(20)
	eq("split again: the overlay reused", bar:GetOverlay(), overlay)
	eq("split again: no widget born", mock.calls.CreateChildByDesc or 0, 0)
	eq("split again: shown", overlay:GetReal()._shown, true)
	eq("overlay width @20%", overlay:GetReal()._placement.sizeX, 80)
	eq("the fill dimmed again", bar:GetFill():GetReal()._bg.g, 0.5)

	-- a resize re-applies both layers
	bar:SetBarWidth(200)
	eq("SetBarWidth: fill @50% of 200", bar:GetFill():GetReal()._placement.sizeX, 100)
	eq("SetBarWidth: overlay @20% of 200", overlay:GetReal()._placement.sizeX, 40)

	-- a colour change with the split on lands on both layers, dimmed and whole
	bar:SetStatusBarColor(1, 0, 0, 1)
	eq("recolour: fill dimmed red", bar:GetFill():GetReal()._bg.r, 0.5)
	eq("recolour: overlay red", overlay:GetReal()._bg.r, 1)
	eq("recolour: fill alpha whole", bar:GetFill():GetReal()._bg.a, 1)

	-- a hundred split refills resolve no anchors either
	local resolves = 0
	local rawResolve = DF.Anchor.ResolveLocal
	DF.Anchor.ResolveLocal = function(...) resolves = resolves + 1; return rawResolve(...) end
	for v = 1, 100 do bar:SetMinMaxAndValue(0, 100, v, v / 2) end
	DF.Anchor.ResolveLocal = rawResolve
	eq("a hundred split refills: no anchor chain resolved", resolves, 0)
	eq("...fill on screen", bar:GetFill():GetReal()._placement.sizeX, 200)
	eq("...overlay on screen", overlay:GetReal()._placement.sizeX, 100)
	eq("...the overlay's corner did not move", overlay:GetReal()._placement.posX, 0)

	-- a bar split BEFORE it is shown: the overlay waits for the bar and comes up with it, the
	-- fill's priority is applied when the fill materialises
	local late = DF:CreateBar(panel, "Late", 100, 10)
	late:SetPoint("topleft", panel, "topleft", 10, -120)
	late:SetMinMaxAndValue(0, 10, 10, 5)
	eq("unshown bar: overlay not materialised", late:GetOverlay():GetReal(), nil)
	late:Show()
	eq("shown: overlay materialised", late:GetOverlay():GetReal() ~= nil, true)
	eq("shown: overlay width", late:GetOverlay():GetReal()._placement.sizeX, 50)
	eq("shown: fill priority applied at birth", late:GetFill():GetReal()._priority, 3)
	eq("shown: fill dimmed at birth", late:GetFill():GetReal()._bg.r, 0.4)
end

--------------------------------------------------------------------------------
print(string.format("\n%d checks, %d failures", checks, fails))
os.exit(fails == 0 and 0 or 1)
