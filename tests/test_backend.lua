-- Headless proof of the backend: CreateFrame shim + deferred materialisation +
-- placement written straight from the anchor resolver + reaction routing + tick.
-- Run from repo root:  luajit tests/test_backend.lua
-- Validates the in-game backend's LOGIC against a widget mock (only pixels need the client).

dofile("fw.lua")
dofile("anchor.lua")
dofile("mixins.lua")
local mock = dofile("tests/widget_mock.lua")   -- installs common/userMods
dofile("backend_allods.lua")

local DF = _G.DetailsFramework
local backend = DF.Backend

local fails, checks = 0, 0
local function eq(label, got, want)
	checks = checks + 1
	local ok = (type(got) == "number" and type(want) == "number")
		and math.abs(got - want) < 0.01 or got == want
	if (ok) then
		print(string.format("  ok   %-32s = %s", label, tostring(got)))
	else
		fails = fails + 1
		print(string.format("  FAIL %-32s = %s (want %s)", label, tostring(got), tostring(want)))
	end
end

backend:SetHost(mock.newHost())

--------------------------------------------------------------------------------
print("== deferred materialisation + resolver-driven placement ==")
-- top-level panel: built, then Open()'d under the host
local success, reason = pcall(DF.Dispatch, DF, function() error("callback failed") end)
eq("callback error reaches caller", not success and tostring(reason):find("callback failed", 1, true) ~= nil, true)

local panel = DF:CreateFrame("panel", "DFMainPanel", nil)
panel:SetPoint("topleft", 100, -100)   -- vs screen (parent default)
panel:SetSize(400, 300)
panel:SetBackgroundColor(0.05, 0.05, 0.08, 0.9)   -- buffered before materialise
eq("panel not materialised pre-Open", panel:GetReal(), nil)

backend:Open(panel)
local pr = panel:GetReal()
eq("panel materialised", pr ~= nil, true)
eq("panel bg flushed on materialise", pr._bg and pr._bg.r, 0.05)
eq("panel placement.posX", pr._placement.posX, 100)
eq("panel placement.posY", pr._placement.posY, 100)
eq("panel placement.sizeX", pr._placement.sizeX, 400)
eq("panel placement.sizeY", pr._placement.sizeY, 300)
eq("panel shown", pr._shown, true)

-- child button (materialises under the panel's real widget; placement parent-relative)
local button = DF:CreateFrame("button", "DFBtn", panel)
button:SetPoint("topleft", panel, "topleft", 10, -40)
button:SetSize(120, 24)
button:SetText("Click")
button:Show()
local br = button:GetReal()
eq("button materialised", br ~= nil, true)
eq("button parent == panel.real", br._parent == pr, true)
eq("button placement.posX (y-flip)", br._placement.posX, 10)
eq("button placement.posY (y-flip)", br._placement.posY, 40)
eq("button placement.sizeX", br._placement.sizeX, 120)
eq("button pickable (bg set)", br._bg ~= nil, true)
eq("button text -> Caption slot", br:GetChildChecked("Caption")._vals.text.ws, "Click")

-- label anchored to a SIBLING (button.bottomleft) -> resolved through absolute space
local label = DF:CreateFrame("label", "DFLbl", panel)
label:SetPoint("topleft", button, "bottomleft", 0, -5)
label:SetSize(120, 20)
label:SetText("Hello")
label:Show()
local lr = label:GetReal()
eq("label placement.posX", lr._placement.posX, 10)
eq("label placement.posY (sibling)", lr._placement.posY, 69)
eq("label text -> self slot", lr._vals.text.ws, "Hello")

--------------------------------------------------------------------------------
print("== reaction routing ==")
local clicked, clickedWrapper = false, nil
button:SetScript("OnClick", function(w) clicked = true; clickedWrapper = w end)
backend:RegisterReactions()
mock.fireReaction("df_click", {widget = button:GetReal(), active = true})
eq("OnClick fired", clicked, true)
eq("OnClick got the wrapper", clickedWrapper == button, true)
-- a reaction on an unknown widget must not error / fire
mock.fireReaction("df_click", {widget = mock.newWidget("stranger"), active = true})
eq("unknown widget ignored", true, true)
-- right-click (ButtonVariant ReactionRightClick -> df_rclick -> OnRightClick) routes separately
local rclicked = false
button:SetScript("OnRightClick", function(w) rclicked = (w == button) end)
mock.fireReaction("df_rclick", {widget = button:GetReal(), active = true})
eq("OnRightClick fired", rclicked, true)

--------------------------------------------------------------------------------
print("== single-tick OnUpdate driver ==")
local lastDt = nil
button:SetScript("OnUpdate", function(_, dt) lastDt = dt end)
backend:EnableTick()
mock.tick(16)
eq("OnUpdate driven by frame tick", lastDt, 0.016)

--------------------------------------------------------------------------------
print("== OnUpdate subscriber set (per-frame perf) ==")
-- the driver iterates ONLY widgets with an OnUpdate script, not every materialised widget
eq("label is NOT a subscriber", backend._onUpdaters[label] or false, false)
eq("button IS a subscriber", backend._onUpdaters[button] or false, true)
-- clearing the script unsubscribes it -> the tick no longer dispatches to it
lastDt = nil
button:SetScript("OnUpdate", nil)
eq("button unsubscribed after SetScript(nil)", backend._onUpdaters[button] or false, false)
mock.tick(32)
eq("cleared OnUpdate not dispatched", lastDt, nil)

--------------------------------------------------------------------------------
print("== the frame subscription follows the subscribers ==")
-- Owning a per-frame handler with nothing to dispatch is not free: the addon pays a Lua call on
-- every frame of the client's life, and an unconditional handler that overruns 3 ms a hundred
-- times is removed AND the addon's frame subscription is blocked until the client restarts
-- (FunctionCommonRegisterFrameHandler). With no OnUpdate script there is nothing to own.
eq("no subscribers -> no frame handler", mock.frameSubscribed(), false)
eq("the subscription was handed back", mock.frameSubs.unregs > 0, true)
local regsBefore = mock.frameSubs.regs
button:SetScript("OnUpdate", function(_, dt) lastDt = dt end)
eq("a new subscriber re-arms it", mock.frameSubscribed(), true)
eq("exactly one re-registration", mock.frameSubs.regs - regsBefore, 1)
lastDt = nil
mock.tick(16)
eq("and it dispatches again", lastDt, 0.016)
-- re-arming must not double-register: the client forbids overwriting a live frame handler
button:SetScript("OnUpdate", function() end)
eq("still one registration", mock.frameSubs.regs - regsBefore, 1)
button:SetScript("OnUpdate", nil)
eq("last subscriber gone -> released again", mock.frameSubscribed(), false)

--------------------------------------------------------------------------------
print("== redundant placement and visibility writes are skipped (perf) ==")
-- A bar-list row is re-Rendered several times a second with mostly unchanged geometry, and every
-- SetPoint/SetSize used to resolve the anchor chain (allocating a rect per link) and write
-- SetPlacementPlain whether or not the result had moved. Render also Show()'d every row it drew.
do
	local perf = DF:CreateFrame("panel", "DFPerfPanel", panel)
	perf:SetPoint("topleft", panel, "topleft", 5, -5)
	perf:SetSize(100, 20)
	perf:Show()
	local pw = perf:GetReal()
	local places, shows = 0, 0
	local realPlace, realShow = pw.SetPlacementPlain, pw.Show
	pw.SetPlacementPlain = function(s, p) places = places + 1; return realPlace(s, p) end
	pw.Show = function(s, v) shows = shows + 1; return realShow(s, v) end

	for _ = 1, 10 do
		perf:SetSize(100, 20)
		perf:SetPoint("topleft", panel, "topleft", 5, -5)
		perf:Show()
	end
	eq("10 redraws, nothing moved: no placement writes", places, 0)
	eq("10 redraws, already shown: no visibility writes", shows, 0)

	perf:SetSize(140, 20)
	eq("a real size change writes once", places, 1)
	eq("and it reached the engine", pw._placement.sizeX, 140)
	perf:SetPoint("topleft", panel, "topleft", 5, -30)
	eq("a real move writes once more", places, 2)
	eq("and it reached the engine", pw._placement.posY, 30)

	perf:Hide()
	eq("hiding writes once", shows, 1)
	perf:Hide()
	eq("hiding again is a no-op", shows, 1)
	perf:Show()
	eq("showing again writes once", shows, 2)
	eq("the widget really is shown", pw._shown, true)
end

--------------------------------------------------------------------------------
print("== SetText skips redundant engine writes (perf) ==")
-- label currently holds "Hello" (buffered + materialised above). Count real SetVal calls.
local writes = 0
local realSetVal = lr.SetVal
lr.SetVal = function(s, slot, ws) writes = writes + 1; return realSetVal(s, slot, ws) end
label:SetText("Hello")   -- unchanged + on screen -> skip the engine write
eq("unchanged text -> no engine write", writes, 0)
label:SetText("World")   -- changed -> exactly one write
eq("changed text -> one engine write", writes, 1)
label:SetText("World")   -- unchanged again -> skip
eq("repeat text -> still one write", writes, 1)
lr.SetVal = realSetVal
label:SetText("Hello")   -- restore for any later assertions

--------------------------------------------------------------------------------
print("== live placement update after materialisation ==")
panel:SetPoint("topleft", 200, -100)   -- move; backend must re-write placement
eq("panel re-placed posX", panel:GetReal()._placement.posX, 200)

--------------------------------------------------------------------------------
print("== SetRealSize: resize in place where the engine holds the position ==")
do
	-- the player dragged the panel: the engine knows, the anchor graph does not
	local pw = panel:GetReal()
	pw._placement.posX, pw._placement.posY = 333, 222
	local grip = DF:CreateFrame("button", "DFGrip", panel)
	grip:SetPoint("bottomright", panel, "bottomright", -3, 2)
	grip:SetSize(40, 20)
	grip:Show()
	mock.resetCalls()
	panel:SetRealSize(500, 300)
	eq("the engine keeps the dragged posX", pw._placement.posX, 333)
	eq("the engine keeps the dragged posY", pw._placement.posY, 222)
	eq("the new width reached the engine", pw._placement.sizeX, 500)
	eq("the new height reached the engine", pw._placement.sizeY, 300)
	eq("one read, one write", (mock.calls.GetPlacementPlain or 0) + (mock.calls.SetPlacementPlain or 0), 2)
	-- the wrapper's size followed: a child anchored to the panel's far edge reflows against it
	grip:SetPoint("bottomright", panel, "bottomright", -3, 2)
	eq("a bottom-right child resolves against the new size", grip:GetReal()._placement.posX, 500 - 3 - 40)
	mock.resetCalls()
	panel:SetRealSize(500, 300)
	eq("the same size again is free", mock.calls.SetPlacementPlain or 0, 0)
	panel:SetRealWidth(520)
	eq("SetRealWidth changes only the width", pw._placement.sizeX .. "x" .. pw._placement.sizeY, "520x300")
	panel:SetRealSize(400, 300)   -- back to the anchored shape for anything after
end

--------------------------------------------------------------------------------
print("== SetPlacedSize: a top-left-anchored widget changes size without resolving anything ==")
do
	-- a status bar's fill: hangs by its top-left corner three frames deep, and its width follows a
	-- number that moves several times a second
	local row = DF:CreateFrame("panel", "DFPlacedRow", panel)
	row:SetPoint("topleft", panel, "topleft", 10, -20)
	row:SetSize(200, 18)
	row:Show()
	local bar = DF:CreateFrame("panel", "DFPlacedBar", row)
	bar:SetPoint("topleft", row, "topleft", 4, -2)
	bar:SetSize(180, 14)
	bar:Show()
	local fill = DF:CreateFrame("panel", "DFPlacedFill", bar)
	fill:SetPoint("topleft", bar, "topleft", 0, 0)
	fill:SetSize(180, 14)
	fill:Show()
	local fw = fill:GetReal()
	eq("the fill is on screen", fw ~= nil, true)
	local resolves = 0
	local rawResolve = DF.Anchor.ResolveLocal
	DF.Anchor.ResolveLocal = function(...) resolves = resolves + 1; return rawResolve(...) end
	mock.resetCalls()
	fill:SetPlacedSize(90, 14)
	eq("the new width reached the engine", fw._placement.sizeX, 90)
	eq("the height is kept", fw._placement.sizeY, 14)
	eq("the corner stays where the anchors put it", fw._placement.posX .. "," .. fw._placement.posY, "0,0")
	eq("one engine write", mock.calls.SetPlacementPlain or 0, 1)
	eq("nothing read back from the engine", mock.calls.GetPlacementPlain or 0, 0)
	eq("no anchor chain resolved", resolves, 0)
	eq("the wrapper's size followed", fill:GetWidth(), 90)
	fill:SetPlacedSize(90, 14)
	eq("the same size again is free", mock.calls.SetPlacementPlain or 0, 1)
	for w = 81, 180 do fill:SetPlacedSize(w, 14) end
	eq("a hundred widths: still no resolve", resolves, 0)
	eq("...and the last one is on screen", fw._placement.sizeX, 180)
	-- a later anchored move still lands right: the placement record was kept honest
	bar:SetPoint("topleft", row, "topleft", 6, -2)
	fill:SetPoint("topleft", bar, "topleft", 1, 0)
	eq("an anchored move after it resolves as ever", fw._placement.posX .. " " .. fw._placement.sizeX, "1 180")
	DF.Anchor.ResolveLocal = rawResolve
	-- a widget that is not on screen yet has no placement to reuse: plain SetSize
	local later = DF:CreateFrame("panel", "DFPlacedLater", panel)
	later:SetPoint("topleft", panel, "topleft", 0, 0)
	later:SetPlacedSize(33, 11)
	eq("not materialised: the size is still recorded", later:GetWidth() .. "x" .. later:GetHeight(), "33x11")
	later:Show()
	eq("...and reaches the engine when it is shown", later:GetReal()._placement.sizeX, 33)
end

--------------------------------------------------------------------------------
print(string.format("\n%d checks, %d failures", checks, fails))
os.exit(fails == 0 and 0 or 1)
