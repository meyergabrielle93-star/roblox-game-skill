--[[
	Config — réglages généraux du jeu (équilibrage, monde, temps).

	Ce module ne contient que des nombres, des chaînes et des tables simples :
	il est partagé entre le serveur et le client, et testable hors de Roblox.
	Pour changer le rythme du jeu, c'est ici (et dans Items.luau) qu'il faut regarder.
]]

local Config = {}

-- Monde ---------------------------------------------------------------------

Config.PlotCount = 5 -- nombre de bases par serveur
Config.TeamSize = 2 -- solo ou duo
Config.RingRadius = 200 -- distance hub -> centre d'une base (studs)
Config.HubRadius = 45
Config.GroundRadius = 340
Config.PlotSize = { x = 140, z = 160 } -- taille d'une base (studs)

Config.Gravity = 100 -- 196.2 = gravité normale de Roblox ; plus bas = sauts "lunaires"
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

-- Classement ----------------------------------------------------------------

Config.LeaderboardRefresh = 120 -- secondes
Config.LeaderboardSize = 10

-- Sauvegarde ----------------------------------------------------------------
-- Changer ces noms = repartir de zéro pour tout le monde. À ne modifier qu'en connaissance de cause.

Config.DataStores = {
	player = "BaseSpatiale_Players_v1",
	duo = "BaseSpatiale_Duos_v1",
	leaderboard = "BaseSpatiale_TopEarners_v1",
}

Config.InviteTimeout = 30 -- secondes pour accepter une invitation

return Config
