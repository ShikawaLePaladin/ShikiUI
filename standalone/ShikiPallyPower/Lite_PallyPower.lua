if ShikiUI.liteSkip or ShikiUI.coreReady then return end
-- ShikiPallyPower autonome : commandes /sui et petite fenetre de reglages (remplacent le menu de ShikiUI, non embarque).
-- Source : tools/lite_pallypower.lua, copie par tools/build_standalone.js (Lite_PallyPower.lua).
ShikiUI = ShikiUI or {}
local SUI = ShikiUI
local C = SUI.Config
local L = SUI.L
local T = SUI.Theme

local getn, tinsert = table.getn, table.insert
local floor = math.floor

local function strings(code, tbl)
	for k, v in pairs(tbl) do SUI.locales[code][k] = v end
end

strings("fr", {
	["msg.loaded"] = "ShikiPallyPower %s charge. /sui pp : grille des benedictions, /sui options : reglages.",
	["msg.unknown.cmd"] = "Commande inconnue. Tape /sui help.",
	["mod.visibility.gear"] = "Reglages",
	["mod.visibility.gear.hint"] = "Clic : reglages des benedictions",
	["msg.lite.options"] = "ShikiPallyPower - reglages",
	["msg.lite.help"] = "/sui options : reglages  -  /sui lang fr|en : langue  -  /sui errors : journal d'erreurs",
	["msg.lite.lang"] = "Langue",
	["msg.lite.scale"] = "Taille des fenetres",
	["msg.lite.on"] = "Oui",
	["msg.lite.off"] = "Non",
	["msg.lite.errors"] = "%d erreur(s) depuis le demarrage.",
})
strings("en", {
	["msg.loaded"] = "ShikiPallyPower %s loaded. /sui pp: blessing grid, /sui options: settings.",
	["msg.unknown.cmd"] = "Unknown command. Type /sui help.",
	["mod.visibility.gear"] = "Settings",
	["mod.visibility.gear.hint"] = "Click: blessing settings",
	["msg.lite.options"] = "ShikiPallyPower - settings",
	["msg.lite.help"] = "/sui options: settings  -  /sui lang fr|en: language  -  /sui errors: error log",
	["msg.lite.lang"] = "Language",
	["msg.lite.scale"] = "Window size",
	["msg.lite.on"] = "On",
	["msg.lite.off"] = "Off",
	["msg.lite.errors"] = "%d error(s) since startup.",
})

local M = {}
SUI.Menu = M

local W, ROW = 360, 22

local function rowList()
	local list = {}
	for i = 1, getn(SUI.options) do
		local o = SUI.options[i]
		if o.cat == "pallypower" and o.type ~= "header" then tinsert(list, o) end
	end
	table.sort(list, function(a, b) return (a.order or 0) < (b.order or 0) end)
	for i = 1, getn(SUI.options) do
		local o = SUI.options[i]
		if o.key == "ui.scale" then
			tinsert(list, { key = o.key, type = o.type, min = o.min, max = o.max, step = o.step, label = "msg.lite.scale", tip = o.tip })
		elseif o.key == "ui.locale" then
			tinsert(list, { key = o.key, type = o.type, choices = o.choices, label = "msg.lite.lang" })
		end
	end
	return list
end

local function valueText(o)
	local v = C.Get(o.key)
	if o.type == "bool" then return L(v and "msg.lite.on" or "msg.lite.off") end
	if o.choiceText then return o.choiceText(o, v) end
	return tostring(v)
end

function M.Refresh()
	local f = M.frame
	if not f then return end
	f.title:SetText(L("msg.lite.options"))
	for i = 1, getn(f.rows) do
		local r = f.rows[i]
		r.label:SetText(L(r.opt.label))
		T.SetButtonText(r.value, valueText(r.opt))
	end
	local acts = SUI.actions.pallypower or {}
	for i = 1, getn(f.acts) do T.SetButtonText(f.acts[i], L(acts[i].label)) end
end

-- dir : 1 = suivant / augmenter, -1 = precedent / diminuer
function M.Step(o, dir)
	local v = C.Get(o.key)
	if o.type == "bool" then
		v = not v
	elseif o.type == "number" then
		v = v + dir * (o.step or 1)
		if o.min and v < o.min then v = o.min end
		if o.max and v > o.max then v = o.max end
		v = floor(v * 100 + 0.5) / 100
	else
		local n, at = getn(o.choices), 1
		for i = 1, n do
			if o.choices[i] == v then at = i end
		end
		at = at + dir
		if at > n then at = 1 end
		if at < 1 then at = n end
		v = o.choices[at]
	end
	C.Set(o.key, v)
	M.Refresh()
end

local function tipOn()
	local o = this.opt
	if not (GameTooltip and o and o.tip) then return end
	GameTooltip:SetOwner(this, "ANCHOR_LEFT")
	GameTooltip:AddLine(L(o.label), 1, 1, 1)
	GameTooltip:AddLine(L(o.tip), 0.75, 0.75, 0.75, 1)
	GameTooltip:Show()
end

local function tipOff()
	if GameTooltip then GameTooltip:Hide() end
end

local function build()
	local list = rowList()
	local acts = SUI.actions.pallypower or {}
	local f = CreateFrame("Frame", "ShikiPallyPower_Options", UIParent)
	f:SetFrameStrata("DIALOG")
	f:SetWidth(W)
	f:SetHeight(34 + getn(list) * ROW + (getn(acts) > 0 and 30 or 0) + 10)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	T.Backdrop(f, T.c.bg, T.c.border)
	f.title = T.Text(f, 13, T.c.text, "LEFT")
	f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -9)
	local close = T.Button(f, "x", 18, 18, function() M.frame:Hide() end)
	close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
	f.close = close
	f.rows = {}
	for i = 1, getn(list) do
		local o = list[i]
		local y = -30 - (i - 1) * ROW
		local r = { opt = o }
		r.label = T.Text(f, 11, T.c.text, "LEFT")
		r.label:SetPoint("TOPLEFT", f, "TOPLEFT", 10, y - 4)
		r.label:SetWidth(200)
		r.label:SetHeight(12)
		local stepper = (o.type == "number")
		r.value = T.Button(f, "", stepper and 90 or 134, 19, function() M.Step(this.opt, arg1 == "RightButton" and -1 or 1) end)
		r.value:SetPoint("TOPRIGHT", f, "TOPRIGHT", stepper and -32 or -10, y)
		r.value:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		r.value.opt = o
		r.value:SetScript("OnEnter", tipOn)
		r.value:SetScript("OnLeave", tipOff)
		if stepper then
			r.minus = T.Button(f, "-", 19, 19, function() M.Step(this.opt, -1) end)
			r.minus:SetPoint("TOPRIGHT", f, "TOPRIGHT", -125, y)
			r.minus.opt = o
			r.plus = T.Button(f, "+", 19, 19, function() M.Step(this.opt, 1) end)
			r.plus:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, y)
			r.plus.opt = o
		end
		f.rows[i] = r
	end
	f.acts = {}
	for i = 1, getn(acts) do
		local b = T.Button(f, "", acts[i].w, 20, function() this.fn() end)
		b.fn = acts[i].fn
		b:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10 + (i - 1) * 140, 8)
		f.acts[i] = b
	end
	SUI.Layout.Register(f, "pp.options", "CENTER", 0, 0)
	if SUI.PallyPower and SUI.PallyPower.DragWire then SUI.PallyPower.DragWire(f, "pp.options") end
	if UISpecialFrames then tinsert(UISpecialFrames, "ShikiPallyPower_Options") end
	f:Hide()
	M.frame = f
	return f
end

function M.Show()
	local f = M.frame or build()
	M.Refresh()
	f:Show()
end

function M.Toggle()
	if M.frame and M.frame:IsShown() then M.frame:Hide() else M.Show() end
end

C.Watch("ui.locale", function() M.Refresh() end)

-- ---------------------------------------------------------------- commandes
local function handler(msg)
	local _, _, cmd, rest = string.find(msg or "", "^%s*(%S*)%s*(.-)%s*$")
	cmd = string.lower(cmd or "")
	rest = rest or ""
	if cmd == "" then
		cmd = "pp"
	end
	if cmd == "options" or cmd == "config" then
		M.Toggle()
	elseif cmd == "lang" then
		local code = string.lower(rest)
		if code == "fr" or code == "en" then C.Set("ui.locale", code) end
		SUI.Print(L("msg.lang", SUI.locale))
	elseif cmd == "errors" then
		SUI.Print(L("msg.lite.errors", SUI.errCount))
		local log = SUI.errlog or {}
		local from = getn(log) - 9
		if from < 1 then from = 1 end
		for i = from, getn(log) do SUI.Print(log[i]) end
	elseif cmd == "help" then
		SUI.Print(L("help.pallypower"))
		SUI.Print(L("msg.lite.help"))
	elseif SUI.commands[cmd] then
		if cmd == "pp" and string.lower(rest) == "options" then
			M.Toggle()
			return
		end
		local ok, err = pcall(SUI.commands[cmd].fn, rest)
		if not ok then SUI.Report("commande " .. cmd, err) end
	else
		SUI.Print(L("msg.unknown.cmd"))
	end
end

SLASH_SHIKIUI1 = "/sui"
SLASH_SHIKIUI2 = "/shikiui"
SlashCmdList["SHIKIUI"] = handler
SUI.Command = handler
