--[[
	Intro — réglages de la cinématique de lancement (10 s, à chaque connexion).

	Trois plans :
	  1. un joueur construit sa base (les bâtiments sortent du sol quand il marche sur les boutons) ;
	  2. un combat dans l'Arène ;
	  3. un braquage : un pilleur vide un coffre et s'enfuit sous les tirs.

	La base filmée (plans 1 et 3) est une vraie base construite par le serveur au démarrage
	(IntroStage), rangée dans ReplicatedStorage. Chaque joueur la copie chez lui le temps de la
	cinématique, derrière les montagnes : personne d'autre ne la voit.
]]

local Config = require(script.Parent.Config)

local Intro = {}

Intro.Duration = 10
Intro.SkipAfter = 0.8 -- le bouton « Passer » apparaît après ce délai
Intro.FolderName = "IntroStage"
Intro.PlotIndex = 1 -- couleur d'équipe de la base filmée (cyan, face aux rouges)

-- Bâtiments déjà là au début, et ceux qui sortent du sol pendant le plan 1 (dans l'ordre).
Intro.Built = { "drill_1", "drill_2", "drill_3", "scan_1", "solar", "tower_1", "tower_2" }
Intro.Builds = { "habitat", "greenhouse", "lab" }

-- Découpage : début de chaque plan (en secondes).
Intro.Shots = {
	{ id = "build", from = 0, to = 3.4 },
	{ id = "fight", from = 3.4, to = 6.7 },
	{ id = "raid", from = 6.7, to = 10 },
}

-- Légendes, courtes.
Intro.Captions = {
	{ from = 0.3, to = 3.1, text = "Construis ta base" },
	{ from = 3.7, to = 6.4, text = "Affronte les autres équipes" },
	{ from = 7.0, to = 8.8, text = "Pille leurs coffres" },
}
Intro.TitleFrom = 8.9 -- titre du jeu à la fin

-- Repère de la base filmée : au-delà des montagnes, face au centre de la carte (comme une vraie base).
Intro.StageAngleDegrees = Config.HubAngleDegrees + 180
Intro.StageDistance = 720

function Intro.stageOrigin(): CFrame
	local angle = math.rad(Intro.StageAngleDegrees)
	local center = Vector3.new(math.cos(angle) * Intro.StageDistance, 1, math.sin(angle) * Intro.StageDistance)
	return CFrame.lookAt(center, Vector3.new(0, 1, 0))
end

-- Plan en cours au temps t.
function Intro.shotAt(t: number): string
	for _, shot in Intro.Shots do
		if t < shot.to then
			return shot.id
		end
	end
	return Intro.Shots[#Intro.Shots].id
end

return Intro
