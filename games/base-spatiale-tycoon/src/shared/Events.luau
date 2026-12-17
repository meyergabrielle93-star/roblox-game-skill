--[[
	Events — événements de l'Arène, toutes les 30 minutes (logique pure, testée hors de Roblox).

	Déroulé :
	  1. Annonce 60 s avant (compte à rebours en haut de l'écran).
	  2. Tous les joueurs qui ont une base sont téléportés dans l'Arène, qui se ferme par un dôme
	     d'énergie. Pendant l'événement : pas de pillage, pas de téléportation, le drapeau de l'Arène
	     est figé, et un joueur éliminé réapparaît dans l'Arène.
	  3. Au bout de 3 minutes, l'équipe qui a le plus de points gagne :
	     bonus de revenus et titre au-dessus de la tête JUSQU'AU PROCHAIN ÉVÉNEMENT, plus des crédits.
	     Tous les participants reçoivent une récompense de participation.
	  4. Chacun est renvoyé dans sa base.

	Règles d'équité :
	  - Tout le monde reçoit le même équipement d'Arène (Events.Kit) : les armes, l'armure et le jet pack
	    débloqués par la recherche, et les bottes lunaires, ne servent pas pendant un mini-jeu.
	  - La Vengeance (Robux) est bloquée pendant un mini-jeu ; son délai est mis en pause.
	  - Une équipe d'un seul joueur gagne ses points ×1,5 face à des duos (une vie en plus à la Pluie
	    de météores).
	  - Un joueur inactif depuis 2 min n'est pas emmené et ne gagne rien ; s'il revient pendant le
	    mini-jeu, il rejoint son équipe dans l'Arène.
	  - Pendant les 30 dernières secondes, les points comptent double.
	Défi solo : avec une seule équipe connectée, un mini-jeu jouable seul est lancé avec un score à
	atteindre (`soloTarget`) pour une récompense plus petite (pas de titre ni de bonus de champion).

	Les événements tournent dans un ordre aléatoire (jamais deux fois le même d'affilée).
	Il faut au moins 2 équipes actives pour un mini-jeu en duel ; dans Roblox Studio, un mini-jeu
	lancé à la main se joue aussi avec une seule équipe (pour tester tous les modes).
	Les horaires sont calés sur l'horloge (xx:00 et xx:30 UTC) : même rythme sur tous les serveurs.
]]

local Events = {}

export type Event = {
	id: string,
	name: string,
	icon: string,
	description: string,
	title: string, -- titre des champions
	scoreUnit: string,
	season: string?, -- seulement pendant cette saison (Season.Current.id)
	weapons: { string }, -- équipement d'Arène : armes données à tous ({} : pas de combat)
	jetpack: boolean?, -- jet pack pour tous (plafond relevé : Events.Rings.ceiling)
	survival: boolean?, -- survie : pas de points doublés, une vie en plus au lieu du ×1,5
	soloTarget: number?, -- jouable en défi solo : score à atteindre
}

Events.interval = 30 * 60 -- un événement toutes les 30 minutes
Events.warning = 60 -- annonce avant le début (secondes)
Events.duration = 180 -- durée d'un événement
Events.resultsTime = 8 -- résultats affichés avant le retour dans les bases
Events.minTeams = 2 -- équipes actives pour un duel (une seule : défi solo)
Events.championBonus = 1.25 -- +25 % de revenus pour l'équipe gagnante, jusqu'au prochain événement
Events.winnerMinutes = 10 -- crédits des gagnants : 10 min de revenus...
Events.winnerMinimum = 3000 -- ... au moins
Events.participationMinutes = 3 -- crédits de tous les participants
Events.participationMinimum = 800
Events.startShield = 4 -- bouclier au début et à chaque réapparition dans l'Arène (secondes)

-- Équité
Events.Kit = { "baton", "pistol" } -- armes d'Arène des mini-jeux de combat (les mêmes pour tous)
Events.soloMultiplier = 1.5 -- points d'une équipe d'un seul joueur face à au moins un duo
Events.soloLives = 2 -- vies d'un joueur seul face à au moins un duo (mini-jeux de survie)
Events.idleLimit = 120 -- secondes sans rien faire : le joueur n'est pas emmené dans l'Arène
Events.lateJoinMinimum = 20 -- un joueur qui revient peut rejoindre s'il reste au moins 20 s
Events.rushTime = 30 -- dernières secondes...
Events.rushMultiplier = 2 -- ... où les points comptent double
-- Défi solo (une seule équipe connectée)
Events.SoloReward = { minutes = 5, minimum = 1500 } -- si le score cible est atteint

-- Réglages propres à chaque événement
Events.GoldFlag = { pickupRadius = 6, dropCooldown = 2, pointsPerSecond = 1 }
Events.Crystals = { every = 1.2, maxActive = 24, bigChance = 0.12, bigValue = 3, pickupRadius = 5, spawnRadius = 66 }
Events.Zone = { radius = 11, moveEvery = 25, spawnRadius = 56, pointsPerSecond = 1 }
Events.Melee = { pointsPerKill = 1 }
-- Pluie de météores : une zone rouge prévient avant chaque impact ; être touché = éliminé.
Events.Meteors = {
	warnTime = 1.6, -- secondes entre la zone rouge et l'impact
	radius = 7, -- rayon de l'impact
	startEvery = 1.8, -- un météore toutes les 1,8 s au début...
	endEvery = 0.45, -- ... puis de plus en plus souvent
	aimedChance = 0.5, -- part des météores qui visent un joueur encore en jeu
	spawnRadius = 70,
}
-- Course au jet pack : des anneaux en hauteur sous le dôme ; en traverser un rapporte des points.
Events.Rings = {
	maxActive = 7,
	radius = 4, -- distance au centre de l'anneau pour le valider
	minHeight = 18, -- hauteur du centre des anneaux (au-dessus du sol de l'Arène)...
	maxHeight = 34,
	ceiling = 38, -- plafond du jet pack pendant la course (au lieu de Gear.Jetpack.maxHeight)
	goldChance = 0.15,
	goldValue = 3,
	spawnRadius = 62,
}
-- Livraison du Père Noël (saison de Noël) : cadeaux à rapporter dans la cheminée de son équipe
Events.Delivery = {
	every = 1.6, -- un cadeau lâché par le traîneau toutes les 1,6 s...
	maxActive = 10, -- ... tant qu'il y en a moins de 10 au sol
	goldChance = 0.15,
	goldValue = 3,
	pickupRadius = 5,
	deliverRadius = 7,
	spawnRadius = 52,
	dropDelay = 1.5, -- un cadeau lâché (porteur éliminé) se ramasse après ce délai
	chimneyDistance = 8, -- cheminées à cette distance du bord de l'Arène, du côté de chaque base
}

Events.List = {
	{
		id = "goldflag",
		name = "Drapeau d'or",
		icon = "🏴",
		description = "Garde le drapeau d'or. 1 point par seconde.",
		title = "Maîtres du drapeau",
		scoreUnit = "pts",
		weapons = Events.Kit,
	},
	{
		id = "melee",
		name = "Mêlée de l'Arène",
		icon = "⚔️",
		description = "1 point par adversaire éliminé.",
		title = "Gladiateurs",
		scoreUnit = "élim.",
		weapons = Events.Kit,
	},
	{
		id = "crystals",
		name = "Pluie de cristaux",
		icon = "💎",
		description = "Ramasse les cristaux. Les dorés valent 3.",
		title = "Chasseurs de cristaux",
		scoreUnit = "pts",
		weapons = Events.Kit,
		soloTarget = 40,
	},
	{
		id = "zone",
		name = "Zone mouvante",
		icon = "🎯",
		description = "Reste seul dans la zone. 1 point par seconde.",
		title = "Rois de la zone",
		scoreUnit = "pts",
		weapons = Events.Kit,
	},
	{
		id = "meteors",
		name = "Pluie de météores",
		icon = "☄️",
		description = "Évite les zones rouges. La dernière équipe debout gagne.",
		title = "Survivants",
		scoreUnit = "s",
		weapons = {},
		survival = true,
		soloTarget = 120,
	},
	{
		id = "rings",
		name = "Course au jet pack",
		icon = "🚀",
		description = "Vole dans les anneaux. Les dorés valent 3.",
		title = "As du jet pack",
		scoreUnit = "pts",
		weapons = {},
		jetpack = true,
		soloTarget = 25,
	},
	{
		id = "delivery",
		name = "Livraison du Père Noël",
		icon = "🎁",
		description = "Porte les cadeaux à ta cheminée. Les dorés valent 3.",
		title = "Livreurs du Père Noël",
		scoreUnit = "cadeaux",
		season = "noel2026",
		weapons = Events.Kit,
		soloTarget = 10,
	},
} :: { Event }

Events.ById = {} :: { [string]: Event }
for _, event in Events.List do
	Events.ById[event.id] = event
end

-- Heure (secondes) du prochain événement strictement après `now`.
function Events.nextStart(now: number): number
	return (math.floor(now / Events.interval) + 1) * Events.interval
end

-- L'événement peut-il avoir lieu ? (les événements de saison seulement pendant leur saison)
function Events.isAvailable(event: Event, season: string?): boolean
	return event.season == nil or event.season == season
end

-- Choisit le prochain événement (jamais le même que `lastId`). `roll` dans [0, 1[.
-- `season` : saison en cours (Season.Current.id) ou nil. `solo` : seulement ceux qui se jouent seul.
function Events.pick(lastId: string?, roll: number, season: string?, solo: boolean?): Event
	local choices = {}
	for _, event in Events.List do
		if event.id ~= lastId and Events.isAvailable(event, season) and (not solo or event.soloTarget ~= nil) then
			table.insert(choices, event)
		end
	end
	local index = math.clamp(math.floor(roll * #choices) + 1, 1, #choices)
	return choices[index]
end

-- Multiplicateur des points marqués. `teamSize` : joueurs de l'équipe dans l'Arène ;
-- `hasDuo` : au moins une équipe de deux joueurs s'affronte ; `remaining` : secondes avant la fin.
function Events.pointsMultiplier(event: Event, teamSize: number, hasDuo: boolean, remaining: number): number
	if event.survival then
		return 1
	end
	local multiplier = 1
	if hasDuo and teamSize == 1 then
		multiplier *= Events.soloMultiplier
	end
	if Events.isRush(event, remaining) then
		multiplier *= Events.rushMultiplier
	end
	return multiplier
end

-- Points doublés ? (les dernières secondes d'un mini-jeu à points)
function Events.isRush(event: Event, remaining: number): boolean
	return not event.survival and remaining <= Events.rushTime and remaining > 0
end

-- Vies d'un joueur dans un mini-jeu de survie.
function Events.livesFor(teamSize: number, hasDuo: boolean): number
	return if hasDuo and teamSize == 1 then Events.soloLives else 1
end

-- Délai entre deux météores, `progress` de 0 (début) à 1 (fin) : de plus en plus serré.
function Events.meteorInterval(progress: number): number
	local t = math.clamp(progress, 0, 1)
	return Events.Meteors.startEvery + (Events.Meteors.endEvery - Events.Meteors.startEvery) * t
end

-- Meilleur joueur : le plus de points personnels (égalité : le premier par ordre alphabétique).
function Events.mvp(points: { [string]: number }): (string?, number)
	local bestName: string? = nil
	local best = 0
	for name, value in points do
		if value > best or (value == best and value > 0 and bestName ~= nil and name < bestName) then
			bestName, best = name, value
		end
	end
	return bestName, best
end

-- Gagnants : les équipes au meilleur score (égalité = plusieurs gagnants). Aucun si personne n'a marqué.
function Events.winners(scores: { [any]: number }): { any }
	local best = 0
	for _, score in scores do
		best = math.max(best, score)
	end
	local list = {}
	if best <= 0 then
		return list
	end
	for team, score in scores do
		if score == best then
			table.insert(list, team)
		end
	end
	return list
end

-- Classement (du meilleur au moins bon) : { { team, score } }.
function Events.ranking(scores: { [any]: number }, idOf: (any) -> number): { { team: any, score: number } }
	local list = {}
	for team, score in scores do
		table.insert(list, { team = team, score = score })
	end
	table.sort(list, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		return idOf(a.team) < idOf(b.team)
	end)
	return list
end

-- Point d'apparition d'une équipe dans l'Arène : sur un cercle, du côté de sa base.
-- `angleDegrees` = direction de la base, `slot` = 1 ou 2 (membre du duo). Renvoie (x, z).
function Events.spawnPoint(angleDegrees: number, slot: number, arenaRadius: number): (number, number)
	local distance = arenaRadius - 16
	local angle = math.rad(angleDegrees + (slot - 1.5) * 8)
	return math.cos(angle) * distance, math.sin(angle) * distance
end

-- Résumé des scores pour la réplication : "plotId:score,plotId:score".
function Events.encodeScores(scores: { [number]: number }): string
	local parts = {}
	for id, score in scores do
		table.insert(parts, id .. ":" .. math.floor(score))
	end
	table.sort(parts)
	return table.concat(parts, ",")
end

function Events.decodeScores(text: any): { [number]: number }
	local scores = {}
	if type(text) ~= "string" then
		return scores
	end
	for id, score in string.gmatch(text, "(%d+):(%-?%d+)") do
		scores[tonumber(id) :: number] = tonumber(score) :: number
	end
	return scores
end

return Events
