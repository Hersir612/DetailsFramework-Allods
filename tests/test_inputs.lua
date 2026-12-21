-- Headless proof of the input widgets (Slider / TextEntry / Switch / Dropdown) on the
-- backend: compose-inner cloning, value<->pos mapping with snap/clamp, reactions firing
-- the wrapper scripts, width re-clone, and the no-XDB switch/dropdown logic.
-- Run from repo root:  luajit tests/test_inputs.lua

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
	if (ok) then print(string.format("  ok   %-42s = %s", label, tostring(got)))
	else fails = fails + 1; print(string.format("  FAIL %-42s = %s (want %s)", label, tostring(got), tostring(want))) end
end

backend:SetHost(mock.newHost())
backend:RegisterReactions()

local panel = DF:CreatePanel(nil, 320, 260, "Panel")
panel:SetPoint("topleft", 50, -50)
backend:Open(panel)

--------------------------------------------------------------------------------
print("== Slider: compose + mapping ==")
local got = {}
local slider = DF:CreateSlider(panel, 180, 20, 10, 50, 5, 20, function(_, v) got[#got + 1] = v end, "Sl")
slider:SetPoint("topleft", panel, "topleft", 10, -10)
slider:Show()
local bar = slider._df_inner
eq("inner bar cloned from the template", bar and bar._name, "DFSliderBar")
eq("steps = (max-min)/step", bar:GetStepsCount(), 8)
eq("default value -> pos", bar:GetPos(), 2)   -- (20-10)/5

slider:SetValue(33)   -- snaps to the 5-grid
eq("SetValue snaps to step", slider._df_svalue, 35)
eq("snapped pos", bar:GetPos(), 5)
slider:SetValue(999)
eq("SetValue clamps to max", slider._df_svalue, 50)

-- thumb drag: the engine moves the pos and fires the reaction on the BAR
bar:SetPos(3)
mock.fireReaction("df_slider", {widget = bar})
eq("OnValueChanged fired with mapped value", got[#got], 25)
eq("GetValue reads the bar position", slider:GetValue(), 25)

print("== Slider: width re-clone (hit-map bake) ==")
local oldBar = bar
slider:SetWidth(240)
slider:RefreshBar()
eq("bar re-cloned on width change", slider._df_inner ~= oldBar, true)
eq("old bar destroyed", oldBar:IsValid(), false)
eq("steps survive the re-clone", slider._df_inner:GetStepsCount(), 8)
eq("value survives the re-clone", slider._df_inner:GetPos(), 3)
local sameBar = slider._df_inner
slider:RefreshBar()
eq("same width -> no re-clone", slider._df_inner == sameBar, true)

--------------------------------------------------------------------------------
print("== TextEntry: compose + enter/changed ==")
local entered, changed = nil, nil
local entry = DF:CreateTextEntry(panel, function(_, text) entered = text end, 140, 20, "En")
entry:SetPoint("topleft", panel, "topleft", 10, -40)
entry:SetText("start")
entry:Show()
local edit = entry._df_inner
eq("inner edit cloned", edit and edit._name, "DFEdit")
eq("buffered text flushed to the edit", edit:GetText().ws, "start")

entry:SetScript("OnTextChanged", function(_, text) changed = text end)
edit:SetText({ws = "typed"})   -- the player types; the engine fires the reaction
mock.fireReaction("df_edit_changed", {widget = edit})
eq("OnTextChanged carries the text", changed, "typed")
mock.fireReaction("df_edit_enter", {widget = edit})
eq("OnEnterPressed carries the text", entered, "typed")
eq("GetText reads the live edit", entry:GetText(), "typed")

--------------------------------------------------------------------------------
print("== Switch (no XDB) ==")
local swState = nil
local sw = DF:CreateSwitch(panel, function(_, s) swState = s end, false, 120, 18, "Rank")
sw:SetPoint("topleft", panel, "topleft", 10, -70)
sw:Show()
eq("off caption", sw._df_textBuf.text, "[  ] Rank")
sw:GetScript("OnClick")(sw, {button = "left"})
eq("click toggles on", sw:GetValue(), true)
eq("callback got the state", swState, true)
eq("on caption", sw._df_textBuf.text, "[x] Rank")
sw:SetValue(false)
eq("SetValue off", sw._df_textBuf.text, "[  ] Rank")

--------------------------------------------------------------------------------
print("== Dropdown (no XDB) ==")
local picked = nil
local drop = DF:CreateDropdown(panel, function()
	return {
		{label = "Alpha", value = "a"},
		{label = "Beta",  value = "b", onclick = function(_, v) picked = v end},
	}
end, "a", 150, 18, "Dd")
drop:SetPoint("topleft", panel, "topleft", 10, -100)
drop:Show()
eq("caption shows the selected label", drop._df_textBuf.text, "Alpha  v")
drop:Open()
eq("popup shown", drop._df_popup._df_shown, true)
eq("row 1 checked", drop._df_rows[1]._df_textBuf.text, "[Alpha]")
eq("row 2 plain", drop._df_rows[2]._df_textBuf.text, "Beta")
drop:_pick(2)
eq("pick closes the popup", drop._df_popup._df_shown, false)
eq("value updated", drop:GetValue(), "b")
eq("option onclick fired", picked, "b")
eq("caption follows", drop._df_textBuf.text, "Beta  v")

print(string.format("%d checks, %d failures", checks, fails))
os.exit(fails == 0 and 0 or 1)
