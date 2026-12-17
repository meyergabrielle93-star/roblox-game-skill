--[[
	GearService — armures et jet pack portés par les joueurs (voir shared/Gear.luau).

	  - Chaque membre d'une équipe porte la meilleure armure débloquée par la recherche de sa base :
	    plastron et épaulières soudés au personnage, points de vie en plus (MaxHealth).
	    La réduction des dégâts est appliquée par CombatService.damage (Gear.reduce).
	  - Le jet pack (Propulsion ionique) est accroché dans le dos. Le vol lui-même est géré par le
	    client (contrôleur Jetpack : le personnage appartient physiquement à son joueur) ; le client
	    prévient le serveur quand il allume ou coupe les réacteurs (JetpackThrust) pour que tout le
	    monde voie les flammes. Le serveur refuse les flammes sans jet pack ou avec un butin.
	  - Pendant un mini-jeu de l'Arène, l'équipement imposé (CombatService.loadoutOf) remplace celui
	    de la base : pas d'armure, jet pack seulement si le mini-jeu en donne un à tout le monde.
	Attributs joueur répliqués : ArmorId (string, "" sans armure), Jetpack (bool).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Gear = require(Shared.Gear)
local Net = require(Shared.Net)

local CombatService = require(script.Parent.CombatService)
local RateLimiter = require(script.Parent.RateLimiter)
local GearModels = require(script.Parent.GearModels)

local GearService = {}

local BASE_HEALTH = 100

-- Avancées terminées de l'équipe du joueur (nil sans base).
local function techsOf(player: Player): { [string]: boolean }?
	local plot = CombatService.teamOf(player)
	return if plot and plot.base then plot.base.research.done else nil
end

-- Armure et jet pack du joueur : ceux de sa base, ou l'équipement imposé d'un mini-jeu.
local function gearOf(player: Player): (Gear.Armor?, boolean)
	local loadout = CombatService.loadoutOf(player)
	local techs = techsOf(player)
	if loadout then
		return if loadout.armor then Gear.armorFor(techs) else nil, loadout.jetpack
	end
	return Gear.armorFor(techs), Gear.hasJetpack(techs)
end

function GearService.armorOf(player: Player): Gear.Armor?
	return (gearOf(player))
end

-- Allume ou coupe les flammes du jet pack d'un joueur.
function GearService.setThrust(player: Player, on: boolean)
	local character = player.Character
	local jetpack = character and character:FindFirstChild("Jetpack")
	if not jetpack then
		return
	end
	local _, hasJetpack = gearOf(player)
	if on and (not hasJetpack or (player:GetAttribute("Loot") or 0) > 0 or (player:GetAttribute("LootResearch") or 0) > 0) then
		on = false
	end
	for _, descendant in jetpack:GetDescendants() do
		if descendant:IsA("ParticleEmitter") then
			descendant.Enabled = on
		end
	end
end

-- Équipe le joueur selon la recherche de sa base (appelé avec la synchronisation des armes).
function GearService.syncPlayer(player: Player)
	local armor, jetpack = gearOf(player)
	player:SetAttribute("ArmorId", if armor then armor.id else "")
	player:SetAttribute("Jetpack", jetpack)

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or humanoid.Health <= 0 then
		return
	end
	-- skins de saison portés (purement visuels)
	local armorSkin = player:GetAttribute("Equip_armorSkin")
	armorSkin = if typeof(armorSkin) == "string" then armorSkin else ""
	local jetpackSkin = player:GetAttribute("Equip_jetpackSkin")
	jetpackSkin = if typeof(jetpackSkin) == "string" then jetpackSkin else ""
	-- armure : modèle et points de vie
	local current = character:FindFirstChild("Armor")
	local currentId = current and current:GetAttribute("ArmorId")
	if currentId ~= (if armor then armor.id else nil) or (current and current:GetAttribute("Skin") ~= armorSkin) then
		if current then
			current:Destroy()
		end
		if armor then
			GearModels.armor(character, armor, armorSkin)
		end
	end
	local maxHealth = BASE_HEALTH + (if armor then armor.health else 0)
	if humanoid.MaxHealth ~= maxHealth then
		local ratio = humanoid.Health / math.max(1, humanoid.MaxHealth)
		humanoid.MaxHealth = maxHealth
		humanoid.Health = math.clamp(ratio * maxHealth, 1, maxHealth)
	end
	-- jet pack
	local pack = character:FindFirstChild("Jetpack")
	if pack and (not jetpack or pack:GetAttribute("Skin") ~= jetpackSkin) then
		pack:Destroy()
		pack = nil
	end
	if jetpack and not pack then
		GearModels.jetpack(character, jetpackSkin)
	end
end

function GearService.init()
	Net.get("JetpackThrust").OnServerEvent:Connect(function(player, on)
		if type(on) ~= "boolean" or not RateLimiter.allow(player, "JetpackThrust", 0.1) then
			return
		end
		GearService.setThrust(player, on)
	end)
	-- un butin ramassé coupe les réacteurs
	local function watch(player: Player)
		player:GetAttributeChangedSignal("Loot"):Connect(function()
			if (player:GetAttribute("Loot") or 0) > 0 then
				GearService.setThrust(player, false)
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

return GearService
