--[[
	Base Spatiale Tycoon — point d'entrée du serveur.

	Ordre de démarrage :
	  1. RemoteEvents  2. décor et bases  3. services  4. joueurs
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net)
local Textures = require(ReplicatedStorage:WaitForChild("Shared").Textures)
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
local CombatService = require(Services.CombatService)
local DefenseService = require(Services.DefenseService)
local WeaponService = require(Services.WeaponService)
local RaidService = require(Services.RaidService)
local ArenaService = require(Services.ArenaService)
local ResearchService = require(Services.ResearchService)
local TravelService = require(Services.TravelService)
local ThemeService = require(Services.ThemeService)
local ElevatorService = require(Services.ElevatorService)
local ReportService = require(Services.ReportService)
local GearService = require(Services.GearService)
local TitleService = require(Services.TitleService)
local RewardService = require(Services.RewardService)
local EventService = require(Services.EventService)
local SeasonService = require(Services.SeasonService)
local PreviewModels = require(Services.PreviewModels)
local IntroStage = require(Services.IntroStage)
local TutorialService = require(Services.TutorialService)
local RateLimiter = require(Services.RateLimiter)

local notifyRemote = Net.get("Notify")
local function notify(player: Player, text: string, kind: string?)
	if player.Parent == Players then
		notifyRemote:FireClient(player, text, kind or "info")
	end
end

local slots = WorldBuilder.build()

local plots = PlotService.getPlots()
CombatService.init({ PlotService = PlotService, notify = notify })
DefenseService.init({ notify = notify })
WeaponService.init()
GearService.init()
PlotService.init(slots, { BaseService = BaseService, notify = notify })
BaseService.init(plots, { notify = notify })
ElevatorService.init(plots)
ProductionService.init({ addToVault = BaseService.addToVault })
MeteorService.init({ addCredits = BaseService.addCredits, effect = BaseService.effect })
PlayerService.init({ PlotService = PlotService })
MonetizationService.init({
	PlotService = PlotService,
	BaseService = BaseService,
	PlayerService = PlayerService,
	ResearchService = ResearchService,
	SeasonService = SeasonService,
	notify = notify,
})
LeaderboardService.init()
RaidService.init(plots, {
	BaseService = BaseService,
	PlotService = PlotService,
	PlayerService = PlayerService,
	notify = notify,
})
ArenaService.init(plots, { BaseService = BaseService, notify = notify, arena = WorldBuilder.arena })
TravelService.init({ PlotService = PlotService, notify = notify })
ThemeService.init({ PlotService = PlotService, notify = notify })
ReportService.init({ PlotService = PlotService, notify = notify })
ResearchService.init(plots, {
	BaseService = BaseService,
	WeaponService = WeaponService,
	PlotService = PlotService,
	notify = notify,
})
TitleService.init()
-- textures des surfaces (shared/Textures.luau), si des emplacements sont remplis
local texturesOk, texturesErr = pcall(Textures.apply, game:GetService("MaterialService"))
if not texturesOk then
	warn("[Textures] " .. tostring(texturesErr))
end
-- aperçus 3D des récompenses pour les menus (ReplicatedStorage.Previews)
local previewsOk, previewsErr = pcall(PreviewModels.publish)
if not previewsOk then
	warn("[PreviewModels] " .. tostring(previewsErr))
end
-- base filmée par la cinématique de lancement (ReplicatedStorage.IntroStage)
local stageOk, stageErr = pcall(IntroStage.publish)
if not stageOk then
	warn("[IntroStage] " .. tostring(stageErr))
end
RewardService.init({
	BaseService = BaseService,
	PlotService = PlotService,
	ResearchService = ResearchService,
	notify = notify,
})
EventService.init({
	BaseService = BaseService,
	PlotService = PlotService,
	ArenaService = ArenaService,
	RaidService = RaidService,
	PlayerService = PlayerService,
	TravelService = TravelService,
	TitleService = TitleService,
	notify = notify,
	arena = WorldBuilder.arena,
})
SeasonService.init({
	PlotService = PlotService,
	BaseService = BaseService,
	ResearchService = ResearchService,
	GearService = GearService,
	PlayerService = PlayerService,
	ThemeService = ThemeService,
	TitleService = TitleService,
	notify = notify,
})
-- tutoriel des nouveaux joueurs (après EventService : sa règle de réapparition passe avant)
TutorialService.init({
	PlotService = PlotService,
	RewardService = RewardService,
	ResearchService = ResearchService,
	PlayerService = PlayerService,
	TravelService = TravelService,
	notify = notify,
})
-- titres : champions de l'Arène, puis titre de saison porté, puis titres de parrainage
TitleService.addProvider(SeasonService.titleOf)
TitleService.addProvider(RewardService.titleOf)

local function onPlayerAdded(player: Player)
	PlayerService.hookCharacter(player)
	CombatService.hookCharacter(player)
	TitleService.hookCharacter(player)
	local profile = DataService.loadPlayer(player)
	if not profile then
		return
	end
	PlayerService.setupPlayer(player, profile)
	MonetizationService.loadPasses(player)
	RewardService.setupPlayer(player, profile)
	SeasonService.setupPlayer(player, profile)
	if not TutorialService.setupPlayer(player, profile) then
		notify(player, "Prends une base libre (cercle vert) pour commencer.", "info")
	end
end

local function onPlayerRemoving(player: Player)
	task.spawn(LeaderboardService.submitValue, player.UserId, LeaderboardService.scoreOf(player))
	RaidService.clear(player)
	PlotService.onPlayerRemoving(player)
	CombatService.clear(player)
	WeaponService.clear(player)
	DataService.releasePlayer(player)
	RateLimiter.clear(player)
	TravelService.clear(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

print("[BaseSpatiale] Serveur prêt : " .. #slots .. " bases.")
