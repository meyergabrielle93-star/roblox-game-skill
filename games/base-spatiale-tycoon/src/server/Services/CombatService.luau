--[[
	CombatService — les règles du combat entre équipes.

	  - Seuls les joueurs qui ont une base (solo ou duo) peuvent attaquer et être attaqués.
	  - On ne blesse jamais un membre de sa propre équipe.
	  - La station d'apparition est une zone sûre.
	  - Bouclier de quelques secondes à chaque réapparition.
	  - Une élimination est attribuée au dernier joueur (ou à la tour) qui a touché la victime.

	Toutes les armes et défenses passent par CombatService.damage : c'est le seul endroit
	où des dégâts sont infligés aux joueurs.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)

local DataService = require(script.Parent.DataService)

local CombatService = {}

export type Source = {
	player: Player?, -- tireur (nil pour une défense)
	plot: any?, -- équipe responsable des dégâts
	label: string, -- "Pistolet laser", "Tour de contrôle Alpha"...
}

local PlotService
local notify: (player: Player, text: string, kind: string?) -> ()
local onDeathCallbacks: { (victim: Player) -> () } = {}
local lastHit: { [Player]: { source: Source, time: number } } = {}

local hubCenter: Vector3
local shopCenter: Vector3
do
	local x, z = Config.hubCenter()
	hubCenter = Vector3.new(x, 0, z)
	local sx, sz = Config.shopCenter()
	shopCenter = Vector3.new(sx, 0, sz)
end

-- La station et la boutique de scientifiques sont des zones sûres.
function CombatService.isInSafeZone(position: Vector3): boolean
	local flat = Vector3.new(position.X, 0, position.Z)
	return (flat - hubCenter).Magnitude <= Config.HubRadius + 2 or (flat - shopCenter).Magnitude <= Config.Shop.radius + 2
end

-- L'équipe (base) d'un joueur, ou nil s'il n'en a pas.
function CombatService.teamOf(player: Player): any?
	local plot = PlotService.getPlot(player)
	if plot and plot.status == "active" then
		return plot
	end
	return nil
end

-- Secondes écoulées depuis le dernier coup reçu (math.huge si aucun récent).
function CombatService.lastHitAge(player: Player): number
	local hit = lastHit[player]
	return if hit then os.clock() - hit.time else math.huge
end

function CombatService.rootOf(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil
	end
	return root, humanoid
end

-- Un joueur peut-il être pris pour cible par l'équipe `attackerPlot` ?
function CombatService.isTarget(victim: Player, attackerPlot: any): boolean
	local victimPlot = CombatService.teamOf(victim)
	if not victimPlot or not attackerPlot or victimPlot == attackerPlot then
		return false
	end
	local root, _ = CombatService.rootOf(victim)
	if not root then
		return false
	end
	if CombatService.isInSafeZone(root.Position) then
		return false
	end
	local character = victim.Character :: Model
	if character:FindFirstChildOfClass("ForceField") then
		return false
	end
	return true
end

-- Inflige des dégâts à un joueur si les règles le permettent. Renvoie true si le coup a porté.
function CombatService.damage(victim: Player, amount: number, source: Source): boolean
	if amount <= 0 or amount ~= amount then
		return false
	end
	local attackerPlot = source.plot
	if source.player then
		attackerPlot = CombatService.teamOf(source.player)
		if not attackerPlot then
			return false
		end
		local attackerRoot = CombatService.rootOf(source.player)
		if not attackerRoot or CombatService.isInSafeZone(attackerRoot.Position) then
			return false
		end
	end
	if not CombatService.isTarget(victim, attackerPlot) then
		return false
	end
	local _, humanoid = CombatService.rootOf(victim)
	if not humanoid then
		return false
	end
	lastHit[victim] = { source = source, time = os.clock() }
	humanoid:TakeDamage(amount)
	return true
end

-- Appelé quand un joueur meurt (pour rendre un butin, etc.)
function CombatService.onDeath(callback: (victim: Player) -> ())
	table.insert(onDeathCallbacks, callback)
end

local function setLeaderstat(player: Player, name: string, value: number)
	local leaderstats = player:FindFirstChild("leaderstats")
	local stat = leaderstats and leaderstats:FindFirstChild(name)
	if stat and stat:IsA("NumberValue") then
		stat.Value = value
	end
end

local function handleDeath(victim: Player)
	local hit = lastHit[victim]
	lastHit[victim] = nil

	local victimProfile = DataService.getProfile(victim)
	if victimProfile then
		victimProfile.Data.stats.deaths += 1
	end

	if hit and os.clock() - hit.time <= Config.Combat.killCreditTime then
		local killer = hit.source.player
		if killer and killer.Parent == Players then
			local profile = DataService.getProfile(killer)
			if profile then
				profile.Data.stats.kills += 1
				setLeaderstat(killer, "Éliminations", profile.Data.stats.kills)
			end
			notify(killer, "💥 Tu as éliminé " .. victim.DisplayName .. " !", "success")
			notify(victim, killer.DisplayName .. " t'a éliminé (" .. hit.source.label .. ").", "error")
		elseif hit.source.plot then
			local teamName = hit.source.plot.slot.model:GetAttribute("TeamName") or "une équipe"
			notify(victim, "Abattu par la défense de " .. tostring(teamName) .. " (" .. hit.source.label .. ").", "error")
		end
	end

	for _, callback in onDeathCallbacks do
		task.spawn(callback, victim)
	end
end

local function onCharacterAdded(player: Player, character: Model)
	-- bouclier de réapparition
	local shield = Instance.new("ForceField")
	shield.Visible = true
	shield.Parent = character
	Debris:AddItem(shield, Config.Combat.respawnShield)

	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid and humanoid:IsA("Humanoid") then
		humanoid.Died:Once(function()
			handleDeath(player)
		end)
	end
end

function CombatService.hookCharacter(player: Player)
	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end
end

function CombatService.clear(player: Player)
	lastHit[player] = nil
end

function CombatService.init(deps: { PlotService: any, notify: any })
	PlotService = deps.PlotService
	notify = deps.notify
end

return CombatService
