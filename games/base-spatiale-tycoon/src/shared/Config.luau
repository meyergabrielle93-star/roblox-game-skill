--[[
	Config — réglages généraux du jeu (équilibrage, monde, temps).

	Ce module ne contient que des nombres, des chaînes et des tables simples :
	il est partagé entre le serveur et le client, et testable hors de Roblox.
	Pour changer le rythme du jeu, c'est ici (et dans Items.luau) qu'il faut regarder.
]]

local Config = {}

-- Monde ---------------------------------------------------------------------

-- Carte : l'Arène est au centre (0, 0). Les 5 bases sont sur un arc de cercle tourné vers elle,
-- la station d'apparition (zone sûre) est dans l'ouverture de l'arc.
-- Liste des joueurs de Roblox (en haut à droite) : masquée, car l'encart des crédits occupe ce coin.
-- Mets true pour la réafficher (elle passera alors par-dessus l'encart sur ordinateur).
Config.ShowPlayerList = false

Config.PlotCount = 5 -- nombre de bases par serveur
Config.TeamSize = 2 -- solo ou duo
Config.RingRadius = 240 -- distance Arène -> centre d'une base (studs)
Config.ArcStepDegrees = 60 -- écart entre deux bases sur l'arc
Config.HubAngleDegrees = 270 -- direction de la station d'apparition (au milieu de l'ouverture)
Config.HubDistance = 210 -- distance Arène -> station
Config.HubRadius = 45
Config.GroundRadius = 385
Config.PlotSize = { x = 140, z = 160 } -- taille d'une base (studs)
Config.WallHeight = 26 -- murs d'énergie autour des bases (plus haut qu'un saut avec bottes)
-- Boutique de scientifiques : au milieu du cercle des bases, sur l'allée station -> Arène.
-- C'est une zone sûre, comme la station.
Config.Shop = {
	distance = 125, -- distance Arène -> centre de la boutique
	radius = 22,
	reach = 8, -- distance (au-delà du bord) jusqu'à laquelle on peut encore acheter
}

-- Angle (degrés) du centre de la base n° index autour de l'Arène.
function Config.plotAngle(index: number): number
	return Config.HubAngleDegrees + index * Config.ArcStepDegrees
end

-- Position (x, z) du centre de la base n° index.
function Config.plotCenter(index: number): (number, number)
	local angle = math.rad(Config.plotAngle(index))
	return math.cos(angle) * Config.RingRadius, math.sin(angle) * Config.RingRadius
end

-- Position (x, z) du centre de la station d'apparition.
function Config.hubCenter(): (number, number)
	local angle = math.rad(Config.HubAngleDegrees)
	return math.cos(angle) * Config.HubDistance, math.sin(angle) * Config.HubDistance
end

-- Position (x, z) du centre de la boutique de scientifiques.
function Config.shopCenter(): (number, number)
	local angle = math.rad(Config.HubAngleDegrees)
	return math.cos(angle) * Config.Shop.distance, math.sin(angle) * Config.Shop.distance
end

Config.Gravity = 100 -- 196.2 = gravité normale de Roblox ; plus bas = sauts "lunaires"

-- Lumière : heure utilisée si le cycle jour/nuit est coupé (DayNight.Enabled = false dans
-- shared/DayNight.luau). 0 = minuit, 12 = midi, 18.3 = crépuscule.
Config.Lighting = {
	clockTime = 18.3,
}
Config.WalkSpeed = 18
Config.JumpHeight = 10

-- Économie ------------------------------------------------------------------

Config.StartingCredits = 0
Config.DuoBonus = 1.2 -- +20 % de revenus quand l'équipe est au complet (2 joueurs)
Config.RebirthBonus = 0.5 -- +50 % de revenus par saut hyperespace
Config.RebirthCostScale = 1.25 -- les prix augmentent de 25 % à chaque saut (chaque partie reste un défi)
Config.BoostMultiplier = 2 -- produit Robux "Surcharge"
Config.BoostDuration = 15 * 60 -- secondes

-- Production ----------------------------------------------------------------

Config.BeltSpeed = 10 -- studs/s
Config.DropLifetime = 25 -- secondes avant qu'un cristal non collecté disparaisse
Config.MaxDropsPerPlot = 60
Config.ProductionTick = 0.1 -- fréquence de la boucle de production (s)

-- Météorites ----------------------------------------------------------------

Config.Meteor = {
	minInterval = 25,
	maxInterval = 45,
	maxPerPlot = 2,
	lifetime = 40,
	incomeSeconds = 10, -- une météorite vaut ~10 s de revenus
	minValue = 25,
}

-- Coffre et pillage ---------------------------------------------------------
-- Les revenus automatiques (foreuses, bâtiments) vont dans le coffre de la base.
-- On le vide pour dépenser l'argent ; les ennemis peuvent le piller.

Config.Vault = {
	capacitySeconds = 600, -- le coffre contient au plus 10 min de revenus...
	minCapacity = 1000, -- ...et au moins 1 000 CR
	raidPercent = 0.35, -- part du coffre volée par un pillage
	raidMinimum = 200, -- en dessous, rien à piller
	raidHold = 3, -- secondes à maintenir pour piller
	raidCooldown = 120, -- coffre verrouillé après un pillage (s)
	protectedUntilOwned = 5, -- coffre impillable tant que la base a moins de 5 constructions
	lootSpeedFactor = 0.8, -- un pilleur chargé est ralenti
}

-- Combat --------------------------------------------------------------------

Config.Combat = {
	respawnShield = 4, -- bouclier (ForceField) après réapparition (s)
	killCreditTime = 10, -- une élimination compte pour le dernier tireur des 10 dernières secondes
	towerRespawn = 45, -- une tour détruite se répare au bout de 45 s
	defenseTick = 0.2, -- fréquence de la boucle des défenses (s)
	-- Les joueurs sans base ne peuvent ni attaquer ni être attaqués.
	-- La station d'apparition est une zone sûre.
}

-- Vengeance (produit Robux, voir Monetization.luau) ---------------------------------------

Config.Revenge = {
	window = 120, -- secondes après sa mort pour acheter la vengeance
	pendingTime = 90, -- si la cible est morte ou protégée, la foudre l'attend jusqu'à 90 s
}

-- Téléportation (boutons « Ma base » et « Boutique ») ---------------------------------

Config.Travel = {
	cooldown = 15, -- secondes entre deux téléportations
	combatLock = 5, -- pas de téléportation dans les 5 s qui suivent un coup reçu
	-- et jamais avec un butin sur soi (il faut le ramener à pied)
}

-- Arène et drapeau -----------------------------------------------------------

Config.Arena = {
	radius = 80,
	captureRadius = 12, -- se tenir à cette distance du drapeau pour le capturer
	captureTime = 12, -- secondes pour capturer (seul)
	duoCaptureTime = 8, -- secondes si les 2 membres de l'équipe sont dans la zone
	bonus = 1.15, -- +15 % de revenus pour l'équipe qui tient le drapeau
}

-- Classement ----------------------------------------------------------------

Config.LeaderboardRefresh = 120 -- secondes
Config.LeaderboardSize = 10

-- Sauvegarde ----------------------------------------------------------------
-- Changer ces noms = repartir de zéro pour tout le monde. À ne modifier qu'en connaissance de cause.

Config.DataStores = {
	player = "BaseSpatiale_Players_v1",
	duo = "BaseSpatiale_Duos_v1",
	leaderboard = "BaseSpatiale_TopEarners_v1",
	reports = "BaseSpatiale_Reports_v1", -- rapports de bugs et suggestions des joueurs
	referrals = "BaseSpatiale_Referrals_v1", -- invitations d'amis en attente (parrain absent du serveur)
	seasonGifts = "BaseSpatiale_SeasonGifts_v1", -- passes de saison offerts à un joueur absent du serveur
}

-- Comptes qui peuvent lire les rapports de bugs en jeu (menu 📝 Signaler), en plus du créateur du jeu
-- (ou du propriétaire du groupe, si le jeu appartient à un groupe). Exemple : { 12345678 }.
Config.AdminUserIds = {} :: { number }

Config.InviteTimeout = 30 -- secondes pour accepter une invitation

return Config
