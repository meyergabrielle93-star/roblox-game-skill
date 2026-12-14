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

	Les événements tournent dans un ordre aléatoire (jamais deux fois le même d'affilée).
	Il faut au moins 2 équipes connectées (1 dans Roblox Studio, pour tester).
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
}

Events.interval = 30 * 60 -- un événement toutes les 30 minutes
Events.warning = 60 -- annonce avant le début (secondes)
Events.duration = 180 -- durée d'un événement
Events.resultsTime = 8 -- résultats affichés avant le retour dans les bases
Events.minTeams = 2 -- équipes connectées nécessaires (1 dans Studio)
Events.championBonus = 1.25 -- +25 % de revenus pour l'équipe gagnante, jusqu'au prochain événement
Events.winnerMinutes = 10 -- crédits des gagnants : 10 min de revenus...
Events.winnerMinimum = 3000 -- ... au moins
Events.participationMinutes = 3 -- crédits de tous les participants
Events.participationMinimum = 800
Events.startShield = 4 -- bouclier au début et à chaque réapparition dans l'Arène (secondes)

-- Réglages propres à chaque événement
Events.GoldFlag = { pickupRadius = 6, dropCooldown = 2, pointsPerSecond = 1 }
Events.Crystals = { every = 1.2, maxActive = 24, bigChance = 0.12, bigValue = 3, pickupRadius = 5, spawnRadius = 66 }
Events.Zone = { radius = 11, moveEvery = 25, spawnRadius = 56, pointsPerSecond = 1 }
Events.Melee = { pointsPerKill = 1 }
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
		description = "Un drapeau d'or apparaît au centre. Attrape-le et garde-le : chaque seconde où ton équipe le porte rapporte 1 point. Élimine le porteur pour le lui voler !",
		title = "🏴 Maîtres du Drapeau d'or",
		scoreUnit = "pts",
	},
	{
		id = "melee",
		name = "Mêlée de l'Arène",
		icon = "⚔️",
		description = "Toutes les équipes s'affrontent dans l'Arène : chaque élimination d'un adversaire rapporte 1 point.",
		title = "⚔️ Gladiateurs de l'Arène",
		scoreUnit = "élim.",
	},
	{
		id = "crystals",
		name = "Pluie de cristaux",
		icon = "💎",
		description = "Des cristaux tombent du ciel dans l'Arène : ramasse-en le plus possible. Les gros cristaux dorés valent 3 points.",
		title = "💎 Chasseurs de cristaux",
		scoreUnit = "pts",
	},
	{
		id = "zone",
		name = "Zone mouvante",
		icon = "🎯",
		description = "Une zone d'énergie se déplace dans l'Arène toutes les 25 s : chaque seconde où ton équipe y est SEULE rapporte 1 point.",
		title = "🎯 Rois de la zone",
		scoreUnit = "pts",
	},
	{
		id = "delivery",
		name = "Livraison du Père Noël",
		icon = "🎁",
		description = "Le traîneau du Père Noël lâche des cadeaux dans l'Arène : ramasses-en un et rapporte-le dans la cheminée de ton équipe (1 point, 3 pour un cadeau doré). Élimine un porteur pour lui voler son cadeau !",
		title = "🎅 Livreurs du Père Noël",
		scoreUnit = "cadeaux",
		season = "noel2026",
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
-- `season` : saison en cours (Season.Current.id) ou nil.
function Events.pick(lastId: string?, roll: number, season: string?): Event
	local choices = {}
	for _, event in Events.List do
		if event.id ~= lastId and Events.isAvailable(event, season) then
			table.insert(choices, event)
		end
	end
	local index = math.clamp(math.floor(roll * #choices) + 1, 1, #choices)
	return choices[index]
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
