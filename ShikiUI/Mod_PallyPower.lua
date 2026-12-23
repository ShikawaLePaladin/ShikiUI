-- ShikiUI PallyPower : benedictions de raid pour paladin (module "pallypower"), dans l'esprit de PallyPower (addon 1.12 original :
-- reconnaissance du CONCEPT d'attribution par grille ; aucun code copie, tout reecrit).
-- Ce que fait le module :
--   1. Fenetre de grille : chaque membre du raid = une ligne, 5 benedictions en colonnes (Kings, Wisdom, Might, Salvation, Light).
--      Clic sur une case = attribuer / retirer CETTE benediction A CE joueur ; clic droit = retirer. En-tete : un bouton par
--      benediction (tout le monde / personne) et un bouton par classe presente (jeu par defaut de la classe, clic droit = vider).
--      Les attributions restent propres a ce module : jamais posees automatiquement, memoire dans ShikiUIDB (global).
--   2. Bouton "Benir" / touche (Bindings.xml SHIKIUI_PALLYPOWER, /sui pp cast) : pose a CHAQUE joueur ses benedictions attribuees,
--      UNE par tour (GCD 1,1 s), en sautant ceux qui l'ont deja (UnitBuff, simple OU greater : jamais reposee par-dessus). Greater
--      (option ; 30 min sur ce serveur) ou simple (10 min) selon le reglage pp.greater. Fonctionne EN combat (benedictions d'urgence).
--   3. Jugement (option pp.judge) : none / light / wisdom / crusader, pose sur la cible courante au demarrage du cycle.
-- NON VERIFIE EN JEU : noms des sorts (client ANGLAIS, meme limite assume que Mod_Totems ; un client francais ne trouvera pas les
--   benedictions), les 9 retours de GetRaidRosterInfo (var 6 = nom de classe EN, releve dans RaidTools), CastSpellByName(spell, unit)
--   sans SuperWoW (methode par echange de cible, comme le soin au clic), Bindings.xml charge par le client sans entree de .toc
--   (convention du dossier d'addon). Pas de synchronisation entre paladins (protocole addon : version 2). Benes de combat (Protection,
--   Liberte, Sacrifice) hors grille : elles se lient au clic via le module Soins au clic.
-- Cout declare : "medium" (grille construite UNE fois hors combat ; fenetre fermee = aucune minuterie, aucune lecture).
-- Lua 5.0 : pas de '#', '%', '...', select, string.match ; au plus 32 valeurs externes par fonction ; aucune globale non declaree.
ShikiUI = ShikiUI or {}
local SUI = ShikiUI
local C = SUI.Config
local L = SUI.L
local T = SUI.Theme

local M = {}
SUI.PallyPower = M

local getn, tinsert = table.getn, table.insert
local max = math.max
local floor, mmin, mmax = math.floor, math.min, math.max
local sfind, slower, sgsub, strsub = string.find, string.lower, string.gsub, string.sub
local EMPTY = ""

-- Pliage d'accents (UTF-8 FR -> lettres pures) : comparaisons de noms de buffs en plie.
-- Les cles sont les sequences UTF-8 FR en decimales : \195\169 = e accentue, etc.
local PLAIN = {
	["\195\160"] = "a", ["\195\162"] = "a", ["\195\164"] = "a", ["\195\167"] = "c", ["\195\168"] = "e",
	["\195\169"] = "e", ["\195\170"] = "e", ["\195\171"] = "e", ["\195\174"] = "i", ["\195\175"] = "i",
	["\195\180"] = "o", ["\195\182"] = "o", ["\195\185"] = "u", ["\195\187"] = "u", ["\195\188"] = "u",
	["\195\156"] = "u", ["\195\138"] = "e", ["\195\137"] = "e", ["\195\136"] = "e", ["\195\139"] = "e",
	["\195\135"] = "c", ["\195\142"] = "i", ["\195\143"] = "i", ["\195\148"] = "o", ["\195\150"] = "o",
	["\195\153"] = "u", ["\195\128"] = "a", ["\195\130"] = "a", ["\195\132"] = "a", ["\195\147"] = "o",
	["\195\146"] = "a", ["\195\149"] = "o", ["\195\154"] = "u", ["\195\161"] = "a", ["\195\163"] = "a",
	["\195\165"] = "a", ["\195\166"] = "a", ["\195\173"] = "i", ["\195\176"] = "o", ["\195\178"] = "o",
	["\195\177"] = "n", ["\195\145"] = "n", ["\195\152"] = "o", ["\195\151"] = "o",
}
local function fold(s)
	local out = slower(s)
	out = sgsub(out, "\195[\128-\191]", function(seq) return PLAIN[seq] or seq end)
	return out
end
local GAMEFR = (getglobal("GetLocale") and getglobal("GetLocale")() == "frFR") and true or false
M.GAMEFR = GAMEFR

M.on = false
M.win = nil
M.roster = {}            -- { { name, unit, file } } dans l'ordre du raid
M.nrost = 0
M.assign = nil           -- name -> { kings = true, ... } (persiste dans ShikiUIDB.global.pallypower.assign)
M.pairs = {}             -- file du cycle en cours : { unit, name, base, who }
M.npairs, M.qi = 0, 0
M.task = nil
M.castn = 0              -- benedictions posees depuis le debut du cycle
M.offset = 0             -- defilement de la grille
M.view = 22              -- lignes visibles
M.buffNames = {}         -- [unite] = { ["blessing of kings"] = true, ... } : noms des buffs lus par tour du cycle
M.tip = nil              -- infobulle cachee pour lire les noms de buffs (creee hors combat, voir EnsureTip)

-- Benedictions attribuables (noms EN du client) ; ordre de pose. [donnees du jeu]
M.BLESS = { "kings", "wisdom", "might", "salvation", "light", "sanctuary" }
M.SPELLS = { kings = "Blessing of Kings", wisdom = "Blessing of Wisdom", might = "Blessing of Might",
	salvation = "Blessing of Salvation", light = "Blessing of Light", sanctuary = "Blessing of Sanctuary" }
-- Benediction par defaut d'une classe (bouton Defauts). [donnees du jeu]
M.CLASSDEF = {
	WARRIOR = { might = true }, ROGUE = { might = true }, HUNTER = { might = true },
	MAGE = { wisdom = true }, WARLOCK = { wisdom = true }, PRIEST = { wisdom = true },
	DRUID = { wisdom = true }, SHAMAN = { wisdom = true }, PALADIN = { wisdom = true },
}
M.JUDGES = { none = EMPTY, light = "Judgement of Light", wisdom = "Judgement of Wisdom", crusader = "Judgement of the Crusader" }
M.GREATERPFX = "Greater "
-- Noms FR (client frFR depuis OctoWow) : incantations, jugements et lecture d'infobulle selon la langue du jeu.
-- Sequences d'echappement ASCII : \195\169 = e accentue, etc. (comparaisons faites en plie, voir fold plus bas).
M.SPELLS_FR = { kings = "Ben\195\169diction des Rois", wisdom = "Ben\195\169diction de Sagesse", might = "Ben\195\169diction de Puissance",
	salvation = "Ben\195\169diction de Salut", light = "Ben\195\169diction de Lumi\195\168re", sanctuary = "B\195\169n\195\169diction du sanctuaire" }
M.GREATER_FR = "Ben\195\169diction sup\195\169rieure "
M.SPELLS_GFR = { kings = "B\195\169n\195\169diction des rois sup\195\169rieure", wisdom = "B\195\169n\195\169diction de sagesse sup\195\169rieure", might = "B\195\169n\195\169diction de puissance sup\195\169rieure", salvation = "B\195\169n\195\169diction de salut sup\195\169rieure", light = "B\195\169n\195\169diction de lumi\195\168re sup\195\169rieure", sanctuary = "B\195\169n\195\169diction du sanctuaire sup\195\169rieure" }
M.JUDGES_FR = { light = "Jugement de Lumi\195\168re", wisdom = "Jugement de Sagesse", crusader = "Jugement du crois\195\169" }
M.ROWS = 40
M.MAXCLASS = 10

-- ---------------------------------------------------------------- attributions
local function deepCopy(t)
	local o = {}
	for k, v in pairs(t) do
		if type(v) == "table" then o[k] = deepCopy(v) else o[k] = v end
	end
	return o
end

-- Une grille PAR PERSONNAGE (ShikiUIDB.global.pallypower.assignc[Nom-Royaume]) ; la 1re fois, l'ancienne grille commune est copiee.
-- Un paladin ne maintient qu'UNE benediction par cible : on garde `keep`, les autres sont retirees.
function M.OnlyBless(a, keep)
	for j = 1, getn(M.BLESS) do
		local k = M.BLESS[j]
		if k ~= keep then
			a[k] = nil
			if a.sg then a.sg[k] = nil end
		end
	end
end

-- Anciennes sauvegardes avec plusieurs benedictions : on garde celle de 10 min (reglage voulu pour ce joueur), sinon la premiere.
function M.Normalize(db)
	for _, a in pairs(db) do
		local keep
		for j = 1, getn(M.BLESS) do
			local k = M.BLESS[j]
			if a[k] and a.sg and a.sg[k] then keep = keep or k end
		end
		for j = 1, getn(M.BLESS) do
			if a[M.BLESS[j]] then keep = keep or M.BLESS[j] end
		end
		if keep then M.OnlyBless(a, keep) end
	end
end

function M.LoadAssign()
	local all = C.GetGlobal("pallypower.assignc")
	if type(all) ~= "table" then
		all = {}
		C.SetGlobal("pallypower.assignc", all)
	end
	M.allAssign = all
	local key = C.CharKey() or "?"
	local db = all[key]
	if type(db) ~= "table" then
		local old = C.GetGlobal("pallypower.assign")
		db = type(old) == "table" and deepCopy(old) or {}
		all[key] = db
	end
	M.assignKey = key
	M.assign = db
	M.Normalize(db)
end

local function asg(name)
	local a = M.assign[name]
	if not a then
		a = {}
		M.assign[name] = a
	end
	return a
end

-- Une benediction est de 10 min si le joueur est marque "10" (toutes ses benedictions) ou si CETTE case l'est (clic droit).
function M.IsSingle(a, b)
	return a and a[b] and (a.single or (a.sg and a.sg[b])) and true or false
end

function M.AnySingle(a)
	if not a then return false end
	if a.single then return true end
	for j = 1, getn(M.BLESS) do
		if M.IsSingle(a, M.BLESS[j]) then return true end
	end
	return false
end

function M.Has(name, b)
	local a = M.assign[name]
	return a and a[b] and true or false
end

local function saveAssign()
	if M.demo then return end      -- demonstration : jamais ecrite dans la base
	if M.allAssign then
		M.allAssign[M.assignKey or "?"] = M.assign
		C.SetGlobal("pallypower.assignc", M.allAssign)
	end
	if M.mini and M.MiniPaint then M.MiniPaint() end
	if M.SyncSoon then M.SyncSoon() end
end

-- ancien indicateur "tout en 10 min" (a.single) : converti en 10 min par case, pour que le clic fasse defiler les etats case par case
local function unsingle(a)
	if not a.single then return end
	a.single = nil
	a.sg = a.sg or {}
	for j = 1, getn(M.BLESS) do
		local k = M.BLESS[j]
		if a[k] then a.sg[k] = true end
	end
end
M.Unsingle = unsingle

function M.Toggle(name, b, want)
	local a = asg(name)
	unsingle(a)
	if want == nil then want = not a[b] end
	if want then a[b] = true M.OnlyBless(a, b) else a[b] = nil end
	if a.sg then a.sg[b] = nil end
	saveAssign()
	M.PaintCells()
end

-- Pose une benediction sur un joueur : mode "10" = benediction de 10 min pour cette case seulement, sinon benediction superieure.
function M.Put10(name, b, ten)
	local a = asg(name)
	unsingle(a)
	a[b] = true
	M.OnlyBless(a, b)
	if ten then
		if not a.sg then a.sg = {} end
		a.sg[b] = true
	elseif a.sg then
		a.sg[b] = nil
	end
	saveAssign()
	M.PaintCells()
end

-- Bouton de classe : attr (jeu par defaut) ou vider la classe.
function M.SetClass(file, attr)
	for i = 1, M.nrost do
		local r = M.roster[i]
		if r.file == file then
			local a = asg(r.name)
			for j = 1, getn(M.BLESS) do a[M.BLESS[j]] = nil end
			if attr then
				local d = M.CLASSDEF[file]
				if d then
					for k, v in pairs(d) do
						if v then a[k] = true end
					end
				end
			end
		end
	end
	saveAssign()
	M.PaintCells()
end

function M.SetAll(b, want)
	for i = 1, M.nrost do
		local a = asg(M.roster[i].name)
		if want then
			unsingle(a)
			a[b] = true
			M.OnlyBless(a, b)
		else
			a[b] = nil
		end
	end
	saveAssign()
	M.PaintCells()
end

function M.ClearAll()
	for _, a in pairs(M.assign) do
		for k in pairs(a) do a[k] = nil end
	end
	saveAssign()
	M.PaintCells()
end

-- Classes presentes dans le raid, sans doublon.
M.classes = {}

function M.ScanClasses()
	for k in pairs(M.classes) do M.classes[k] = nil end
	for i = 1, M.nrost do
		local f = M.roster[i].file
		if f and not M.classes[f] then M.classes[f] = true end
	end
end

-- ---------------------------------------------------------------- liste du raid
local function rosterAdd(name, unit, file)
	for i = 1, M.nrost do
		if M.roster[i].name == name then return end
	end
	if M.nrost >= M.ROWS then return end
	M.nrost = M.nrost + 1
	M.roster[M.nrost] = { name = name, unit = unit, file = file or "WARRIOR", unk = not file }
end

-- Ce que le jeu dit du groupe en ce moment (noms et classes). Un membre loin ou en train d'arriver peut etre annonce sans nom
-- ou sans classe, sans nouvel evenement ensuite : la liste restait fausse jusqu'au /reload.
function M.RosterSig()
	local out, n = {}, 0
	local gnr = getglobal("GetNumRaidMembers")
	local nr = type(gnr) == "function" and gnr() or 0
	if nr > 0 then
		local gri = getglobal("GetRaidRosterInfo")
		for i = 1, gri and nr or 0 do
			local name, _, _, _, _, file = gri(i)
			n = n + 1
			out[n] = tostring(name) .. ":" .. tostring(file)
		end
	else
		local gnp = getglobal("GetNumPartyMembers")
		local np = type(gnp) == "function" and gnp() or 0
		for i = 1, np do
			local u = "party" .. i
			local _, file = UnitClass(u)
			n = n + 1
			out[n] = tostring(UnitName(u)) .. ":" .. tostring(file)
		end
	end
	return table.concat(out, ",")
end

-- Relit la liste si le groupe a change depuis la derniere lecture.
function M.CheckRoster()
	if M.on and not M.demo and M.rsig and M.RosterSig() ~= M.rsig then M.OnRoster() end
end

function M.ScanRoster()
	M.rsig = M.RosterSig()
	M.nrost = 0
	for i = 1, M.ROWS do M.roster[i] = nil end      -- groupe qui retrecit : aucune ancienne entree ne reste (ligne fantome)
	local nr = 0
	local gnr = getglobal("GetNumRaidMembers")
	if type(gnr) == "function" then nr = gnr() or 0 end
	if nr > 0 then
		local gri = getglobal("GetRaidRosterInfo")
		for i = 1, nr do
			if gri then
				local name, _, _, _, _, file = gri(i)
				if name then rosterAdd(name, "raid" .. i, file) end
			end
		end
	else
		local np = 0
		local gnp = getglobal("GetNumPartyMembers")
		if type(gnp) == "function" then np = gnp() or 0 end
		local _, fe = UnitClass("player")
		rosterAdd(UnitName("player") or EMPTY, "player", fe)
		for i = 1, np do
			local u = "party" .. i
			if UnitExists(u) then
				local _, f2 = UnitClass(u)
				rosterAdd(UnitName(u) or EMPTY, u, f2)
			end
		end
	end
	M.ScanClasses()
	M.offset = 0
	if M.win and M.win:IsShown() then M.Rebuild() end
end

function M.OnRoster()
	if M.on and not M.demo then
		M.ScanRoster()
		M.PrunePeers()
		M.AutoNew()
	end
end

-- Un paladin parti ne doit plus "couvrir" de benediction ; un nouvel arrivant ne parle que si on lui demande (REQ).
function M.PrunePeers()
	local here = {}
	for i = 1, M.nrost do here[M.roster[i].name] = true end
	local lists = { M.peers, M.peerKnown, M.peerSingle, M.peerFree, M.peerTanks, M.peerNormal, M.peerTalent }
	for i = 1, 7 do
		local t = lists[i]
		if t then
			for name in pairs(t) do
				if not here[name] then t[name] = nil end
			end
		end
	end
	local n = M.nrost
	if n ~= M.lastSize then
		M.lastSize = n
		if n > 1 and M.SyncReq then
			if M.rtask then SUI.Cancel(M.rtask) end
			M.rtask = SUI.After(3, function() M.rtask = nil if M.on then M.SyncReq() M.SyncSoon() end end, "pp.syncreq")
		end
	end
end

-- ---------------------------------------------------------------- benedictions posees ?
-- En 1.12, UnitBuff renvoie une TEXTURE, pas un nom (comme le documente Mod_PowerAuras) : le nom d'un buff se lit
-- par une infobulle cachee (SetUnitBuff + ligne 1), methode eprouvee dans PowerAuras. Les noms d'une unite sont lus
-- UNE fois par tour du cycle (cache par unite, vide a chaque BuildPairs) : au plus 32 lectures d'infobulle par joueur.
local function unitBuffNames(unit)
	local names = M.buffNames[unit]
	if names then return names end
	names = {}
	M.buffNames[unit] = names
	local ub = getglobal("UnitBuff")
	if type(ub) ~= "function" or not M.tip then return names end
	for i = 1, 32 do
		if not ub(unit, i) then break end
		M.tip:SetOwner(UIParent, "ANCHOR_NONE")
		M.tip:SetUnitBuff(unit, i)
		local fs = getglobal("ShikiUI_PPTipTextLeft1")
		local nm = fs and fs:GetText()
		if nm and nm ~= "" then names[fold(nm)] = true end
	end
	return names
end

-- Vrai si l'unite porte deja cette benediction (simple OU greater : on ne repose jamais par-dessus).
function M.HasBuff(unit, base)
	local names = unitBuffNames(unit)
	-- identifiant de la benediction (kings...) retrouve depuis son nom EN : les tables FR sont indexees par identifiant
	local id
	for j = 1, getn(M.BLESS) do
		if M.SPELLS[M.BLESS[j]] == base then id = M.BLESS[j] break end
	end
	local want, gw = fold(base), fold(M.GREATERPFX .. base)
	local fwant, fgw
	if id and M.SPELLS_FR[id] then
		fwant = fold(M.SPELLS_FR[id])
		fgw = fold(M.SPELLS_GFR[id] or (M.GREATER_FR .. M.SPELLS_FR[id]))
	end
	-- noms reconnus par l'icone dans le grimoire (autre traduction que les notres)
	local bs = id and M.byIcon and M.byIcon["s:" .. id]
	local bg = id and M.byIcon and M.byIcon["g:" .. id]
	if bs then bs = fold(bs) end
	if bg then bg = fold(bg) end
	for n in pairs(names) do
		if n == want or n == gw or n == fwant or n == fgw or n == bs or n == bg then return true end
	end
	return false
end

-- ---------------------------------------------------------------- chronos
-- Le client ne donne pas la duree des benedictions posees sur les AUTRES : le module compte a partir de SES lancements
-- (30 min la superieure, 10 min la simple). Heure reelle (time) : les chronos survivent a un /reload ou une reconnexion.
M.DUR_SINGLE, M.DUR_GREATER = 600, 1800

function M.Now()
	local t = getglobal("time")
	if type(t) == "function" then return t() end
	return GetTime()
end

function M.Timers()
	local all = C.GetGlobal("pallypower.timers")
	if type(all) ~= "table" then
		all = {}
		C.SetGlobal("pallypower.timers", all)
	end
	local key = M.assignKey or "?"
	if type(all[key]) ~= "table" then all[key] = {} end
	return all[key]
end

-- Apres un lancement : la superieure couvre toute la classe visible. Un paladin = une benediction par joueur.
-- foreign = pose vue par SuperWoW d'un autre lanceur : seuls les chronos de CETTE benediction sont remis a neuf (rien n'est annule).
function M.Stamp(unit, b, greater, foreign)
	if M.demo then return end
	local file
	for i = 1, M.nrost do
		if M.roster[i].unit == unit then file = M.roster[i].file end
	end
	local t, prev = M.Timers(), {}
	local vis = getglobal("UnitIsVisible")
	local e = M.Now() + (greater and M.DUR_GREATER or M.DUR_SINGLE)
	for i = 1, M.nrost do
		local r = M.roster[i]
		if r.unit == unit or (greater and r.file == file and (type(vis) ~= "function" or vis(r.unit))) then
			local rec = t[r.name]
			local a = M.assign and M.assign[r.name]
			if not foreign or (rec and rec.b == b) or (a and a[b]) then
				prev[r.name] = rec or false
				t[r.name] = { b = b, e = e }
			end
		end
	end
	if not foreign then M.lastStamp = { at = GetTime(), prev = prev } end
end

-- SuperWoW (UNIT_CASTEVENT) : toute benediction reussie sur un membre du groupe remet son chrono a neuf, qu'elle vienne du cycle,
-- d'un clic a la main, d'une macro ou d'un autre paladin. Sans cela le chrono ne connaissait que les poses du module
-- (ex. Salut refaite ailleurs : "4 min" affiches alors qu'il en restait 26).
function M.BlessOfSpell(sid)
	local si = getglobal("SpellInfo")
	if type(si) ~= "function" then return nil end
	local ok, nm, _, tex = pcall(si, sid)
	if not ok or type(nm) ~= "string" then return nil end
	local f = fold(nm)
	if not (sfind(f, "diction", 1, true) or sfind(f, "blessing", 1, true)) then return nil end   -- l'icone des Rois est aussi celle d'Armure du mage
	for b, en in pairs(M.SPELLS) do
		if f == fold(M.GREATERPFX .. en) or (M.SPELLS_GFR[b] and f == fold(M.SPELLS_GFR[b])) then return b, true end
		if f == fold(en) or (M.SPELLS_FR[b] and f == fold(M.SPELLS_FR[b])) then return b, false end
	end
	if type(tex) == "string" and M.BOOKICON then
		local _, _, file = sfind(slower(tex), "([^\\]+)$")
		for b, icons in pairs(M.BOOKICON) do
			if file == icons[2] then return b, true end
			if file == icons[1] then return b, false end
		end
	end
	return nil
end

function M.OnBlessCast(ev, a1, a2, a3, a4)
	if a3 ~= "CAST" or not a2 or M.nrost == 0 then return end
	local sid = tonumber(a4)
	if not sid then return end
	local b, greater = M.BlessOfSpell(sid)
	if not b then return end
	local unit
	for i = 1, M.nrost do
		local ex, g = UnitExists(M.roster[i].unit)
		if ex and g == a2 then unit = M.roster[i].unit end
	end
	if not unit then return end
	local _, me = UnitExists("player")
	local mine = me ~= nil and a1 == me
	M.Stamp(unit, b, greater, not mine)
	if mine then M.lastStamp = nil end          -- reussite confirmee par le serveur : un echec d'un AUTRE sort juste apres n'annule plus ce chrono
	if M.mini and M.MiniPaint then M.MiniPaint() end
end

-- Le serveur a refuse le sort : les chronos d'avant reviennent.
function M.Unstamp()
	local s = M.lastStamp
	if not s or GetTime() - s.at > 1 then return end
	local t = M.Timers()
	for name, rec in pairs(s.prev) do
		if rec then t[name] = rec else t[name] = nil end
	end
	M.lastStamp = nil
end

-- Secondes restantes de MA benediction b sur ce joueur ; nil = pas de chrono.
function M.Left(name, b)
	local rec = M.Timers()[name]
	if not rec or rec.b ~= b then return nil end
	local left = rec.e - M.Now()
	if left <= 0 then return nil end
	return left
end

function M.Expiring(name, b)
	local limit = (C.Get("pallypower.rebuff") or 4) * 60
	if limit <= 0 then return false end
	local left = M.Left(name, b)
	return (left and left < limit) and true or false
end

-- ---------------------------------------------------------------- cycle de benediction
-- La langue annoncee par le client (GetLocale) ne dit pas dans quelle langue sont les sorts : chez OctoWow un client "enUS" peut avoir
-- des sorts en francais, et l'inverse. Le nom lance est donc celui LU DANS LE GRIMOIRE : anglais ou francais, puis a defaut par l'icone
-- (independante de la langue). Sans grimoire lisible, on retombe sur la langue du client.
local function inBook(en, fr)
	local k = M.known
	if not k then return nil end
	return (en and k[fold(en)]) or (fr and k[fold(fr)]) or nil
end

-- Nom de la benediction b : greater = superieure, sinon simple
function M.BookName(b, greater)
	local en = greater and (M.GREATERPFX .. M.SPELLS[b]) or M.SPELLS[b]
	local fr = M.SPELLS_FR[b]
	if greater and fr then fr = M.SPELLS_GFR[b] or (M.GREATER_FR .. fr) end
	local real = inBook(en, fr)
	if not real and M.byIcon then real = M.byIcon[(greater and "g:" or "s:") .. b] end
	if real then return real end
	if GAMEFR and fr then return fr end
	return en
end

function M.JudgeName(jid)
	if not M.JUDGES[jid] or jid == "none" then return EMPTY end
	return inBook(M.JUDGES[jid], M.JUDGES_FR[jid]) or (GAMEFR and M.JUDGES_FR[jid]) or M.JUDGES[jid]
end

function M.SpellName(b, single)
	return M.BookName(b, C.Get("pallypower.greater") and not single)
end

-- Niveaux d'apprentissage des rangs (1.12) : le client refuse un rang trop haut sur une cible de bas niveau ("niveau trop bas").
-- Benediction superieure (30 min) : posee sur TOUS les niveaux par defaut (verifie par le joueur en jeu) ; l'option pallypower.greaterlvl permet de repasser en 10 min sous un niveau donne.
M.RANKLVL = { might = { 4, 12, 22, 32, 42, 52, 60 }, wisdom = { 14, 24, 34, 44, 54, 60 }, kings = { 20 }, salvation = { 26 },
	light = { 40, 50, 60 }, sanctuary = { 30, 40, 50, 60 } }
M.GREATERLVL = 0

-- Rang a lancer sur une unite : nil = rang maximum (pas de suffixe) ; n = rang n (au minimum 1 : sur une cible plus basse que le rang 1, on tente le rang 1 et le serveur tranche).
function M.RankFor(b, unit)
	local tbl = M.RANKLVL[b]
	local ul = getglobal("UnitLevel")
	local lv = tbl and type(ul) == "function" and ul(unit)
	if type(lv) ~= "number" or lv <= 0 then return nil end
	local r = 1
	for i = 1, getn(tbl) do
		if tbl[i] <= lv then r = i end
	end
	if r >= getn(tbl) then return nil end
	return r
end

-- Vrai si la cible est trop basse pour une benediction superieure (la pose devient une benediction simple de 10 min).
function M.LowLevel(unit)
	local ul = getglobal("UnitLevel")
	local lv = type(ul) == "function" and ul(unit)
	return type(lv) == "number" and lv > 0 and lv < (C.Get("pallypower.greaterlvl") or M.GREATERLVL)
end

-- Nom complet du sort pour une unite : single = 10 min ; rang adapte au niveau.
-- Renvoie aussi le booleen "simple" reellement utilise.
-- La Salut superieure touche TOUTE la classe. Elle reste en 30 min si chaque membre de la classe, soit a la Salut chez moi
-- (hors tank), soit recoit de moi une AUTRE benediction de 10 min : posee en 2e passe, elle remplace la Salut sur lui (un paladin
-- = une benediction par cible). Sinon (tank ou joueur sans rien de moi) : Salut en 10 min pour la classe, comme avant.
function M.GreaterOK(b, unit)
	if b ~= "salvation" or not unit then return true end
	local file
	for i = 1, M.nrost do
		if M.roster[i].unit == unit then file = M.roster[i].file end
	end
	if not file then return true end
	for i = 1, M.nrost do
		local r = M.roster[i]
		if r.file == file then
			local a = M.assign and M.assign[r.name]
			local ok = a and a.salvation and not M.IsTank(r.name)
			if not ok and a then
				for j = 1, getn(M.BLESS) do
					local o = M.BLESS[j]
					if o ~= "salvation" and M.IsSingle(a, o) and M.Knows(o) then ok = true end
				end
			end
			if not ok then return false end
		end
	end
	return true
end

function M.CastName(b, single, unit)
	if not single and (M.LowLevel(unit) or not M.GreaterOK(b, unit)) then single = true end
	local rk = M.RankFor(b, unit)
	local nm = M.SpellName(b, single)
	if single and rk then nm = nm .. "(" .. (M.rankWord or (GAMEFR and "Rang" or "Rank")) .. " " .. rk .. ")" end
	return nm, single
end

-- Joueur atteignable pour une benediction : present, connecte, visible, a 30 yd (UnitXP / SuperWoW, sinon bande de 28 yd) et en vue (UnitXP).
function M.Reachable(unit)
	if unit == "player" then return true end
	if not UnitExists(unit) then return false end
	local ic = getglobal("UnitIsConnected")
	if type(ic) == "function" and not ic(unit) then return false end
	local vis = getglobal("UnitIsVisible")
	if type(vis) == "function" and not vis(unit) then return false end
	local api = SUI.Api
	if api and type(api.Distance) == "function" then
		local d, src = api.Distance(unit)
		if src == "band" and d == nil then return false end
		if type(d) == "number" and d > 30 then return false end
	end
	if api and type(api.InSight) == "function" then
		if api.InSight(unit) == false then return false end
	end
	return true
end

-- Symboles des rois en sac (Benediction superieure) : nil si les sacs ne sont pas lisibles.
M.SYMBOL_ID = 21177
function M.SymbolCount()
	local gn, gl, gi = getglobal("GetContainerNumSlots"), getglobal("GetContainerItemLink"), getglobal("GetContainerItemInfo")
	if type(gn) ~= "function" or type(gl) ~= "function" then return nil end
	local n = 0
	for bag = 0, 4 do
		for slot = 1, (gn(bag) or 0) do
			local link = gl(bag, slot)
			if link and sfind(link, "item:" .. M.SYMBOL_ID .. ":", 1, true) then
				local cnt = 1
				if type(gi) == "function" then
					local _, c = gi(bag, slot)
					if type(c) == "number" and c > 0 then cnt = c end
				end
				n = n + cnt
			end
		end
	end
	return n
end

-- Vrai si on sait qu'il n'y a plus aucun Symbole : les benedictions deviennent des benedictions simples (10 min).
function M.NoSymbols()
	local n = M.SymbolCount()
	return n ~= nil and n <= 0
end

-- Construit la liste (unite, sort) de tout ce qui manque, dans l'ordre de la liste puis des benedictions.
-- Mes classes sans aucune benediction cote ShikiUI mais attribuees dans l'addon d'origine : on les reprend (jamais d'ecrasement).
function M.PullFromPallyPower()
	local me = UnitName("player")
	if not me then return end
	local seen, changed = {}, false
	for i = 1, M.nrost do
		local file = M.roster[i].file
		if file and not seen[file] then
			seen[file] = true
			local any = false
			for k = 1, M.nrost do
				local r = M.roster[k]
				local a = M.assign[r.name]
				if r.file == file and a then
					for j = 1, getn(M.BLESS) do if a[M.BLESS[j]] then any = true end end
				end
			end
			if not any then
				local b = M.OrigBless(me, file)
				if b and M.Knows(b) then
					for k = 1, M.nrost do
						local r = M.roster[k]
						if r.file == file then
							local a = asg(r.name)
							a[b] = true
							changed = true
						end
					end
				end
			end
		end
	end
	if changed then saveAssign() end
end

function M.BuildPairs()
	M.PullFromPallyPower()
	M.npairs, M.qi, M.castn = 0, 0, 0
	M.skipped = 0
	M.buffNames = {}   -- les noms de buffs sont relus a chaque tour du cycle
	M.noSym = M.NoSymbols()
	if M.noSym then SUI.Print(L("msg.pallypower.nosymbol")) end
	M.ScanKnown()      -- une benediction absente du livre de sorts (talent non appris) est ignoree au lieu d'echouer en silence
	-- deux passes : d'abord les benedictions de classe (30 min), ensuite les benedictions simples (10 min).
	-- Une benediction de classe touche TOUTE la classe : posee apres, elle ecraserait la benediction simple d'un autre joueur de la classe
	-- (ex. Sagesse de classe sur le druide soigneur ecraserait Puissance 10 min sur le druide feral).
	local renewed = {}      -- classes qui vont recevoir une superieure pendant ce cycle
	for pass = 1, 2 do
		for i = 1, M.nrost do
			local r = M.roster[i]
			local a = M.assign[r.name]
			if a then
				for j = 1, getn(M.BLESS) do
					local b = M.BLESS[j]
					if a[b] then
						-- cible de bas niveau : benediction simple, au rang que son niveau permet (seconde passe)
						local nm, single = M.CastName(b, M.IsSingle(a, b) or M.noSym, r.unit)
						if nm and M.Knows(b) and (pass == 2) == single
							and ((pass == 2 and renewed[r.file]) or M.Expiring(r.name, b) or not M.HasBuff(r.unit, M.SPELLS[b])) then
							M.npairs = M.npairs + 1
							local greater = (not single and C.Get("pallypower.greater")) and true or false
							if greater then renewed[r.file] = true end
							M.pairs[M.npairs] = { unit = r.unit, name = nm, base = M.SPELLS[b], frb = GAMEFR and M.SPELLS_FR[b] or nil, who = r.name, tries = 0,
								b = b, greater = greater, force = (pass == 2 and renewed[r.file]) or nil }
						end
					end
				end
			end
		end
	end
end

local function castOn(unit, name)
	-- SuperWoW : lancement direct sur l'unite ; sinon methode par echange de cible (comme le soin au clic).
	if SUI.Api.superwow then
		CastSpellByName(name, unit)
		return
	end
	local had = UnitExists("target")
	TargetUnit(unit)
	CastSpellByName(name)
	if SpellIsTargeting and SpellIsTargeting() then SpellStopTargeting() end      -- cible refusee : pas de sort "en attente" au curseur
	if had then TargetLastTarget() else ClearTarget() end                          -- (TargetUnit attend un jeton d'unite, pas un nom)
end

-- Un tour du cycle : pose UNE benediction (GCD), planifie le tour suivant ; arret propre quand tout est pose.
function M.CastStep()
	if not M.on or not M.task then return end
	if UnitIsDead("player") then return end      -- mort : le cycle attend (file gardee)
	-- une incantation en cours (soin, ...) serait interrompue par la benediction : le tour est repousse
	if M.busyUntil and GetTime() < M.busyUntil then return end
	-- verification du dernier lancement (buffs relus a neuf) : le serveur ou le temps de recharge global a pu le refuser
	local lp = M.lastp
	if lp then
		M.buffNames[lp.unit] = nil
		if UnitExists(lp.unit) and not UnitIsDead(lp.unit) and not M.HasBuff(lp.unit, lp.base) and lp.tries < 2 then
			lp.checks = (lp.checks or 0) + 1
			if lp.checks < 2 then return end             -- laisser le temps au serveur (latence) : pas de 2e Symbole gaspille
			lp.checks = 0
			lp.tries = lp.tries + 1
			castOn(lp.unit, lp.name)
			M.Stamp(lp.unit, lp.b, lp.greater)
			return
		end
		M.lastp = nil
	end
	while M.qi < M.npairs do
		M.qi = M.qi + 1
		local p = M.pairs[M.qi]
		-- le jeton "raidN" peut designer un autre joueur si le raid a change depuis la construction de la file
		if p and UnitExists(p.unit) and not UnitIsDead(p.unit) and (not p.who or UnitName(p.unit) == p.who) then
			-- buffs relus a neuf : une benediction superieure posee plus haut couvre peut-etre deja toute la classe, ou un autre paladin est passe
			M.buffNames[p.unit] = nil
			if not p.force and M.HasBuff(p.unit, p.base) and not (p.who and M.Expiring(p.who, p.b)) then
				-- deja couvert
			elseif not M.Reachable(p.unit) then
				M.skipped = (M.skipped or 0) + 1      -- hors de portee / de vue : ignore pour ce cycle
			else
				castOn(p.unit, p.name)
				M.Stamp(p.unit, p.b, p.greater)
				p.tries = 1
				M.lastp = p
				M.castn = M.castn + 1
				M.PaintStatus()
				return
			end
		end
	end
	local sk = M.skipped or 0
	M.Stop()
	M.PaintStatus()
	if M.castn > 0 then SUI.Print(L("msg.pallypower.done", M.castn)) end
	if sk > 0 then SUI.Print(L("msg.pallypower.range", sk)) end
end

function M.CastAll()
	if not M.on then SUI.Print(L("msg.pallypower.off")) return end
	if M.npairs > 0 and M.qi < M.npairs then SUI.Print(L("msg.pallypower.busy")) return end
	if M.task then SUI.Cancel(M.task) M.task = nil end
	-- le jugement part avant tout, meme si plus personne ne manque (c'est un geste a part)
	local jid = C.Get("pallypower.judge") or "none"
	local j = M.JudgeName(jid)
	if j ~= EMPTY and UnitExists("target") and UnitCanAttack("player", "target") then CastSpellByName(j) end
	M.BuildPairs()
	if M.npairs == 0 then
		SUI.Print(L("msg.pallypower.allset"))
		M.PaintStatus()
		return
	end
	M.qi = 0
	M.task = SUI.Every(1.7, M.CastStep, "pp.cast", true)
	M.CastStep()
	M.PaintStatus()
end

function M.Stop()
	if M.task then SUI.Cancel(M.task) M.task = nil end
	M.npairs, M.qi, M.lastp = 0, 0, nil
end

-- ---------------------------------------------------------------- fenetre (grille)
-- Clic gauche : fait defiler vide -> superieure (30 min) -> 10 min -> vide. Clic droit : pose la benediction de 10 min sur CETTE case
-- (ou la convertit en 10 min) ; un second clic droit la retire.
local function cellClick()
	local b = this
	if not (b.who and b.bless) then return end
	local a = M.assign[b.who]
	if a then unsingle(a) end
	if a and a[b.bless] and not M.IsSingle(a, b.bless) then
		M.Toggle(b.who, b.bless, false)
	else
		M.Put10(b.who, b.bless, false)      -- superieure (30 min), a la place de l'ancienne
	end
end

local function cellRClick()
	local b = this
	if not (b.who and b.bless) then return end
	local a = M.assign[b.who]
	if a then unsingle(a) end
	if a and a[b.bless] and M.IsSingle(a, b.bless) then
		M.Toggle(b.who, b.bless, false)
	else
		M.Put10(b.who, b.bless, true)       -- 10 min, a la place de l'ancienne
	end
end

local function mkBtn(parent, label, w, h, fn, rfn)
	local b = CreateFrame("Button", nil, parent)
	b:SetWidth(w)
	b:SetHeight(h)
	T.Backdrop(b, T.c.bg, T.c.border)
	b.txt = T.Text(b, 10, T.c.text, "CENTER", true)
	b.txt:SetPoint("CENTER", b, "CENTER", 0, 0)
	b.txt:SetText(label or EMPTY)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", function()
		if arg1 == "RightButton" and rfn then rfn() else fn() end
	end)
	return b
end

local function tip(b, key)
	b:SetScript("OnEnter", function()
		GameTooltip:SetOwner(this, "ANCHOR_TOP")
		GameTooltip:AddLine(L(key), 1, 1, 1, 1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end



-- Dimensions de la fenetre classique : 6 colonnes de bene (74 px + 6 d ecart) + colonne de noms, hauteur
-- selon le nombre de LIGNES affichees (fini la moitie d ecran vide avec 4 joueurs).
local COLW, COLGAP = 74, 6
-- Colonne des cases : x = 136 (T, 10, nom a gauche) ; la fenetre detaillee epouse EXACTEMENT les 6 colonnes (le pas est de 80)
local GRIDX = 136
function M.WinW()
	return GRIDX + (getn(M.BLESS) - 1) * (COLW + COLGAP) + COLW + 12
end
function M.WinH()
	local rows = 0
	for i = 1, M.ROWS do
		local r = M.list and M.list[i]
		if r and r.name then rows = rows + 1 end
	end
	if rows < 1 then rows = 1 end
	return 30 + 18 + 6 + rows * (14 + 4) + 16 + 4 * 24 + 10
end
function M.Build()
	if M.win then return end
	local f = CreateFrame("Frame", "ShikiUI_PallyPowerWin", UIParent)
	f:SetWidth(M.WinW())
	f:SetHeight(M.WinH())
	T.Backdrop(f, T.c.panel, T.c.border)
	f:SetFrameStrata("HIGH")
	f:EnableMouse(true)
	f:EnableMouseWheel(true)
	f:SetClampedToScreen(true)
	f:Hide()
	M.win = f
	f.title = T.Text(f, 13, T.c.text, "LEFT")
	f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -8)
	f.title:SetText(L("mod.pallypower.title"))
	f.status = T.Text(f, 11, T.c.dim, "LEFT")
	f.status:SetPoint("LEFT", f.title, "RIGHT", 10, 0)
	f.close = mkBtn(f, "x", 18, 18, function() M.Close() end)
	f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
	-- rangee 1 : un bouton par benediction (tout le monde / clic droit : personne)
	f.allB = {}
	for j = 1, getn(M.BLESS) do
		local b = M.BLESS[j]
		local btn = mkBtn(f, L("mod.pallypower.bless." .. b), 74, 18,
			function() M.SetAll(b, not M.AllHave(b)) end,
			function() M.SetAll(b, false) end)
		btn:SetPoint("TOPLEFT", f, "TOPLEFT", GRIDX + (j - 1) * (COLW + COLGAP), -30)     -- pile au-dessus de la colonne de cases
		f.allB[b] = btn
	end
	-- rangee 2 : boutons de classes presentes (jeu par defaut / clic droit = vider)
	f.classB = {}
	for i = 1, M.MAXCLASS do
		local b = mkBtn(f, EMPTY, 46, 18, function()
			local file = this.file
			if not file then return end
			M.PickerOpen(this, M.Knows, M.MyClassBless(file), function(bless, ten) M.ApplyClassAssign(file, bless, ten) end)
		end, function()
			if this.file then M.SetClass(this.file, false) end
		end)
		b:SetPoint("TOPLEFT", f, "TOPLEFT", 10 + (i - 1) * 50, -52)
		b:Hide()
		f.classB[i] = b
	end
	-- grille : NOM + une case par benediction, M.ROWS lignes preparees, M.view visibles (molette)
	f.rows = {}
	for i = 1, M.ROWS do
		local row = CreateFrame("Frame", nil, f)
		row:SetHeight(14)
		row:SetWidth(M.WinW() - 16)
		row.bg = row:CreateTexture(nil, "BACKGROUND")
		row.bg:SetAllPoints(row)
		row.bg:SetTexture(1, 1, 1, (i / 2 == floor(i / 2)) and 0.05 or 0.02)
		row.name = T.Text(row, 10, T.c.text, "LEFT", true)
		row.name:SetPoint("LEFT", row, "LEFT", 40, 0)
		row.name:SetWidth(84)
		row.bT = mkBtn(row, "T", 16, 13, function()
			local r = this:GetParent()
			if r._n then M.ToggleFlag(r._n, "tank") end
		end)
		row.bT:SetPoint("LEFT", row, "LEFT", 2, 0)
		tip(row.bT, "msg.pallypower.tip.rowtank")
		row.bS = mkBtn(row, "10", 18, 13, function()
			local r = this:GetParent()
			if r._n then M.ToggleFlag(r._n, "single") end
		end)
		row.bS:SetPoint("LEFT", row, "LEFT", 20, 0)
		tip(row.bS, "msg.pallypower.tip.rowsingle")
		row.cells = {}
		for j = 1, getn(M.BLESS) do
			local b = M.BLESS[j]
			local cell = CreateFrame("Button", nil, row)
			cell:SetWidth(74)
			cell:SetHeight(13)
			cell.bless = b
			T.Backdrop(cell, T.c.bg, T.c.border)
			cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			cell:SetScript("OnClick", function()
				if arg1 == "RightButton" then cellRClick() else cellClick() end
			end)
			cell:SetPoint("LEFT", row, "LEFT", GRIDX - 8 + (j - 1) * (COLW + COLGAP), 0)   -- aligne sur les boutons de colonne
			tip(cell, "msg.pallypower.tip.cell")
			row.cells[b] = cell
		end
		if i == 1 then
			row:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -74)
		else
			row:SetPoint("TOPLEFT", f.rows[i - 1], "BOTTOMLEFT", 0, -2)
		end
		row:Hide()
		f.rows[i] = row
	end
	-- pied : defauts, vider, BENIR
	f.bDef = mkBtn(f, L("msg.pallypower.b.def"), 80, 20, function()
		for i = 1, M.nrost do
			local r = M.roster[i]
			local d = M.CLASSDEF[r.file]
			local a = asg(r.name)
			for k in pairs(a) do a[k] = nil end
			if d then
				for k, v in pairs(d) do
					if v then a[k] = true end
				end
			end
		end
		saveAssign()
		M.PaintCells()
	end)
	f.bDef:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 8)
	f.bClear = mkBtn(f, L("msg.pallypower.b.clear"), 80, 20, function() M.ClearAll() end)
	f.bClear:SetPoint("LEFT", f.bDef, "RIGHT", 6, 0)
	f.bCast = mkBtn(f, L("msg.pallypower.cast"), 110, 20, function() M.CastAll() end)
	f.bCast:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 8)
	f.bAuto = mkBtn(f, L("msg.pallypower.b.auto"), 80, 20, function() M.AutoAssign() end)
	tip(f.bAuto, "msg.pallypower.tip.auto")
	f.bTank = mkBtn(f, L("msg.pallypower.b.tank"), 80, 20, function() M.TargetFlag("tank") end)
	tip(f.bTank, "msg.pallypower.tip.tank")
	f.bOne = mkBtn(f, L("msg.pallypower.b.single"), 80, 20, function() M.TargetFlag("single") end)
	tip(f.bOne, "msg.pallypower.tip.single")
	f.bRep = mkBtn(f, L("msg.pallypower.b.report"), 80, 20, function() M.Report() end)
	tip(f.bRep, "msg.pallypower.tip.report")
	f.bWis = mkBtn(f, L("msg.pallypower.b.whisper"), 80, 20, function() M.WhisperAll() end)
	tip(f.bWis, "msg.pallypower.tip.whisper")
	f.bTeam = mkBtn(f, L("msg.pallypower.b.team"), 62, 18, function() M.TeamToggle() end)
	f.bTeam:SetPoint("TOPRIGHT", f, "TOPRIGHT", -46, -4)
	T.GearButton(f, "pallypower", { size = 14, point = "TOPRIGHT", x = -26, y = -4, title = L("msg.pallypower.gear") })
	f:SetScript("OnMouseWheel", function()
		if arg1 > 0 then M.Scroll(-3) else M.Scroll(3) end
	end)
	SUI.Layout.Register(f, "pp.win", "CENTER", 240, 0)
	if SUI.Mover and SUI.Mover.Register then
		SUI.Mover.Register("pp.win", f, { label = L("mod.pallypower.title"), scale = false })
	end
	M.DragWire(f, "pp.win")
	T.OnAccent(function()
		if M.win and M.win:IsShown() then M.PaintCells() end
	end)
end

-- ---------------------------------------------------------------- icones et classes
M.BICON = { kings = "Spell_Magic_MageArmor", wisdom = "Spell_Holy_SealOfWisdom", might = "Spell_Holy_FistOfJustice",
	salvation = "Spell_Holy_SealOfSalvation", light = "Spell_Holy_PrayerOfHealing02", sanctuary = "Spell_Holy_GreaterBlessingofSanctuary" }
M.CORDER = { "WARRIOR", "ROGUE", "HUNTER", "MAGE", "WARLOCK", "PRIEST", "DRUID", "SHAMAN", "PALADIN" }
M.CCOORD = { WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.5, 0, 0.25 }, ROGUE = { 0.5, 0.75, 0, 0.25 }, DRUID = { 0.75, 1, 0, 0.25 },
	HUNTER = { 0, 0.25, 0.25, 0.5 }, SHAMAN = { 0.25, 0.5, 0.25, 0.5 }, PRIEST = { 0.5, 0.75, 0.25, 0.5 }, WARLOCK = { 0.75, 1, 0.25, 0.5 },
	PALADIN = { 0, 0.25, 0.5, 0.75 } }
-- (nombre de joueurs de la classe, nombre qui portent cette attribution)
function M.ClassState(file, b)
	local n, have = 0, 0
	for i = 1, M.nrost do
		local r = M.roster[i]
		if r.file == file then
			n = n + 1
			if M.Has(r.name, b) then have = have + 1 end
		end
	end
	return n, have
end

local CELL = 34

local function iconBtn(parent, tex)
	local b = CreateFrame("Button", nil, parent)
	b:SetWidth(CELL)
	b:SetHeight(CELL)
	T.Backdrop(b, T.c.bg, T.c.border)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2)
	b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
	b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	if tex then b.icon:SetTexture(tex) end
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	return b
end

-- ---------------------------------------------------------------- petit menu de choix (une icone par benediction)
local PSIZE, PGAP = 26, 3

function M.PickerClose()
	if M.picker then M.picker:Hide() end
end

function M.PickerBuild()
	if M.picker then return end
	local p = CreateFrame("Frame", "ShikiUI_PPPicker", M.win)
	p:SetWidth(8 + (getn(M.BLESS) + 1) * (PSIZE + PGAP))
	p:SetHeight(PSIZE + 22)
	T.Backdrop(p, T.c.panel, T.c.border)
	p:SetFrameStrata("FULLSCREEN_DIALOG")
	p:SetClampedToScreen(true)
	p:EnableMouse(true)
	p:Hide()
	p.b = {}
	for i = 1, getn(M.BLESS) + 1 do
		local bless = M.BLESS[i]                  -- la derniere case (nil) : aucune
		local c = CreateFrame("Button", nil, p)
		c:SetWidth(PSIZE)
		c:SetHeight(PSIZE)
		T.Backdrop(c, T.c.bg, T.c.border)
		c:SetPoint("TOPLEFT", p, "TOPLEFT", 4 + (i - 1) * (PSIZE + PGAP), -4)
		c.bless = bless
		if bless then
			c.icon = c:CreateTexture(nil, "ARTWORK")
			c.icon:SetPoint("TOPLEFT", c, "TOPLEFT", 2, -2)
			c.icon:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -2, 2)
			c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		else
			c.txt = T.Text(c, 13, T.c.text, "CENTER", true)
			c.txt:SetPoint("CENTER", c, "CENTER", 0, 0)
			c.txt:SetText("x")
		end
		c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		c:SetScript("OnClick", function()
			if this.off then return end
			local pick, b, ten = p.onPick, this.bless, arg1 == "RightButton"
			p:Hide()
			if pick then pick(b, (b and ten) and true or false) end
		end)
		c:SetScript("OnEnter", function()
			GameTooltip:SetOwner(this, "ANCHOR_TOP")
			GameTooltip:AddLine(this.bless and L("msg.pallypower.bless." .. this.bless) or L("msg.pallypower.pick.none"), 1, 1, 1, 1)
			if this.off then GameTooltip:AddLine(L("msg.pallypower.pick.unknown"), 0.7, 0.7, 0.7, 1) end
			GameTooltip:Show()
		end)
		c:SetScript("OnLeave", function() GameTooltip:Hide() end)
		p.b[i] = c
	end
	p.hint = T.Text(p, 9, T.c.dim, "CENTER")
	p.hint:SetPoint("BOTTOM", p, "BOTTOM", 0, 5)
	p.hint:SetText(L("msg.pallypower.pick.hint"))
	M.picker = p
end

-- anchor = bouton clique (un second clic dessus referme), knows(b) = ce paladin la connait, current = choix actuel,
-- onPick(benediction ou nil, dix minutes)
function M.PickerOpen(anchor, knows, current, onPick)
	M.PickerBuild()
	local p = M.picker
	if p:IsShown() and p.anchor == anchor and p.cur == current then
		p:Hide()
		return
	end
	p.anchor, p.cur, p.onPick = anchor, current, onPick
	local ar, ag, ab = T.Accent()
	local bc = T.c.border
	for i = 1, getn(M.BLESS) + 1 do
		local c = p.b[i]
		if c.bless then
			c.off = not knows(c.bless)
			c.icon:SetTexture("Interface\\Icons\\" .. M.BICON[c.bless])
			local v = c.off and 0.3 or 1
			c.icon:SetVertexColor(v, v, v, 1)  -- style:ok
		end
		if c.bless and c.bless == current then
			c:SetBackdropBorderColor(ar, ag, ab, 1)
		else
			c:SetBackdropBorderColor(bc[1], bc[2], bc[3], bc[4] or 1)
		end
	end
	p:ClearAllPoints()
	p:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	p:Show()
end

-- Bascule entre la vue Paladins et la vue par joueur.
function M.ApplyView()
	local f = M.win
	if not f then return end
	M.PickerClose()
	if C.Get("pallypower.team") then
		M.TeamApply()
		return
	end
	if M.twin then M.twin:Hide() end
	f.bTeam.txt:SetText(L("msg.pallypower.b.team"))
	f:SetWidth(M.WinW())
	f:SetHeight(520)
	M.Put(f.bDef, 10, 8, 80)
	M.Put(f.bClear, 94, 8, 80)
	M.Put(f.bAuto, 178, 8, 80)
	M.Put(f.bCast, M.WinW() - 10 - 110, 8, 110)
	f.bTank:Hide()
	f.bOne:Hide()
	M.Put(f.bRep, 10, 36, 100)
	M.Put(f.bWis, 114, 36, 100)
	for _, b in pairs(f.allB) do b:Show() end
	M.PaintRows()
end

-- Tout le monde dans la liste porte-t-il cette attribution ? (bouton d'en-tete : tout / personne)
function M.AllHave(b)
	if M.nrost == 0 then return false end
	for i = 1, M.nrost do
		if not M.Has(M.roster[i].name, b) then return false end
	end
	return true
end

function M.Scroll(d)
	if not M.win then return end
	local maxoff = mmax(0, M.nrost - M.view)
	M.offset = mmax(0, mmin(maxoff, M.offset + d))
	M.PaintRows()
end

-- Peint les lignes visibles (noms, couleurs de classe) et rattache les cases a leur joueur.
function M.PaintRows()
	local f = M.win
	if not f then return end
	if C.Get("pallypower.team") then return end
	-- hauteur ADAPTEE : la fenetre epouse le nombre de joueurs affiches (fini la moitie d ecran vide)
	local vis = 0
	for i2 = M.offset + 1, M.offset + M.view do
		if M.roster[i2] then vis = vis + 1 end
	end
	local want = 30 + 18 + 6 + max(vis, 1) * (14 + 4) + 16 + 4 * 24 + 10
	if f:GetHeight() ~= want then f:SetHeight(want) end
	for i = 1, M.ROWS do
		local row = f.rows[i]
		local r = M.roster[i]
		if r and i > M.offset and i <= M.offset + M.view then
			row.name:SetText(r.name)
			local cc = RAID_CLASS_COLORS[r.file]
			if cc then row.name:SetTextColor(cc.r, cc.g, cc.b) end
			row._n = r.name
			local fa = M.assign[r.name]
			M.PaintFlag(row.bT, M.IsTank(r.name))
			M.PaintFlag(row.bS, fa and fa.single)
			row:Show()
			for j = 1, getn(M.BLESS) do
				row.cells[M.BLESS[j]].who = r.name
			end
		else
			row._n = nil
			row:Hide()
		end
	end
end

-- Peint l'ETAT des cases (attribuee = bordure accent) sans reconstruire.
function M.PaintCells()
	local f = M.win
	if not f or not f:IsShown() then return end
	local ar, ag, ab = T.Accent()
	local bc = T.c.border
	for i = 1, M.ROWS do
		local row = f.rows[i]
		if row:IsShown() and row._n then
			for j = 1, getn(M.BLESS) do
				local cell = row.cells[M.BLESS[j]]
				if not cell.ico then
					cell.ico = cell:CreateTexture(nil, "ARTWORK")
					cell.ico:SetWidth(11)
					cell.ico:SetHeight(11)
					cell.ico:SetPoint("LEFT", cell, "LEFT", 3, 0)
					cell.ico:SetTexCoord(0.07, 0.93, 0.07, 0.93)
					cell.ico:SetTexture("Interface\\Icons\\" .. M.BICON[cell.bless])
				end
				if cell.who and M.Has(cell.who, cell.bless) then
					cell:SetBackdropBorderColor(ar, ag, ab, 1)
					cell:SetBackdropColor(ar, ag, ab, 0.22)          -- case attribuee : fond teinte + icone de la benediction
					cell.ico:Show()
				else
					cell:SetBackdropBorderColor(bc[1], bc[2], bc[3], bc[4] or 1)
					local bg = T.c.bg
					cell:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
					cell.ico:Hide()
				end
				if not cell.ten then
					cell.ten = T.Text(cell, 10, T.c.text, "CENTER")
					cell.ten:SetPoint("CENTER", cell, "CENTER", 6, 0)
				end
				local aa = cell.who and M.assign[cell.who]
				cell.ten:SetText((aa and M.IsSingle(aa, cell.bless)) and "10 min" or EMPTY)
			end
		end
	end
	M.PaintClasses()
	M.PaintStatus()
end

-- Peint les boutons de classes presentes.
function M.PaintClasses()
	local f = M.win
	if not f then return end
	if C.Get("pallypower.team") then return end
	local n = 0
	for file in pairs(M.classes) do
		n = n + 1
		local b = f.classB[n]
		if b then
			b.txt:SetText(file)
			b.file = file
			b:Show()
		end
	end
	for i = n + 1, M.MAXCLASS do
		f.classB[i].file = nil
		f.classB[i]:Hide()
	end
end

function M.PaintStatus()
	local f = M.win
	if not f then return end
	if M.npairs > 0 and M.qi < M.npairs then
		f.status:SetText(L("msg.pallypower.progress", M.qi, M.npairs))
	elseif M.nrost > 0 then
		f.status:SetText(L("msg.pallypower.count", M.nrost))
	else
		f.status:SetText(EMPTY)
	end
end

-- Reconstruit la grille (roster change) : lignes, classes, cases.
function M.Rebuild()
	M.Build()
	M.ApplyView()
	M.PaintRows()
	M.PaintCells()
end

function M.Open()
	if not M.on then return end
	SUI.WhenSafe(function()
		if not M.on then return end
		M.Build()
		if not M.demo then M.ScanRoster() end      -- en demonstration le groupe simule est conserve
		M.win:Show()
		M.Rebuild()
	end)
end

function M.Close()
	M.PickerClose()
	if M.win then M.win:Hide() end
end

function M.ToggleWin()
	if M.win and M.win:IsShown() then M.Close() else M.Open() end
end

-- ---------------------------------------------------------------- attribution automatique, tanks, benedictions de 10 min
-- Drapeaux par joueur (dans M.assign[nom]) : tank = recoit Rois + Puissance + Lumiere (jamais Salut) ; single = benedictions
-- SIMPLES (10 min) posees a ce joueur au lieu des benedictions superieures (utile pour un tank, un hybride, un joueur precis).
M.TANKSET = { "kings", "might", "light", "sanctuary" }   -- (2026-11-19) Sanctuary : la bene tank ajoutee aux tanks
M.HYBRID = { PALADIN = true, SHAMAN = true, DRUID = true }

-- Sorts connus du paladin (livre de sorts) : on n'attribue jamais une benediction qu'il ne possede pas.
-- Icones des benedictions : { simple, superieure } (nom de texture sans le chemin)
M.BOOKICON = {
	kings = { "spell_magic_magearmor", "spell_magic_greaterblessingofkings" },
	wisdom = { "spell_holy_sealofwisdom", "spell_holy_greaterblessingofwisdom" },
	might = { "spell_holy_fistofjustice", "spell_holy_greaterblessingofkings" },
	salvation = { "spell_holy_sealofsalvation", "spell_holy_greaterblessingofsalvation" },
	light = { "spell_holy_prayerofhealing02", "spell_holy_greaterblessingoflight" },
	sanctuary = { "spell_nature_lightningshield", "spell_holy_greaterblessingofsanctuary" },
}

function M.ScanKnown()
	local gsn = getglobal("GetSpellName")
	local gst = getglobal("GetSpellTexture")
	local known, byIcon = {}, {}
	local any, word = false, nil
	if type(gsn) == "function" then
		for i = 1, 300 do
			local nm, rank = gsn(i, "spell")
			if not nm then break end
			any = true
			local low = fold(nm)
			known[low] = nm
			if not word and type(rank) == "string" then
				local _, _, w = string.find(rank, "^(%a+) %d")
				if w == "Rank" or w == "Rang" then word = w end
			end
			-- le nom doit dire "benediction" / "blessing" : d'autres sorts partagent ces icones
			if type(gst) == "function" and (string.find(low, "diction", 1, true) or string.find(low, "blessing", 1, true)) then
				local tex = gst(i, "spell")
				if type(tex) == "string" then
					local _, _, file = string.find(slower(tex), "([^\\]+)$")
					for b, icons in pairs(M.BOOKICON) do
						if file == icons[1] then byIcon["s:" .. b] = nm end
						if file == icons[2] then byIcon["g:" .. b] = nm end
					end
				end
			end
		end
	end
	M.known = any and known or nil
	M.byIcon = any and byIcon or nil
	M.rankWord = word
end

function M.Knows(b)
	if not M.known then return true end
	local fr = M.SPELLS_FR[b]
	if inBook(M.SPELLS[b], fr) then return true end
	if inBook(M.GREATERPFX .. M.SPELLS[b], M.SPELLS_GFR[b]) then return true end
	local icons = M.byIcon
	return (icons and (icons["s:" .. b] or icons["g:" .. b])) and true or false
end

-- Vrai quand mon grimoire est lu et ne contient AUCUNE benediction (paladin de niveau 1 a 3).
function M.KnowsNone()
	if not M.known then return false end
	for j = 1, getn(M.BLESS) do
		if M.Knows(M.BLESS[j]) then return false end
	end
	return true
end

M.peerTanks = {}      -- [nom] = true : tank annonce par le chef avec l'addon PallyPower (messages TANK / CLTNK), pour la session
-- Ma specialisation : paladin avec le plus de points dans Protection (onglet 2) = tank, sans avoir a se marquer a la main.
-- Relu au plus toutes les 3 s (IsTank est appele pour chaque ligne du raid).
M.specTank, M.specAt = false, -100
function M.SpecTank()
	local now = GetTime()
	if now - M.specAt < 3 then return M.specTank end
	M.specAt = now
	M.specTank = false
	local _, class = UnitClass("player")
	local gtt = getglobal("GetTalentTabInfo")
	if class == "PALADIN" and type(gtt) == "function" then
		local ok, a, b, c = pcall(function()
			local _, _, p1 = gtt(1)
			local _, _, p2 = gtt(2)
			local _, _, p3 = gtt(3)
			return p1, p2, p3
		end)
		if ok and type(a) == "number" and type(b) == "number" and type(c) == "number" then
			M.specTank = (b > 0 and b >= a and b >= c) and true or false
		end
	end
	return M.specTank
end

function M.IsTank(name)
	local a = M.assign and M.assign[name]
	if (a and a.tank) or M.peerTanks[name] then return true end
	-- mon propre rang : tank d'apres ma specialisation, sauf si je l'ai retire a la main (a.nospec)
	if name == UnitName("player") and not (a and a.nospec) and M.SpecTank() then return true end
	return false
end

function M.SetFlag(name, flag, want)
	local a = asg(name)
	if want == nil then want = not a[flag] end
	if want then a[flag] = true else a[flag] = nil end
	saveAssign()
	M.PaintCells()
	M.PaintRows()
	return want
end

-- ---------------------------------------------------------------- repartition (bouton Auto et Auto equipe)
-- Regle du joueur (2026-11-25) : Salut, puis Sagesse / Puissance, puis Rois, puis Lumiere. Un paladin ne maintient qu'UNE benediction
-- par cible. Chaque paladin garde la meme benediction superieure sur toutes les classes ; les joueurs a qui elle ne convient pas
-- (tank, hybride) recoivent de CE paladin une benediction de 10 min a la place. Jamais de Salut a un tank (sauf paladin tank).
M.PLANSLOTS = { "salv", "mw", "kings", "light", "sanct" }
M.SLOTBLESS = { salv = "salvation", kings = "kings", light = "light", sanct = "sanctuary" }
M.MELEE = { WARRIOR = true, ROGUE = true, HUNTER = true }

function M.SlotBless(slot, file)
	if slot == "mw" then
		if M.MELEE[file] then return "might" end
		return "wisdom"
	end
	return M.SLOTBLESS[slot]
end

-- Ce que ce joueur doit recevoir, du plus important au moins important (un par paladin present).
function M.WishList(r)
	local file = r.file
	local w
	if M.IsTank(r.name) then
		w = { "kings", "might", "light", "sanctuary", "wisdom" }
		if file == "PALADIN" then tinsert(w, 1, "sanctuary") end       -- paladin tank : Sanctuaire d'abord (10 min, de mes propres mains), jamais la Salut
	elseif file == "WARRIOR" or file == "ROGUE" then
		w = { "salvation", "might", "kings", "light", "sanctuary" }
	elseif file == "MAGE" or file == "WARLOCK" or file == "PRIEST" then
		w = { "salvation", "wisdom", "kings", "light", "sanctuary" }
	elseif file == "HUNTER" then
		w = { "salvation", "might", "kings", "wisdom", "light", "sanctuary" }
	else
		-- druide / chaman / paladin : rage ou energie = corps a corps (puissance d'abord), mana = sagesse d'abord
		local pt = 0
		local upt = getglobal("UnitPowerType")
		if type(upt) == "function" then pt = upt(r.unit) or 0 end
		if pt == 1 or pt == 3 then
			w = { "salvation", "might", "kings", "wisdom", "light", "sanctuary" }
		elseif file == "PALADIN" then
			w = { "salvation", "wisdom", "kings", "light", "might", "sanctuary" }
		else
			w = { "salvation", "wisdom", "kings", "might", "light", "sanctuary" }
		end
	end
	if not C.Get("pallypower.autosalv") then
		for i = getn(w), 1, -1 do
			if w[i] == "salvation" then table.remove(w, i) end
		end
	end
	return w
end

local function slotKnown(name, slot)
	if slot == "mw" then return M.TeamKnows(name, "might") or M.TeamKnows(name, "wisdom") end
	return M.TeamKnows(name, M.SLOTBLESS[slot])
end

local function slotOf(b)
	if b == "might" or b == "wisdom" then return "mw" end
	for slot, bb in pairs(M.SLOTBLESS) do
		if bb == b then return slot end
	end
	return nil
end

-- Priorite par paladin (/sui pp prefer Nom benediction), gardee d'un raid a l'autre.
function M.Prefs()
	local t = C.GetGlobal("pallypower.prefer")
	if type(t) ~= "table" then
		t = {}
		C.SetGlobal("pallypower.prefer", t)
	end
	return t
end

M.PREFWORD = { salut = "salvation", salvation = "salvation", salva = "salvation", lumiere = "light", light = "light",
	rois = "kings", kings = "kings", sagesse = "wisdom", wisdom = "wisdom", puissance = "might", might = "might",
	sanctuaire = "sanctuary", sanctuary = "sanctuary" }

-- Place imposee : la priorite reglee, sinon un paladin tank donne la Salut.
function M.PrefSlot(name)
	local b = M.Prefs()[name]
	if b then return slotOf(b) end
	if M.IsTank(name) then return "salv" end
	return nil
end

function M.SetPref(name, word)
	if not name or name == EMPTY then
		local any = false
		for n, b in pairs(M.Prefs()) do
			any = true
			SUI.Print(L("msg.pallypower.pref.set", n, L("msg.pallypower.bless." .. b)))
		end
		if not any then SUI.Print(L("msg.pallypower.pref.usage")) end
		return
	end
	name = string.upper(string.sub(name, 1, 1)) .. string.lower(string.sub(name, 2))
	word = string.lower(word or EMPTY)
	if word == "none" or word == "aucune" then
		M.Prefs()[name] = nil
		SUI.Print(L("msg.pallypower.pref.none", name))
		return
	end
	local b = M.PREFWORD[word]
	if not b then
		SUI.Print(L("msg.pallypower.pref.usage"))
		return
	end
	M.Prefs()[name] = b
	SUI.Print(L("msg.pallypower.pref.set", name, L("msg.pallypower.bless." .. b)))
end

-- Points dans le talent "Improved Blessings" (Sagesse / Puissance) : le mien est lu dans l'arbre (3, 1), celui des autres dans leur SELF.
M.peerTalent = {}      -- [nom] = points
function M.BlessTalent(name)
	if name ~= UnitName("player") then return M.peerTalent[name] or 0 end
	local gti = getglobal("GetTalentInfo")
	if type(gti) ~= "function" then return 0 end
	local ok, _, _, _, _, rank = pcall(gti, 3, 1)
	if ok and type(rank) == "number" then return rank end
	return 0
end

-- Qui prend Sagesse / Puissance grace a son talent : le plus de points, sans priver le raid d'une benediction que lui seul connait.
local function talentPick(free, want, chosen)
	local best, score
	for k = 1, getn(free) do
		local p = free[k]
		local pts = M.BlessTalent(p)
		if not chosen[p] and pts > 0 and slotKnown(p, "mw") then
			local alone = false
			for i = 1, getn(want) do
				local s = want[i]
				if s ~= "mw" and slotKnown(p, s) then
					local other = false
					for j = 1, getn(free) do
						if free[j] ~= p and slotKnown(free[j], s) then other = true end
					end
					if not other then alone = true end
				end
			end
			local n = pts * 100 - k
			if not alone and (not score or n > score) then best, score = p, n end
		end
	end
	return best
end

-- Benediction que donne deja ce paladin (pour qu'il la garde).
local function heldSlot(name)
	for i = 1, getn(M.CORDER) do
		local file = M.CORDER[i]
		if M.classes[file] then
			local b
			if name == UnitName("player") then
				b = M.MyClassBless(file)
			else
				local bid = M.peers[name] and M.peers[name][M.SYNC_CLS[file] or -1]
				for bb, id in pairs(M.SYNC_BID) do
					if id == bid then b = bb end
				end
			end
			if b then return slotOf(b) end
		end
	end
	return nil
end

-- Un paladin hors de la repartition donne-t-il deja quelque chose ? (benedictions annoncees : classe + exceptions)
local function fixedList(free)
	local isFree, out = {}, {}
	for i = 1, getn(free) do isFree[free[i]] = true end
	if C.Get("pallypower.autosplit") == false then return out end
	for name, p in pairs(M.peers) do
		if not isFree[name] then
			local any = false
			for id = 0, 9 do
				if p[id] and p[id] >= 0 then any = true end
			end
			if any then tinsert(out, name) end
		end
	end
	return out
end

local function fixedCover(fixed, r)
	local covered = {}
	local cid = M.SYNC_CLS[r.file]
	for i = 1, getn(fixed) do
		local bid = M.peerNormal[fixed[i]] and M.peerNormal[fixed[i]][r.name]
		if not bid then bid = cid and M.peers[fixed[i]][cid] end
		for b, id in pairs(M.SYNC_BID) do
			if id == bid then covered[b] = true end
		end
	end
	return covered
end

-- Quel paladin tient quelle benediction superieure : priorites reglees, puis Sagesse / Puissance au talent, puis les plus rares d'abord ;
-- chacun garde la sienne, et la Salut va de preference aux autres paladins que moi.
local function pickSlots(free, fixed)
	local taken = {}
	for i = 1, getn(fixed) do
		local p = M.peers[fixed[i]]
		for b, id in pairs(M.SYNC_BID) do
			for cid = 0, 9 do
				if p[cid] == id then taken[slotOf(b) or "?"] = true end
			end
		end
	end
	local order = {}
	for i = 1, getn(M.PLANSLOTS) do
		local s = M.PLANSLOTS[i]
		if not taken[s] and (s ~= "salv" or C.Get("pallypower.autosalv")) then tinsert(order, s) end
	end
	local want, cap = {}, {}
	for i = 1, getn(order) do
		local s = order[i]
		cap[s] = 0
		for k = 1, getn(free) do
			if slotKnown(free[k], s) then cap[s] = cap[s] + 1 end
		end
		if cap[s] > 0 and getn(want) < getn(free) then tinsert(want, s) end
	end
	local chosen, used = {}, {}
	local held = {}
	for k = 1, getn(free) do held[free[k]] = heldSlot(free[k]) end
	-- d'abord les places imposees (priorite reglee, paladin tank)
	local open = {}
	for i = 1, getn(order) do open[order[i]] = true end
	for k = 1, getn(free) do
		local p = free[k]
		local s = M.PrefSlot(p)
		if s and open[s] and not used[s] and slotKnown(p, s) then
			local listed = false
			for i = 1, getn(want) do
				if want[i] == s then listed = true end
			end
			if not listed then
				for i = getn(want), 1, -1 do
					if not used[want[i]] then want[i] = s break end
				end
			end
			chosen[p] = s
			used[s] = true
		end
	end
	local function place(s)
		local best, score
		for k = 1, getn(free) do
			local p = free[k]
			if not chosen[p] and slotKnown(p, s) then
				local n = 100 - k
				local mySalv = s == "salv" and p == UnitName("player")      -- je passe en dernier pour la Salut
				if held[p] == s and not mySalv then n = n + 10000 end
				if mySalv then n = n - 1000 end
				for i = 1, getn(want) do
					if want[i] ~= s and slotKnown(p, want[i]) then n = n - 100 end
				end
				if not score or n > score then best, score = p, n end
			end
		end
		if best then chosen[best] = s used[s] = true end
	end
	for i = 1, getn(want) do
		if want[i] == "mw" and not used.mw then
			local p = talentPick(free, want, chosen)
			if p then chosen[p] = "mw" used.mw = true end
		end
	end
	local byCap = {}
	for i = 1, getn(want) do
		local at = 1
		while byCap[at] and cap[byCap[at]] <= cap[want[i]] do at = at + 1 end
		tinsert(byCap, at, want[i])
	end
	for i = 1, getn(byCap) do
		if not used[byCap[i]] then place(byCap[i]) end
	end
	for i = 1, getn(order) do
		if not used[order[i]] then place(order[i]) end
	end
	return chosen
end

-- free = paladins dont on decide la benediction. Retour : { greater = [paladin][classe], give = [joueur][paladin] }
function M.Plan(free)
	local fixed = fixedList(free)
	local chosen = pickSlots(free, fixed)
	local total = getn(free) + getn(fixed)
	local plan = { greater = {}, give = {}, free = free }
	local seq = {}                 -- paladins dans l'ordre d'importance de leur benediction
	for i = 1, getn(M.PLANSLOTS) do
		for k = 1, getn(free) do
			if chosen[free[k]] == M.PLANSLOTS[i] then tinsert(seq, free[k]) end
		end
	end
	for k = 1, getn(free) do
		if not chosen[free[k]] then tinsert(seq, free[k]) end
		plan.greater[free[k]] = {}
	end
	for i = 1, M.nrost do
		local r = M.roster[i]
		local wish = M.WishList(r)
		local target = {}
		for k = 1, mmin(total, getn(wish)) do target[wish[k]] = true end
		local covered = fixedCover(fixed, r)
		local give = {}
		for k = 1, getn(seq) do
			local p = seq[k]
			if chosen[p] then
				local g = M.SlotBless(chosen[p], r.file)
				if target[g] and not covered[g] and M.TeamKnows(p, g) then
					give[p] = g
					covered[g] = true
				end
			end
		end
		for k = 1, getn(seq) do
			local p = seq[k]
			if not give[p] then
				for j = 1, getn(wish) do
					if not covered[wish[j]] and M.TeamKnows(p, wish[j]) then
						give[p] = wish[j]
						covered[wish[j]] = true
						break
					end
				end
			end
		end
		plan.give[r.name] = give
	end
	-- benediction superieure de chaque paladin sur chaque classe : la plus demandee, celle de son role en cas d'egalite
	for k = 1, getn(free) do
		local p = free[k]
		for c = 1, getn(M.CORDER) do
			local file = M.CORDER[c]
			if M.classes[file] then
				local count = {}
				for i = 1, M.nrost do
					local r = M.roster[i]
					local g = r.file == file and plan.give[r.name][p]
					if g then count[g] = (count[g] or 0) + 1 end
				end
				local own = chosen[p] and M.SlotBless(chosen[p], file)
				local best, n = nil, 0
				if own and count[own] then best, n = own, count[own] end
				for j = 1, getn(M.BLESS) do
					local b = M.BLESS[j]
					if count[b] and count[b] > n then best, n = b, count[b] end
				end
				plan.greater[p][file] = best
			end
		end
	end
	return plan
end

-- Ecrit MA part du plan dans la grille (only = un seul joueur).
function M.ApplyPlanSelf(plan, only)
	local me = UnitName("player")
	local mine = plan.greater[me]
	if not mine then return end
	for i = 1, M.nrost do
		local r = M.roster[i]
		if not only or r.name == only then
			local a = asg(r.name)
			for j = 1, getn(M.BLESS) do a[M.BLESS[j]] = nil end
			a.sg, a.single = nil, nil
			local g = plan.give[r.name][me]
			if g then
				a[g] = true
				if g ~= mine[r.file] then a.sg = { [g] = true } end
				if C.Get("pallypower.autosingle") and (M.IsTank(r.name) or M.HYBRID[r.file]) then a.single = true end
			end
		end
	end
	if not only then
		for file in pairs(M.classes) do M.MirrorToPallyPower(file, mine[file]) end
	end
end

function M.AutoOne(r)
	if M.nrost == 0 then M.ScanRoster() end
	M.ApplyPlanSelf(M.Plan({ (UnitName("player")) }), r.name)
end

function M.AutoAssign()
	if M.nrost == 0 then M.ScanRoster() end
	M.ApplyPlanSelf(M.Plan({ (UnitName("player")) }))
	saveAssign()
	M.PaintCells()
	M.PaintRows()
	if M.TeamPaint then M.TeamPaint() end
	SUI.Print(L("msg.pallypower.autodone", M.nrost))
end

-- La grande benediction qu'un autre joueur de la meme classe a deja dans la grille (le choix fait a la main passe avant le plan).
function M.MateBless(r)
	if M.IsTank(r.name) then return end
	for i = 1, M.nrost do
		local o = M.roster[i]
		if o.name ~= r.name and o.file == r.file and not o.unk and not M.IsTank(o.name) then
			local a = M.assign[o.name]
			if a then
				for j = 1, getn(M.BLESS) do
					local b = M.BLESS[j]
					if a[b] and not M.IsSingle(a, b) then return b end
				end
			end
		end
	end
end

-- Un tank marque quand il etait seul de sa classe garde une superieure (30 min, toute la classe). Des qu'un autre de la classe a une
-- benediction differente, celle du tank passe en 10 min (meme benediction), sinon l'une ecraserait l'autre.
function M.TankToSingle(file)
	local done = false
	for i = 1, M.nrost do
		local t = M.roster[i]
		local ta = t.file == file and M.IsTank(t.name) and M.assign[t.name]
		if ta then
			for j = 1, getn(M.BLESS) do
				local b = M.BLESS[j]
				if ta[b] and not M.IsSingle(ta, b) then
					local clash = false
					for k = 1, M.nrost do
						local o = M.roster[k]
						local oa = k ~= i and o.file == file and M.assign[o.name]
						if oa and not oa[b] then
							for n = 1, getn(M.BLESS) do
								if oa[M.BLESS[n]] then clash = true end
							end
						end
					end
					if clash then
						ta.sg = ta.sg or {}
						ta.sg[b] = true
						done = true
						SUI.Print(L("msg.pallypower.tank10", t.name, L("msg.pallypower.bless." .. b)))
					end
				end
			end
		end
	end
	return done
end

-- Nouveaux arrivants (option pallypower.autonew) : chacun recoit sa benediction dans la grille. Seuls les joueurs arrives depuis la
-- derniere lecture et SANS aucune benediction sont servis : les reglages existants ne bougent pas. La premiere lecture ne fait que noter.
function M.AutoNew()
	local first = M.seen == nil
	local old = M.seen or {}
	local solo = (M.seenN or 0) <= 1
	local me = UnitName("player")
	local unknown = getglobal("UNKNOWNOBJECT")
	local now, new, n = {}, {}, 0
	for i = 1, M.nrost do
		local r = M.roster[i]
		if not r.unk and r.name ~= EMPTY and r.name ~= unknown then
			now[r.name] = true
			n = n + 1
			-- moi-meme : servi quand le groupe se forme
			if not old[r.name] or (solo and r.name == me and M.nrost > 1) then tinsert(new, r) end
		end
	end
	M.seen, M.seenN = now, n
	if first or M.nrost < 2 or not C.Get("pallypower.autonew") then return end
	local _, class = UnitClass("player")
	if class ~= "PALADIN" then return end
	local done = false
	for i = 1, getn(new) do
		local r = new[i]
		local a = M.assign[r.name]
		local has = false
		for j = 1, getn(M.BLESS) do
			if a and a[M.BLESS[j]] then has = true end
		end
		if not has then
			local b = M.MateBless(r)
			if b and M.Knows(b) then
				a = asg(r.name)
				a.sg, a.single = nil, nil
				a[b] = true
			else
				M.AutoOne(r)
				a = M.assign[r.name]
			end
			for j = 1, getn(M.BLESS) do
				local k = M.BLESS[j]
				if a and a[k] then
					done = true
					SUI.Print(L("msg.pallypower.joined", r.name, L("msg.pallypower.bless." .. k)))
				end
			end
		end
	end
	for i = 1, getn(new) do
		if M.TankToSingle(new[i].file) then done = true end
	end
	if done then
		saveAssign()
		M.PaintCells()
		M.PaintRows()
		if M.TeamPaint then M.TeamPaint() end
	end
end

function M.ToggleFlag(n, flag)
	if M.nrost == 0 then M.ScanRoster() end
	local rr
	for i = 1, M.nrost do
		if M.roster[i].name == n then rr = M.roster[i] end
	end
	if not rr then
		SUI.Print(L("msg.pallypower.notinraid", n))
		return nil
	end
	local want
	if flag == "tank" then
		want = not M.IsTank(n)
		M.SetFlag(n, flag, want)
		if not want then M.peerTanks[n] = nil end
		if n == UnitName("player") then asg(n).nospec = (not want) and true or nil end      -- retire a la main : la specialisation ne le remet pas
		M.ShareTank(n, want)
	else
		want = M.SetFlag(n, flag)
	end
	if flag == "tank" and want then
		M.AutoOne(rr)
		saveAssign()
		M.PaintCells()
		M.PaintRows()
	end
	SUI.Print(L(want and ("msg.pallypower.flag." .. flag .. ".on") or ("msg.pallypower.flag." .. flag .. ".off"), n))
	return want
end

-- Joueur cible (le "focus" du 1.12) : bascule tank / 10 min sur lui, s il fait partie du groupe.
function M.TargetFlag(flag)
	local n = UnitName("target")
	if not n or not UnitExists("target") then
		SUI.Print(L("msg.pallypower.notarget"))
		return
	end
	M.ToggleFlag(n, flag)
end

function M.Put(b, x, y, w)
	b:ClearAllPoints()
	b:SetWidth(w)
	b:SetPoint("BOTTOMLEFT", M.win, "BOTTOMLEFT", x, y)
	b:Show()
end

function M.PaintFlag(b, on)
	local ar, ag, ab = T.Accent()
	local bc = T.c.border
	if on then
		b:SetBackdropBorderColor(ar, ag, ab, 1)
	else
		b:SetBackdropBorderColor(bc[1], bc[2], bc[3], bc[4] or 1)
	end
end

-- Deplacement a la souris : glisser sur le fond (les boutons gardent leur clic). Meme enregistrement que le mode "Deplacer".
local function dragWire(f, key)
	local function stop()
		local fr = M.dragf
		if not fr then return end
		M.dragf = nil
		fr:StopMovingOrSizing()
		local l, b = fr:GetLeft(), fr:GetBottom()
		if not (l and b) then return end
		local sc = fr:GetScale() or 1
		local rec = SUI.Mover and SUI.Mover.items and SUI.Mover.items[key]
		if rec and SUI.Mover.Commit then
			SUI.Mover.Commit(rec, l * sc, b * sc)
		elseif SUI.Layout then
			local _, _, s = C.GetPos(SUI.Layout.ReadKey(key))
			C.SetPos(SUI.Layout.WriteKey(key), l * sc, b * sc, s)
			SUI.Layout.Apply(key)
		end
	end
	f:EnableMouse(true)
	f:SetScript("OnMouseDown", function()
		if arg1 ~= "LeftButton" or SUI.InCombat() then return end
		this:StartMoving()
		M.dragf = this
	end)
	f:SetScript("OnMouseUp", stop)
	f:SetScript("OnHide", stop)
end
M.DragWire = dragWire

-- ---------------------------------------------------------------- demonstration (/sui pp demo) : raid simule, vos attributions ne sont pas touchees
M.DEMOCLASS = { "WARRIOR", "WARRIOR", "ROGUE", "ROGUE", "HUNTER", "HUNTER", "MAGE", "MAGE", "MAGE", "MAGE", "WARLOCK", "WARLOCK", "WARLOCK",
	"PRIEST", "PRIEST", "PRIEST", "PRIEST", "DRUID", "DRUID", "DRUID", "SHAMAN", "SHAMAN", "SHAMAN" }

function M.Demo(on)
	if on == false then
		if not M.demo then return end
		M.demo = false
		M.assign = M.realAssign or M.assign
		M.realAssign = nil
		M.ScanRoster()
		M.PaintCells()
		SUI.Print(L("msg.pallypower.demo.off"))
		return
	end
	if not M.on then return end
	if not M.demo then M.realAssign = M.assign end
	M.demo = true
	M.assign = {}
	M.nrost = 0
	local n = 0
	for i = 1, 5 do
		n = n + 1
		M.roster[n] = { name = "Paladin" .. i, unit = "raid" .. n, file = "PALADIN" }
	end
	for i = 1, getn(M.DEMOCLASS) do
		n = n + 1
		M.roster[n] = { name = "Joueur" .. i, unit = "raid" .. n, file = M.DEMOCLASS[i] }
	end
	M.nrost = n
	M.ScanClasses()
	M.offset = 0
	asg("Joueur1").tank = true
	asg("Paladin3").tank = true
	M.AutoAssign()
	M.Build()
	M.win:Show()
	M.Rebuild()
	SUI.Print(L("msg.pallypower.demo.on", n))
end

-- ---------------------------------------------------------------- rapport : dire aux joueurs qui recoit quoi
local function className(file)
	local t = getglobal("LOCALIZED_CLASS_NAMES_MALE")
	return (t and t[file]) or file
end

-- Lignes du rapport : une par benediction, avec les classes completes puis les joueurs isoles ; derniere ligne : les 10 minutes.
function M.ReportLines()
	local lines = {}
	for j = 1, getn(M.BLESS) do
		local b = M.BLESS[j]
		local full, solo = {}, {}
		for _, file in ipairs(M.CORDER) do
			local n, have = M.ClassState(file, b)
			if n > 0 and have == n then
				tinsert(full, className(file))
			elseif have > 0 then
				for i = 1, M.nrost do
					local r = M.roster[i]
					if r.file == file and M.Has(r.name, b) then tinsert(solo, r.name) end
				end
			end
		end
		if getn(full) + getn(solo) > 0 then
			local who = table.concat(full, ", ")
			if getn(solo) > 0 then who = who .. (who ~= EMPTY and " + " or EMPTY) .. table.concat(solo, ", ") end
			tinsert(lines, L("msg.pallypower.bless." .. b) .. " : " .. who)
		end
	end
	local sg = {}
	for i = 1, M.nrost do
		local a = M.assign[M.roster[i].name]
		if M.AnySingle(a) then tinsert(sg, M.roster[i].name) end
	end
	if getn(sg) > 0 then tinsert(lines, L("msg.pallypower.rep.single") .. " : " .. table.concat(sg, ", ")) end
	return lines
end

-- Envoie le rapport au chat du raid (sinon du groupe) ; hors groupe il s'affiche chez toi seulement.
function M.Report()
	local lines = M.ReportLines()
	if getn(lines) == 0 then
		SUI.Print(L("msg.pallypower.rep.none"))
		return 0
	end
	local ch
	if GetNumRaidMembers and GetNumRaidMembers() > 0 then ch = "RAID" elseif GetNumPartyMembers and GetNumPartyMembers() > 0 then ch = "PARTY" end
	local head = L("msg.pallypower.rep.head")
	if ch then SendChatMessage(head, ch) else SUI.Print(head) end
	for i = 1, getn(lines) do
		local t = lines[i]
		if string.len(t) > 250 then t = strsub(t, 1, 247) .. "..." end
		if ch then SendChatMessage(t, ch) else SUI.Print(t) end
	end
	return getn(lines)
end

-- Texte prive d'un joueur : ses benedictions (et "10 min" si besoin), nil s'il n'en a aucune.
function M.WhisperText(name)
	local a = M.assign[name]
	if not a then return nil end
	local t = {}
	for j = 1, getn(M.BLESS) do
		if a[M.BLESS[j]] then tinsert(t, L("msg.pallypower.bless." .. M.BLESS[j])) end
	end
	if getn(t) == 0 then return nil end
	local s = L("msg.pallypower.whisper", table.concat(t, ", "))
	if M.AnySingle(a) then s = s .. " " .. L("msg.pallypower.whisper.single") end
	return s
end

-- Un message prive par joueur, espaces (anti-flood) : 1 toutes les 0,6 s.
function M.WhisperAll()
	if M.wtask then SUI.Cancel(M.wtask) M.wtask = nil end
	M.wq = {}
	local me = UnitName("player")
	for i = 1, M.nrost do
		local r = M.roster[i]
		if r.name ~= me then
			local t = M.WhisperText(r.name)
			if t then tinsert(M.wq, { r.name, t }) end
		end
	end
	M.wi = 0
	if getn(M.wq) == 0 then
		SUI.Print(L("msg.pallypower.rep.none"))
		return 0
	end
	SUI.Print(L("msg.pallypower.rep.wsent", getn(M.wq)))
	M.wtask = SUI.Every(0.6, function()
		M.wi = M.wi + 1
		local e = M.wq[M.wi]
		if not e then
			SUI.Cancel(M.wtask)
			M.wtask = nil
			return
		end
		SendChatMessage(e[2], "WHISPER", nil, e[1])
	end, "pp.whisper")
	return getn(M.wq)
end

-- ---------------------------------------------------------------- synchro entre paladins (meme canal que PallyPowerTW : prefixe PLPWR)
M.SYNC_PREFIX = "PLPWR"
M.SYNC_CLS = { WARRIOR = 0, ROGUE = 1, PRIEST = 2, DRUID = 3, PALADIN = 4, HUNTER = 5, MAGE = 6, WARLOCK = 7, SHAMAN = 8 }
M.SYNC_BID = { wisdom = 0, might = 1, salvation = 2, light = 3, kings = 4, sanctuary = 5 }
M.peers = {}

local function syncChan()
	if GetNumRaidMembers and GetNumRaidMembers() > 0 then return "RAID" end
	if GetNumPartyMembers and GetNumPartyMembers() > 0 then return "PARTY" end
	return nil
end

local function syncSend(msg)
	local ch = syncChan()
	local sam = getglobal("SendAddonMessage")
	if not ch or type(sam) ~= "function" then return false end
	sam(M.SYNC_PREFIX, msg, ch, UnitName("player"))
	return true
end

-- Texte "SELF" : rangs des benedictions connues puis, par classe (0-9), la benediction que JE donne ("n" = aucune).
function M.SyncSelfText()
	local s = "SELF "
	local order = { "wisdom", "might", "salvation", "light", "kings", "sanctuary" }      -- ids PLPWR 0 a 5
	local pts = math.min(9, M.BlessTalent(UnitName("player")))
	for i = 1, 6 do
		s = s .. (M.Knows(order[i]) and ("1" .. (i <= 2 and pts or 0)) or "nn")
	end
	s = s .. "@"
	for id = 0, 9 do
		local ch = "n"
		for file, cid in pairs(M.SYNC_CLS) do
			if cid == id then
				local b = M.MyClassBless(file) or M.OrigBless(UnitName("player"), file)
				if b then ch = tostring(M.SYNC_BID[b]) end
			end
		end
		s = s .. ch
	end
	return s
end

-- Envoie mes attributions aux autres paladins (utile seulement si je suis paladin et qu'il y a un groupe).
function M.SyncSend()
	if M.demo or C.Get("pallypower.sync") == false then return false end
	local _, cls = UnitClass("player")
	if cls ~= "PALADIN" then return false end
	local ok = syncSend(M.SyncSelfText())
	M.SyncNormal()
	return ok
end

-- Mes exceptions de 10 min (message NASSIGN de PallyPowerTW) ; -1 retire celles que je n'ai plus.
M.sentNormal = {}
function M.SyncNormal()
	local me = UnitName("player")
	local now = {}
	for i = 1, M.nrost do
		local r = M.roster[i]
		local a = M.assign and M.assign[r.name]
		local cid = M.SYNC_CLS[r.file]
		if a and cid then
			local main = M.MyClassBless(r.file)
			for j = 1, getn(M.BLESS) do
				local b = M.BLESS[j]
				if b ~= main and M.IsSingle(a, b) then
					now[r.name] = cid
					syncSend("NASSIGN " .. me .. " " .. cid .. " " .. r.name .. " " .. M.SYNC_BID[b])
					break
				end
			end
		end
	end
	for name, cid in pairs(M.sentNormal) do
		if not now[name] then syncSend("NASSIGN " .. me .. " " .. cid .. " " .. name .. " -1") end
	end
	M.sentNormal = now
end

-- Le chef me donne une exception pour un joueur (bid -1 = retour a la benediction de sa classe).
function M.OnNormalForMe(sender, name, bid)
	if not M.CanRemote(sender) then return end
	local file
	for i = 1, M.nrost do
		if M.roster[i].name == name then file = M.roster[i].file end
	end
	if not file then return end
	local main = M.MyClassBless(file)
	local b = main
	if bid >= 0 then
		b = nil
		for bb, id in pairs(M.SYNC_BID) do
			if id == bid then b = bb end
		end
		if not b or not M.Knows(b) then return end
	end
	local a = asg(name)
	for j = 1, getn(M.BLESS) do a[M.BLESS[j]] = nil end
	a.sg, a.single = nil, nil
	if b then
		a[b] = true
		if bid >= 0 and b ~= main then a.sg = { [b] = true } end
	end
	saveAssign()
	M.PaintCells()
	M.PaintRows()
end

-- Envoi differe (regroupe plusieurs clics en un seul message).
function M.SyncSoon()
	if M.demo or C.Get("pallypower.sync") == false then return end
	if M.stask then SUI.Cancel(M.stask) end
	M.stask = SUI.After(1.2, function() M.stask = nil M.SyncSend() end, "pp.sync")
end

-- Un AUTRE paladin donne-t-il deja cette benediction a cette classe ? (option de repartition, vrai par defaut)
function M.PeerCovers(file, b)
	if C.Get("pallypower.autosplit") == false then return false end
	local cid, bid = M.SYNC_CLS[file], M.SYNC_BID[b]
	if not cid or not bid then return false end
	for name, p in pairs(M.peers) do
		if p[cid] == bid then return true end
	end
	return false
end

local function classNameById(id)
	for file, cid in pairs(M.SYNC_CLS) do
		if cid == id then return className(file) end
	end
	return "?"
end

local function blessNameById(bid)
	for b, id in pairs(M.SYNC_BID) do
		if id == bid then return L("msg.pallypower.bless." .. b) end
	end
	return "?"
end

-- "Rois : Mage, Pretre ; Sagesse : Druide" pour un paladin pair.
function M.PeerText(name)
	local p = M.peers[name]
	if not p then return nil end
	local by = {}
	for id = 0, 8 do
		local bid = p[id]
		if bid and bid >= 0 then
			if not by[bid] then by[bid] = {} end
			tinsert(by[bid], classNameById(id))
		end
	end
	local parts = {}
	for bid = 0, 5 do
		if by[bid] then tinsert(parts, blessNameById(bid) .. " : " .. table.concat(by[bid], ", ")) end
	end
	if getn(parts) == 0 then return nil end
	return table.concat(parts, " ; ")
end

-- Liste lisible de ce que font les autres paladins (une ligne par paladin).
function M.PeerLines()
	local out = {}
	for name in pairs(M.peers) do
		local t = M.PeerText(name)
		tinsert(out, name .. " -> " .. (t or L("msg.pallypower.sync.none")))
	end
	table.sort(out)
	return out
end

M.peerNormal = {}     -- [paladin] = { [joueur] = id benediction } : ses exceptions de 10 min
M.peerFree = {}       -- [nom] = true : ce paladin accepte les ordres de tout le monde (FREEASSIGN YES)

-- Chef ou assistant du raid, chef du groupe : seuls leurs ordres sont suivis par les autres paladins.
function M.IsLead(name)
	local nr = GetNumRaidMembers and GetNumRaidMembers() or 0
	if nr > 0 then
		for i = 1, nr do
			local n, rank = GetRaidRosterInfo(i)
			if n == name then return (rank or 0) >= 1 end
		end
		return false
	end
	if name == UnitName("player") then
		local ipl = getglobal("IsPartyLeader")
		return (ipl and ipl()) and true or false
	end
	local np = GetNumPartyMembers and GetNumPartyMembers() or 0
	for i = 1, np do
		if UnitName("party" .. i) == name then
			return (UnitIsPartyLeader and UnitIsPartyLeader("party" .. i)) and true or false
		end
	end
	return false
end

-- Puis-je regler ce paladin ? (sinon son addon refuserait l'ordre en silence et ma vue mentirait)
function M.CanOrder(name)
	if M.demo or name == UnitName("player") or not syncChan() then return true end
	return (M.peerFree[name] or M.IsLead(UnitName("player"))) and true or false
end

function M.ShareTank(name, on)
	if M.demo or C.Get("pallypower.sync") == false or not M.IsLead(UnitName("player")) then return false end
	return syncSend((on and "TANK " or "CLTNK ") .. name)
end

function M.OnAddon(ev, a1, a2, a3, a4)
	if not M.on or type(a2) ~= "string" or C.Get("pallypower.sync") == false then return end
	if a1 == M.SHK_PREFIX then M.TeamOnShk(a2, a4) return end
	if a1 ~= M.SYNC_PREFIX then return end
	local sender = a4
	if not sender or sender == UnitName("player") then return end
	if a2 == "REQ" then
		M.SyncSoon()
		return
	end
	local before = M.PeerText(sender)
	local changed = false
	if strsub(a2, 1, 5) == "SELF " then
		local _, _, rest = string.find(a2, "^SELF [%w]*@?([%w]*)")
		local p = {}
		for id = 0, 9 do
			local ch = strsub(rest or "", id + 1, id + 1)
			p[id] = tonumber(ch) or -1
		end
		M.peers[sender] = p
		local _, _, kn = string.find(a2, "^SELF (%w*)@")
		if kn then
			local k = {}
			for i = 0, 5 do
				local pr = strsub(kn, i * 2 + 1, i * 2 + 2)
				if pr ~= "" and pr ~= "nn" then k[i] = true end
			end
			M.peerKnown[sender] = k
			-- caractere apres le rang = points de talent (Sagesse = 2e, Puissance = 4e)
			M.peerTalent[sender] = math.max(tonumber(strsub(kn, 2, 2)) or 0, tonumber(strsub(kn, 4, 4)) or 0)
		end
		changed = true
	elseif strsub(a2, 1, 7) == "ASSIGN " then
		local _, _, name, class, skill = string.find(a2, "^ASSIGN (%S+) (%S+) (%S+)")
		if name == sender and class and skill then
			local p = M.peers[sender] or {}
			p[tonumber(class) or 0] = tonumber(skill) or -1
			M.peers[sender] = p
			changed = true
		elseif name == UnitName("player") and class and skill then
			M.TeamOnAssign(sender, tonumber(class), tonumber(skill))
		end
	elseif strsub(a2, 1, 8) == "MASSIGN " then
		-- une seule benediction pour toutes les classes (Maj + clic dans l'addon PallyPower)
		local _, _, name, skill = string.find(a2, "^MASSIGN (%S+) (%S+)")
		skill = tonumber(skill)
		if name == sender and skill then
			local p = M.peers[sender] or {}
			for id = 0, 9 do p[id] = skill end
			M.peers[sender] = p
			changed = true
		elseif name == UnitName("player") and skill then
			for id = 0, 8 do M.TeamOnAssign(sender, id, skill, true) end
		end
	elseif strsub(a2, 1, 8) == "NASSIGN " then
		local _, _, pal, _, name, bid = string.find(a2, "^NASSIGN (%S+) (%S+) (%S+) (%S+)")
		bid = tonumber(bid)
		if pal == sender and bid then
			local t = M.peerNormal[sender] or {}
			if bid >= 0 then t[name] = bid else t[name] = nil end
			M.peerNormal[sender] = t
		elseif pal == UnitName("player") and bid then
			M.OnNormalForMe(sender, name, bid)
		end
	elseif a2 == "FREEASSIGN YES" then
		M.peerFree[sender] = true
	elseif a2 == "FREEASSIGN NO" then
		M.peerFree[sender] = nil
	elseif strsub(a2, 1, 5) == "TANK " or strsub(a2, 1, 6) == "CLTNK " then
		local _, _, word, name = string.find(a2, "^(%u+) (%S+)")
		if name and M.IsLead(sender) then
			if word == "TANK" then M.peerTanks[name] = true else M.peerTanks[name] = nil end
			if M.win and M.win:IsShown() and M.PaintRows then M.PaintRows() end
		end
	elseif a2 == "CLEAR" then
		M.peerNormal[sender] = nil
		if M.peers[sender] then M.peers[sender] = nil changed = true end
	end
	if changed then
		local now = M.PeerText(sender)
		if now ~= before and C.Get("pallypower.syncmsg") ~= false then
			SUI.Print(L("msg.pallypower.sync.changed", sender, now or L("msg.pallypower.sync.none")))
		end
		if M.win and M.win:IsShown() and M.PaintCells then M.PaintCells() end
		if M.twin and M.twin:IsShown() then M.TeamPaint() end
	end
end

function M.SyncReq()
	syncSend("REQ")
end

-- ---------------------------------------------------------------- vue "Paladins" : ce que donnent les autres paladins, reglage a distance, repartition auto
-- Lignes = paladins (toi + ceux qui ont envoye leur SELF), colonnes = classes presentes, case = benediction donnee a la classe.
-- Clic : change la benediction (parmi celles que CE paladin connait) ; clic droit : 10 min / 30 min. Pour un AUTRE paladin, l'ordre part
-- en message ASSIGN (protocole PLPWR) : il l'applique s'il accepte les ordres du chef (option pallypower.remote). Le reglage 10 min
-- n'a pas de message dans PLPWR : message ShikiUI "SHKPP S10" (compris seulement par les paladins qui ont ShikiUI).
M.SHK_PREFIX = "SHKPP"
M.peerKnown = {}      -- [nom] = { [id benediction PLPWR] = true } (lu dans leur SELF)
M.peerSingle = {}     -- [nom] = { [id classe] = true } : 10 min demande a ce paladin pour cette classe

local function fileOfCid(cid)
	for f, id in pairs(M.SYNC_CLS) do
		if id == cid then return f end
	end
	return nil
end

local function bessOfBid(bid)
	for b, id in pairs(M.SYNC_BID) do
		if id == bid then return b end
	end
	return nil
end

local function shkSend(msg)
	local ch = syncChan()
	local sam = getglobal("SendAddonMessage")
	if not ch or type(sam) ~= "function" then return false end
	sam(M.SHK_PREFIX, msg, ch, UnitName("player"))
	return true
end

-- Benediction que JE donne a une classe (premiere complete) et son mode.
function M.MyClassBless(file)
	local count = {}
	for i = 1, M.nrost do
		local r = M.roster[i]
		local a = r.file == file and M.assign and M.assign[r.name]
		if a then
			for j = 1, getn(M.BLESS) do
				local b = M.BLESS[j]
				if a[b] and not M.IsSingle(a, b) then count[b] = (count[b] or 0) + 1 end
			end
		end
	end
	local best, most = nil, 0
	for j = 1, getn(M.BLESS) do
		local b = M.BLESS[j]
		if count[b] and count[b] > most then best, most = b, count[b] end
	end
	if best then return best end
	-- classe entierement en 10 min : la benediction que tout le monde a
	for j = 1, getn(M.BLESS) do
		local n, have = M.ClassState(file, M.BLESS[j])
		if n > 0 and have == n then return M.BLESS[j] end
	end
	return nil
end

function M.MyClassSingle(file, b)
	if not b then return false end
	local any = false
	for i = 1, M.nrost do
		local r = M.roster[i]
		if r.file == file then
			any = true
			if not M.IsSingle(M.assign[r.name], b) then return false end
		end
	end
	return any
end

-- Si l'addon PallyPower d'origine est charge en meme temps, il garde sa propre table (PallyPower_Assignments) et sa grille restait vide
-- pour moi apres "Auto equipe" : on y recopie ma benediction de classe (identifiants 0-5, -1 = aucune ; classes 0-8 = SYNC_CLS).
function M.MirrorToPallyPower(file, b)
	local pa = getglobal("PallyPower_Assignments")
	local me = UnitName("player")
	local cid = M.SYNC_CLS and M.SYNC_CLS[file]
	if type(pa) ~= "table" or not me or cid == nil then return end
	if type(pa[me]) ~= "table" then return end
	pa[me][cid] = b and M.SYNC_BID[b] or -1
	local up = getglobal("PallyPower_UpdateUI")
	if type(up) == "function" then pcall(up) end
end

-- Je donne EXACTEMENT cette benediction (ou aucune) a toute la classe ; single = 10 min.
function M.ApplyClassAssign(file, b, single)
	for i = 1, M.nrost do
		local r = M.roster[i]
		if r.file == file then
			local a = asg(r.name)
			unsingle(a)
			for j = 1, getn(M.BLESS) do a[M.BLESS[j]] = nil end
			a.sg = nil
			if b then
				a[b] = true
				if single then a.sg = {} a.sg[b] = true end
			end
		end
	end
	saveAssign()
	M.MirrorToPallyPower(file, b)
	M.PaintCells()
	M.PaintRows()
end

-- Qui a le droit de regler mes benedictions : le chef / assistants du raid, le chef du groupe.
function M.CanRemote(sender)
	if C.Get("pallypower.remote") == false then return false end
	local nr = GetNumRaidMembers and GetNumRaidMembers() or 0
	if nr > 0 then
		for i = 1, nr do
			local n, rank = GetRaidRosterInfo(i)
			if n == sender then return (rank or 0) >= 1 end
		end
		return false
	end
	local np = GetNumPartyMembers and GetNumPartyMembers() or 0
	for i = 1, np do
		if UnitName("party" .. i) == sender then
			return UnitIsPartyLeader and UnitIsPartyLeader("party" .. i) and true or false
		end
	end
	return false
end

function M.TeamOnAssign(sender, cid, bid, quiet)
	if not cid or not bid or not M.CanRemote(sender) then return end
	local file = fileOfCid(cid)
	if not file then return end
	local b = (bid >= 0) and bessOfBid(bid) or nil
	if b and not M.Knows(b) and not M.KnowsNone() then return end
	M.ApplyClassAssign(file, b, false)
	if quiet and not M.classes[file] then return end      -- MASSIGN : un message par classe presente seulement
	SUI.Print(L("msg.pallypower.team.recv", sender, className(file), b and L("msg.pallypower.bless." .. b) or L("msg.pallypower.team.tip.none")))
end

function M.TeamOnShk(msg, sender)
	if not sender or sender == UnitName("player") then return end
	local _, _, name, cid, flag = string.find(msg, "^S10 (%S+) (%d+) (%d)")
	if not name or name ~= UnitName("player") or not M.CanRemote(sender) then return end
	local file = fileOfCid(tonumber(cid))
	local b = file and M.MyClassBless(file)
	if b then M.ApplyClassAssign(file, b, flag == "1") end
end

function M.TeamPaladins()
	local out = {}
	local _, cls = UnitClass("player")
	if cls == "PALADIN" then tinsert(out, (UnitName("player"))) end
	local names = {}
	for n in pairs(M.peers) do tinsert(names, n) end
	table.sort(names)
	for i = 1, getn(names) do tinsert(out, names[i]) end
	return out
end

-- Cet autre paladin a-t-il annonce qu'il ne connait aucune benediction ?
function M.PeerKnowsNone(name)
	local k = M.peerKnown[name]
	if not k then return false end
	for i = 0, 5 do
		if k[i] then return false end
	end
	return true
end

function M.TeamKnows(name, b)
	if name == UnitName("player") then return M.Knows(b) end
	local k = M.peerKnown[name]
	if not k then return true end
	if M.testTeam and M.PeerKnowsNone(name) then return true end      -- /sui pp essai : comptes comme sachant tout
	return k[M.SYNC_BID[b]] and true or false
end

-- Benediction de classe d'un paladin telle que l'addon PallyPower d'origine la connait (il recoit les messages de tout le monde) :
-- nil = pas de table pour lui ; false = aucune ; sinon l'identifiant (wisdom, might...).
function M.OrigBless(name, file)
	local pa = getglobal("PallyPower_Assignments")
	local cid = M.SYNC_CLS[file]
	if type(pa) ~= "table" or type(pa[name]) ~= "table" or cid == nil then return nil end
	local v = pa[name][cid]
	if type(v) ~= "number" then return nil end
	if v < 0 then return false end
	return bessOfBid(v) or false
end

function M.TeamGet(name, file)
	if name == UnitName("player") then
		local mine = M.MyClassBless(file)
		if mine then return mine end
		return M.OrigBless(name, file) or nil       -- classe incomplete chez moi : on montre ce que l'addon d'origine a retenu
	end
	local o = M.OrigBless(name, file)
	if o ~= nil then return o or nil end            -- l'addon d'origine fait foi quand il est la : plus de ligne qui diverge
	local p = M.peers[name]
	local cid = M.SYNC_CLS[file]
	local bid = p and cid and p[cid]
	if bid and bid >= 0 then return bessOfBid(bid) end
	return nil
end

function M.TeamSingle(name, file)
	if name == UnitName("player") then return M.MyClassSingle(file, M.MyClassBless(file)) end
	local ps = M.peerSingle[name]
	local cid = M.SYNC_CLS[file]
	return (ps and cid and ps[cid]) and true or false
end

function M.TeamSet(name, file, b, single)
	if name == UnitName("player") then
		M.ApplyClassAssign(file, b, single)
		return
	end
	local cid = M.SYNC_CLS[file]
	if not cid then return end
	if not M.CanOrder(name) then
		SUI.Print(L("msg.pallypower.team.nolead", name))
		return
	end
	local bid = b and M.SYNC_BID[b] or -1
	syncSend("ASSIGN " .. name .. " " .. cid .. " " .. bid)
	shkSend("S10 " .. name .. " " .. cid .. " " .. ((b and single) and 1 or 0))
	local p = M.peers[name] or {}
	p[cid] = bid
	M.peers[name] = p
	local ps = M.peerSingle[name] or {}
	ps[cid] = (b and single) and true or nil
	M.peerSingle[name] = ps
end

-- Repartition d'equipe : chaque paladin qui acceptera l'ordre recoit sa benediction superieure (ASSIGN) puis ses exceptions de
-- 10 min joueur par joueur (NASSIGN, compris par PallyPowerTW et ShikiPallyPower).
function M.TeamAuto()
	if M.nrost == 0 then M.ScanRoster() end
	local pal = {}
	local all = M.TeamPaladins()
	for i = 1, getn(all) do
		if M.CanOrder(all[i]) then tinsert(pal, all[i]) else SUI.Print(L("msg.pallypower.team.nolead", all[i])) end
		if not M.testTeam and M.PeerKnowsNone(all[i]) then SUI.Print(L("msg.pallypower.team.noskill", all[i])) end
	end
	if getn(pal) < 2 then
		M.AutoAssign()
		return
	end
	local plan = M.Plan(pal)
	local me = UnitName("player")
	local step = 0
	local function later(fn)
		step = step + 1
		SUI.After(0.25 * step, fn, "pp.teamauto")
	end
	for k = 1, getn(pal) do
		local p = pal[k]
		if p == me then
			M.ApplyPlanSelf(plan)
			saveAssign()
			M.PaintCells()
			M.PaintRows()
		else
			for c = 1, getn(M.CORDER) do
				local file = M.CORDER[c]
				if M.classes[file] then
					local b = plan.greater[p][file]
					later(function() M.TeamSet(p, file, b, false) M.TeamPaint() end)
				end
			end
			local old = M.peerNormal[p] or {}
			local new = {}
			for i = 1, M.nrost do
				local r = M.roster[i]
				local g = plan.give[r.name][p]
				local bid = g and g ~= plan.greater[p][r.file] and M.SYNC_BID[g] or nil
				if bid or old[r.name] then
					local msg = "NASSIGN " .. p .. " " .. M.SYNC_CLS[r.file] .. " " .. r.name .. " " .. (bid or -1)
					later(function() syncSend(msg) end)
					new[r.name] = bid
				end
			end
			M.peerNormal[p] = new
		end
	end
	SUI.Print(L("msg.pallypower.team.autodone", getn(pal)))
	M.TeamPaint()
end

-- ---- fenetre
local TC, TG = 32, 4

function M.TeamBuild()
	if M.twin then return end
	M.Build()
	-- 3e vue de la fenetre principale : un cadre enfant qui la recouvre (pas de fenetre separee)
	local f = CreateFrame("Frame", "ShikiUI_PallyTeam", M.win)
	f:SetAllPoints(M.win)
	f:Hide()
	M.twin = f
	f.hint = T.Text(f, 10, T.c.dim, "LEFT")
	f.hint:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -26)
	f.hint:SetText(L("msg.pallypower.team.hint"))
	f.empty = T.Text(f, 11, T.c.dim, "LEFT")
	f.empty:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -50)
	f.empty:SetWidth(300)
	f.empty:SetText(L("msg.pallypower.team.none"))
	f.hc = {}
	for i = 1, M.MAXCLASS do
		local h = T.Text(f, 8, T.c.dim, "CENTER")
		h:SetWidth(TC + TG)
		h:Hide()
		f.hc[i] = h
	end
	f.rows = {}
	for r = 1, 8 do
		local row = { cells = {} }
		row.name = T.Text(f, 11, T.c.text, "LEFT", true)
		row.name:SetWidth(100)
		row.name:Hide()
		for i = 1, M.MAXCLASS do
			local c = CreateFrame("Button", nil, f)
			c:SetWidth(TC)
			c:SetHeight(TC)
			T.Backdrop(c, T.c.bg, T.c.border)
			c.icon = c:CreateTexture(nil, "ARTWORK")
			c.icon:SetPoint("TOPLEFT", c, "TOPLEFT", 2, -2)
			c.icon:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -2, 2)
			c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			c.ten = T.Text(c, 10, T.c.text, "RIGHT", true)
			c.ten:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -2, 2)
			c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			c:SetScript("OnClick", function()
				if not (this.pal and this.file) then return end
				local pal, file = this.pal, this.file
				GameTooltip:Hide()
				M.PickerOpen(this, function(b) return M.TeamKnows(pal, b) end, M.TeamGet(pal, file), function(b, ten)
					M.TeamSet(pal, file, b, ten)
					M.TeamPaint()
				end)
			end)
			c:SetScript("OnEnter", function()
				if not (this.pal and this.file) then return end
				GameTooltip:SetOwner(this, "ANCHOR_TOP")
				local b = M.TeamGet(this.pal, this.file)
				GameTooltip:AddLine(this.pal .. " - " .. className(this.file), 1, 1, 1, 1)
				if b then
					GameTooltip:AddLine(L("msg.pallypower.bless." .. b) .. " : " .. L(M.TeamSingle(this.pal, this.file) and "msg.pallypower.team.tip.10" or "msg.pallypower.team.tip.30"), 1, 1, 1, 1)
				else
					GameTooltip:AddLine(L("msg.pallypower.team.tip.none"), 0.7, 0.7, 0.7, 1)
				end
				if this.pal ~= UnitName("player") then GameTooltip:AddLine(L("msg.pallypower.team.tip.remote"), 0.7, 0.7, 0.7, 1) end
				GameTooltip:Show()
			end)
			c:SetScript("OnLeave", function() GameTooltip:Hide() end)
			c:Hide()
			row.cells[i] = c
		end
		f.rows[r] = row
	end
	f.bAuto = mkBtn(f, L("msg.pallypower.team.auto"), 110, 20, function() M.TeamAuto() end)
	f.bAuto:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 8)
	f.bRef = mkBtn(f, L("msg.pallypower.team.refresh"), 90, 20, function() M.SyncReq() M.SyncSend() M.TeamPaint() end)
	f.bRef:SetPoint("LEFT", f.bAuto, "RIGHT", 6, 0)
end

function M.TeamPaint()
	local f = M.twin
	if not f or not f:IsShown() then return end
	local pal = M.TeamPaladins()
	local cls = {}
	-- toutes les classes, meme absentes : on voit ce que chacun prevoit (voleur...)
	for i = 1, getn(M.CORDER) do tinsert(cls, M.CORDER[i]) end
	local ncls = mmax(getn(cls), 4)
	local np = mmin(getn(pal), 8)
	local x0 = 10 + 104
	local W = mmax(380, x0 + ncls * (TC + TG) + 10)
	M.win:SetWidth(W)
	M.win:SetHeight(74 + mmax(np, 1) * (TC + TG) + 36)
	M.Put(M.win.bCast, W - 10 - 110, 8, 110)
	if np == 0 then f.empty:Show() else f.empty:Hide() end
	for i = 1, M.MAXCLASS do
		local h = f.hc[i]
		local file = cls[i]
		if file and np > 0 then
			h:SetText(className(file))
			h:ClearAllPoints()
			h:SetPoint("TOP", f, "TOPLEFT", x0 + (i - 1) * (TC + TG) + TC / 2, -48)
			h:Show()
		else
			h:Hide()
		end
	end
	for r = 1, 8 do
		local row = f.rows[r]
		local name = pal[r]
		if name and r <= np then
			local y = -(42 + TC - 4 + 4 + (r - 1) * (TC + TG))
			row.name:ClearAllPoints()
			row.name:SetPoint("TOPLEFT", f, "TOPLEFT", 10, y - 9)
			row.name:SetText(name == UnitName("player") and L("msg.pallypower.team.me", name) or name)
			row.name:Show()
			for i = 1, M.MAXCLASS do
				local c = row.cells[i]
				local file = cls[i]
				if file then
					c.pal, c.file = name, file
					c:ClearAllPoints()
					c:SetPoint("TOPLEFT", f, "TOPLEFT", x0 + (i - 1) * (TC + TG), y)
					local b = M.TeamGet(name, file)
					if b then
						c.icon:SetTexture("Interface\\Icons\\" .. M.BICON[b])
						c.icon:Show()
					else
						c.icon:Hide()
					end
					c.ten:SetText((b and M.TeamSingle(name, file)) and "10" or EMPTY)
					c:Show()
				else
					c.pal, c.file = nil, nil
					c:Hide()
				end
			end
		else
			row.name:Hide()
			for i = 1, M.MAXCLASS do
				row.cells[i].pal = nil
				row.cells[i]:Hide()
			end
		end
	end
end

-- Passe la fenetre en vue "Paladins" (appele par ApplyView).
function M.TeamApply()
	local f = M.win
	M.TeamBuild()
	for _, b in pairs(f.allB) do b:Hide() end
	for i = 1, M.MAXCLASS do f.classB[i]:Hide() end
	for i = 1, M.ROWS do f.rows[i]:Hide() end
	f.bDef:Hide()
	f.bClear:Hide()
	f.bAuto:Hide()
	f.bTank:Hide()
	f.bOne:Hide()
	f.bRep:Hide()
	f.bWis:Hide()
	f.bTeam.txt:SetText(L("msg.pallypower.team.back"))
	local first = not M.twin:IsShown()
	M.twin:Show()
	if first then
		M.SyncReq()
		M.SyncSend()
	end
	M.TeamPaint()
end

function M.TeamOpen()
	if not M.on then return end
	C.Set("pallypower.team", true)
	M.Open()
end

function M.TeamToggle()
	C.Set("pallypower.team", not C.Get("pallypower.team"))
	if not (M.win and M.win:IsShown()) then M.Open() end
end

-- ---------------------------------------------------------------- mini-panneau (facon "Pally Buffs" de l'addon d'origine)
-- Une icone par benediction attribuee : le chiffre = nombre de joueurs visibles qui la manquent, bordure rouge (aucun),
-- jaune (partiel), verte (complet). Clic = pose cette benediction au joueur suivant qui la manque ; clic droit = grille ;
-- bouton "Benir" / touche SHIKIUI_PALLYPOWER_NEXT = prochaine benediction manquante (une par appui, GCD respecte).
-- Lecture par TEXTURE (UnitBuff, pas d'infobulle) : quelques lectures par joueur toutes les 2 s, sans cout notable.
M.TEXPAT = { kings = { "spell_magic_magearmor", "spell_magic_greaterblessingofkings" }, wisdom = { "sealofwisdom", "greaterblessingofwisdom" },
	might = { "fistofjustice", "spell_holy_greaterblessingofkings" }, salvation = { "sealofsalvation", "greaterblessingofsalvation" },
	light = { "prayerofhealing02", "greaterblessingoflight" } }
M.miniState = {}
M.MINIGAP = 4

function M.HasTex(unit, b)
	local pats = M.TEXPAT[b]
	local ub = getglobal("UnitBuff")
	if type(ub) ~= "function" then return false end
	if pats then
		for i = 1, 32 do
			local tex = ub(unit, i)
			if not tex then break end
			tex = slower(tex)
			for j = 1, getn(pats) do
				if sfind(tex, pats[j], 1, true) then return true end
			end
		end
		return false
	end
	-- pas de motif d'icone (Sanctuaire...) : lecture du NOM du buff (comme le cycle), au plus toutes les 6 s par joueur
	local now = GetTime()
	M.nameAt = M.nameAt or {}
	if (M.nameAt[unit] or 0) + 6 < now then
		M.nameAt[unit] = now
		M.buffNames[unit] = nil
	end
	return M.HasBuff(unit, M.SPELLS[b])
end

-- Etat par benediction : n = joueurs attribues, miss = noms qui la manquent, units = unites correspondantes.
function M.MiniScan()
	local st = {}
	M.miniState = st
	local vis = getglobal("UnitIsVisible")
	local late = {}       -- { s, nom, unite, simple } : presentes mais bientot finies
	for i = 1, M.nrost do
		local r = M.roster[i]
		local a = M.assign and M.assign[r.name]
		if a then
			for j = 1, getn(M.BLESS) do
				local b = M.BLESS[j]
				if a[b] then
					local s = st[b]
					if not s then
						s = { key = b, n = 0, miss = {}, units = {}, singles = {}, lack = 0 }
						st[b] = s
					end
					s.n = s.n + 1
					local ok = UnitExists(r.unit) and not UnitIsDeadOrGhost(r.unit)
					if ok and type(vis) == "function" and not vis(r.unit) then ok = false end
					if ok then
						if not M.HasTex(r.unit, b) then
							tinsert(s.miss, r.name)
							tinsert(s.units, r.unit)
							tinsert(s.singles, M.IsSingle(a, b))
							s.lack = s.lack + 1
						elseif M.Expiring(r.name, b) then
							tinsert(late, { s, r.name, r.unit, M.IsSingle(a, b) })
						end
					end
				end
			end
		end
	end
	for i = 1, getn(late) do
		local s = late[i][1]
		tinsert(s.miss, late[i][2])
		tinsert(s.units, late[i][3])
		tinsert(s.singles, late[i][4])
	end
	return st
end

-- "Alice" (absente) ou "Alice (3 min)" (bientot finie)
function M.MissLabel(s, k)
	local name = s.miss[k]
	if k <= s.lack then return name end
	return name .. " (" .. math.ceil((M.Left(name, s.key) or 0) / 60) .. " min)"
end

-- Pose UNE benediction manquante : celle demandee (clic sur son icone), sinon la premiere dans l'ordre Rois, Sagesse...
-- Elle suit TOUJOURS la grille : 30 min ou 10 min selon le reglage du joueur vise. Renvoie vrai si lancee.
function M.CastNext(b)
	if not M.on then return false end
	if UnitIsDeadOrGhost("player") then return false end
	M.CheckRoster()
	if M.nrost == 0 then M.ScanRoster() end
	local st = M.MiniScan()
	-- d'abord les benedictions de classe, puis les simples (10 min) : sinon la benediction de classe ecraserait la simple d'un autre joueur de la classe
	for pass = 1, 2 do
		local single = (pass == 2)
		for urgent = 1, 2 do      -- d'abord les absentes, ensuite les bientot finies
			for j = 1, getn(M.BLESS) do
				local bb = M.BLESS[j]
				if b == nil or b == bb then
					local s = st[bb]
					if s then
						for k = 1, getn(s.units) do
							if (urgent == 1) == (k <= s.lack) then
								local nm, eff = M.CastName(bb, (s.singles[k] or M.NoSymbols()) and true or false, s.units[k])
								if nm and eff == single and M.Reachable(s.units[k]) then
									castOn(s.units[k], nm)
									M.Stamp(s.units[k], bb, not eff and C.Get("pallypower.greater"))
									M.lastCast = s.miss[k]
									if M.mini then M.MiniPaint() end
									return true
								end
							end
						end
					end
				end
			end
		end
	end
	local missing = false
	for key, st1 in pairs(st) do
		if (b == nil or b == key) and getn(st1.units) > 0 then missing = true end
	end
	SUI.Print(L(missing and "msg.pallypower.norange" or "msg.pallypower.allset"))
	return false
end

M.MC = 28          -- cote d'une icone du mini-panneau

function M.BuildMini()
	if M.mini then return M.mini end
	local f = CreateFrame("Frame", "ShikiUI_PPMini", UIParent)
	f:SetFrameStrata("MEDIUM")
	f:SetWidth(40)
	f:SetHeight(M.MC + 8)
	T.Backdrop(f, T.c.bg, T.c.border)
	f.btn = {}
	for j = 1, getn(M.BLESS) do
		local b = iconBtn(f, "Interface\\Icons\\" .. M.BICON[M.BLESS[j]])
		b:SetWidth(M.MC)
		b:SetHeight(M.MC)
		b.bless = M.BLESS[j]
		b.cnt = T.Text(b, 12, T.c.text, "RIGHT", true)
		b.cnt:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
		b:SetScript("OnClick", function()
			if arg1 == "RightButton" then return end   -- (menu ouvre par le petit bouton o)
			M.CastNext(this.bless)
		end)
		b:SetScript("OnEnter", function()
			local s = M.miniState[this.bless]
			GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
			GameTooltip:SetText(L("msg.pallypower.bless." .. this.bless))
			if s and s.miss[1] then
				for k = 1, mmin(getn(s.miss), 10) do GameTooltip:AddLine(M.MissLabel(s, k), 1, 0.6, 0.6) end
				if getn(s.miss) > 10 then GameTooltip:AddLine("...", 0.7, 0.7, 0.7) end
			else
				GameTooltip:AddLine(L("msg.pallypower.mini.ok"), 0.5, 1, 0.5)
			end
			GameTooltip:AddLine(L("msg.pallypower.mini.hint"), 0.6, 0.6, 0.6)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		f.btn[j] = b
	end
	-- dernier bouton : "benir le suivant" (affiche le total qui manque)
	local g = iconBtn(f, nil)
	g:SetWidth(M.MC)
	g:SetHeight(M.MC)
	g.txt = T.Text(g, 13, T.c.text, "CENTER", true)
	g.txt:SetPoint("CENTER", g, "CENTER", -2, -3)     -- decale : le petit o occupe le coin haut droit
	g:SetScript("OnClick", function()
		if arg1 == "RightButton" then return end
		M.CastNext()
	end)
	g:SetScript("OnEnter", function()
		GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
		GameTooltip:SetText(L("msg.pallypower.bind.next"))
		GameTooltip:AddLine(L("msg.pallypower.mini.hint"), 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	g:SetScript("OnLeave", function() GameTooltip:Hide() end)
	f.go = g
	-- petit bouton o : pose sur le coin de la case du nombre (ouvre la grille) ; un clic ailleurs sur la case = benir le suivant
	local oBtn = iconBtn(g, "InterfaceIconsSpell_Magic_PolymorphPorc")
	oBtn:SetWidth(12)
	oBtn:SetHeight(12)
	oBtn:SetPoint("TOPRIGHT", g, "TOPRIGHT", -1, -1)
	oBtn:SetFrameLevel(g:GetFrameLevel() + 3)
	oBtn.txt = T.Text(oBtn, 10, T.c.text, "CENTER", true)
	oBtn.txt:SetPoint("CENTER", oBtn, "CENTER", 0, 0)
	oBtn.txt:SetText("o")
	oBtn:SetScript("OnClick", function() M.Open() end)
	oBtn:SetScript("OnEnter", function()
		GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
		GameTooltip:SetText(L("msg.pallypower.open"))
		GameTooltip:Show()
	end)
	f.oBtn = oBtn

	-- les icones a refaire clignotent
	f:SetScript("OnUpdate", function()
		local a = M.BlinkAlpha()
		if a == this.lastA then return end          -- la valeur ne change que 3 fois par seconde : rien a faire entre deux
		this.lastA = a
		for j = 1, getn(M.BLESS) do
			local b = f.btn[j]
			if b then b:SetAlpha(b.blink and a or 1) end
		end
	end)

	SUI.Layout.Register(f, "pallypower.mini", "LEFT", 8, 120)
	M.DragWire(f, "pallypower.mini")
	M.mini = f
	return f
end

-- Disposition du mini-panneau : "row" (une ligne), "col" (une colonne) ou "grid" (2 colonnes).
function M.MiniCols(mode, n)
	local cols = n
	if mode == "col" then cols = 1 elseif mode == "grid" then cols = 2 end
	if cols > n then cols = n end
	if cols < 1 then cols = 1 end
	return cols
end

function M.MiniPaint()
	local f = M.mini
	if not f then return end
	local st = M.MiniScan()
	local total, away = 0, 0
	local tc = T.c
	local mc, gap = M.MC, 3
	local list, shown = {}, 0
	for j = 1, getn(M.BLESS) do
		local b = f.btn[j]
		local s = st[M.BLESS[j]]
		if s and s.n > 0 then
			shown = shown + 1
			list[shown] = b
			-- seuls les joueurs qu'on peut benir maintenant comptent (hors de portee : ni chiffre ni clignotement, contour neutre)
			local nm = 0
			for k = 1, getn(s.units) do
				if M.Reachable(s.units[k]) then nm = nm + 1 end
			end
			total = total + nm
			away = away + getn(s.miss) - nm
			local col = tc.good
			if nm >= s.n then col = tc.bad elseif nm > 0 then col = tc.warn elseif getn(s.miss) > 0 then col = tc.border end
			b:SetBackdropBorderColor(col[1], col[2], col[3], 1)
			b.cnt:SetText(nm > 0 and nm or EMPTY)
			b.blink = nm > 0
			f.lastA = nil
			b:Show()
		else
			b:Hide()
		end
	end
	if shown == 0 then
		f:Hide()
		return
	end
	list[shown + 1] = f.go                       -- dernier : le bouton "suivant" (porte le petit o)
	local n = shown + 1
	local cols = M.MiniCols(C.Get("pallypower.minilayout"), n)
	local rows = math.floor((n + cols - 1) / cols)
	for i = 1, n do
		local c = SUI.Mod(i - 1, cols)
		local r = math.floor((i - 1) / cols)
		list[i]:ClearAllPoints()
		list[i]:SetPoint("TOPLEFT", f, "TOPLEFT", 4 + c * (mc + gap), -4 - r * (mc + gap))
	end
	f.oBtn:Show()
	f.go.txt:SetText(total > 0 and total or EMPTY)
	local col = tc.good
	if total > 0 then col = tc.warn elseif away > 0 then col = tc.border end
	f.go:SetBackdropBorderColor(col[1], col[2], col[3], 1)
	f:SetWidth(8 + cols * mc + (cols - 1) * gap)
	f:SetHeight(8 + rows * mc + (rows - 1) * gap)
	f:Show()
end

function M.BlinkAlpha()
	local x = GetTime() * 1.6
	if x - floor(x) < 0.5 then return 1 end
	return 0.3
end

-- ---------------------------------------------------------------- aura
-- Les auras du paladin sont des "formes" de la barre : isActive dit si c'est la MIENNE qui est active (celle d'un autre paladin
-- ne compte pas). Reconnue par son icone, sinon par son nom francais ou anglais.
M.AURAS = { "devotion", "retribution", "concentration", "shadow", "frost", "fire", "sanctity" }
M.AURADEF = {
	devotion = { "spell_holy_devotionaura", "Devotion Aura", "Aura de d\195\169votion" },
	retribution = { "spell_holy_auraoflight", "Retribution Aura", "Aura de vindicte" },
	concentration = { "spell_holy_mindsooth", "Concentration Aura", "Aura de concentration" },
	shadow = { "spell_shadow_sealofkings", "Shadow Resistance Aura", "Aura de r\195\169sistance \195\160 l'Ombre" },
	frost = { "spell_frost_wizardmark", "Frost Resistance Aura", "Aura de r\195\169sistance au Givre" },
	fire = { "spell_fire_sealoffire", "Fire Resistance Aura", "Aura de r\195\169sistance au Feu" },
	sanctity = { "spell_holy_mindvision", "Sanctity Aura", "Aura de saintet\195\169" },
}

-- Numero de forme, texture, active ; nil si le paladin ne l'a pas apprise.
function M.FindAura(key)
	local def = M.AURADEF[key]
	local gn, gi = getglobal("GetNumShapeshiftForms"), getglobal("GetShapeshiftFormInfo")
	if not def or type(gn) ~= "function" or type(gi) ~= "function" then return nil end
	for i = 1, (gn() or 0) do
		local tex, name, active = gi(i)
		local _, _, file = string.find(slower(tex or EMPTY), "([^\\]+)$")
		local low = fold(name or EMPTY)
		if file == def[1] or low == fold(def[2]) or low == fold(def[3]) then return i, tex, active end
	end
	return nil
end

function M.AuraBuild()
	if M.aura then return M.aura end
	local f = CreateFrame("Button", "ShikiUI_PPAura", UIParent)
	f:SetWidth(34)
	f:SetHeight(34)
	T.Backdrop(f)
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", 3, -3)
	f.icon:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, 3)
	f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	f:SetScript("OnClick", function()
		if arg1 == "RightButton" then M.AuraNext() else M.AuraCast() end
	end)
	f:SetScript("OnEnter", function()
		GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
		GameTooltip:SetText(L("choice.pallypower.aura." .. (C.Get("pallypower.aura") or "none")))
		GameTooltip:AddLine(L("msg.pallypower.aura.hint"), 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", function() GameTooltip:Hide() end)
	f:SetScript("OnUpdate", function() this:SetAlpha(this.blink and M.BlinkAlpha() or 1) end)
	SUI.Layout.Register(f, "pallypower.aura", "CENTER", 0, -120)
	M.aura = f
	return f
end

function M.AuraTick()
	if not M.on then return end
	local key = C.Get("pallypower.aura")
	local _, cls = UnitClass("player")
	local i, tex, active
	if cls == "PALADIN" and key ~= "none" then i, tex, active = M.FindAura(key) end
	if not i then
		if M.aura then M.aura:Hide() end
		return
	end
	if not M.aura then
		if SUI.InCombat() then return end
		M.AuraBuild()
	end
	local f = M.aura
	local missing = not active and not UnitIsDeadOrGhost("player")
	f.icon:SetTexture(tex)
	f.blink = missing
	local col = missing and T.c.bad or T.c.border
	f:SetBackdropBorderColor(col[1], col[2], col[3], 1)
	f:Show()
	if missing then
		if not M.auraAlerted then
			M.auraAlerted = true
			local play = getglobal("PlaySound")
			if C.Get("pallypower.aurasound") and type(play) == "function" then play("RaidWarning") end
		end
	else
		M.auraAlerted = nil
	end
end

function M.AuraCast()
	local i, _, active = M.FindAura(C.Get("pallypower.aura"))
	local cast = getglobal("CastShapeshiftForm")
	if i and not active and type(cast) == "function" then cast(i) end      -- deja active : un clic l'enleverait
end

-- Aura suivante parmi celles apprises (clic droit, /sui pp aura).
function M.AuraNext()
	local cur = C.Get("pallypower.aura")
	local at = 0
	for i = 1, getn(M.AURAS) do
		if M.AURAS[i] == cur then at = i end
	end
	local pick = "none"
	for i = at + 1, getn(M.AURAS) do
		if M.FindAura(M.AURAS[i]) then pick = M.AURAS[i] break end
	end
	C.Set("pallypower.aura", pick)
	SUI.Print(L("msg.pallypower.aura.set", L("choice.pallypower.aura." .. pick)))
	M.AuraTick()
end
M.AURA_EV = { "PLAYER_AURAS_CHANGED", "UPDATE_SHAPESHIFT_FORMS", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_DEAD" }

function M.MiniTick()
	if not M.on then return end
	M.CheckRoster()
	M.AuraTick()
	if not C.Get("pallypower.mini") then
		if M.mini then M.mini:Hide() end
		return
	end
	if not M.mini then
		if SUI.InCombat() then return end
		M.BuildMini()
	end
	M.MiniPaint()
end

-- ---------------------------------------------------------------- cycle de vie
function M.OnKey(key)
	if key == nil or sfind(key or EMPTY, "^pallypower%.") then
		if key == "pallypower.team" and M.win then
			M.ApplyView()
			M.PaintCells()
		end
		if M.win and M.win:IsShown() then M.PaintStatus() end
		if key == "pallypower.mini" then M.MiniTick() end
		if key == "pallypower.aura" then M.auraAlerted = nil M.AuraTick() end
		if key == "pallypower.minilayout" and M.mini then M.MiniPaint() end
	end
end

-- L'infobulle cachee qui lit les noms de buffs (methode PowerAuras) : creee une seule fois, hors combat.
function M.EnsureTip()
	if M.tip then return end
	local existing = getglobal("ShikiUI_PPTip")
	if existing then M.tip = existing return end
	local ok, t = pcall(CreateFrame, "GameTooltip", "ShikiUI_PPTip", UIParent, "GameTooltipTemplate")
	if ok and t then
		t:SetOwner(UIParent, "ANCHOR_NONE")
		M.tip = t
	end
end

-- /sui pp debug : pour chaque benediction attribuee, ce que le module voit (portee, icone, nom du buff, textures).
function M.Debug()
	if M.nrost == 0 then M.ScanRoster() end
	M.buffNames = {}
	local n = 0
	local ub = getglobal("UnitBuff")
	for i = 1, M.nrost do
		local r = M.roster[i]
		local a = M.assign and M.assign[r.name]
		if a then
			local d, src = nil, nil
			if SUI.Api and SUI.Api.Distance then d, src = SUI.Api.Distance(r.unit) end
			local texs = EMPTY
			if type(ub) == "function" then
				for k = 1, 32 do
					local t = ub(r.unit, k)
					if not t then break end
					texs = texs .. sgsub(t, "^.*\\", EMPTY) .. " "
				end
			end
			for j = 1, getn(M.BLESS) do
				local b = M.BLESS[j]
				if a[b] then
					n = n + 1
					SUI.Print("PP " .. r.name .. " (" .. r.unit .. ") " .. b .. " : portee=" .. tostring(M.Reachable(r.unit)) .. " d=" .. tostring(d) .. "/" .. tostring(src) .. " tex=" .. tostring(M.HasTex(r.unit, b)) .. " nom=" .. tostring(M.HasBuff(r.unit, M.SPELLS[b])) .. " sort=" .. tostring((M.CastName(b, M.IsSingle(a, b), r.unit))))
				end
			end
			SUI.Print("PP buffs de " .. r.name .. " : " .. texs)
		end
	end
	SUI.Print("PP symboles=" .. tostring(M.SymbolCount()) .. " connus=" .. tostring(M.known and "oui" or "non") .. " occupe=" .. tostring(M.busyUntil ~= nil) .. " lignes=" .. n)
	local g = getglobal("GetLocale")
	SUI.Print("PP langue client=" .. tostring(g and g()) .. " rang=" .. tostring(M.rankWord))
	for k = 1, getn(M.BLESS) do
		local b = M.BLESS[k]
		SUI.Print("PP " .. b .. " : " .. M.BookName(b, false) .. " | " .. M.BookName(b, true) .. (M.Knows(b) and "" or " (absent du grimoire)"))
	end
end

-- Mes incantations : le cycle attend la fin d'un soin en cours au lieu de l'interrompre.
function M.OnCastEv(ev, a1, a2)
	if ev == "SPELLCAST_START" or ev == "SPELLCAST_CHANNEL_START" then
		-- 1.12 : SPELLCAST_START (nom, duree ms) ; SPELLCAST_CHANNEL_START (duree ms, nom)
		local ms = tonumber(ev == "SPELLCAST_START" and a2 or a1)
		M.busyUntil = (ms and ms > 0) and (GetTime() + ms / 1000) or nil
	else
		M.busyUntil = nil
		if ev == "SPELLCAST_FAILED" or ev == "SPELLCAST_INTERRUPTED" then M.Unstamp() end
	end
end
M.CAST_EV = { "SPELLCAST_START", "SPELLCAST_STOP", "SPELLCAST_FAILED", "SPELLCAST_INTERRUPTED", "SPELLCAST_CHANNEL_START", "SPELLCAST_CHANNEL_STOP" }

function M.Enable()
	M.on = true
	for i = 1, getn(M.CAST_EV) do SUI.On(M.CAST_EV[i], M.OnCastEv) end
	if SUI.Api.superwow and getglobal("SpellInfo") then SUI.On("UNIT_CASTEVENT", M.OnBlessCast) end
	M.LoadAssign()
	SUI.WhenSafe(M.EnsureTip)
	SUI.On("RAID_ROSTER_UPDATE", M.OnRoster)
	SUI.On("PARTY_MEMBERS_CHANGED", M.OnRoster)
	SUI.On("PLAYER_ENTERING_WORLD", M.OnRoster)
	SUI.On("SPELLS_CHANGED", M.ScanKnown)
	SUI.On("CHAT_MSG_ADDON", M.OnAddon)
	for i = 1, getn(M.AURA_EV) do SUI.On(M.AURA_EV[i], M.AuraTick) end
	SUI.WhenSafe(M.ScanKnown)
	if not M.watching then
		M.watching = true
		C.Watch("pallypower.", M.OnKey)
	end
	local _, cls = UnitClass("player")
	if cls ~= "PALADIN" and not M.warned then
		M.warned = true
		SUI.Print(L("msg.pallypower.nopaladin"))
	end
	M.ScanRoster()
	if not M.miniTask then M.miniTask = SUI.Every(2, M.MiniTick, "pp.mini") end
	SUI.WhenSafe(M.MiniTick)
	M.rtask = SUI.After(3, function() M.rtask = nil if M.on then M.SyncReq() M.SyncSoon() end end, "pp.syncreq")
end

function M.Disable()
	if M.demo then M.Demo(false) end
	if M.wtask then SUI.Cancel(M.wtask) M.wtask = nil end
	M.on = false
	for i = 1, getn(M.CAST_EV) do SUI.Off(M.CAST_EV[i], M.OnCastEv) end
	SUI.Off("UNIT_CASTEVENT", M.OnBlessCast)
	M.busyUntil = nil
	M.Stop()
	if M.miniTask then SUI.Cancel(M.miniTask) M.miniTask = nil end
	if M.mini then M.mini:Hide() end
	if M.aura then M.aura:Hide() end
	for i = 1, getn(M.AURA_EV) do SUI.Off(M.AURA_EV[i], M.AuraTick) end
	SUI.Off("RAID_ROSTER_UPDATE", M.OnRoster)
	SUI.Off("PARTY_MEMBERS_CHANGED", M.OnRoster)
	SUI.Off("PLAYER_ENTERING_WORLD", M.OnRoster)
	SUI.Off("SPELLS_CHANGED", M.ScanKnown)
	SUI.Off("CHAT_MSG_ADDON", M.OnAddon)
	if M.stask then SUI.Cancel(M.stask) M.stask = nil end
	if M.rtask then SUI.Cancel(M.rtask) M.rtask = nil end
	M.Close()
end

-- ---------------------------------------------------------------- declaration
SUI.RegisterCategory("pallypower", 68)
SUI.RegisterAction("pallypower", "mod.menu.act.pallyteam", function() M.TeamOpen() end, 130)

local function opt(key, typ, order, def, extra)
	local o = { key = "pallypower." .. key, type = typ, cat = "pallypower", label = "opt.pallypower." .. key, tip = "tip.pallypower." .. key, default = def, order = order }
	if extra then
		for k, v in pairs(extra) do o[k] = v end
	end
	return o
end

local function judgeText(o, v) return L("choice.pallypower.judge." .. v) end
local function miniText(o, v) return L("choice.pallypower.minilayout." .. v) end
local function auraText(o, v) return L("choice.pallypower.aura." .. v) end

SUI.RegisterModule("pallypower", {
	default = false,
	cost = "medium",
	options = {
		opt("greater", "bool", 10, true, { simple = true }),
		opt("greaterlvl", "number", 10.5, M.GREATERLVL, { min = 0, max = 60, step = 1 }),
		opt("mini", "bool", 16, true, { simple = true }),
		opt("minilayout", "choice", 16.5, "row", { choices = { "row", "col", "grid" }, choiceText = miniText, simple = true }),
		opt("autosingle", "bool", 17, false, { simple = true }),
		opt("autonew", "bool", 17.5, true, { simple = true }),
		opt("autosalv", "bool", 18, true),
		opt("rebuff", "number", 12, 4, { min = 0, max = 9, step = 1, simple = true }),
		opt("aura", "choice", 13, "none", { choices = { "none", "devotion", "retribution", "concentration", "shadow", "frost", "fire", "sanctity" },
			choiceText = auraText, simple = true }),
		opt("aurasound", "bool", 13.5, true, { simple = true }),
		opt("sync", "bool", 19, true),
		opt("remote", "bool", 19.2, true),
		opt("team", "bool", 15.5, false),
		opt("syncmsg", "bool", 19.5, true),
		opt("autosplit", "bool", 19.7, true),
		opt("judge", "choice", 20, "none", { choices = { "none", "light", "wisdom", "crusader" }, choiceText = judgeText, simple = true }),
	},
	enable = function() M.Enable() end,
	disable = function() M.Disable() end,
})

-- /sui pp focus : 5 s pour poser la souris sur un bouton, puis dit quel cadre RECOIT la souris et l'etat du mini-panneau / de la fenetre
-- (diagnostic "je n'arrive pas a cliquer" : un cadre transparent par-dessus apparait ici avec son nom).
local function probeFrame(f)
	local nm = (f.GetName and f:GetName()) or "?"
	local me = "?"
	if f.IsMouseEnabled then me = f:IsMouseEnabled() and "mouse" or "nomouse" end
	return nm .. "[" .. tostring(f:GetFrameStrata()) .. "/" .. tostring(f:GetFrameLevel()) .. " " .. me .. "]"
end

function M.FocusProbe()
	SUI.Print(L("msg.pallypower.focus.wait"))
	SUI.After(5, function()
		local gf = getglobal("GetMouseFocus")
		local f = type(gf) == "function" and gf() or nil
		local s = EMPTY
		local n = 0
		while f and n < 8 do
			s = s .. probeFrame(f) .. " < "
			f = f.GetParent and f:GetParent() or nil
			n = n + 1
		end
		SUI.Print("FOCUS " .. (s ~= EMPTY and s or "none"))
		local mm = M.mini
		if mm then
			local l, b = mm:GetLeft(), mm:GetBottom()
			SUI.Print("MINI " .. probeFrame(mm) .. " shown=" .. tostring(mm:IsShown()) .. " x=" .. tostring(l and math.floor(l)) .. " y="
				.. tostring(b and math.floor(b)) .. " w=" .. tostring(math.floor(mm:GetWidth())) .. " h=" .. tostring(math.floor(mm:GetHeight()))
				.. " scale=" .. tostring(mm:GetEffectiveScale()))
		else
			SUI.Print("MINI none")
		end
		if M.win then
			SUI.Print("WIN " .. probeFrame(M.win) .. " shown=" .. tostring(M.win:IsShown()))
		else
			SUI.Print("WIN none")
		end
	end, "pp.focus")
end

-- Le module reste actif en mode Raid : les benedictions d'urgence se posent EN combat.
SUI.RegisterCommand("pp", function(rest)
	if not M.on then
		C.Set("modules.pallypower", true)
	end
	rest = rest or EMPTY
	if rest == "open" then
		M.Open()
	elseif rest == "close" then
		M.Close()
	elseif rest == "cast" then
		M.CastAll()
	elseif rest == "next" then
		M.CastNext()
	elseif rest == "sync" then
		M.SyncReq()
		M.SyncSend()
		local pl = M.PeerLines()
		if getn(pl) == 0 then SUI.Print(L("msg.pallypower.sync.nopeer")) end
		for i = 1, getn(pl) do SUI.Print(pl[i]) end
	elseif rest == "report" then
		M.Report()
	elseif rest == "debug" then
		M.Debug()
	elseif rest == "focus" then
		M.FocusProbe()
	elseif rest == "whisper" then
		M.WhisperAll()
	elseif rest == "demo" then
		M.Demo()
	elseif rest == "demooff" then
		M.Demo(false)
	elseif rest == "auto" then
		M.AutoAssign()
	elseif string.find(rest, "^prefer") then
		local _, _, name, word = string.find(rest, "^prefer%s*(%S*)%s*(%S*)")
		M.SetPref(name, word)
	elseif rest == "aura" then
		M.AuraNext()
	elseif rest == "team" then
		M.TeamToggle()
	elseif rest == "essai" or rest == "test" then
		M.testTeam = not M.testTeam
		SUI.Print(L(M.testTeam and "msg.pallypower.team.teston" or "msg.pallypower.team.testoff"))
	elseif rest == "tank" or rest == "single" then
		M.TargetFlag(rest)
	elseif rest == "clear" then
		M.ClearAll()
		SUI.Print(L("msg.pallypower.cleared"))
	else
		M.ToggleWin()
	end
end, "help.pallypower")

setglobal("BINDING_NAME_SHIKIUI_PALLYPOWER_NEXT", L("msg.pallypower.bind.next"))
setglobal("BINDING_NAME_SHIKIUI_PALLYPOWER", L("msg.pallypower.bind.all"))
