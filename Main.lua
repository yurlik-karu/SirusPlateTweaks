----------------------------------------------------------------------
-- Sirus Plate Tweaks 1.15.2
-- Overlay for the built-in (Dragonflight-style) Sirus nameplates.
-- NO hooks and NO writes into Blizzard tables (avoids taint / blocked actions):
-- everything is drawn by our own frames anchored to the Blizzard plates and
-- refreshed from one polling frame.
----------------------------------------------------------------------
local format, floor = string.format, math.floor
local GetTime = GetTime

SPT = SPT or {}

SPT.defaults = {
	-- numbers: cur | curmax | pct | curpct | off
	hpMode = "cur", -- other units
	mpMode = "cur", -- mana of other units
	mana = "friendly", -- friendly | all | off
	selfHpMode = "curmax",
	selfMpMode = "curmax",
	font = 0,
	-- plates
	barsEnemy = true,
	barsFriendly = false,
	barWidth = 130,
	barHeight = 14,
	borderSize = 1, -- border thickness for all our frames, 0 = no border
	indicators = true, -- raid target marks + group leader icon next to the plate
	indSize = 16,
	instants = true, -- brief icons of instant casts next to the cast line
	instTime = 1.5, -- seconds an instant-cast icon stays
	hideBlizzBars = true, -- hide the stock HP bar on plates where we draw no bar of our own (friendly ones)
	hideSelfMana = true, -- hide the stock mana bar of the personal plate
	selfBarWidth = 130,
	selfBarHeight = 14,
	selfPos = "below", -- personal plate: below | above (above = shifted up by selfOffset px)
	selfOffset = 170,
	numPos = "left", -- HP/MP text inside the bar: left | right (name goes to the other side)
	lvlPos = "right", -- level next to the bar: left | right
	stackMode = "together", -- together: all plates are one pile; separate: enemies and friends are spread independently
	stackEn = true, stackFp = true, stackFn = true, -- who is spread: enemies / friendly players / friendly NPCs and pets
	stackDir = "both", -- both | up | down
	stackTarget = true, -- the selected target keeps its place
	stackSmooth = 0.35, -- how fast plates slide to their new place (1 = at once)
	plateDown = 0, -- lower our plates by this many px (leaves room for quest markers above)
	stack = true, -- push overlapping enemy plates apart (our own layout, the engine option is not used)
	stackGap = 4, -- minimal gap between plates, px
	stackMax = 120, -- a plate is never moved further than this, px
	namePos = "inside", -- enemy name: inside | above | below the bar
	nameWidth = 160, -- width of the name when it is not inside the bar (cut with ".." if longer)
	showLevel = true,
	showMarks = true, -- elite / rare markers
	combatColors = true, -- blue = not in combat, red = in combat, orange = aggro on me
	role = "auto", -- auto | dps | tank
	targetScale = 1.0,
	nonTargetAlpha = 0.8,
	hideCombo = true,
	-- auras
	hots = true,
	dots = true,
	maxdur = 40,
	maxicons = 6,
	iconsize = 20,
	auraPos = "center", -- left | center | right
	timerMode = "own", -- own | system | off
	hideBlizzAuras = true,
	castEnemy = true, -- own cast line (icon + text) under enemy plates
	castFriendly = true, -- own cast line under friendly plates
}
local defaults = SPT.defaults

-- every colour the addon uses: key, label, r, g, b  (editable in /spt -> Цвета)
SPT.colorDefs = {
	{"selfHp", "HP игрока", 0.2, 0.85, 0.2},
	{"mana", "Мана (цифры)", 0.4, 0.8, 1},
	{"notCombat", "Моб не в бою", 0.3, 0.5, 1},
	{"combat", "Моб в бою", 1, 0.1, 0.1},
	{"aggro", "Агро на мне (урон)", 1, 0.5, 0},
	{"tankSafe", "Танк: агро держу", 0.2, 0.85, 0.2},
	{"tankWarn", "Танк: теряю агро", 1, 0.9, 0},
	{"tankLoose", "Танк: почти потерял", 1, 0.5, 0},
	{"tapped", "Чужой / серый моб", 0.6, 0.6, 0.6},
	{"npcName", "Имя моба", 1, 1, 1},
	{"border", "Рамка полоски", 0, 0, 0},
	{"targetHl", "Рамка цели", 1, 1, 1},
	{"elite", "Рамка: элита", 1, 0.82, 0},
	{"rare", "Рамка: редкий", 0.75, 0.85, 1},
	{"rareelite", "Рамка: редкая элита", 0.8, 0.4, 1},
	{"boss", "Рамка: босс", 1, 0.4, 0.1},
	{"castNormal", "Каст", 1, 0.75, 0.1},
	{"castChannel", "Канал", 0.3, 0.9, 0.4},
	{"castNoInt", "Некастуемый", 0.6, 0.6, 0.6},
	{"lvlRed", "Ур.: +5 и выше / ??", 1, 0.1, 0.1},
	{"lvlOrange", "Ур.: +3..+4", 1, 0.5, 0.25},
	{"lvlYellow", "Ур.: равный", 1, 1, 0},
	{"lvlGreen", "Ур.: ниже", 0.25, 0.75, 0.25},
	{"lvlGray", "Ур.: серый", 0.6, 0.6, 0.6},
}
SPT.cver = 0 -- bumped when a colour changes (invalidates cached texts)

local DB
local function C(key)
	local c = DB.colors[key]
	return c[1], c[2], c[3]
end
local S = setmetatable({}, {__mode = "k"}) -- state per Blizzard UnitFrame
local BAR_TEX = "Interface\\TargetingFrame\\UI-StatusBar"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local STRATA = {"BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN"}
local failed
local greenRange = 5
local selScale = 1 -- the client already scales the selected plate by this (nameplateSelectedScale)

---------------------------------------------------------------------
-- helpers
---------------------------------------------------------------------
local function Short(n)
	n = n or 0
	if n >= 1000000 then
		return format("%.2fM", n / 1000000)
	elseif n >= 10000 then
		return format("%.1fk", n / 1000)
	elseif n >= 1000 then
		return format("%.2fk", n / 1000)
	end
	return tostring(floor(n))
end

local function Fmt(mode, cur, max)
	if mode == "cur" then
		return Short(cur)
	elseif mode == "curmax" then
		return Short(cur) .. " / " .. Short(max)
	elseif mode == "pct" then
		return format("%d%%", floor(cur / max * 100 + 0.5))
	elseif mode == "curpct" then
		return Short(cur) .. " " .. format("%d%%", floor(cur / max * 100 + 0.5))
	end
	return nil
end

local function Hex(r, g, b)
	return format("|cff%02x%02x%02x", floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5))
end

local function PowerColor(unit)
	local ptype, token = UnitPowerType(unit)
	if ptype == 0 then
		return C("mana")
	end
	local c = (token and PowerBarColor[token]) or PowerBarColor[ptype] or PowerBarColor["MANA"] or {r = 0.2, g = 0.4, b = 1}
	return c.r, c.g, c.b
end

local function SetFS(fs, size)
	size = size + DB.font
	if fs.sz ~= size then
		fs:SetFont(fs.path, size, "OUTLINE")
		fs.sz = size
	end
end

-- root frame position = clamp shift (dy) + stacking shift (sy)
local function PlaceRoot(st)
	local y = (st.dy or 0) + (st.sy or 0) - (DB.plateDown or 0)
	if st.ry ~= y then
		st.ry = y
		st.root:ClearAllPoints()
		st.root:SetPoint("CENTER", st.uf.healthBar, "CENTER", 0, y)
	end
end

local function NewFS(parent, uf, size, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	fs.path = (uf.name and uf.name:GetFont()) or STANDARD_TEXT_FONT
	fs:SetFont(fs.path, size, "OUTLINE")
	fs.sz = size
	fs:SetJustifyH(justify or "CENTER")
	return fs
end

-- strata and level of a frame and all frames below it; the relative levels inside the tree are kept
-- (children do not follow a later change of the parent)
local function SetStrataTree(root, strata, base)
	local list = {}
	local base0 = root:GetFrameLevel()
	local function walk(f)
		list[#list + 1] = {f, f:GetFrameLevel() - base0}
		local kids = {f:GetChildren()}
		for i = 1, #kids do
			walk(kids[i])
		end
	end
	walk(root)
	for i = 1, #list do
		local f, rel = list[i][1], list[i][2]
		pcall(f.SetFrameStrata, f, strata)
		pcall(f.SetFrameLevel, f, math.max(0, base + rel))
	end
end

-- name of a plate without our bar: the stock one, or (when plates are lowered) our own copy of it
local function NameRef(st, uf)
	if st.fnameOn then
		return st.fname
	end
	return uf.name
end

local function HideFName(st)
	if st.fnameOn then
		st.fnameOn = false
		st.fname:Hide()
	end
end

local function AnchorFName(st, uf)
	local fs = st.fname
	if not fs then
		return
	end
	local y = -(DB.plateDown or 0) + (st.sy or 0)
	if st.fnY ~= y then
		st.fnY = y
		fs:ClearAllPoints()
		fs:SetPoint("CENTER", uf.name, "CENTER", 0, y)
	end
end

local function ShowFName(st, uf)
	local down = DB.plateDown or 0
	if not uf.name:IsShown() then
		HideFName(st)
		return
	end
	local fs = st.fname
	if not fs then
		fs = st.root:CreateFontString(nil, "OVERLAY")
		fs:SetJustifyH("CENTER")
		st.fname = fs
	end
	local path, size, flags = uf.name:GetFont()
	local fkey = tostring(path) .. tostring(size) .. tostring(flags)
	if st.fnKey ~= fkey and path then
		st.fnKey = fkey
		fs:SetFont(path, size or 12, flags)
	end
	AnchorFName(st, uf)
	fs:SetText(uf.name:GetText() or "")
	fs:SetTextColor(uf.name:GetTextColor())
	fs:Show()
	st.fnameOn = true
	if uf.name:GetAlpha() > 0 then
		uf.name:SetAlpha(0)
	end
	st.hidName = true
end

local function Show(obj, flag)
	if flag then
		if not obj:IsShown() then
			obj:Show()
		end
	elseif obj:IsShown() then
		obj:Hide()
	end
end

---------------------------------------------------------------------
-- role / threat / colours
---------------------------------------------------------------------
local RF_NAME
local function IsTank()
	if DB.role == "tank" then
		return true
	elseif DB.role == "dps" then
		return false
	end
	local _, class = UnitClass("player")
	local form = GetShapeshiftForm() or 0
	if class == "DRUID" then
		return form == 1
	elseif class == "WARRIOR" or class == "DEATHKNIGHT" then
		return form == 2
	elseif class == "PALADIN" then
		RF_NAME = RF_NAME or GetSpellInfo(25780)
		return RF_NAME and UnitBuff("player", RF_NAME) ~= nil
	end
	return false
end


-- 0..3 like UnitThreatSituation, with fallbacks (training dummies, etc.)
local function ThreatStatus(token)
	local tt = token .. "target"
	if UnitExists(tt) and UnitIsUnit(tt, "player") then
		return 3
	end
	local s = UnitThreatSituation("player", token)
	if not s and UnitIsUnit(token, "target") then
		s = UnitThreatSituation("player", "target")
	end
	return s or 0
end

local function CombatColor(token, tank)
	if not UnitAffectingCombat("player") then
		return nil
	end
	if not UnitAffectingCombat(token) then
		return C("notCombat")
	end
	local status = ThreatStatus(token)
	if tank then
		return C((status >= 3 and "tankSafe") or (status == 2 and "tankWarn") or (status == 1 and "tankLoose") or "combat")
	end
	return C(status >= 2 and "aggro" or "combat")
end

local function BarColor(st, token, tank, isPlayer)
	if isPlayer then
		local c = st.class and RAID_CLASS_COLORS[st.class]
		if c then
			return c.r, c.g, c.b
		end
	end
	if UnitCanAttack("player", token) then
		if UnitIsTapped(token) and not UnitIsTappedByPlayer(token) then
			return C("tapped")
		end
		if DB.combatColors and not isPlayer then
			local r, g, b = CombatColor(token, tank)
			if r then
				return r, g, b
			end
		end
	end
	return UnitSelectionColor(token)
end

local function LevelColor(level)
	if level <= 0 then
		return C("lvlRed")
	end
	local diff = level - UnitLevel("player")
	if diff >= 5 then
		return C("lvlRed")
	elseif diff >= 3 then
		return C("lvlOrange")
	elseif diff >= -2 then
		return C("lvlYellow")
	elseif -diff <= greenRange then
		return C("lvlGreen")
	end
	return C("lvlGray")
end

-- symbol, colour key
local CLASS_MARK = {
	elite = {"+", "elite"},
	rare = {"R", "rare"},
	rareelite = {"R+", "rareelite"},
	worldboss = {"+", "boss"},
}

---------------------------------------------------------------------
-- state creation
---------------------------------------------------------------------
local function MakeIcon(parent, uf)
	local ic = CreateFrame("Frame", nil, parent)
	ic.tex = ic:CreateTexture(nil, "ARTWORK")
	ic.tex:SetAllPoints()
	ic.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	ic.bd = CreateFrame("Frame", nil, ic)
	ic.bd:SetPoint("TOPLEFT", -1, 1)
	ic.bd:SetPoint("BOTTOMRIGHT", 1, -1)
	ic.bd:SetBackdrop({edgeFile = WHITE, edgeSize = 1})
	ic.bd:SetBackdropBorderColor(0, 0, 0, 1)
	ic.cd = CreateFrame("Cooldown", nil, ic)
	ic.cd:SetAllPoints()
	ic.txt = CreateFrame("Frame", nil, ic)
	ic.txt:SetAllPoints()
	ic.txt:SetFrameLevel(ic:GetFrameLevel() + 3)
	ic.count = NewFS(ic.txt, uf, 9, "RIGHT")
	ic.count:SetPoint("BOTTOMRIGHT", 1, 0)
	ic.time = NewFS(ic.txt, uf, 10, "CENTER")
	ic.time:SetPoint("CENTER", 0, 0)
	return ic
end

local function Border(parent, off)
	local b = CreateFrame("Frame", nil, parent)
	b:SetPoint("TOPLEFT", -off, off)
	b:SetPoint("BOTTOMRIGHT", off, -off)
	b:SetBackdrop({edgeFile = WHITE, edgeSize = 1})
	b:SetBackdropBorderColor(0, 0, 0, 1)
	return b
end

-- change thickness of a Border() frame; size 0 hides it (edge = thickness of the drawn ring)
local function SetBorder(b, size, edge, keepVisible)
	edge = edge or size
	local key = size .. "/" .. edge
	if b.bkey ~= key then
		b.bkey = key
		if size <= 0 then
			if not keepVisible then
				b:Hide()
			end
		else
			local parent = b:GetParent()
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", parent, "TOPLEFT", -size, size)
			b:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", size, -size)
			b:SetBackdrop({edgeFile = WHITE, edgeSize = edge})
			if not keepVisible then
				b:Show()
			end
		end
	end
end

local function CreateState(uf)
	local st = {}
	local hb = uf.healthBar
	local base = hb:GetFrameLevel()

	-- tiny root frame in the centre of the Blizzard bar (scaling happens around it)
	st.root = CreateFrame("Frame", nil, uf)
	st.root:SetWidth(1)
	st.root:SetHeight(1)
	st.root:SetPoint("CENTER", hb, "CENTER", 0, 0)
	st.root:SetFrameLevel(base + 1)

	local bar = CreateFrame("StatusBar", nil, st.root)
	bar:SetPoint("CENTER", st.root, "CENTER", 0, 0)
	bar:SetWidth(130)
	bar:SetHeight(14)
	bar:SetFrameLevel(base + 2)
	bar:SetStatusBarTexture(BAR_TEX)
	bar.bg = bar:CreateTexture(nil, "BACKGROUND")
	bar.bg:SetAllPoints()
	bar.bg:SetTexture(0, 0, 0, 0.7)
	bar.hl = Border(bar, 2) -- target highlight (white, 2px)
	bar.hl:SetBackdropBorderColor(1, 1, 1, 1)
	bar.hl:Hide()
	bar.border = Border(bar, 1)
	bar.txtFrame = CreateFrame("Frame", nil, bar)
	bar.txtFrame:SetAllPoints()
	bar.txtFrame:SetFrameLevel(base + 6)
	bar.text = NewFS(bar.txtFrame, uf, 9, "LEFT")
	bar.text:SetPoint("LEFT", bar, "LEFT", 3, 0)
	bar.name = NewFS(bar.txtFrame, uf, 9, "RIGHT")
	bar.name:SetPoint("RIGHT", bar, "RIGHT", -3, 0)
	-- invisible box for the name when it sits above / below the bar (auras and cast line anchor to it)
	bar.nbox = CreateFrame("Frame", nil, bar)
	bar.nbox:SetWidth(160)
	bar.nbox:SetHeight(12)
	bar.nbox:SetPoint("BOTTOM", bar, "TOP", 0, 2)
	bar.level = NewFS(bar.txtFrame, uf, 9, "LEFT")
	bar.level:SetPoint("LEFT", bar, "RIGHT", 4, 0)
	st.bar = bar

	-- numbers (plates without our bar)
	st.side = NewFS(st.root, uf, 9, "CENTER")

	-- cast line: icon + bar with text
	local cast = CreateFrame("Frame", nil, st.root)
	cast:SetFrameLevel(base + 3)
	cast:SetWidth(110)
	cast:SetHeight(12)
	cast.ih = CreateFrame("Frame", nil, cast)
	cast.ih:SetWidth(12)
	cast.ih:SetHeight(12)
	cast.ih:SetPoint("LEFT", cast, "LEFT", 0, 0)
	cast.icon = cast.ih:CreateTexture(nil, "ARTWORK")
	cast.icon:SetAllPoints()
	cast.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	cast.ih.border = Border(cast.ih, 1)
	cast.bar = CreateFrame("StatusBar", nil, cast)
	cast.bar:SetPoint("TOPLEFT", cast.ih, "TOPRIGHT", 3, 0)
	cast.bar:SetPoint("BOTTOMRIGHT", cast, "BOTTOMRIGHT", 0, 0)
	cast.bar:SetStatusBarTexture(BAR_TEX)
	cast.bar.bg = cast.bar:CreateTexture(nil, "BACKGROUND")
	cast.bar.bg:SetAllPoints()
	cast.bar.bg:SetTexture(0, 0, 0, 0.7)
	cast.bar.border = Border(cast.bar, 1)
	cast.tf = CreateFrame("Frame", nil, cast.bar)
	cast.tf:SetAllPoints()
	cast.tf:SetFrameLevel(cast.bar:GetFrameLevel() + 2)
	cast.text = NewFS(cast.tf, uf, 8, "LEFT")
	cast.text:SetPoint("LEFT", cast.bar, "LEFT", 3, 0)
	cast.shield = cast:CreateTexture(nil, "OVERLAY")
	cast.shield:SetTexture("Interface\\CastingBar\\UI-CastingBar-Arena-Shield")
	cast.shield:SetWidth(14)
	cast.shield:SetHeight(14)
	cast.shield:SetPoint("LEFT", cast, "RIGHT", 3, 0)
	cast.shield:Hide()
	cast:Hide()
	st.cast = cast

	-- icons of instant casts (up to 3), to the right of the cast line
	st.inst = CreateFrame("Frame", nil, st.root)
	st.inst:SetWidth(1)
	st.inst:SetHeight(1)
	st.inst:SetFrameLevel(base + 3)
	st.inst:SetPoint("LEFT", cast, "RIGHT", 22, 0)
	st.instIcons = {}
	for i = 1, 3 do
		local f = CreateFrame("Frame", nil, st.inst)
		f:SetWidth(12)
		f:SetHeight(12)
		f.tex = f:CreateTexture(nil, "ARTWORK")
		f.tex:SetAllPoints()
		f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		f.border = Border(f, 1)
		f:Hide()
		st.instIcons[i] = f
	end

	-- raid mark / leader icons
	st.indF = CreateFrame("Frame", nil, st.root)
	st.indF:SetFrameLevel(base + 7)
	st.indF:SetWidth(1)
	st.indF:SetHeight(1)
	st.indF:SetPoint("CENTER", st.root, "CENTER", 0, 0)
	st.mark = st.indF:CreateTexture(nil, "OVERLAY")
	st.mark:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
	st.mark:Hide()
	st.lead = st.indF:CreateTexture(nil, "OVERLAY")
	st.lead:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
	st.lead:Hide()

	-- own auras row
	st.aur = CreateFrame("Frame", nil, st.root)
	st.aur:SetWidth(1)
	st.aur:SetHeight(1)
	st.aur:SetFrameLevel(base + 4)
	st.icons = {}
	st.rec = {}
	for i = 1, 16 do
		st.rec[i] = {}
	end
	st.order = {}

	-- personal plate: name, hp, mp
	local pb = CreateFrame("StatusBar", nil, st.root)
	pb:SetPoint("CENTER", st.root, "CENTER", 0, 0)
	pb:SetWidth(130)
	pb:SetHeight(14)
	pb:SetFrameLevel(base + 2)
	pb:SetStatusBarTexture(BAR_TEX)
	pb.bg = pb:CreateTexture(nil, "BACKGROUND")
	pb.bg:SetAllPoints()
	pb.bg:SetTexture(0, 0, 0, 0.7)
	pb.border = Border(pb, 1)
	pb.tf = CreateFrame("Frame", nil, pb)
	pb.tf:SetAllPoints()
	pb.tf:SetFrameLevel(base + 6)
	pb.text = NewFS(pb.tf, uf, 9, "CENTER")
	pb.text:SetPoint("CENTER", pb, "CENTER", 0, 0)
	pb:Hide()
	st.pbar = pb
	st.selfMP = NewFS(st.root, uf, 10, "CENTER")
	st.selfMP:SetPoint("TOP", pb, "BOTTOM", 0, -2)
	st.selfName = NewFS(st.root, uf, 12, "CENTER")
	st.selfName:SetPoint("BOTTOM", pb, "TOP", 0, 2)

	return st
end

---------------------------------------------------------------------
-- auras
---------------------------------------------------------------------
local function ShowAuras(st, uf, token, friendly, wanted, anchor, ref, drawBar)
	local aur = st.aur
	if not wanted then
		Show(aur, false)
		return
	end
	local filter = friendly and "HELPFUL|PLAYER" or "HARMFUL|PLAYER"
	local hidden = DB.hidden
	local n = 0
	for i = 1, 40 do
		local name, _, tex, count, _, duration, expires = UnitAura(token, i, filter)
		if not name then
			break
		end
		if duration and duration > 0 and not hidden[name] and (not friendly or duration <= DB.maxdur) then
			-- the server sometimes sends the same aura twice: keep one per name (the later expiration)
			local dup
			for k = 1, n do
				if st.rec[k].name == name then
					dup = st.rec[k]
					break
				end
			end
			if dup then
				if expires > dup.exp then
					dup.tex, dup.count, dup.dur, dup.exp = tex, count, duration, expires
				end
			elseif n < 16 then
				n = n + 1
				local r = st.rec[n]
				r.name, r.tex, r.count, r.dur, r.exp = name, tex, count, duration, expires
			end
		end
	end

	local order = st.order
	for i = 1, n do
		order[i] = i
		local j = i
		while j > 1 and st.rec[order[j - 1]].exp > st.rec[order[j]].exp do
			order[j - 1], order[j] = order[j], order[j - 1]
			j = j - 1
		end
	end
	local shown = math.min(n, DB.maxicons)

	local size = DB.iconsize
	local pos = DB.auraPos
	local key = pos .. tostring(ref) .. tostring(anchor)
	if st.akey ~= key then
		st.akey = key
		st.shown = nil
		aur:ClearAllPoints()
		local h = (pos == "left" and "LEFT") or (pos == "right" and "RIGHT") or ""
		if h == "" then
			aur:SetPoint("BOTTOM", anchor, "TOP", 0, 2)
		else
			local dy = 2
			aur:SetPoint("BOTTOM" .. h, ref, "TOP" .. h, 0, dy)
		end
	end

	-- plate clamped to the top edge of the screen: slide our whole plate down so the icons stay visible
	if drawBar then
		local top = anchor:GetTop()
		local dy = st.dy or 0
		local want = 0
		if top and shown > 0 then
			local sc = aur:GetEffectiveScale()
			local limit = UIParent:GetTop() * UIParent:GetEffectiveScale()
			local unshifted = top * anchor:GetEffectiveScale() - dy * sc
			local need = unshifted + (size + 6) * sc - limit
			if need > 0 then
				want = -need / sc
			end
		end
		if math.abs(want - dy) > 0.5 then
			st.dy = want
			PlaceRoot(st)
		end
	end

	local mode = DB.timerMode
	local now = GetTime()
	for i = 1, math.max(shown, #st.icons) do
		local ic = st.icons[i]
		if i <= shown then
			if not ic then
				ic = MakeIcon(aur, uf)
				st.icons[i] = ic
			end
			local r = st.rec[order[i]]
			ic:SetWidth(size)
			ic:SetHeight(size)
			if st.shown ~= shown or ic.size ~= size then
				ic:ClearAllPoints()
				local v = "BOTTOM"
				if pos == "left" then
					ic:SetPoint(v .. "LEFT", aur, v .. "LEFT", (i - 1) * (size + 3), 0)
				elseif pos == "right" then
					ic:SetPoint(v .. "RIGHT", aur, v .. "RIGHT", -(i - 1) * (size + 3), 0)
				else
					ic:SetPoint(v, aur, v, (i - (shown + 1) / 2) * (size + 3), 0)
				end
				ic.size = size
			end
			if ic.tmode ~= mode then
				ic.tmode = mode
				local sys = (mode == "system")
				ic.cd.noCooldownCount = (not sys) or nil
				if ic.cd.SetHideCountdownNumbers then
					ic.cd:SetHideCountdownNumbers(not sys)
				end
				ic.exp = nil
			end
			SetBorder(ic.bd, DB.borderSize)
			ic.bd:SetBackdropBorderColor(C("border"))
			ic.tex:SetTexture(r.tex)
			if r.count and r.count > 1 then
				ic.count:SetText(r.count)
			else
				ic.count:SetText("")
			end
			if ic.exp ~= r.exp and CooldownFrame_SetTimer then
				CooldownFrame_SetTimer(ic.cd, r.exp - r.dur, r.dur, 1)
				ic.exp = r.exp
			end
			if mode == "own" then
				local left = r.exp - now
				ic.time:SetText((left <= 0 and "") or (left >= 60 and format("%.2f\208\188", left / 60)) or (left >= 10 and floor(left)) or format("%.1f", left))
			else
				ic.time:SetText("")
			end
			SetFS(ic.time, 10)
			SetFS(ic.count, 9)
			ic:Show()
		elseif ic then
			ic:Hide()
			ic.exp = nil
		end
	end
	st.shown = shown
	Show(aur, shown > 0)
end

---------------------------------------------------------------------
-- casts
---------------------------------------------------------------------
local function Fit(fs, str, maxw)
	fs:SetText(str)
	if fs:GetStringWidth() <= maxw then
		return
	end
	local t = str
	while #t > 0 do
		local i = #t
		while i > 1 and t:byte(i) >= 128 and t:byte(i) < 192 do -- step back over UTF-8 continuation bytes
			i = i - 1
		end
		t = t:sub(1, i - 1)
		fs:SetText(t .. "..")
		if fs:GetStringWidth() <= maxw then
			return
		end
	end
end

local CAST_PARTS = {"BorderShield", "Icon", "Text", "Border", "Spark", "Flash", "TextBorder", "Shield"}
local function SetBlizzCast(uf, hide)
	local cb = uf.castBar
	if not cb then
		return
	end
	local a = hide and 0 or 1
	if cb:GetAlpha() ~= a then
		cb:SetAlpha(a)
	end
	for i = 1, #CAST_PARTS do
		local o = cb[CAST_PARTS[i]]
		if o and o.GetAlpha and o:GetAlpha() ~= a then
			o:SetAlpha(a)
		end
	end
end

-- instant casts seen in the combat log, per source GUID: {tex, expire}
local instants = {}
local plateTok = {}

local function UpdateInstants(st, h, casting)
	local list = DB.instants and instants[st.guid]
	local now = GetTime()
	local n = 0
	if list then
		local j = 0
		for i = 1, #list do
			local e = list[i]
			if e.t > now then
				j = j + 1
				list[j] = e
			end
		end
		for i = #list, j + 1, -1 do
			list[i] = nil
		end
		n = j
	end
	-- while casting: to the right of the cast line; otherwise centred under the plate
	local mode = casting and "c" or "i"
	if st.instMode ~= mode then
		st.instMode = mode
		st.inst:ClearAllPoints()
		if casting then
			st.inst:SetPoint("LEFT", st.cast, "RIGHT", 22, 0)
		else
			st.inst:SetPoint("CENTER", st.cast, "CENTER", 0, 0)
		end
	end
	local bs = DB.borderSize
	for i = 1, 3 do
		local f = st.instIcons[i]
		if i <= n then
			f:SetWidth(h)
			f:SetHeight(h)
			f:ClearAllPoints()
			if casting then
				f:SetPoint("LEFT", st.inst, "LEFT", (i - 1) * (h + 2), 0)
			else
				f:SetPoint("CENTER", st.inst, "CENTER", (i - (n + 1) / 2) * (h + 2), 0)
			end
			f.tex:SetTexture(list[i].tex)
			SetBorder(f.border, bs)
			f.border:SetBackdropBorderColor(C("border"))
			f:Show()
		else
			f:Hide()
		end
	end
end

local function UpdateCast(st, uf, token, drawBar, friendly)
	local cast = st.cast
	if not (friendly and DB.castFriendly or (not friendly and DB.castEnemy)) then
		if st.hidCast then
			SetBlizzCast(uf, false)
			st.hidCast = false
		end
		Show(cast, false)
		Show(st.inst, false)
		return
	end
	SetBlizzCast(uf, true)
	st.hidCast = true

	-- position: under our bar, or under the numbers line (always, so instant icons have a place too)
	local hb = uf.healthBar
	local rel, dy
	if drawBar then
		rel, dy = st.bar, -3
		if DB.namePos == "below" then
			rel, dy = st.bar.nbox, -2 -- bar, then the name, then the cast line
		end
	else
		rel = (st.side:IsShown() and st.side) or ((not hb:IsShown() and uf.name:IsShown()) and NameRef(st, uf)) or hb
		dy = -2
	end
	if st.castRel ~= rel then
		st.castRel = rel
		cast:ClearAllPoints()
		cast:SetPoint("TOP", rel, "BOTTOM", 0, dy)
	end
	local w, h = DB.barWidth, 12 + DB.font
	if st.cw ~= w or st.ch ~= h then
		st.cw, st.ch = w, h
		cast:SetWidth(w)
		cast:SetHeight(h)
		cast.ih:SetWidth(h)
		cast.ih:SetHeight(h)
		st.castKey = nil
	end
	local r = {UnitCastingInfo(token)}
	local chan = false
	if not r[1] then
		r = {UnitChannelInfo(token)}
		chan = r[1] and true or false
	end
	local name, tex, s, e = r[1], r[4], r[5], r[6]
	Show(st.inst, true)
	UpdateInstants(st, h, (name and s and e) and true or false)
	if not name or not s or not e then
		Show(cast, false)
		return
	end
	local notInt = chan and r[8] or r[9]

	local bs = DB.borderSize
	SetBorder(cast.bar.border, bs)
	SetBorder(cast.ih.border, bs)
	local cr, cg, cb = C("border")
	cast.bar.border:SetBackdropBorderColor(cr, cg, cb, 1)
	cast.ih.border:SetBackdropBorderColor(cr, cg, cb, 1)
	cast.icon:SetTexture(tex)
	local dur = e - s
	local now = GetTime() * 1000
	cast.bar:SetMinMaxValues(0, dur)
	cast.bar:SetValue(chan and (e - now) or (now - s))
	if notInt then
		cast.shield:SetWidth(h + 2)
		cast.shield:SetHeight(h + 2)
		cast.shield:Show()
	else
		cast.shield:Hide()
	end
	if notInt then
		cast.bar:SetStatusBarColor(C("castNoInt"))
	elseif chan then
		cast.bar:SetStatusBarColor(C("castChannel"))
	else
		cast.bar:SetStatusBarColor(C("castNormal"))
	end
	SetFS(cast.text, 8)
	local key = name .. "|" .. w .. "|" .. DB.font
	if st.castKey ~= key then
		st.castKey = key
		Fit(cast.text, name, w - h - 10)
	end
	Show(cast, true)
end

---------------------------------------------------------------------
-- plate update
---------------------------------------------------------------------
-- hide / restore pieces of the Blizzard plate that would stick out around our own drawing
local function BlizzPiece(st, uf, key, hide)
	local o = uf[key]
	if not o or not o.SetAlpha then
		return
	end
	st.orig = st.orig or {}
	if hide then
		if st.orig[key] == nil then
			st.orig[key] = o:GetAlpha()
		end
		if o:GetAlpha() ~= 0 then
			o:SetAlpha(0)
		end
	elseif st.orig[key] ~= nil then
		o:SetAlpha(st.orig[key])
		st.orig[key] = nil
	end
end

local function BlizzPieces(st, uf, hideHighlights, hideClass, hideMark)
	BlizzPiece(st, uf, "selectionHighlight", hideHighlights)
	BlizzPiece(st, uf, "aggroHighlight", hideHighlights)
	BlizzPiece(st, uf, "ClassificationFrame", hideClass)
	BlizzPiece(st, uf, "RaidTargetFrame", hideMark)
end

-- raid mark + leader icon next to the plate
local leaderName
local function UpdateIndicators(st, uf, token, isSelf, drawBar)
	local mark, lead = st.mark, st.lead
	if not DB.indicators then
		Show(mark, false)
		Show(lead, false)
		st.indKey = nil
		return
	end
	local idx = GetRaidTargetIndex(token)
	local isLead = leaderName and UnitIsPlayer(token) and UnitName(token) == leaderName
	local size = DB.indSize
	local ref, side
	if isSelf then
		ref, side = st.selfName, "LEFT"
	elseif drawBar then
		ref, side = st.bar, (DB.lvlPos == "right") and "LEFT" or "RIGHT"
	else
		ref, side = (uf.name:IsShown() and NameRef(st, uf)) or uf.healthBar, "LEFT"
	end
	local key = side .. tostring(ref) .. size .. (idx and "m" or "-") .. (isLead and "l" or "-")
	if st.indKey ~= key then
		st.indKey = key
		local prev, first = ref, true
		for _, tex in ipairs({mark, lead}) do
			tex:SetWidth(size)
			tex:SetHeight(size)
			tex:ClearAllPoints()
		end
		local list = {}
		if idx then
			list[#list + 1] = mark
		end
		if isLead then
			list[#list + 1] = lead
		end
		for _, tex in ipairs(list) do
			if side == "LEFT" then
				tex:SetPoint("RIGHT", prev, "LEFT", first and -3 or -2, 0)
			else
				tex:SetPoint("LEFT", prev, "RIGHT", first and 3 or 2, 0)
			end
			prev, first = tex, false
		end
	end
	if idx then
		if st.markIdx ~= idx then
			st.markIdx = idx
			local col, row = (idx - 1) % 4, floor((idx - 1) / 4)
			mark:SetTexCoord(col * 0.25, (col + 1) * 0.25, row * 0.25, (row + 1) * 0.25)
		end
		mark:Show()
	else
		mark:Hide()
	end
	if isLead then
		lead:Show()
	else
		lead:Hide()
	end
end

local function HideAll(st)
	Show(st.bar, false)
	Show(st.side, false)
	Show(st.aur, false)
	Show(st.selfName, false)
	Show(st.pbar, false)
	Show(st.selfMP, false)
	Show(st.cast, false)
	Show(st.inst, false)
	Show(st.mark, false)
	Show(st.lead, false)
	HideFName(st)
	-- the next time this plate shows up its texts are measured from scratch
	st.nameKey, st.lay, st.nbw, st.fitN = nil, nil, nil, 0
end

local function Restore(st, uf, keepBar)
	if (st.dy and st.dy ~= 0) or (st.sy and st.sy ~= 0) then
		st.dy, st.sy = 0, 0
		PlaceRoot(st)
	end
	if st.hidCast then
		SetBlizzCast(uf, false)
		st.hidCast = false
	end
	if st.hidBar and not keepBar then
		uf.healthBar:SetAlpha(1)
		st.hidBar = false
	end
	if st.hidName then
		uf.name:SetAlpha(1)
		st.hidName = false
	end
end

local stackList, stackN = {}, 0

local function UpdatePlate(plate, tank, hasTarget)
	local uf = plate.UnitFrame
	local token = plate.namePlateUnitToken
	if not uf or not token or not uf.healthBar or not uf.name then
		return
	end
	local st = S[uf]
	if not st then
		st = CreateState(uf)
		st.uf = uf
		S[uf] = st
	end

	local guid = UnitGUID(token)
	if st.token ~= token or st.guid ~= guid then
		st.token, st.guid = token, guid
		st.class = nil
		st.shown = nil
		st.lvlKey = nil
		st.nameKey = nil
		st.fitN = 0
		for _, ic in ipairs(st.icons) do
			ic.exp = nil
		end
	end

	if not UnitExists(token) then
		HideAll(st)
		return
	end

	local hb = uf.healthBar
	local hp, hpMax = UnitHealth(token), UnitHealthMax(token)
	local isSelf = UnitIsUnit(token, "player")
	local isPlayer = UnitIsPlayer(token)
	if isPlayer and not st.class then
		st.class = select(2, UnitClass(token))
	end

	------------------------------------------------ personal plate
	if isSelf then
		Show(st.bar, false)
		Show(st.side, false)
		Show(st.aur, false)
		Show(st.cast, false)
		Show(st.inst, false)
		HideFName(st)
		if hb:GetAlpha() > 0 then
			hb:SetAlpha(0)
		end
		st.hidBar = true
		st.root:SetAlpha(1)
		st.root:SetScale(1)
		st.scale, st.alpha = 1, 1
		-- "above head" = our plate shifted up by a fixed number of pixels
		local want = 0
		if DB.selfPos == "above" then
			-- the model gets smaller on screen as the camera moves away: offset ~ 1 / distance (calibrated at zoom 15)
			local zoom = (GetCameraZoom and GetCameraZoom()) or 15
			if zoom < 1 then
				zoom = 1
			end
			want = DB.selfOffset * 15 / zoom
		end
		if st.ry ~= want or st.dy ~= want then
			st.dy = want
			st.sy = 0
			st.ry = want
			st.root:ClearAllPoints()
			st.root:SetPoint("CENTER", hb, "CENTER", 0, want)
		end
		local pb = st.pbar
		if st.pw ~= DB.selfBarWidth or st.ph ~= DB.selfBarHeight then
			st.pw, st.ph = DB.selfBarWidth, DB.selfBarHeight
			pb:SetWidth(st.pw)
			pb:SetHeight(st.ph)
		end
		local c = RAID_CLASS_COLORS[st.class or ""]
		SetFS(st.selfName, 12)
		SetFS(pb.text, 9)
		SetFS(st.selfMP, 10)
		st.selfName:SetText(UnitName("player"))
		if c then
			st.selfName:SetTextColor(c.r, c.g, c.b)
		end
		pb:SetStatusBarColor(C("selfHp"))
		local sr, sg, sb = C("border")
		SetBorder(pb.border, DB.borderSize)
		pb.border:SetBackdropBorderColor(sr, sg, sb, 1)
		BlizzPieces(st, uf, true, false, DB.indicators)
		UpdateIndicators(st, uf, token, true, false)
		local ok = hpMax and hpMax > 0
		if ok then
			pb:SetMinMaxValues(0, hpMax)
			pb:SetValue(hp)
		end
		local t = ok and Fmt(DB.selfHpMode, hp, hpMax)
		if t then
			pb.text:SetText(t)
		end
		Show(pb.text, t and true or false)
		local pm = UnitPowerMax("player")
		local m = pm and pm > 0 and Fmt(DB.selfMpMode, UnitPower("player"), pm)
		if m then
			st.selfMP:SetText(Hex(PowerColor("player")) .. m .. "|r")
		end
		Show(st.selfName, true)
		Show(pb, ok and true or false)
		Show(st.selfMP, m and true or false)
		return
	end
	Show(st.selfName, false)
	Show(st.pbar, false)
	Show(st.selfMP, false)

	------------------------------------------------ other units
	-- hostile = attackable (this also covers mind-controlled party members); the rest counts as friendly
	local hostile = UnitCanAttack("player", token) or UnitIsEnemy("player", token)
	local friendly = not hostile
	local isTarget = UnitIsUnit(token, "target")
	local drawBar = hpMax and hpMax > 0 and ((friendly and DB.barsFriendly) or (not friendly and DB.barsEnemy))
	local root = st.root
	PlaceRoot(st)

	-- target emphasis: bigger, opaque, in front; the others are dimmed
	local scale = isTarget and (DB.targetScale / selScale) or 1
	if st.scale ~= scale then
		st.scale = scale
		root:SetScale(scale)
	end
	local alpha = (hasTarget and not isTarget) and DB.nonTargetAlpha or 1
	if st.alpha ~= alpha then
		st.alpha = alpha
		root:SetAlpha(alpha)
	end
	-- target goes one strata higher
	-- (lowest strata: the plates stay behind windows, buffs and the minimap; the target is above other plates by frame level)
	local strata = isTarget and "T" or "N"
	if st.strata ~= strata then
		st.strata = strata
		SetStrataTree(root, "BACKGROUND", isTarget and 60 or 1)
	end

	local nameAnchor
	if drawBar then
		local bar = st.bar
		if hb:GetAlpha() > 0 then
			hb:SetAlpha(0)
		end
		st.hidBar = true
		if uf.name:GetAlpha() > 0 then
			uf.name:SetAlpha(0)
		end
		st.hidName = true
		HideFName(st)

		if st.bw ~= DB.barWidth or st.bh ~= DB.barHeight then
			st.bw, st.bh = DB.barWidth, DB.barHeight
			bar:SetWidth(st.bw)
			bar:SetHeight(st.bh)
		end
		bar:SetMinMaxValues(0, hpMax)
		bar:SetValue(hp)
		local r, g, b = BarColor(st, token, tank, isPlayer)
		bar:SetStatusBarColor(r, g, b)

		-- border by classification (elite / rare)
		local cl = UnitClassification(token)
		local mark = DB.showMarks and CLASS_MARK[cl]
		local bs = DB.borderSize
		SetBorder(bar.border, bs)
		SetBorder(bar.hl, bs + 1, 1, true)
		local br, bg, bb = C(mark and mark[2] or "border")
		bar.border:SetBackdropBorderColor(br, bg, bb, 1)
		if isTarget then
			local hr, hg, hb2 = C("targetHl")
			bar.hl:SetBackdropBorderColor(hr, hg, hb2, 1)
		end
		Show(bar.hl, isTarget)

		-- name
		st.nm = UnitName(token) or ""
		local c = isPlayer and st.class and RAID_CLASS_COLORS[st.class]
		if c then
			bar.name:SetTextColor(c.r, c.g, c.b)
		elseif UnitIsTapped(token) and not UnitIsTappedByPlayer(token) then
			bar.name:SetTextColor(C("tapped"))
		else
			bar.name:SetTextColor(C("npcName"))
		end

		-- level (+ marker)
		if DB.showLevel then
			local lvl = UnitLevel(token) or 0
			local key = lvl .. (mark and mark[1] or "") .. SPT.cver
			if st.lvlKey ~= key then
				st.lvlKey = key
				local lr, lg, lb = LevelColor(lvl)
				local s = Hex(lr, lg, lb) .. (lvl > 0 and lvl or "??") .. "|r"
				if mark then
					s = s .. Hex(C(mark[2])) .. mark[1] .. "|r"
				end
				bar.level:SetText(s)
			end
			SetFS(bar.level, 9)
			Show(bar.level, true)
		else
			Show(bar.level, false)
		end
		Show(bar, true)
		nameAnchor = (DB.namePos == "above") and bar.nbox or bar
		stackN = stackN + 1
		stackList[stackN] = st
		st.isTarget = isTarget
		st.sBar = true
		st.sCat = friendly and (isPlayer and "fp" or "fn") or "en"
	else
		Restore(st, uf, DB.hideBlizzBars)
		if DB.hideBlizzBars then
			if hb:GetAlpha() > 0 then
				hb:SetAlpha(0)
			end
			st.hidBar = true
		end
		Show(st.bar, false)
		ShowFName(st, uf)
		nameAnchor = (uf.name:IsShown() and NameRef(st, uf)) or hb
		if st.fnameOn then
			stackN = stackN + 1
			stackList[stackN] = st
			st.isTarget = isTarget
			st.sBar = false
			st.sCat = friendly and (isPlayer and "fp" or "fn") or "en"
		end
	end

	-- numbers
	local text
	if hpMax and hpMax > 0 and not UnitIsDeadOrGhost(token) then
		text = Fmt(DB.hpMode, hp, hpMax)
		if DB.mana ~= "off" and DB.mpMode ~= "off" and (DB.mana == "all" or friendly) and UnitPowerType(token) == 0 then
			local pm = UnitPowerMax(token)
			if pm and pm > 0 then
				local m = Fmt(DB.mpMode, UnitPower(token), pm)
				if m then
					text = (text and (text .. "  ") or "") .. Hex(PowerColor(token)) .. m .. "|r"
				end
			end
		end
	end
	if drawBar then
		local bar = st.bar
		SetFS(bar.text, 9)
		SetFS(bar.name, 9)
		local np = DB.namePos
		if np ~= "above" and np ~= "below" then
			np = "inside"
		end
		local lay = DB.numPos .. DB.lvlPos .. np
		if st.lay ~= lay then
			st.lay = lay
			local nl = (DB.numPos == "left")
			bar.text:ClearAllPoints()
			bar.text:SetPoint(nl and "LEFT" or "RIGHT", bar, nl and "LEFT" or "RIGHT", nl and 3 or -3, 0)
			bar.text:SetJustifyH(nl and "LEFT" or "RIGHT")
			bar.name:ClearAllPoints()
			bar.nbox:ClearAllPoints()
			if np == "inside" then
				bar.name:SetPoint(nl and "RIGHT" or "LEFT", bar, nl and "RIGHT" or "LEFT", nl and -3 or 3, 0)
				bar.name:SetJustifyH(nl and "RIGHT" or "LEFT")
				bar.nbox:SetPoint("BOTTOM", bar, "TOP", 0, 2)
			else
				if np == "above" then
					bar.nbox:SetPoint("BOTTOM", bar, "TOP", 0, 2)
				else
					bar.nbox:SetPoint("TOP", bar, "BOTTOM", 0, -2)
				end
				bar.name:SetPoint("CENTER", bar.nbox, "CENTER", 0, 0)
				bar.name:SetJustifyH("CENTER")
			end
			local ll = (DB.lvlPos == "left")
			bar.level:ClearAllPoints()
			bar.level:SetPoint(ll and "RIGHT" or "LEFT", bar, ll and "LEFT" or "RIGHT", ll and -4 or 4, 0)
			bar.level:SetJustifyH(ll and "RIGHT" or "LEFT")
			st.nameKey = nil
		end
		Show(bar.text, text ~= nil)
		local leftW = 0
		if text then
			bar.text:SetText(text)
			leftW = bar.text:GetStringWidth() + 6
		end
		-- name takes the rest of the bar and is cut so it never overlaps the numbers
		local maxw = DB.barWidth - 8 - leftW
		if np ~= "inside" then
			maxw = DB.nameWidth
			local nh = 10 + DB.font
			if st.nbw ~= maxw or st.nbh ~= nh then
				st.nbw, st.nbh = maxw, nh
				bar.nbox:SetWidth(maxw)
				bar.nbox:SetHeight(nh)
			end
		end
		local key = st.nm .. "|" .. floor(maxw) .. "|" .. DB.font
		-- text widths can be wrong in the first moments after a plate appears: measure again for ~1 s
		local fn = st.fitN or 0
		if fn < 20 then
			st.fitN = fn + 1
			st.nameKey = nil
		end
		if st.nameKey ~= key then
			st.nameKey = key
			if maxw < 14 then
				bar.name:SetText("")
			else
				Fit(bar.name, st.nm, maxw)
			end
		end
		Show(bar.name, true)
		Show(st.side, false)
	else
		local sa = (st.fnameOn and st.fname) or ((not hb:IsShown() and uf.name:IsShown()) and uf.name or hb)
		if st.sideAnchor ~= sa then
			st.sideAnchor = sa
			st.side:ClearAllPoints()
			st.side:SetPoint("TOP", sa, "BOTTOM", 0, -1)
		end
		SetFS(st.side, 9)
		Show(st.side, text ~= nil)
		if text then
			st.side:SetText(text)
		end
	end

	UpdateCast(st, uf, token, drawBar, friendly)
	BlizzPieces(st, uf, (drawBar or DB.hideBlizzBars) and true or false, (drawBar or DB.hideBlizzBars) and true or false, DB.indicators) -- the stock elite icon hangs on the (hidden) stock bar, so it floats away without it
	UpdateIndicators(st, uf, token, false, drawBar)

	-- auras
	local want = friendly and DB.hots or (not friendly and DB.dots)
	ShowAuras(st, uf, token, friendly, want, nameAnchor, drawBar and st.bar or nameAnchor, drawBar)
	if uf.BuffFrame then
		local a = (DB.hideBlizzAuras and want) and 0 or 1
		if uf.BuffFrame:GetAlpha() ~= a then
			uf.BuffFrame:SetAlpha(a)
		end
	end
end

local comboHidden
local function HandleCombo()
	local bar
	if NamePlateDriverFrame and NamePlateDriverFrame.GetClassNameplateBar then
		bar = NamePlateDriverFrame:GetClassNameplateBar()
	end
	bar = bar or ClassNameplateBarRogueDruidFrame
	if DB.hideCombo then
		if bar and bar:GetAlpha() > 0 then
			bar:SetAlpha(0)
		end
		comboHidden = bar or comboHidden
	elseif comboHidden then
		comboHidden:SetAlpha(1)
		comboHidden = nil
	end
end

-- Blizzard re-shows its cast bar on every cast start/fade, so hide it every frame
-- (the stock name and bar come back for a moment when a plate is selected: that is the "doubled name" flash)
local function HideBlizzCasts()
	local casts = DB.castEnemy or DB.castFriendly
	for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
		local uf = plate.UnitFrame
		local st = uf and S[uf]
		if st then
			if casts and st.hidCast then
				SetBlizzCast(uf, true)
			end
			if st.fnameOn and uf.name and uf.name:GetAlpha() > 0 then
				uf.name:SetAlpha(0)
			end
			if st.hidBar and uf.healthBar and uf.healthBar:GetAlpha() > 0 then
				uf.healthBar:SetAlpha(0)
			end
		end
	end
end

local manaHidden
local function HandleMana()
	local bar
	if NamePlateDriverFrame and NamePlateDriverFrame.GetClassNameplateManaBar then
		bar = NamePlateDriverFrame:GetClassNameplateManaBar()
	end
	bar = bar or ClassNameplateManaBarFrame
	if DB.hideSelfMana then
		if bar and bar:GetAlpha() > 0 then
			bar:SetAlpha(0)
		end
		manaHidden = bar or manaHidden
	elseif manaHidden then
		manaHidden:SetAlpha(1)
		manaHidden = nil
	end
end

local function StackBefore(a, b)
	if DB.stackTarget and a.isTarget ~= b.isTarget then
		return a.isTarget and true or false
	end
	if a.by ~= b.by then
		return a.by < b.by
	end
	return tostring(a.token) < tostring(b.token)
end

local function StackWanted(st)
	if not DB.stack then
		return false
	end
	if st.sCat == "en" then
		return DB.stackEn
	elseif st.sCat == "fp" then
		return DB.stackFp
	end
	return DB.stackFn
end

-- our own plate spreading: plates that would overlap on screen are pushed apart vertically
local function Stack()
	local list, n = {}, 0
	for i = 1, stackN do
		local st = stackList[i]
		local hb = st.uf.healthBar
		local rs = st.root:GetEffectiveScale()
		if rs and rs > 0 then
			local ok = false
			local aur = ((st.shown or 0) > 0) and (DB.iconsize + 4) or 0
			if st.sBar then
				local cx, cy = hb:GetCenter()
				if cx and cy then
					local es = hb:GetEffectiveScale()
					local out = DB.namePos == "above" or DB.namePos == "below"
					local nh = 12 + DB.font
					st.gx = cx * es
					st.by = cy * es + (st.dy or 0) * rs
					st.hw = (math.max(DB.barWidth, out and DB.nameWidth or 0) / 2) * rs
					st.up = (DB.barHeight / 2 + (DB.namePos == "above" and nh or 0) + aur) * rs
					st.dn = (DB.barHeight / 2 + (DB.namePos == "below" and nh or 0)) * rs
					ok = true
				end
			else
				local nm = st.uf.name
				local cx, cy = nm:GetCenter()
				if cx and cy then
					local es = nm:GetEffectiveScale()
					local nh = 14 + DB.font
					st.gx = cx * es
					st.by = cy * es - (DB.plateDown or 0) * rs
					st.hw = (math.max(40, (st.fname and st.fname:GetStringWidth() or 0)) / 2) * rs
					st.up = (nh / 2 + aur) * rs
					st.dn = (nh / 2 + ((st.side and st.side:IsShown()) and nh or 0)) * rs
					ok = true
				end
			end
			if ok then
				st.rsc = rs
				st.sInc = StackWanted(st)
				st.grp = (DB.stackMode == "separate" and st.sCat ~= "en") and 2 or 1
				n = n + 1
				list[n] = st
			end
		end
	end
	for i = 1, stackN do
		stackList[i] = nil
	end
	stackN = 0
	if n == 0 then
		return
	end
	if DB.stack and n > 1 then
		table.sort(list, StackBefore)
	end
	local gap = (DB.stackGap or 2)
	local dir = DB.stackDir
	local smooth = DB.stackSmooth or 0.35
	for i = 1, n do
		local st = list[i]
		local off = 0
		if st.sInc and not (DB.stackTarget and st.isTarget) then
			for _ = 1, n + 2 do
				local moved = false
				for j = 1, i - 1 do
					local p = list[j]
					if p.sInc and p.grp == st.grp and math.abs(st.gx - p.gx) < st.hw + p.hw then
						local sc = st.by + off
						local pc = p.by + p.off
						local g = gap * st.rsc
						if sc - st.dn < pc + p.up + g and sc + st.up + g > pc - p.dn then
							local goUp
							if dir == "up" then
								goUp = true
							elseif dir == "down" then
								goUp = false
							else
								goUp = (sc >= pc)
							end
							if goUp then
								off = (pc + p.up + g + st.dn) - st.by
							else
								off = (pc - p.dn - g - st.up) - st.by
							end
							moved = true
						end
					end
				end
				if not moved then
					break
				end
			end
		end
		local mx = (DB.stackMax or 120) * st.rsc
		if off > mx then
			off = mx
		elseif off < -mx then
			off = -mx
		end
		st.off = off
		local target = off / st.rsc
		local cur = st.sy or 0
		local d = target - cur
		if math.abs(d) < 0.6 or smooth >= 1 then
			cur = target
		else
			cur = cur + d * smooth
		end
		if cur ~= (st.sy or 0) then
			st.sy = cur
			if st.sBar then
				PlaceRoot(st)
			else
				AnchorFName(st, st.uf)
			end
		end
	end
end

local function Update()
	if not C_NamePlate then
		return
	end
	local tank = IsTank()
	local hasTarget = UnitExists("target") and true or false
	if GetQuestGreenRange then
		greenRange = GetQuestGreenRange() or greenRange
	end
	leaderName = nil
	if GetNumRaidMembers() > 0 then
		for i = 1, GetNumRaidMembers() do
			local name, rank = GetRaidRosterInfo(i) -- rank: 2 = leader, 1 = assistant
			if rank == 2 then
				leaderName = name
				break
			end
		end
	elseif GetNumPartyMembers() > 0 then
		if UnitIsPartyLeader("player") then
			leaderName = UnitName("player")
		else
			for i = 1, GetNumPartyMembers() do
				if UnitIsPartyLeader("party" .. i) then
					leaderName = UnitName("party" .. i)
					break
				end
			end
		end
	end
	local sv = tonumber(GetCVar("nameplateSelectedScale"))
	selScale = (sv and sv > 0) and sv or 1
	for g in pairs(plateTok) do
		plateTok[g] = nil
	end
	local plates = C_NamePlate.GetNamePlates()
	for _, plate in ipairs(plates) do
		local g = plate.namePlateUnitToken and UnitGUID(plate.namePlateUnitToken)
		if g then
			plateTok[g] = plate.namePlateUnitToken
		end
	end
	for g in pairs(instants) do
		if not plateTok[g] then
			instants[g] = nil
		end
	end
	stackN = 0
	for _, plate in ipairs(plates) do
		UpdatePlate(plate, tank, hasTarget)
	end
	pcall(Stack)
	pcall(HandleCombo)
	pcall(HandleMana)
end

---------------------------------------------------------------------
-- driver
---------------------------------------------------------------------
local function say(...)
	DEFAULT_CHAT_FRAME:AddMessage("|cff00ff99SPT:|r " .. strjoin(" ", tostringall(...)))
end
SPT.say = say

function SPT.GetDB()
	return DB
end

function SPT.Fill()
	for k, v in pairs(defaults) do
		if DB[k] == nil then
			DB[k] = v
		end
	end
	DB.hidden = DB.hidden or {}
	DB.colors = DB.colors or {}
	for _, d in ipairs(SPT.colorDefs) do
		local c = DB.colors[d[1]]
		if type(c) ~= "table" or not c[1] or not c[2] or not c[3] then
			DB.colors[d[1]] = {d[3], d[4], d[5]}
		end
	end
end

function SPT.Reset()
	for k in pairs(DB) do
		DB[k] = nil
	end
	SPT.Fill()
	DB.ver = 4
	SPT.cver = SPT.cver + 1
end

function SPT.ResetColors()
	DB.colors = nil
	SPT.Fill()
	SPT.cver = SPT.cver + 1
end

function SPT.Retry()
	failed = nil
end

local cl = CreateFrame("Frame")
cl:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
cl:SetScript("OnEvent", function(_, _, _, sub, srcGUID, _, _, _, _, _, spellId, spellName)
	if sub ~= "SPELL_CAST_SUCCESS" or not DB or not DB.instants then
		return
	end
	local token = plateTok[srcGUID]
	if not token or not spellId then
		return
	end
	local _, _, icon, _, _, _, castTime = GetSpellInfo(spellId)
	if not icon or (castTime and castTime > 0) then
		return -- a real cast (the cast line shows it), not an instant one
	end
	local ch = UnitChannelInfo(token)
	if ch and ch == spellName then
		return -- start of a channel
	end
	local list = instants[srcGUID]
	if not list then
		list = {}
		instants[srcGUID] = list
	end
	list[#list + 1] = {tex = icon, t = GetTime() + DB.instTime}
	if #list > 3 then
		table.remove(list, 1)
	end
end)

local driver = CreateFrame("Frame")
local acc = 0
driver:RegisterEvent("ADDON_LOADED")
driver:SetScript("OnEvent", function(self, event, name)
	if event == "ADDON_LOADED" and name == "SirusPlateTweaks" then
		SirusPlateTweaksDB = SirusPlateTweaksDB or {}
		DB = SirusPlateTweaksDB
		-- migrate 1.1 settings
		if DB.hp ~= nil then
			local map = {value = "cur", percent = "pct", both = "curpct", off = "off"}
			DB.hpMode = map[DB.hp] or "cur"
			DB.hp = nil
		end
		if DB.bars ~= nil then
			DB.barsEnemy = DB.bars
			DB.bars = nil
		end
		if DB.castBars ~= nil then
			DB.castEnemy = DB.castBars
			DB.castFriendly = DB.castBars
			DB.castBars = nil
		end
		SPT.Fill()
		DB.ver = DB.ver or 0
		if DB.ver < 2 then -- 1.5: the name now lives inside a bigger bar
			DB.barWidth, DB.barHeight, DB.ver = defaults.barWidth, defaults.barHeight, 2
		end
		if DB.ver < 3 then
			if DB.targetScale == 1.15 then
				DB.targetScale = defaults.targetScale
			end
			DB.ver = 3
		end
		DB.ver = 4
		if not C_NamePlate then
			say("|cffff5555new nameplate API not found, addon is idle|r")
			return
		end
		self:SetScript("OnUpdate", function(_, elapsed)
			if failed then
				return
			end
			pcall(HideBlizzCasts)
			acc = acc + elapsed
			if acc < 0.05 then
				return
			end
			acc = 0
			local ok, err = pcall(Update)
			if not ok then
				failed = true
				say("|cffff5555error, updates stopped:|r", tostring(err), " (/spt retry)")
			end
		end)
	end
end)

---------------------------------------------------------------------
-- slash commands
---------------------------------------------------------------------
local function spellName(arg)
	return strmatch(arg, "%[(.-)%]") or strtrim(arg)
end

local function Dump()
	local t = "target"
	if not UnitExists(t) then
		say("нет цели: выделите игрока с миркой или питомца и повторите /spt dump")
		return
	end
	local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit(t)
	say("цель:", UnitName(t), "| плейт:", plate and "есть" or "НЕТ", "| token:", plate and plate.namePlateUnitToken or "-", "| ошибка аддона:", tostring(failed))
	say("friend", tostring(UnitIsFriend("player", t)), "canAttack", tostring(UnitCanAttack("player", t)), "reaction", tostring(UnitReaction("player", t)),
		"player", tostring(UnitIsPlayer(t)), "pvp", tostring(UnitIsPVP(t)), "controlled", tostring(UnitPlayerControlled(t)), "class", tostring(UnitClassification(t)))
	local cv = {}
	for _, k in ipairs({"nameplateShowFriends", "nameplateShowFriendlyPets", "nameplateShowFriendlyGuardians", "nameplateShowFriendlyTotems",
		"nameplateShowEnemies", "nameplateShowEnemyPets", "nameplateShowEnemyGuardians", "nameplateShowEnemyTotems", "nameplateMaxDistance"}) do
		local v = GetCVar(k)
		cv[#cv + 1] = (strsub(k, 10)) .. "=" .. tostring(v)
	end
	say("CVar:", table.concat(cv, " "))
	if plate and plate.UnitFrame then
		local uf = plate.UnitFrame
		say("scale: plate", plate:GetScale(), "uf", uf:GetScale(), "uf eff", uf:GetEffectiveScale(), "UIParent", UIParent:GetEffectiveScale(),
			"| nameplateSelectedScale", tostring(GetCVar("nameplateSelectedScale")), "| zoom", tostring(GetCameraZoom and GetCameraZoom()))
	end
	local n, m = 0, 0
	if C_NamePlate then
		for _, pl in ipairs(C_NamePlate.GetNamePlates()) do
			n = n + 1
			if pl.UnitFrame and S[pl.UnitFrame] then
				m = m + 1
			end
		end
	end
	say("всего плейтов:", n, "| обработано нами:", m)
	if plate then
		local uf = plate.UnitFrame
		if uf then
			local st = S[uf]
			say("UnitFrame shown", tostring(uf:IsShown()), "alpha", uf:GetAlpha(), "| hb shown", tostring(uf.healthBar and uf.healthBar:IsShown()),
				"| name shown", tostring(uf.name and uf.name:IsShown()), "| наше состояние:", st and "есть" or "НЕТ",
				"| bar", tostring(st and st.bar:IsShown()), "| side", tostring(st and st.side:IsShown()))
		else
			say("у плейта нет UnitFrame")
		end
	end
end
SPT.Dump = Dump

local function help()
	say("|cffffff00/spt|r - окно настроек")
	say("/spt dump - диагностика текущей цели (для отчёта об ошибках);  /spt help - эта справка;  /spt reset - сбросить настройки;  /spt retry - перезапуск после ошибки")
	say("/spt hide <заклинание или shift-клик по ссылке> - скрывать эту ауру на союзниках")
	say("/spt unhide <заклинание>;  /spt hidelist - список скрытых")
	say("Остальные параметры (формат HP/MP, полоски, цвета, ауры) - в окне настроек.")
end

SLASH_SIRUSPLATETWEAKS1 = "/spt"
SlashCmdList["SIRUSPLATETWEAKS"] = function(msg)
	if not DB then
		return
	end
	local cmd, arg = strmatch(strtrim(msg or ""), "^(%S*)%s*(.-)$")
	cmd = strlower(cmd)
	if cmd == "" then
		if SPT.Toggle then
			SPT.Toggle()
		else
			say("окно настроек не загружено (Options.lua)")
		end
	elseif cmd == "help" or cmd == "?" then
		help()
	elseif cmd == "reset" then
		SPT.Reset()
		say("настройки сброшены")
		if SPT.RefreshOptions then
			SPT.RefreshOptions()
		end
	elseif cmd == "dump" then
		Dump()
	elseif cmd == "retry" then
		failed = nil
		say("retrying")
	elseif cmd == "hide" and arg ~= "" then
		DB.hidden[spellName(arg)] = true
		say("скрыто:", spellName(arg))
		if SPT.RefreshOptions then
			SPT.RefreshOptions()
		end
	elseif cmd == "unhide" and arg ~= "" then
		DB.hidden[spellName(arg)] = nil
		say("снова показывается:", spellName(arg))
		if SPT.RefreshOptions then
			SPT.RefreshOptions()
		end
	elseif cmd == "hidelist" then
		local list = {}
		for k in pairs(DB.hidden) do
			list[#list + 1] = k
		end
		table.sort(list)
		say("скрытые ауры:", #list > 0 and table.concat(list, ", ") or "(нет)")
	else
		help()
	end
end
