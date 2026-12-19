-- ShikiUI Api : detection de SuperWoW / Nampower / UnitXP / ClassicAPI et repli sur l'API 1.12 standard.
-- Chaque appel d'extension est protege (pcall) et possede un repli. Rien n'est suppose present.
-- Signatures utilisees (relevees dans les addons reels installes : pfUI, Puppeteer, SuperCleveRoidMacros, SuperAPI) :
--   SUPERWOW_VERSION (global), UnitExists(unit) -> exists, guid  (SuperWoW)
--   GetNampowerVersion() -> major, minor, patch ; GetUnitGUID(unit) (Nampower 3.0+) ; SetMouseoverUnit(unit)
--   UnitXP("distanceBetween", u1, u2) ; UnitXP("inSight", u1, u2) ; UnitXP("behind", u1, u2) ; sonde pcall(UnitXP, "nop", "nop")
--   CLASSIC_API_VERSION = X*10000 + Y*100 + Z ; C_NamePlate.GetNamePlateGUIDs() ; frame:RegisterUnitEvent (>= 1.15.0)
ShikiUI = ShikiUI or {}
local SUI = ShikiUI
local Api = {}
SUI.Api = Api

Api.superwow = false
Api.swVersion = nil
Api.nampower = false
Api.npVersion = nil          -- "major.minor.patch"
Api.npMajor = 0
Api.classic = false
Api.classicVersion = 0
Api.unitxp = false
Api.sightSafe = false        -- UnitXP("inSight") n'est appele que quelques secondes apres l'entree dans le monde
Api.sightSafeAt = nil
Api.feat = {}

local SIGHT_DELAY = 3
local CLASSIC_UNITEVENT = 11500   -- 1.15.0 : frame:RegisterUnitEvent

function Api.Detect()
	Api.superwow = (SUPERWOW_VERSION ~= nil) or (SetAutoloot ~= nil and SpellInfo ~= nil)
	Api.swVersion = SUPERWOW_VERSION and tonumber(SUPERWOW_VERSION) or nil
	Api.nampower = false
	Api.npVersion = nil
	Api.npMajor = 0
	if GetNampowerVersion then
		local ok, major, minor, patch = pcall(GetNampowerVersion)
		if ok and major then
			Api.nampower = true
			Api.npMajor = tonumber(major) or 0
			Api.npVersion = tostring(major) .. "." .. tostring(minor or 0) .. "." .. tostring(patch or 0)
		end
	end
	Api.classic = (type(CLASSIC_API_VERSION) == "number")
	Api.classicVersion = Api.classic and CLASSIC_API_VERSION or 0
	local f = Api.feat
	f.guid = Api.superwow or (GetUnitGUID ~= nil)
	f.mouseover = (SetMouseoverUnit ~= nil)
	f.unitEventFilter = Api.classic and Api.classicVersion >= CLASSIC_UNITEVENT
	f.nameplateGuids = (C_NamePlate ~= nil and C_NamePlate.GetNamePlateGUIDs ~= nil)
	f.spellQueue = Api.nampower
end

-- Appele a PLAYER_ENTERING_WORLD : UnitXP est teste ici, et la ligne de vue seulement apres un delai.
function Api.OnWorld()
	Api.unitxp = false
	if UnitXP and (pcall(UnitXP, "nop", "nop")) then
		-- Garde-fou : le UnitXP d'origine (experience) accepte n'importe quels arguments. On exige donc
		-- aussi un horodatage de version numerique, ou une reponse booleenne de "inSight".
		local ok, v = pcall(UnitXP, "version", "coffTimeDateStamp")
		if ok and type(v) == "number" and v > 1000000000 then
			Api.unitxp = true
		else
			local ok2, s = pcall(UnitXP, "inSight", "player", "player")
			Api.unitxp = (ok2 and type(s) == "boolean") and true or false
		end
	end
	Api.sightSafe = false
	Api.sightSafeAt = GetTime() + SIGHT_DELAY
end

local function sightOk()
	if not Api.unitxp then return false end
	if not Api.sightSafe then
		if Api.sightSafeAt and GetTime() >= Api.sightSafeAt then Api.sightSafe = true end
	end
	return Api.sightSafe
end

-- Distance en yards : retourne distance, source ("xp" | "pos" | "band"). En repli, 'band' : 10 / 28 / nil (au-dela).
function Api.Distance(unit)
	if not UnitExists(unit) then return nil, nil end
	if Api.unitxp then
		local ok, d = pcall(UnitXP, "distanceBetween", "player", unit)
		if ok and type(d) == "number" then return d, "xp" end
	end
	if Api.superwow and UnitPosition then
		local ok, x1, y1, z1 = pcall(UnitPosition, "player")
		local ok2, x2, y2, z2 = pcall(UnitPosition, unit)
		if ok and ok2 and x1 and x2 and z1 and z2 then
			local dx, dy, dz = x2 - x1, y2 - y1, z2 - z1
			return math.sqrt(dx * dx + dy * dy + dz * dz), "pos"
		end
	end
	if CheckInteractDistance then
		if CheckInteractDistance(unit, 3) then return 10, "band" end
		if CheckInteractDistance(unit, 4) then return 28, "band" end
		return nil, "band"
	end
	return nil, nil
end

function Api.FormatDistance(d, src)
	if src == "xp" or src == "pos" then
		return string.format("%d yd", math.floor(d + 0.5))
	elseif src == "band" then
		if d == 10 then return "<10 yd" end
		if d == 28 then return "10-28 yd" end
		return ">28 yd"
	end
	return ""
end

-- true / false si UnitXP repond, nil sinon.
function Api.InSight(unit)
	if not sightOk() then return nil end
	local ok, v = pcall(UnitXP, "inSight", "player", unit)
	if not ok then return nil end
	if v == nil then return nil end
	return v and true or false
end

-- true si le JOUEUR est derriere 'unit' ; nil si UnitXP absent.
function Api.Behind(unit)
	if not sightOk() then return nil end
	local ok, v = pcall(UnitXP, "behind", "player", unit)
	if not ok or v == nil then return nil end
	return v == true or v == 1   -- l'extension peut repondre un entier
end

function Api.GUID(unit)
	if GetUnitGUID then
		local ok, g = pcall(GetUnitGUID, unit)
		if ok and g then return g end
	end
	if Api.superwow then
		local exists, g = UnitExists(unit)
		if exists and g then return g end
	end
	return nil
end

function Api.SetMouseover(unit)
	if SetMouseoverUnit then
		if unit then pcall(SetMouseoverUnit, unit) else pcall(SetMouseoverUnit) end
	end
end

-- Resume lisible pour /sui status et le message de demarrage.
function Api.Summary()
	local t = {}
	if Api.superwow then table.insert(t, "SuperWoW" .. (Api.swVersion and (" " .. tostring(Api.swVersion)) or "")) end
	if Api.nampower then table.insert(t, "Nampower " .. Api.npVersion) end
	if Api.unitxp then table.insert(t, "UnitXP") end
	if Api.classic then table.insert(t, "ClassicAPI " .. tostring(Api.classicVersion)) end
	if table.getn(t) == 0 then return nil end
	return table.concat(t, ", ")
end

-- Addons Shiki* reconnus (integration par detection, aucune dependance dure).
function Api.Integrations()
	local t = {}
	if ShikiwaRotation then table.insert(t, "ShikiwaRotation") end
	if ShikaSwap then table.insert(t, "ShikaSwap") end
	if ShikiwaSignal then table.insert(t, "ShikiwaSignal") end
	if IsAddOnLoaded and IsAddOnLoaded("ShikiwaHeal") then table.insert(t, "ShikiwaHeal") end
	return t
end

-- ---------------------------------------------------------------- noms de sorts du client francais
-- Le client frFR donne les noms FRANCAIS partout (grimoire, infobulles, journal de combat, SpellInfo) alors que les tables des modules sont en
-- anglais. Une seule table ici (releve : Babble-Spell-2.3 de BigWigs, client 1.12 francais) ; ne contient que les sorts utilises par ShikiUI.
--   Api.SpellEN(nom du client) -> nom anglais (le nom recu s'il est inconnu, ou si le client n'est pas francais)
--   Api.SpellKey(nom) -> cle de comparaison (minuscules) : la meme pour "Renew" et "R\195\169novation"
Api.SPELLFR = {
	["Abolish Disease"] = "Abolir maladie", ["Abolish Poison"] = "Abolir le poison", ["Adrenaline Rush"] = "Pouss\195\169e d'adr\195\169naline",
	["Amplify Curse"] = "Mal\195\169diction amplifi\195\169e", ["Amplify Magic"] = "Amplification de la magie", ["Ancestral Spirit"] = "Esprit ancestral",
	["Arcane Intellect"] = "Intelligence des arcanes", ["Arcane Power"] = "Pouvoir des arcanes", ["Aspect of the Hawk"] = "Aspect du faucon",
	["Backlash"] = "Contrecoup", ["Barkskin"] = "Ecorce", ["Bash"] = "Sonner", ["Battle Shout"] = "Cri de guerre", ["Bestial Wrath"] = "Courroux bestial",
	["Blade Flurry"] = "D\195\169luge de lames", ["Blessing of Freedom"] = "B\195\169n\195\169diction de libert\195\169",
	["Blessing of Kings"] = "B\195\169n\195\169diction des rois", ["Blessing of Might"] = "B\195\169n\195\169diction de puissance",
	["Blessing of Protection"] = "B\195\169n\195\169diction de protection", ["Blessing of Sacrifice"] = "B\195\169n\195\169diction de sacrifice",
	["Blessing of Salvation"] = "B\195\169n\195\169diction de salut", ["Blessing of Wisdom"] = "B\195\169n\195\169diction de sagesse",
	["Blind"] = "C\195\169cit\195\169", ["Bloodthirst"] = "Sanguinaire", ["Chain Heal"] = "Salve de gu\195\169rison",
	["Challenging Roar"] = "Rugissement provocateur", ["Challenging Shout"] = "Cri de d\195\169fi", ["Cleanse"] = "Epuration",
	["Clearcasting"] = "Id\195\169es claires", ["Cold Blood"] = "Sang froid", ["Concussion Blow"] = "Bourrasque", ["Consecration"] = "Cons\195\169cration",
	["Counterspell"] = "Contresort", ["Crusader Strike"] = "Inquisition", ["Cure Disease"] = "Gu\195\169rison des maladies",
	["Cure Poison"] = "Gu\195\169rison du poison", ["Curse of Agony"] = "Mal\195\169diction d'agonie", ["Dampen Magic"] = "Att\195\169nuation de la magie",
	["Death Coil"] = "Voile mortel", ["Death Wish"] = "Souhait mortel", ["Devour Magic"] = "D\195\169vorer la magie",
	["Disease Cleansing Totem"] = "Totem de Purification des maladies", ["Dispel Magic"] = "Dissipation de la magie", ["Divine Favor"] = "Faveur divine",
	["Divine Protection"] = "Protection divine", ["Divine Spirit"] = "Esprit divin", ["Earth Shock"] = "Horion de terre",
	["Earthbind Totem"] = "Totem de lien terrestre", ["Elemental Mastery"] = "Ma\195\174trise \195\169l\195\169mentaire",
	["Entangling Roots"] = "Sarments", ["Execute"] = "Ex\195\169cution", ["Fear"] = "Peur", ["Fear Ward"] = "Gardien de peur",
	["Feign Death"] = "Feindre la mort", ["Fire Nova Totem"] = "Totem Nova de feu", ["Fire Resistance Totem"] = "Totem de r\195\169sistance au Feu",
	["Fire Vulnerability"] = "Vuln\195\169rabilit\195\169 au Feu", ["Flametongue Totem"] = "Totem Langue de feu", ["Flash Heal"] = "Soins rapides",
	["Flash of Light"] = "Eclair lumineux", ["Flurry"] = "Rafale",
	["Frenzied Regeneration"] = "R\195\169g\195\169n\195\169ration fr\195\169n\195\169tique", ["Frost Nova"] = "Nova de givre",
	["Frost Resistance Totem"] = "Totem de r\195\169sistance au Givre", ["Garrote"] = "Garrot", ["Gouge"] = "Suriner",
	["Grace of Air Totem"] = "Totem de Gr\195\162ce a\195\169rienne", ["Greater Heal"] = "Soins sup\195\169rieurs",
	["Grounding Totem"] = "Totem de Gl\195\168be", ["Growl"] = "Grondement", ["Hammer of Justice"] = "Marteau de la justice", ["Heal"] = "Soins",
	["Healing Stream Totem"] = "Totem gu\195\169risseur", ["Healing Touch"] = "Toucher gu\195\169risseur", ["Healing Wave"] = "Vague de soins",
	["Holy Light"] = "Lumi\195\168re sacr\195\169e", ["Holy Nova"] = "Nova sacr\195\169e", ["Holy Shield"] = "Bouclier sacr\195\169",
	["Holy Shock"] = "Horion sacr\195\169", ["Howl of Terror"] = "Hurlement de terreur", ["Hunter's Mark"] = "Marque du chasseur",
	["Ice Barrier"] = "Barri\195\168re de glace", ["Inner Fire"] = "Feu int\195\169rieur", ["Inner Focus"] = "Focalisation am\195\169lior\195\169e",
	["Innervate"] = "Innervation", ["Intercept"] = "Interception", ["Intimidating Shout"] = "Cri d'intimidation", ["Judgement"] = "Jugement",
	["Kick"] = "Coup de pied", ["Kidney Shot"] = "Aiguillon perfide", ["Last Stand"] = "Dernier rempart", ["Lay on Hands"] = "Imposition des mains",
	["Lesser Heal"] = "Soins inf\195\169rieurs", ["Lesser Healing Wave"] = "Vague de soins inf\195\169rieurs", ["Lightning Shield"] = "Bouclier de foudre",
	["Mage Armor"] = "Armure du mage", ["Magma Totem"] = "Totem de Magma", ["Mana Spring Totem"] = "Totem Fontaine de mana",
	["Mana Tide Totem"] = "Totem de Vague de mana", ["Mark of the Wild"] = "Marque du fauve", ["Mind Blast"] = "Attaque mentale",
	["Mocking Blow"] = "Coup railleur", ["Mortal Strike"] = "Frappe mortelle",
	["Nature Resistance Totem"] = "Totem de r\195\169sistance \195\160 la Nature", ["Nature's Swiftness"] = "Rapidit\195\169 de la nature",
	["Poison Cleansing Totem"] = "Totem de Purification du poison", ["Polymorph"] = "M\195\169tamorphose",
	["Polymorph: Pig"] = "M\195\169tamorphose: cochon", ["Polymorph: Turtle"] = "M\195\169tamorphose: Tortue",
	["Power Infusion"] = "Infusion de puissance", ["Power Word: Fortitude"] = "Mot de pouvoir : Robustesse",
	["Power Word: Shield"] = "Mot de pouvoir : Bouclier", ["Prayer of Healing"] = "Pri\195\168re de soins",
	["Presence of Mind"] = "Pr\195\169sence spirituelle", ["Psychic Scream"] = "Cri psychique", ["Pummel"] = "Vol\195\169e de coups",
	["Purge"] = "Expiation", ["Purify"] = "Purification", ["Rapid Fire"] = "Tir rapide", ["Rebirth"] = "Renaissance",
	["Recklessness"] = "T\195\169m\195\169rit\195\169", ["Redemption"] = "R\195\169demption", ["Regrowth"] = "R\195\169tablissement",
	["Reincarnation"] = "R\195\169incarnation", ["Rejuvenation"] = "R\195\169cup\195\169ration",
	["Remove Curse"] = "D\195\169livrance de la mal\195\169diction", ["Remove Lesser Curse"] = "D\195\169livrance de la mal\195\169diction mineure",
	["Renew"] = "R\195\169novation", ["Repentance"] = "Repentir", ["Resurrection"] = "R\195\169surrection", ["Righteous Fury"] = "Fureur vertueuse",
	["Sap"] = "Assommer", ["Seal of Righteousness"] = "Sceau de pi\195\169t\195\169", ["Searing Totem"] = "Totem incendiaire",
	["Sentry Totem"] = "Totem Sentinelle", ["Shadow Protection"] = "Protection contre l'Ombre", ["Shadow Trance"] = "Transe de l'ombre",
	["Shadow Weaving"] = "Tissage de l'ombre", ["Shadow Word: Pain"] = "Mot de l'ombre : Douleur", ["Shadowform"] = "Forme d'Ombre",
	["Shield Bash"] = "Coup de bouclier", ["Shield Block"] = "Ma\195\174trise du blocage", ["Shield Wall"] = "Mur protecteur",
	["Slice and Dice"] = "D\195\169biter", ["Stealth"] = "Camouflage", ["Stoneclaw Totem"] = "Totem de Griffes de pierre",
	["Stoneskin Totem"] = "Totem de Peau de pierre", ["Stormstrike"] = "Courroux naturel", ["Strength of Earth Totem"] = "Totem de Force de la Terre",
	["Sunder Armor"] = "Fracasser armure", ["Swiftmend"] = "Prompte gu\195\169rison", ["Taunt"] = "Provocation", ["Thorns"] = "Epines",
	["Tiger's Fury"] = "Fureur du tigre", ["Tranquil Air Totem"] = "Totem de Tranquillit\195\169 de l'air", ["Tremor Totem"] = "Totem de S\195\169isme",
	["Vanish"] = "Disparition", ["War Stomp"] = "Choc martial", ["Weakened Soul"] = "Ame affaiblie", ["Whirlwind"] = "Tourbillon",
	["Windfury Totem"] = "Totem Furie-des-vents", ["Windwall Totem"] = "Totem de Mur des vents",
	-- propres a OctoWoW, ou oublies par Babble-Spell (releve : Spell.dbc du client)
	["Hand of Freedom"] = "Main de libert\195\169", ["Hand of Protection"] = "Main de protection", ["Hand of Sacrifice"] = "Main de sacrifice",
	["Hand of Reckoning"] = "Main de r\195\169tribution", ["Earthshaker Slam"] = "Heurtoir de Trembleterre", ["Revive Champion"] = "Ressusciter un champion",
	["Blessing of Sanctuary"] = "B\195\169n\195\169diction du sanctuaire", ["Totemic Recall"] = "Rappel tot\195\169mique", ["Summon The Lost"] = "Invocation des Perdus",
	["Sweeping Strikes"] = "Attaques circulaires", ["Dash"] = "C\195\169l\195\169rit\195\169", ["Hammer of Wrath"] = "Marteau de courroux",
}
local FRCLIENT = (GetLocale and GetLocale() == "frFR") and true or false
local FOLDS = {
	{ "\195[\160-\165\128-\133]", "a" }, { "\195[\167\135]", "c" }, { "\195[\168-\171\136-\139]", "e" }, { "\195[\172-\175\140-\143]", "i" },
	{ "\195[\178-\182\146-\150]", "o" }, { "\195[\185-\188\153-\156]", "u" }, { "\226\128[\152\153]", "'" }, { "\194\160", " " }, { "%s*:%s*", ":" },
}
-- Minuscules, sans accents, apostrophe et espace insecable normalises, sans espace autour des deux-points
function Api.Fold(s)
	s = s or ""
	for i = 1, table.getn(FOLDS) do s = string.gsub(s, FOLDS[i][1], FOLDS[i][2]) end
	return string.lower(s)      -- en dernier : selon la langue de Windows, lower peut abimer les octets accentues
end
local frIndex, enMemo = nil, {}
function Api.SpellEN(name)
	if not FRCLIENT or type(name) ~= "string" then return name end
	local en = enMemo[name]
	if en then return en end
	if not frIndex then
		frIndex = {}
		for k, v in pairs(Api.SPELLFR) do frIndex[Api.Fold(v)] = k end
	end
	en = frIndex[Api.Fold(name)] or name
	enMemo[name] = en
	return en
end
function Api.SpellKey(name)
	return string.lower(Api.SpellEN(name) or "")
end

-- ---------------------------------------------------------------- sous-type d'un objet
-- Le client francais laisse VIDE le sous-type des objets (ItemSubClass.dbc : colonne francaise non remplie) : GetItemInfo rend "" pour
-- "Shield", "Dagger", "Tailoring"... On le retrouve par les numeros de classe (ClassicAPI). Retour : nom anglais, ou nil si inconnu.
Api.ITEMSUB = {
	[2] = { [0] = "Axe", [1] = "Axe", [2] = "Bow", [3] = "Gun", [4] = "Mace", [5] = "Mace", [6] = "Polearm", [7] = "Sword", [8] = "Sword",
		[10] = "Staff", [13] = "Fist Weapon", [15] = "Dagger", [16] = "Thrown", [17] = "Spear", [18] = "Crossbow", [19] = "Wand", [20] = "Fishing Pole" },
	[4] = { [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate", [6] = "Shield", [7] = "Libram", [8] = "Idol", [9] = "Totem" },
}
function Api.ItemSub(id)
	id = tonumber(id)
	if not id then return nil end
	local ci = getglobal("C_Item")
	local fn = (type(ci) == "table" and ci.GetItemInfoInstant) or getglobal("GetItemInfoInstant")
	if type(fn) ~= "function" then return nil end
	local ok, _, _, _, _, _, class, sub = pcall(fn, id)
	if not ok or type(class) ~= "number" or type(sub) ~= "number" then return nil end
	local t = Api.ITEMSUB[class]
	return t and t[sub] or nil
end

-- ---------------------------------------------------------------- donnees du Codex (dossier ShikiUI\Codex)
-- Anciennement quatre addons a part (ShikiCodexData*). Chaque fichier de donnees se range ici sous forme de TEXTE : au lancement du jeu rien
-- n'est construit. Api.Unpack(groupe) execute les morceaux a la premiere demande, dans l'ordre, puis les oublie (la memoire est rendue).
-- Ce texte vient uniquement des fichiers de l'addon, jamais d'un joueur ni d'un import.
local packs = {}
-- un groupe a besoin d'un autre, charge avant lui
local PACKDEP = { ShikiCodexData_Quests = "ShikiCodexData", ShikiCodexData_Mobs = "ShikiCodexData_Quests", ShikiCodexData_Places = "ShikiCodexData_Quests" }

function Api.Pack(group, file, text)
	local p = packs[group]
	if not p then
		p = {}
		packs[group] = p
	end
	table.insert(p, { file, text })
end

function Api.HasPack(group)
	return packs[group] ~= nil
end

-- Retour : vrai si le groupe est (ou etait deja) charge par ShikiUI ; faux s'il n'est pas dans l'addon ou si un fichier est illisible.
function Api.Unpack(group)
	local p = packs[group]
	if not p then return false end
	if PACKDEP[group] then Api.Unpack(PACKDEP[group]) end
	if p.done then return p.ok end
	p.done, p.ok = true, true
	for i = 1, table.getn(p) do
		local fn, err = loadstring(p[i][2], "Codex " .. p[i][1])
		local ok = false
		if fn then ok, err = pcall(fn) end
		p[i] = false
		if not ok then
			p.ok = false
			SUI.Report("codex.data", err)
			break
		end
	end
	for i = 1, table.getn(p) do p[i] = false end
	return p.ok
end
