----------------------------------------------------------------------
-- Sirus Plate Tweaks - settings window (/spt)
----------------------------------------------------------------------
SPT = SPT or {}
local floor = math.floor
local WHITE = "Interface\\Buttons\\WHITE8X8"

local controls = {}
local pages = {}
local tabs = {}
local frame
local counter = 0

local function DB()
	return SPT.GetDB()
end

local function Uniq(prefix)
	counter = counter + 1
	return "SPT" .. prefix .. counter
end

local function Label(parent, text, x, y, font)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
	fs:SetPoint("TOPLEFT", x, y)
	fs:SetJustifyH("LEFT")
	fs:SetText(text)
	return fs
end

local function MakeButton(parent, text, w, h)
	local b
	local ok = pcall(function()
		b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	end)
	if not ok or not b then
		b = CreateFrame("Button", nil, parent)
		b:SetNormalTexture("Interface\\Buttons\\UI-Panel-Button-Up")
		b:GetNormalTexture():SetTexCoord(0, 0.625, 0, 0.6875)
		b:SetPushedTexture("Interface\\Buttons\\UI-Panel-Button-Down")
		b:GetPushedTexture():SetTexCoord(0, 0.625, 0, 0.6875)
		b:SetHighlightTexture("Interface\\Buttons\\UI-Panel-Button-Highlight", "ADD")
		b:GetHighlightTexture():SetTexCoord(0, 0.625, 0, 0.6875)
		b.fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		b.fs:SetPoint("CENTER")
		b.SetText = function(self, t)
			self.fs:SetText(t)
		end
	end
	b:SetWidth(w)
	b:SetHeight(h)
	b:SetText(text)
	return b
end

---------------------------------------------------------------------
-- widgets
---------------------------------------------------------------------
local function AddCheck(page, key, text, x, y)
	local cb = CreateFrame("CheckButton", nil, page)
	cb:SetWidth(26)
	cb:SetHeight(26)
	cb:SetPoint("TOPLEFT", x, y)
	cb:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
	cb:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
	cb:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
	cb:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
	local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:SetPoint("LEFT", cb, "RIGHT", 2, 1)
	fs:SetText(text)
	cb:SetScript("OnClick", function(self)
		DB()[key] = self:GetChecked() and true or false
	end)
	controls[#controls + 1] = function()
		cb:SetChecked(DB()[key] and true or false)
	end
end

local function AddSlider(page, key, text, x, y, min, max, step, fmt)
	local name = Uniq("Slider")
	local s = CreateFrame("Slider", name, page, "OptionsSliderTemplate")
	s:SetPoint("TOPLEFT", x + 6, y - 18)
	s:SetWidth(180)
	s:SetMinMaxValues(min, max)
	s:SetValueStep(step)
	local low, high, title = _G[name .. "Low"], _G[name .. "High"], _G[name .. "Text"]
	if low then low:SetText(format(fmt, min)) end
	if high then high:SetText(format(fmt, max)) end
	local refreshing = false
	local function setTitle(v)
		if title then
			title:SetText(text .. ": |cffffffff" .. format(fmt, v) .. "|r")
		end
	end
	s:SetScript("OnValueChanged", function(self, v)
		if refreshing then
			return
		end
		v = floor(v / step + 0.5) * step
		DB()[key] = v
		setTitle(v)
	end)
	controls[#controls + 1] = function()
		refreshing = true
		local v = DB()[key] or min
		s:SetValue(v)
		setTitle(v)
		refreshing = false
	end
end

local function AddDropdown(page, key, text, items, x, y, width)
	local name = Uniq("DD")
	Label(page, text, x, y, "GameFontNormal")
	local dd = CreateFrame("Frame", name, page, "UIDropDownMenuTemplate")
	dd:SetPoint("TOPLEFT", x - 16, y - 14)
	UIDropDownMenu_SetWidth(dd, width or 170)
	local function labelOf(v)
		for _, it in ipairs(items) do
			if it[1] == v then
				return it[2]
			end
		end
		return tostring(v)
	end
	UIDropDownMenu_Initialize(dd, function(self, level)
		for _, it in ipairs(items) do
			local info = UIDropDownMenu_CreateInfo and UIDropDownMenu_CreateInfo() or {}
			info.text = it[2]
			info.value = it[1]
			info.checked = (DB()[key] == it[1])
			info.func = function()
				DB()[key] = it[1]
				UIDropDownMenu_SetText(dd, it[2])
				CloseDropDownMenus()
			end
			UIDropDownMenu_AddButton(info, level)
		end
	end)
	controls[#controls + 1] = function()
		UIDropDownMenu_SetText(dd, labelOf(DB()[key]))
	end
end

---------------------------------------------------------------------
-- hidden-aura list
---------------------------------------------------------------------
local hiddenRows = {}
local hiddenInfo
local function RefreshHidden()
	if not hiddenInfo then
		return
	end
	local list = {}
	for k in pairs(DB().hidden) do
		list[#list + 1] = k
	end
	table.sort(list)
	for i, row in ipairs(hiddenRows) do
		local nm = list[i]
		if nm then
			row.nm = nm
			row:SetText(nm .. "  |cffff5555[x]|r")
			row:Show()
		else
			row:Hide()
		end
	end
	hiddenInfo:SetText(#list > #hiddenRows and ("и ещё " .. (#list - #hiddenRows) .. " (/spt hidelist)") or (#list == 0 and "(список пуст)" or ""))
end

local function BuildHidden(page, y)
	Label(page, "Не показывать на союзниках (по названию):", 0, y)
	local eb = CreateFrame("EditBox", nil, page)
	eb:SetPoint("TOPLEFT", 4, y - 22)
	eb:SetWidth(230)
	eb:SetHeight(22)
	eb:SetAutoFocus(false)
	eb:SetFontObject(ChatFontNormal)
	eb:SetTextInsets(6, 6, 0, 0)
	eb:SetBackdrop({bgFile = WHITE, edgeFile = WHITE, edgeSize = 1})
	eb:SetBackdropColor(0, 0, 0, 0.6)
	eb:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
	eb:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	local function add()
		local t = strtrim(eb:GetText() or "")
		t = strmatch(t, "%[(.-)%]") or t
		if t ~= "" then
			DB().hidden[t] = true
			eb:SetText("")
			RefreshHidden()
		end
	end
	eb:SetScript("OnEnterPressed", function(self)
		add()
		self:ClearFocus()
	end)
	local btn = MakeButton(page, "Добавить", 90, 22)
	btn:SetPoint("LEFT", eb, "RIGHT", 6, 0)
	btn:SetScript("OnClick", add)

	for i = 1, 6 do
		local row = CreateFrame("Button", nil, page)
		row:SetWidth(330)
		row:SetHeight(16)
		row:SetPoint("TOPLEFT", 8, y - 50 - (i - 1) * 17)
		local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		fs:SetPoint("LEFT")
		fs:SetJustifyH("LEFT")
		row.SetText = function(self, t)
			fs:SetText(t)
		end
		row:SetHighlightTexture(WHITE, "ADD")
		row:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.12)
		row:SetScript("OnClick", function(self)
			if self.nm then
				DB().hidden[self.nm] = nil
				RefreshHidden()
			end
		end)
		hiddenRows[i] = row
	end
	hiddenInfo = Label(page, "", 8, y - 50 - 6 * 17, "GameFontDisableSmall")
	controls[#controls + 1] = RefreshHidden
end

---------------------------------------------------------------------
-- window
---------------------------------------------------------------------
---------------------------------------------------------------------
-- colours page
---------------------------------------------------------------------
local function ToHex(c)
	return format("%02X%02X%02X", floor(c[1] * 255 + 0.5), floor(c[2] * 255 + 0.5), floor(c[3] * 255 + 0.5))
end

local function SetColor(key, r, g, b)
	local c = DB().colors[key]
	c[1], c[2], c[3] = r, g, b
	SPT.cver = SPT.cver + 1
end

local function AddColor(page, def, x, y)
	local key = def[1]
	local sw = CreateFrame("Button", nil, page)
	sw:SetWidth(18)
	sw:SetHeight(18)
	sw:SetPoint("TOPLEFT", x, y)
	sw:SetBackdrop({bgFile = WHITE, edgeFile = WHITE, edgeSize = 1})
	sw:SetBackdropBorderColor(0.7, 0.7, 0.7, 1)
	local fs = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetPoint("LEFT", sw, "RIGHT", 5, 0)
	fs:SetWidth(122)
	fs:SetHeight(14)
	fs:SetJustifyH("LEFT")
	fs:SetText(def[2])
	local eb = CreateFrame("EditBox", nil, page)
	eb:SetPoint("LEFT", sw, "RIGHT", 132, 0)
	eb:SetWidth(54)
	eb:SetHeight(18)
	eb:SetAutoFocus(false)
	eb:SetMaxLetters(7)
	eb:SetFontObject(ChatFontNormal)
	eb:SetTextInsets(4, 4, 0, 0)
	eb:SetBackdrop({bgFile = WHITE, edgeFile = WHITE, edgeSize = 1})
	eb:SetBackdropColor(0, 0, 0, 0.6)
	eb:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)

	local function refresh()
		local c = DB().colors[key]
		sw:SetBackdropColor(c[1], c[2], c[3], 1)
		eb:SetText(ToHex(c))
	end
	local function apply()
		local t = (eb:GetText() or ""):gsub("#", "")
		local r, g, b = strmatch(t, "^(%x%x)(%x%x)(%x%x)$")
		if r then
			SetColor(key, tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255)
		end
		refresh()
	end
	eb:SetScript("OnEnterPressed", function(self)
		apply()
		self:ClearFocus()
	end)
	eb:SetScript("OnEditFocusLost", apply)
	eb:SetScript("OnEscapePressed", function(self)
		refresh()
		self:ClearFocus()
	end)

	sw:SetScript("OnClick", function()
		local c = DB().colors[key]
		local prev = {c[1], c[2], c[3]}
		ColorPickerFrame.func = function()
			local r, g, b = ColorPickerFrame:GetColorRGB()
			SetColor(key, r, g, b)
			refresh()
		end
		ColorPickerFrame.cancelFunc = function()
			SetColor(key, prev[1], prev[2], prev[3])
			refresh()
		end
		ColorPickerFrame.hasOpacity = nil
		ColorPickerFrame.opacityFunc = nil
		ColorPickerFrame.previousValues = prev
		ColorPickerFrame:SetColorRGB(prev[1], prev[2], prev[3])
		ColorPickerFrame:SetFrameStrata("FULLSCREEN_DIALOG")
		ColorPickerFrame:Hide()
		ColorPickerFrame:Show()
	end)
	controls[#controls + 1] = refresh
end

local function BuildColors(page)
	Label(page, "Квадрат - палитра. Справа можно ввести HEX, например FF0000 (красный).", 0, 0, "GameFontDisableSmall")
	local defs = SPT.colorDefs
	local rows = math.ceil(#defs / 2)
	for i, def in ipairs(defs) do
		local col = (i > rows) and 1 or 0
		local row = (i - 1) % rows
		AddColor(page, def, col * 212, -22 - row * 24)
	end
	local btn = MakeButton(page, "Сбросить цвета", 140, 22)
	btn:SetPoint("TOPLEFT", 0, -22 - rows * 24 - 10)
	btn:SetScript("OnClick", function()
		SPT.ResetColors()
		SPT.RefreshOptions()
	end)
end

local FORMATS = {
	{"cur", "Текущее (27.3k)"},
	{"curmax", "Текущее / максимум (27.3k / 30k)"},
	{"pct", "Проценты (91%)"},
	{"curpct", "Текущее и проценты (27.3k 91%)"},
	{"off", "Не показывать"},
}

local function SelectTab(i)
	for j, p in ipairs(pages) do
		if j == i then
			p:Show()
		else
			p:Hide()
		end
		tabs[j].fs:SetTextColor(j == i and 1 or 0.6, j == i and 0.82 or 0.6, j == i and 0 or 0.6)
	end
end

function SPT.RefreshOptions()
	for _, fn in ipairs(controls) do
		fn()
	end
end

local function Build()
	frame = CreateFrame("Frame", "SPTOptionsFrame", UIParent)
	frame:SetWidth(470)
	frame:SetHeight(640)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("DIALOG")
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:SetClampedToScreen(true)
	frame:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 32,
		insets = {left = 11, right = 12, top = 12, bottom = 11},
	})
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetScript("OnShow", SPT.RefreshOptions)
	tinsert(UISpecialFrames, "SPTOptionsFrame")

	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOP", 0, -18)
	title:SetText("Sirus Plate Tweaks")

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -6, -6)

	local names = {"Числа", "Плейты", "Ауры", "Раздвижка", "Цвета"}
	for i, n in ipairs(names) do
		local t = CreateFrame("Button", nil, frame)
		t:SetWidth(82)
		t:SetHeight(22)
		t:SetPoint("TOPLEFT", 22 + (i - 1) * 86, -46)
		t:SetBackdrop({bgFile = WHITE})
		t:SetBackdropColor(0, 0, 0, 0.4)
		t:SetHighlightTexture(WHITE, "ADD")
		t:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.12)
		t.fs = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		t.fs:SetPoint("CENTER")
		t.fs:SetText(n)
		t:SetScript("OnClick", function()
			SelectTab(i)
		end)
		tabs[i] = t
		local p = CreateFrame("Frame", nil, frame)
		p:SetPoint("TOPLEFT", 26, -78)
		p:SetWidth(420)
		p:SetHeight(450)
		pages[i] = p
	end

	local reset = MakeButton(frame, "Сбросить", 90, 22)
	reset:SetPoint("BOTTOMLEFT", 24, 18)
	reset:SetScript("OnClick", function()
		SPT.Reset()
		SPT.RefreshOptions()
	end)
	local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("BOTTOMRIGHT", -24, 22)
	hint:SetText("/spt help - команды")

	-- page 1: numbers
	local p = pages[1]
	Label(p, "Другие игроки и мобы", 0, 0, "GameFontHighlight")
	AddDropdown(p, "hpMode", "Здоровье", FORMATS, 0, -22, 160)
	AddDropdown(p, "mpMode", "Мана", FORMATS, 215, -22, 160)
	AddDropdown(p, "mana", "Показывать ману у", {
		{"friendly", "Только союзников"}, {"all", "Всех юнитов"}, {"off", "Никого"},
	}, 0, -82, 160)
	AddSlider(p, "font", "Размер шрифта (+/-)", 215, -82, -4, 8, 1, "%d")
	Label(p, "Ваш личный плейт", 0, -160, "GameFontHighlight")
	AddDropdown(p, "selfHpMode", "Здоровье (в полоске)", FORMATS, 0, -182, 160)
	AddDropdown(p, "selfMpMode", "Мана / энергия (под полоской)", FORMATS, 215, -182, 160)
	AddDropdown(p, "selfPos", "Положение личного плейта", {{"below", "Внизу (как сейчас)"}, {"above", "Над головой (по смещению)"}}, 0, -242, 160)
	AddSlider(p, "selfOffset", "Смещение вверх (зум 15), px", 215, -242, 20, 400, 5, "%d")
	AddSlider(p, "selfBarWidth", "Ширина полоски игрока", 0, -300, 40, 220, 2, "%d")
	AddSlider(p, "selfBarHeight", "Высота полоски игрока", 215, -300, 1, 24, 1, "%d")
	AddSlider(p, "plateDown", "Опустить плейты (место для значков квеста), px", 0, -374, 0, 40, 1, "%d")
	AddCheck(p, "hideBlizzBars", "Скрывать стандартную полоску HP там, где нет нашей", 0, -424)
	AddCheck(p, "hideSelfMana", "Скрывать стандартную полоску маны личного плейта", 0, -352)
	Label(p, "Личный плейт стоит у ног, поэтому \"над головой\" - оценка по зуму камеры: смещение задаётся для зума 15 и пересчитывается при приближении/отдалении.", 0, -394, "GameFontDisableSmall")

	-- page 2: plates (two columns of checks, then dropdowns, then sliders)
	p = pages[2]
	AddCheck(p, "barsEnemy", "Полоска у врагов", 0, 0)
	AddCheck(p, "barsFriendly", "Полоска у союзников", 0, -24)
	AddCheck(p, "showLevel", "Уровень моба", 0, -48)
	AddCheck(p, "showMarks", "Метки элиты / редких", 0, -72)
	AddCheck(p, "combatColors", "Цвета боя (угроза)", 0, -96)
	AddCheck(p, "hideCombo", "Скрыть комбо-поинты", 215, 0)
	AddCheck(p, "castEnemy", "Строка каста у врагов", 215, -24)
	AddCheck(p, "castFriendly", "Строка каста у союзников", 215, -48)
	AddCheck(p, "indicators", "Метки рейда и лидер", 215, -72)
	AddCheck(p, "instants", "Иконки мгновенных кастов", 215, -96)
	AddDropdown(p, "role", "Роль (цвета угрозы)", {
		{"auto", "Авто (по стойке/форме)"}, {"dps", "Урон (оранжевый = агро на мне)"}, {"tank", "Танк (зелёный = держу агро)"},
	}, 0, -134, 220)
	AddDropdown(p, "namePos", "Имя врага", {{"inside", "В полоске"}, {"above", "Над полоской"}, {"below", "Под полоской"}}, 255, -134, 110)
	AddDropdown(p, "numPos", "Цифры HP/MP в полоске", {{"left", "Слева (имя справа)"}, {"right", "Справа (имя слева)"}}, 0, -190, 160)
	AddDropdown(p, "lvlPos", "Уровень моба", {{"right", "Справа от полоски"}, {"left", "Слева от полоски"}}, 215, -190, 160)
	AddSlider(p, "barWidth", "Ширина полоски", 0, -248, 60, 220, 2, "%d")
	AddSlider(p, "barHeight", "Высота полоски", 215, -248, 1, 24, 1, "%d")
	AddSlider(p, "targetScale", "Масштаб цели", 0, -298, 0.2, 2, 0.05, "%.2f")
	AddSlider(p, "nonTargetAlpha", "Прозрачность остальных", 215, -298, 0.3, 1, 0.05, "%.2f")
	AddSlider(p, "borderSize", "Ширина границ (0 = нет)", 0, -348, 0, 4, 1, "%d")
	AddSlider(p, "indSize", "Размер значков меток", 215, -348, 8, 32, 1, "%d")
	AddSlider(p, "nameWidth", "Ширина имени (над/под)", 0, -398, 60, 300, 2, "%d")
	AddSlider(p, "instTime", "Мгновенные: сек на экране", 215, -398, 0.5, 5, 0.5, "%.1f")

	-- page 3: auras
	p = pages[3]
	AddCheck(p, "hots", "Мои HoT на союзниках", 0, 0)
	AddCheck(p, "dots", "Мои DoT/дебафы на врагах", 0, -26)
	AddCheck(p, "hideBlizzAuras", "Скрывать стандартные ауры плейта", 0, -52)
	AddDropdown(p, "timerMode", "Таймер на иконках", {
		{"own", "Наш (белый), системный скрыт"}, {"system", "Только системный"}, {"off", "Без таймера"},
	}, 215, 0, 170)
	AddDropdown(p, "auraPos", "Позиция иконок", {
		{"left", "Слева"}, {"center", "По центру"}, {"right", "Справа"},
	}, 215, -52, 170)
	AddSlider(p, "maxdur", "Макс. длит. баффа союзников, с", 0, -112, 5, 300, 5, "%d")
	AddSlider(p, "maxicons", "Иконок максимум", 215, -112, 1, 16, 1, "%d")
	AddSlider(p, "iconsize", "Размер иконок", 0, -172, 10, 50, 1, "%d")
	BuildHidden(p, -235)

	-- page 4: spreading plates apart
	p = pages[4]
	AddCheck(p, "stack", "Раздвигать плейты", 0, 0)
	AddCheck(p, "stackTarget", "Выбранную цель не двигать", 215, 0)
	AddDropdown(p, "stackMode", "Как считать", {
		{"together", "Вместе (одна куча)"}, {"separate", "Раздельно (враги / союзники)"},
	}, 0, -40, 220)
	AddDropdown(p, "stackDir", "Куда двигать", {
		{"both", "Вверх и вниз"}, {"up", "Только вверх"}, {"down", "Только вниз"},
	}, 255, -40, 110)
	Label(p, "Для кого раздвигать", 0, -112, "GameFontHighlight")
	AddCheck(p, "stackEn", "Враги", 0, -136)
	AddCheck(p, "stackFp", "Игроки-союзники", 0, -160)
	AddCheck(p, "stackFn", "Союзные НПС и питомцы", 0, -184)
	AddSlider(p, "stackGap", "Мин. зазор между плейтами, px", 0, -232, 0, 20, 1, "%d")
	AddSlider(p, "stackMax", "Макс. сдвиг плейта, px", 215, -232, 0, 300, 5, "%d")
	AddSlider(p, "stackSmooth", "Плавность (1 = мгновенно)", 0, -288, 0.1, 1, 0.05, "%.2f")
	Label(p, "Вместе: враги и союзники расталкивают друг друга. Раздельно: куча врагов и куча союзников считаются независимо. Сдвигаются и союзные плейты без полоски (имя + цифры).", 0, -350, "GameFontDisableSmall")

	BuildColors(pages[5])

	SelectTab(1)
end

function SPT.Open()
	if not DB() then
		return
	end
	if not frame then
		Build()
		SPT.RefreshOptions()
	end
	frame:Show()
end

function SPT.Toggle()
	if not DB() then
		return
	end
	if not frame then
		Build()
		SPT.RefreshOptions()
		frame:Show()
		return
	end
	if frame:IsShown() then
		frame:Hide()
	else
		frame:Show()
	end
end

---------------------------------------------------------------------
-- entry in Interface -> AddOns (Модификации)
---------------------------------------------------------------------
local panel = CreateFrame("Frame", "SPTInterfacePanel", UIParent)
panel.name = "Sirus Plate Tweaks"
panel:Hide()
local ptitle = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
ptitle:SetPoint("TOPLEFT", 16, -16)
ptitle:SetText("Sirus Plate Tweaks")
local pdesc = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
pdesc:SetPoint("TOPLEFT", ptitle, "BOTTOMLEFT", 0, -10)
pdesc:SetWidth(520)
pdesc:SetJustifyH("LEFT")
pdesc:SetText("Надстройка над встроенными плейтами Sirus: цвета классов, цифры HP/MP, полоски врагов с уровнем и угрозой, свои HoT/DoT и строка каста.\n\nВсе параметры лежат в отдельном окне. Оно же открывается командой /spt (справка: /spt help).")
local pbtn = MakeButton(panel, "Открыть настройки", 180, 26)
pbtn:SetPoint("TOPLEFT", pdesc, "BOTTOMLEFT", 0, -20)
pbtn:SetScript("OnClick", function()
	if InterfaceOptionsFrame then
		InterfaceOptionsFrame:Hide()
	end
	if GameMenuFrame then
		GameMenuFrame:Hide()
	end
	SPT.Open()
end)
if InterfaceOptions_AddCategory then
	pcall(InterfaceOptions_AddCategory, panel)
end
