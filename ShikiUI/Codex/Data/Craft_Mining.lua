ShikiUI.Api.Pack("ShikiCodexData", "Craft_Mining", [[
-- ShikiCodexData\Craft_Mining.lua - FICHIER GENERE par tools/build_codex_data.js : ne pas modifier a la main (relancer l'outil).
-- Sources : Atlas-CFM_Core 1.87 (GPL v2, auteur : CFM et contributeurs) ; pfQuest 8.0.0 (MIT, Eric Mauser "Shagu") ; pfQuest-octo-plus 1.0.0 (MIT, contributeurs de pfQuest-octo).
-- Licence de ce fichier : GPL v2 (voir LICENSE et NOTICE.txt dans ce dossier). Format : FORMAT.md.
local D = ShikiCodexData
D.craft["Mining"] = { n = "Mining", f = "Minage", cat = {
	{ n = "Mining", f = "Minage", r = {
		{ 2770, 1, 15, false },
		{ 3340, 65, 15, false },
		{ 2771, 65, 15, false },
		{ 2775, 75, 15, false },
		{ 2775, 75, 15, false },
		{ 4278, 75, 15, false },
		{ 2772, 125, 15, false },
		{ 2772, 125, 15, false },
		{ 5833, 150, 15, false },
		{ 2776, 155, 15, false },
		{ 2776, 155, 15, false },
		{ 3858, 175, 15, false },
		{ 3858, 175, 15, false },
		{ 7911, 230, 15, false },
		{ 7911, 230, 15, false },
		{ 11370, 230, 15, false },
		{ 10620, 245, 15, false },
		{ 10620, 245, 15, false },
		{ 10620, 275, 15, false },
		{ 10620, 275, 15, false },
		{ 10620, 275, 15, false },
		{ 22202, 305, 15, false },
		{ 22203, 305, 15, false },
		{ 55252, 310, 6, false },
	} },
	{ n = "Smelting", f = "Fonte", r = {
		{ 2840, 1, 15, false, 2770, 1 },
		{ 3576, 50, 15, false, 2771, 1 },
		{ 2841, 65, 15, false, 2840, 1, 3576, 1 },
		{ 2842, 75, 15, false, 2775, 1 },
		{ 3575, 125, 15, false, 2772, 1 },
		{ 3577, 155, 15, false, 2776, 1 },
		{ 3859, 165, 15, false, 3575, 1, 3857, 1 },
		{ 3860, 175, 15, false, 3858, 1 },
		{ 11371, 230, 15, false, 11370, 8 },
		{ 6037, 230, 15, false, 7911, 1 },
		{ 12359, 250, 15, false, 10620, 1 },
		{ 17771, 300, 15, false, 18562, 1, 12360, 10, 17010, 1, 18567, 3 },
		{ 61216, 300, 6, false, 61198, 1, 3859, 1, 20381, 1 },
	} },
} }
]])
