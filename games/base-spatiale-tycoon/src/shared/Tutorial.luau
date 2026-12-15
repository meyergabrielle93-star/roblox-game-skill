--[[
	Tutorial — le tutoriel des nouveaux joueurs (logique pure, testable hors de Roblox).

	Un nouveau joueur commence sur sa propre STATION D'ENTRAÎNEMENT, en orbite loin de la carte des autres
	joueurs. NOVA, l'IA de la station, le guide pas à pas sur les 5 premières constructions du vrai jeu
	(mêmes machines, mêmes prix, même plan que sa future base), avec des crédits d'entraînement qui
	tombent 5 fois plus vite. Au milieu : vider son coffre, repousser un drone pillard, ouvrir un paquet.

	À la 5e construction : diplôme, la station est démontée et le joueur « atterrit » à la station
	d'apparition de la vraie carte. Sa PRIME DE DIPLÔME l'attend dans la première base qu'il revendique :
	de quoi reconstruire ses 5 premières constructions + le scientifique du paquet de bienvenue.
	Passer le tutoriel est possible à tout moment (sans prime).
]]

local Config = require(script.Parent.Config)
local Items = require(script.Parent.Items)

local Tutorial = {}

-- Les 5 constructions du tutoriel (les 5 premières du vrai jeu)
Tutorial.Items = { "drill_1", "drill_2", "solar", "drill_3", "scan_1" }

-- Les crédits d'entraînement tombent plus vite que dans le vrai jeu
Tutorial.SpeedMultiplier = 5

-- Stations d'entraînement : en cercle, loin au-delà des montagnes, en orbite
Tutorial.Stations = {
	count = 12, -- une par joueur en même temps (bien plus que la taille d'un serveur)
	radius = 760, -- distance au centre de la carte
	altitude = 260,
	floor = { x1 = -70, x2 = 70, z1 = -80, z2 = 50 }, -- emprise de la plateforme (coordonnées de base)
	vault = { x = 30, z = -64 }, -- coffre rapproché de l'entrée (moins de marche)
	pack = { x = -12, z = -64 }, -- présentoir du paquet de bienvenue
	nova = { x = 0, z = -48 }, -- hologramme de NOVA
	fallDepth = 40, -- tombé sous la plateforme : retour au départ
}

-- Le drone pillard de l'étape « raid »
Tutorial.Drone = {
	speed = 12, -- studs/s
	stealPerSecond = 0.06, -- part du coffre volée chaque seconde quand il est arrivé
	holdDuration = 0.4, -- appui pour le repousser
}

export type Step = {
	id: string,
	item: string?, -- construction à faire
	nova: string, -- ce que dit NOVA
	goal: string, -- objectif affiché en court
}

Tutorial.Steps = {
	{
		id = "welcome",
		nova = "Salut, moi c'est NOVA. On monte ta première base ici, au calme.",
		goal = "Parle à NOVA",
	},
	{
		id = "drill_1",
		item = "drill_1",
		nova = "Marche sur le bouton vert. La première foreuse est gratuite.",
		goal = "Construis la foreuse",
	},
	{
		id = "watch",
		nova = "Les cristaux tombent sur le tapis. La raffinerie les vend et l'argent va au coffre.",
		goal = "Regarde le tapis",
	},
	{
		id = "collect",
		nova = "Le coffre se remplit. Va le vider, touche E.",
		goal = "Vide le coffre",
	},
	{
		id = "drill_2",
		item = "drill_2",
		nova = "Une deuxième foreuse, deux fois plus de cristaux.",
		goal = "Construis la foreuse II",
	},
	{
		id = "solar",
		item = "solar",
		nova = "Les panneaux rapportent sans tapis. S'il te manque des crédits, vide le coffre.",
		goal = "Construis les panneaux",
	},
	{
		id = "raid",
		nova = "Un drone vide ton coffre. Va le chasser, touche E.",
		goal = "Chasse le drone",
	},
	{
		id = "drill_3",
		item = "drill_3",
		nova = "Sur la planète, d'autres équipes pilleront ton coffre. Vide-le souvent. Ensuite : la foreuse à plasma.",
		goal = "Construis la foreuse à plasma",
	},
	{
		id = "pack",
		nova = "Les scientifiques débloquent les armes et les défenses. Ce paquet est pour toi.",
		goal = "Ouvre le paquet",
	},
	{
		id = "scan_1",
		item = "scan_1",
		nova = "Dernier achat : le scanner. Il augmente la valeur des cristaux.",
		goal = "Construis le scanner",
	},
	{
		id = "graduate",
		nova = "C'est bon, tu as les bases. Prends une base libre en bas, ta prime t'y attend.",
		goal = "Descends sur la planète",
	},
} :: { Step }

Tutorial.StepById = {} :: { [string]: Step }
Tutorial.StepIndex = {} :: { [string]: number }
for index, step in Tutorial.Steps do
	Tutorial.StepById[step.id] = step
	Tutorial.StepIndex[step.id] = index
end

Tutorial.WatchVault = 40 -- crédits dans le coffre avant de demander de le vider

function Tutorial.first(): string
	return Tutorial.Steps[1].id
end

-- Étape suivante (nil après la dernière).
function Tutorial.nextStep(id: string): string?
	local index = Tutorial.StepIndex[id]
	local nextOne = index and Tutorial.Steps[index + 1]
	return if nextOne then nextOne.id else nil
end

-- Numéro de la construction (1 à 5) en cours, pour la barre de progression.
function Tutorial.progress(id: string): (number, number)
	local index = Tutorial.StepIndex[id] or 1
	return index, #Tutorial.Steps
end

-- Coût d'une construction du tutoriel (le vrai prix, sans renaissance).
function Tutorial.cost(itemId: string): number
	local item = Items.ById[itemId]
	return if item then item.cost else 0
end

-- Prime de diplôme : de quoi reconstruire les 5 constructions dans sa vraie base.
function Tutorial.graduationCredits(): number
	local total = 0
	for _, itemId in Tutorial.Items do
		total += Tutorial.cost(itemId)
	end
	return total
end

-- Un joueur doit-il faire le tutoriel ? Les anciens joueurs (qui ont déjà construit) en sont dispensés.
function Tutorial.isNewPlayer(data: { tutorialDone: boolean?, stats: { purchases: number? }? }): boolean
	if data.tutorialDone == true then
		return false
	end
	local stats = data.stats
	return not (stats and (stats.purchases or 0) > 0)
end

-- Centre et orientation d'une station d'entraînement (l'entrée, -Z, regarde vers la carte).
function Tutorial.stationOrigin(index: number): CFrame
	local s = Tutorial.Stations
	local angle = math.rad(Config.HubAngleDegrees) + (index - 1) * (math.pi * 2 / s.count)
	local center = Vector3.new(math.cos(angle) * s.radius, s.altitude, math.sin(angle) * s.radius)
	return CFrame.lookAt(center, Vector3.new(0, s.altitude, 0))
end

-- Point d'apparition sur la station (regard tourné vers l'intérieur, comme dans une vraie base).
function Tutorial.spawnCFrame(origin: CFrame): CFrame
	local spawn = Items.Layout.Spawn
	return origin * CFrame.new(spawn.x, 4, spawn.z) * CFrame.Angles(0, math.pi, 0)
end

-- Origine décalée qui pose le coffre (Items.Layout.Vault) à l'emplacement rapproché du tutoriel.
function Tutorial.vaultOrigin(origin: CFrame): CFrame
	local real = Items.Layout.Vault
	local wanted = Tutorial.Stations.vault
	return origin * CFrame.new(wanted.x - real.x, 0, wanted.z - real.z)
end

return Tutorial
