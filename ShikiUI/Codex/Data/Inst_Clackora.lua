ShikiUI.Api.Pack("ShikiCodexData", "Inst_Clackora", [[
-- ShikiCodexData\Inst_Clackora.lua - FICHIER GENERE par tools/build_codex_data.js : ne pas modifier a la main (relancer l'outil).
-- Sources : Atlas-CFM_Core 1.87 (GPL v2, auteur : CFM et contributeurs) ; pfQuest 8.0.0 (MIT, Eric Mauser "Shagu") ; pfQuest-octo-plus 1.0.0 (MIT, contributeurs de pfQuest-octo).
-- Licence de ce fichier : GPL v2 (voir LICENSE et NOTICE.txt dans ce dossier). Format : FORMAT.md.
local D = ShikiCodexData
D.inst["Clackora"] = {
	n = "Cla'ckora", kd = "world", lv = 1, hi = 60, mx = 40, acr = "Clackora", m = 4, loc = "Azshara",
	boss = {
		{ n = "Cla'ckora",
			id = { 55501, 55494, 55495, 55498, 55504, 55502, 55499, 55500, 55496, 55503, 55497, 92020 },
			rt = { 20, 20, 20, 20, 20, 17, 17, 17, 17, 17, 17, 5 },
			fl = { 0, 0, 0, 0, 0, 2, 2, 2, 2, 2, 2, 0 }
		},
	},
}
]])
