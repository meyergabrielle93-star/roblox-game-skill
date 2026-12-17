--[[
	PlayerService — personnage (vitesse, saut, groupe de collision), leaderstats,
	réglages du joueur et réapparition dans sa base.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local CosmeticService = require(script.Parent.CosmeticService)
local DataService = require(script.Parent.DataService)
local ProductionService = require(script.Parent.ProductionService)
local RateLimiter = require(script.Parent.RateLimiter)

local PlayerService = {}

-- Règle externe (EventService) : où faire réapparaître un joueur (nil : dans sa base).
PlayerService.spawnOverride = nil :: ((player: Player) -> CFrame?)?
-- Déplacements identiques pour tous (mini-jeux de l'Arène : pas de bottes lunaires). Voir EventService.
PlayerService.equalMovement = nil :: ((player: Player) -> boolean)?

local PlotService
local SETTINGS = { music = true, sfx = true, guide = true, trail = true }

-- Traînée cosmique (pack de départ) : voir CosmeticService.
PlayerService.applyCosmetics = CosmeticService.apply

function PlayerService.applyMovement(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	local equal = PlayerService.equalMovement ~= nil and PlayerService.equalMovement(player)
	local boots = player:GetAttribute("Pass_MoonBoots") == true and not equal
	humanoid.UseJumpPower = false
	local loot = player:GetAttribute("Loot")
	local science = player:GetAttribute("LootResearch")
	local carrying = (typeof(loot) == "number" and loot > 0) or (typeof(science) == "number" and science > 0)
	local slow = if carrying then Config.Vault.lootSpeedFactor else 1
	humanoid.WalkSpeed = (if boots then Config.WalkSpeed * 1.5 else Config.WalkSpeed) * slow
	humanoid.JumpHeight = if boots then Config.JumpHeight * 2.2 else Config.JumpHeight
end

local function setCollisionGroup(instance: Instance)
	if instance:IsA("BasePart") then
		instance.CollisionGroup = ProductionService.CharacterGroup
	end
end

local function onCharacterAdded(player: Player, character: Model)
	for _, descendant in character:GetDescendants() do
		setCollisionGroup(descendant)
	end
	character.DescendantAdded:Connect(setCollisionGroup)

	character:WaitForChild("Humanoid", 10)
	PlayerService.applyMovement(player)
	character:WaitForChild("HumanoidRootPart", 10)
	PlayerService.applyCosmetics(player)

	local override = PlayerService.spawnOverride and PlayerService.spawnOverride(player)
	if override then
		task.defer(function()
			if character.Parent then
				character:PivotTo(override)
			end
		end)
		return
	end
	local plot = PlotService.getPlot(player)
	if plot then
		task.defer(function()
			if character.Parent then
				PlotService.teleportToPlot(player, plot)
			end
		end)
	end
end

function PlayerService.setupPlayer(player: Player, profile: any)
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local credits = Instance.new("NumberValue")
	credits.Name = "Crédits"
	credits.Parent = leaderstats
	local rebirths = Instance.new("NumberValue")
	rebirths.Name = "Sauts"
	rebirths.Parent = leaderstats
	local kills = Instance.new("NumberValue")
	kills.Name = "Éliminations"
	kills.Value = profile.Data.stats.kills or 0
	kills.Parent = leaderstats
	leaderstats.Parent = player

	for key in SETTINGS do
		player:SetAttribute("Setting_" .. key, profile.Data.settings[key] ~= false)
	end
	player:SetAttribute("Cosmetic_Trail", profile.Data.cosmetics.trail == true)
	player:SetAttribute("StarterPackBought", profile.Data.starterPackBought == true)
	PlayerService.applyCosmetics(player)
	player:SetAttribute("PlotId", 0)
	player:SetAttribute("Loot", 0)
	player:SetAttribute("LootResearch", 0)
	player:SetAttribute("Loaded", true)
end

function PlayerService.init(deps: { PlotService: any })
	PlotService = deps.PlotService

	Net.get("SetSetting").OnServerEvent:Connect(function(player, key, value)
		if not RateLimiter.allow(player, "SetSetting", 0.25) then
			return
		end
		if typeof(key) ~= "string" or SETTINGS[key] == nil or typeof(value) ~= "boolean" then
			return
		end
		local profile = DataService.getProfile(player)
		if profile then
			profile.Data.settings[key] = value
			player:SetAttribute("Setting_" .. key, value)
			if key == "trail" then
				PlayerService.applyCosmetics(player)
			end
		end
	end)
end

-- À appeler dès l'arrivée du joueur (avant le chargement de sa sauvegarde).
function PlayerService.hookCharacter(player: Player)
	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end
end

return PlayerService
