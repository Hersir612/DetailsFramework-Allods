-- DFProbe :: Scripts/Probe.lua
-- Phase 0 in-game smoke test of DetailsFramework-Allods. Materialises a panel + two
-- labels + a button through the SetPoint anchor resolver + backend, then verifies on
-- HARDWARE the things headless tests can't: that the widgets actually render where the
-- resolver says, and that click / hover reactions route back to the wrapper scripts.
-- Reports to the "Дополнения" chat channel.

local DF = LibStub("DetailsFramework-Allods")

local function say(s)
	pcall(userMods.SendSelfChatMessage, userMods.ToWString("[DFProbe] " .. tostring(s)), "notice")
end

local built = false
local function build()
	if (built) then return end
	if (not (DF and DF.Backend)) then say("ERROR: DetailsFramework-Allods not loaded"); return end

	local host
	if (mainForm) then
		local ok, h = pcall(mainForm.GetChildChecked, mainForm, "DFHost", false)
		if (ok) then host = h end
	end
	if (not host) then say("ERROR: DFHost not found on mainForm"); return end
	built = true

	local backend = DF.Backend
	backend:SetHost(host)
	backend:RegisterReactions()
	backend:EnableTick()

	-- top-level panel, anchored vs the screen, opened under the host
	local panel = DF:CreateFrame("panel", "DFProbePanel", nil)
	panel:SetPoint("topleft", 320, -220)
	panel:SetSize(320, 200)
	panel:SetBackgroundColor(0.05, 0.05, 0.08, 0.92)
	backend:Open(panel)

	-- title label (child of panel)
	local title = DF:CreateFrame("label", "DFProbeTitle", panel)
	title:SetPoint("topleft", panel, "topleft", 14, -12)
	title:SetSize(292, 22)
	title:SetText("DetailsFramework-Allods probe")
	title:Show()

	-- status label, anchored to the SIBLING title's bottom (cross-frame anchor)
	local status = DF:CreateFrame("label", "DFProbeStatus", panel)
	status:SetPoint("topleft", title, "bottomleft", 0, -8)
	status:SetSize(292, 22)
	status:SetText("click the button below")
	status:Show()

	-- button, anchored to the sibling status' bottom
	local clicks = 0
	local btn = DF:CreateFrame("button", "DFProbeBtn", panel)
	btn:SetPoint("topleft", status, "bottomleft", 0, -14)
	btn:SetSize(150, 26)
	btn:SetBackgroundColor(0.18, 0.20, 0.28, 1)
	btn:SetText("Click me")
	btn:SetScript("OnClick", function()
		clicks = clicks + 1
		status:SetText("clicks: " .. clicks)
		say("click #" .. clicks .. " routed OK")
	end)
	btn:SetScript("OnEnter", function() status:SetText("hovering (reaction routed)") end)
	btn:Show()

	-- Tier-1 Bar (meter-row primitive): a demo "DPS" bar filled to 62%
	local bar = DF:CreateBar(panel, "DFProbeBar", 240, 18)
	bar:SetPoint("topleft", btn, "bottomleft", 0, -14)
	bar:SetStatusBarColor(0.20, 0.55, 0.85, 1)
	bar:SetMinMaxValues(0, 100)
	bar:SetValue(62)
	bar:Show()

	-- Tier-1 input widgets: slider (native DiscreteSlider clone), text entry (native
	-- EditLine clone), switch and dropdown (proven-button composites)
	local slider = DF:CreateSlider(panel, 180, 20, 0, 100, 5, 40, function(_, v)
		status:SetText("slider: " .. tostring(v))
	end, "DFProbeSlider")
	slider:SetPoint("topleft", bar, "bottomleft", 0, -14)
	slider:Show()

	local entry = DF:CreateTextEntry(panel, function(_, text)
		status:SetText("entered: " .. text)
		say("entry committed: " .. text)
	end, 140, 20, "DFProbeEntry")
	entry:SetPoint("topleft", slider, "bottomleft", 0, -10)
	entry:SetText("edit me")
	entry:Show()

	local sw = DF:CreateSwitch(panel, function(_, s)
		status:SetText("switch: " .. tostring(s))
	end, true, 120, 18, "Toggle", "DFProbeSwitch")
	sw:SetPoint("topleft", entry, "bottomleft", 0, -10)
	sw:Show()

	local drop = DF:CreateDropdown(panel, function()
		return {
			{label = "First",  value = 1},
			{label = "Second", value = 2},
			{label = "Third",  value = 3},
		}
	end, 1, 150, 18, "DFProbeDrop")
	drop:SetPoint("topleft", sw, "bottomleft", 0, -10)
	drop:SetScript("OnValueChanged", function(_, v) status:SetText("dropdown: " .. tostring(v)) end)
	drop:Show()

	say("built OK. Expect a dark panel near top-center: title, status, button, a blue bar")
	say("~62% full, then the INPUT row: a draggable slider (status shows the value, 0-100")
	say("step 5), a typable edit ('edit me', Enter commits), a [x] Toggle switch, and a")
	say("dropdown opening a 3-option list. Each interaction updates the status line.")
end

-- avatar.* throws before login -> build on EVENT_AVATAR_CREATED
function DFProbe_OnAvatarCreated()
	pcall(build)
end
common.RegisterEventHandler(DFProbe_OnAvatarCreated, "EVENT_AVATAR_CREATED")

-- addon reloaded after login: avatar already exists, build now
local ok, exists = pcall(avatar.IsExist)
if (ok and exists) then pcall(build) end
