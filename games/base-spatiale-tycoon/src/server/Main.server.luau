--[[
	Base Spatiale Tycoon — point d'entrée du serveur.

	Ordre de démarrage :
	  1. RemoteEvents  2. décor et bases  3. services  4. joueurs
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net)
Net.setup()

local Services = script.Parent:WaitForChild("Services")
local WorldBuilder = require(Services.WorldBuilder)
local DataService = require(Services.DataService)
local PlotService = require(Services.PlotService)
local BaseService = require(Services.BaseService)
local ProductionService = require(Services.ProductionService)
local MeteorService = require(Services.MeteorService)
local PlayerService = require(Services.PlayerService)
local MonetizationService = require(Services.MonetizationService)
local LeaderboardService = require(Services.LeaderboardService)
local RateLimiter = require(Services.RateLimiter)

local notifyRemote = Net.get("Notify")
local function notify(player: Player, text: string, kind: string?)
	if player.Parent == Players then
		notifyRemote:FireClient(player, text, kind or "info")
	end
end

local slots = WorldBuilder.build()

PlotService.init(slots, { BaseService = BaseService, notify = notify })
BaseService.init(PlotService.getPlots(), { notify = notify })
ProductionService.init({ addCredits = BaseService.addCredits })
MeteorService.init({ addCredits = BaseService.addCredits, effect = BaseService.effect })
PlayerService.init({ PlotService = PlotService })
MonetizationService.init({
	PlotService = PlotService,
	BaseService = BaseService,
	PlayerService = PlayerService,
	notify = notify,
})
LeaderboardService.init()

local function onPlayerAdded(player: Player)
	PlayerService.hookCharacter(player)
	local profile = DataService.loadPlayer(player)
	if not profile then
		return
	end
	PlayerService.setupPlayer(player, profile)
	MonetizationService.loadPasses(player)
	notify(player, "Bienvenue ! Choisis une base libre (cercle vert) pour commencer.", "info")
end

local function onPlayerRemoving(player: Player)
	task.spawn(LeaderboardService.submitValue, player.UserId, LeaderboardService.scoreOf(player))
	PlotService.onPlayerRemoving(player)
	DataService.releasePlayer(player)
	RateLimiter.clear(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

print("[BaseSpatiale] Serveur prêt : " .. #slots .. " bases.")
