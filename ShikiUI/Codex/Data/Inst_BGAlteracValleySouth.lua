ShikiUI.Api.Pack("ShikiCodexData", "Inst_BGAlteracValleySouth", [[
-- ShikiCodexData\Inst_BGAlteracValleySouth.lua - FICHIER GENERE par tools/build_codex_data.js : ne pas modifier a la main (relancer l'outil).
-- Sources : Atlas-CFM_Core 1.87 (GPL v2, auteur : CFM et contributeurs) ; pfQuest 8.0.0 (MIT, Eric Mauser "Shagu") ; pfQuest-octo-plus 1.0.0 (MIT, contributeurs de pfQuest-octo).
-- Licence de ce fichier : GPL v2 (voir LICENSE et NOTICE.txt dans ce dossier). Format : FORMAT.md.
local D = ShikiCodexData
D.inst["BGAlteracValleySouth"] = {
	n = "Alterac Valley (South)", f = "Vall\195\169e d'Alterac (Sud)", kd = "bg", lv = 51, hi = 60, mx = 40, acr = "AV", loc = "Hillsbrad Foothills", lf = "Contreforts d'Hillsbrad", rp = { "StormpikeFrostwolf" },
	boss = {
		{ n = "Lokholar the Ice Lord (Summon)",
			id = { 19105, 19113, 19111, 19112, 19109, 19110 }
		},
	},
}
]])
