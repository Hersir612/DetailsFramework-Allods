-- Headless proof of the keystone: the SetPoint->absolute anchor resolver.
-- Run from repo root:  luajit tests/test_anchor.lua
-- No engine required — this validates stena #1 (anchoring) entirely offline.
--
-- Proves: 1-point + SetSize; WoW y-up -> Allods y-down offset flip (both directions);
-- sibling anchoring resolved through absolute space; SetAllPoints 2-point sizing;
-- center anchoring; and parent-relative SetPlacementPlain conversion.

-- load the library floor in ScriptFileRefs order (mimics the engine's load model)
dofile("fw.lua")
dofile("anchor.lua")
dofile("mixins.lua")

local DF = _G.DetailsFramework
assert(DF and DF.Anchor and DF.SetPointMixin, "library failed to load")

--------------------------------------------------------------------------------
-- test helpers
--------------------------------------------------------------------------------
local fails, checks = 0, 0
local function approx(a, b) return type(a) == "number" and math.abs(a - b) < 0.001 end
local function eq(label, got, want)
	checks = checks + 1
	if (approx(got, want)) then
		print(string.format("  ok   %-34s = %g", label, got))
	else
		fails = fails + 1
		print(string.format("  FAIL %-34s = %s (want %g)", label, tostring(got), want))
	end
end

local function makeFrame(parent)
	local f = {dframework = true}
	DF:Mixin(f, DF.FrameMixin)
	DF:Mixin(f, DF.SetPointMixin)
	DF:Mixin(f, DF.ScriptHookMixin)
	f._df_parent = parent
	return f
end

--------------------------------------------------------------------------------
-- scene
--------------------------------------------------------------------------------
-- root host = full screen (the only frame with a fixed absolute rect)
local root = {dframework = true, _df_rect = {left = 0, top = 0, w = 1920, h = 1080}}
DF:Mixin(root, DF.FrameMixin); root._df_parent = nil

-- panel: top-left of screen, inset (100,100), 400x300
local panel = makeFrame(root)
panel:SetPoint("topleft", root, "topleft", 100, -100)   -- WoW -100 y = 100 down
panel:SetSize(400, 300)

-- button: top-left of panel, inset (10, -40), 120x24  (parent = panel)
local button = makeFrame(panel)
button:SetPoint("topleft", panel, "topleft", 10, -40)
button:SetSize(120, 24)

-- label: hangs below the button via a SIBLING anchor (button.bottomleft), parent=panel
local label = makeFrame(panel)
label:SetPoint("topleft", button, "bottomleft", 0, -5)
label:SetSize(120, 20)

-- fill: SetAllPoints(panel) -> must derive size from the 2 points (parent=panel)
local fill = makeFrame(panel)
fill:SetAllPoints(panel)

-- centerBox: centered in panel, 50x50 (parent=panel)
local centerBox = makeFrame(panel)
centerBox:SetPoint("center", panel, "center", 0, 0)
centerBox:SetSize(50, 50)

-- tag: bottom-left anchored to panel's top-left with POSITIVE WoW y (upward), parent=root
local tag = makeFrame(root)
tag:SetPoint("bottomleft", panel, "topleft", 0, 5)       -- WoW +5 y = 5 up
tag:SetSize(30, 20)

--------------------------------------------------------------------------------
-- assertions: absolute rects (y-down screen space)
--------------------------------------------------------------------------------
print("absolute rects:")
local pr = panel:GetAbsoluteRect()
eq("panel.left", pr.left, 100); eq("panel.top", pr.top, 100); eq("panel.w", pr.w, 400); eq("panel.h", pr.h, 300)

local br = button:GetAbsoluteRect()
eq("button.left", br.left, 110); eq("button.top", br.top, 140); eq("button.w", br.w, 120); eq("button.h", br.h, 24)

local lr = label:GetAbsoluteRect()                       -- sibling-anchored to button.bottomleft(110,164) -5y
eq("label.left", lr.left, 110); eq("label.top", lr.top, 169)

local fr = fill:GetAbsoluteRect()                        -- SetAllPoints derived size
eq("fill.left", fr.left, 100); eq("fill.top", fr.top, 100); eq("fill.w", fr.w, 400); eq("fill.h", fr.h, 300)

local cr = centerBox:GetAbsoluteRect()
eq("center.left", cr.left, 275); eq("center.top", cr.top, 225)

local tr = tag:GetAbsoluteRect()                         -- +5 WoW y -> 5 ABOVE panel top
eq("tag.left", tr.left, 100); eq("tag.top", tr.top, 75)

--------------------------------------------------------------------------------
-- assertions: parent-relative placement (what SetPlacementPlain receives)
--------------------------------------------------------------------------------
print("parent-relative placement:")
local pp = panel:GetPlacement()
eq("panel.posX", pp.posX, 100); eq("panel.posY", pp.posY, 100); eq("panel.sizeX", pp.sizeX, 400)

local bp = button:GetPlacement()                          -- y flip: WoW -40 -> Allods +40
eq("button.posX", bp.posX, 10); eq("button.posY", bp.posY, 40)

local lp = label:GetPlacement()                           -- sibling anchor, expressed vs real parent (panel)
eq("label.posX", lp.posX, 10); eq("label.posY", lp.posY, 69)

local fp = fill:GetPlacement()
eq("fill.posX", fp.posX, 0); eq("fill.posY", fp.posY, 0); eq("fill.sizeX", fp.sizeX, 400); eq("fill.sizeY", fp.sizeY, 300)

local cp = centerBox:GetPlacement()
eq("center.posX", cp.posX, 175); eq("center.posY", cp.posY, 125)

--------------------------------------------------------------------------------
-- assertions: resolved GetWidth/GetHeight (declared vs computed)
--------------------------------------------------------------------------------
print("resolved sizes:")
eq("button:GetWidth()", button:GetWidth(), 120)           -- declared
eq("fill:GetWidth()", fill:GetWidth(), 400)               -- computed from 2 points
eq("fill:GetHeight()", fill:GetHeight(), 300)

--------------------------------------------------------------------------------
-- the resolver against the reference: the original implementation (constraint lists, a fresh
-- rect per frame, a fresh stack per resolve), kept here as the oracle, on random anchor graphs
--------------------------------------------------------------------------------
print("random anchor graphs against the reference resolver:")
local refResolve
do
	local FRAC = DF.Anchor.FRAC
	local function frac(point) return FRAC[point] or FRAC.topleft end
	local function solveAxis(cons, declaredSize)
		local n = #cons
		if (n == 0) then return 0, declaredSize end
		local f1, c1 = cons[1][1], cons[1][2]
		if (n >= 2) then
			for i = 2, n do
				local f2, c2 = cons[i][1], cons[i][2]
				if (f2 ~= f1) then
					local size = (c2 - c1) / (f2 - f1)
					return c1 - f1 * size, size
				end
			end
		end
		return c1 - f1 * (declaredSize or 0), declaredSize
	end
	local function resolveRect(frame, stack, memo)
		if (not frame) then return nil end
		if (frame._df_rect) then return frame._df_rect end
		if (memo[frame]) then return memo[frame] end
		if (stack[frame]) then return {left = 0, top = 0, w = frame._df_w or 0, h = frame._df_h or 0, cycle = true} end
		stack[frame] = true
		local points = frame._df_points
		local hCons, vCons = {}, {}
		if (not points or next(points) == nil) then
			local parent = frame:GetParent()
			local prect = parent and resolveRect(parent, stack, memo)
			hCons[1] = {0, prect and prect.left or 0}
			vCons[1] = {0, prect and prect.top or 0}
		else
			for _, p in pairs(points) do
				local rel = p.relativeTo or frame:GetParent()
				local rr = rel and resolveRect(rel, stack, memo)
				local rl, rt = rr and rr.left or 0, rr and rr.top or 0
				local rw, rh = rr and rr.w or 0, rr and rr.h or 0
				local rf = frac(p.relativePoint)
				local tx = rl + rf[1] * rw + (p.x or 0)
				local ty = rt + rf[2] * rh - (p.y or 0)
				local sf = frac(p.point)
				hCons[#hCons + 1] = {sf[1], tx}
				vCons[#vCons + 1] = {sf[2], ty}
			end
		end
		stack[frame] = nil
		local left, w = solveAxis(hCons, frame._df_w)
		local top, h = solveAxis(vCons, frame._df_h)
		local rect = {left = left, top = top, w = w or 0, h = h or 0}
		memo[frame] = rect
		return rect
	end
	refResolve = function(frame) return resolveRect(frame, {}, {}) end
end

local POINTS = {}
for name in pairs(DF.Anchor.FRAC) do POINTS[#POINTS + 1] = name end
table.sort(POINTS)
math.randomseed(20261008)
local function pick(t) return t[math.random(#t)] end
local mismatches, graphs = 0, 0
for g = 1, 60 do
	-- a tree of frames; each anchors to the root, its parent, or an EARLIER sibling (acyclic), with
	-- one or two points; some are left unanchored (the parent's top-left), some unsized
	local frames = {}
	for i = 1, 12 do
		local parent = (i == 1 or math.random() < 0.3) and root or frames[math.random(i - 1)]
		local f = makeFrame(parent)
		if (math.random() < 0.85) then f:SetSize(math.random(10, 300), math.random(10, 200)) end
		local nPoints = (math.random() < 0.7) and 1 or 2
		for _ = 1, nPoints do
			if (math.random() < 0.9) then
				local rel = (math.random() < 0.5) and parent or ((i > 1) and frames[math.random(i - 1)] or root)
				f:SetPoint(pick(POINTS), rel, pick(POINTS), math.random(-50, 50), math.random(-50, 50))
			end
		end
		frames[i] = f
	end
	graphs = graphs + 1
	for _, f in ipairs(frames) do
		local a, b = f:GetAbsoluteRect(), refResolve(f)
		if (not (approx(a.left, b.left) and approx(a.top, b.top) and approx(a.w, b.w) and approx(a.h, b.h))) then
			mismatches = mismatches + 1
			if (mismatches <= 3) then
				print(string.format("  mismatch in graph %d: got %g,%g %gx%g want %g,%g %gx%g", g, a.left, a.top, a.w, a.h, b.left, b.top, b.w, b.h))
			end
		end
		local pl, ref = f:GetPlacement(), f:GetParent()
		local pref = (ref == root) and {left = 0, top = 0} or refResolve(ref)
		if (not (approx(pl.posX, b.left - pref.left) and approx(pl.posY, b.top - pref.top))) then mismatches = mismatches + 1 end
	end
end
eq("graphs compared", graphs, 60)
eq("frames resolved differently from the reference", mismatches, 0)

--------------------------------------------------------------------------------
-- what a resolve allocates: nothing, once the frames' scratch tables exist
--------------------------------------------------------------------------------
print("allocation per resolve:")
do
	-- the interpreter's own allocations, not the compiler's: a trace compiled inside the loop is
	-- a few KB of GC-counted memory that has nothing to do with what the resolver allocates
	local jit = rawget(_G, "jit")
	if (jit) then jit.off(); jit.flush() end
	local out = {}
	DF.Anchor.ResolveLocal(label, out)   -- warm: the scratch rects of the chain exist now
	collectgarbage("stop")
	local kb0 = collectgarbage("count")
	for _ = 1, 1000 do DF.Anchor.ResolveLocal(label, out) end
	local kb = collectgarbage("count") - kb0
	collectgarbage("restart")
	print(string.format("  · %.2f KB for 1000 resolves of a three-deep chain", kb))
	checks = checks + 1
	if (kb < 1) then print("  ok   a resolve allocates nothing")
	else fails = fails + 1; print(string.format("  FAIL a resolve allocates nothing: %.2f KB per 1000", kb)) end
	-- SetPoint rewrites the point's record in place
	local kb1 = collectgarbage("count")
	collectgarbage("stop")
	for i = 1, 1000 do label:SetPoint("topleft", button, "bottomleft", i % 7, -5) end
	local kbp = collectgarbage("count") - kb1
	collectgarbage("restart")
	print(string.format("  · %.2f KB for 1000 SetPoints on an anchored frame", kbp))
	checks = checks + 1
	if (kbp < 1) then print("  ok   SetPoint allocates nothing")
	else fails = fails + 1; print(string.format("  FAIL SetPoint allocates nothing: %.2f KB per 1000", kbp)) end
	label:SetPoint("topleft", button, "bottomleft", 0, -5)
end

--------------------------------------------------------------------------------
print(string.format("\n%d checks, %d failures", checks, fails))
os.exit(fails == 0 and 0 or 1)
