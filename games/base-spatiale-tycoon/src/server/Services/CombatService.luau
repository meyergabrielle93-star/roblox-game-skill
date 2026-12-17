--[[
	CombatService — les règles du combat entre équipes.

	  - Seuls les joueurs qui ont une base (solo ou duo) peuvent attaquer et être attaqués.
	  - On ne blesse jamais un membre de sa propre équipe.
	  - La station d'apparition est une zone sûre.
	  - Bouclier de quelques secondes à chaque réapparition.
	  - Une élimination est attribuée au dernier joueur (ou à la tour) qui a touché la victime.

	Toutes les armes et défenses passent par CombatService.damage : c'est le seul endroit
	où des dégâts sont infligés aux joueurs.

	Mini-jeux de l'Arène (EventService) :
	  - `CombatService.loadoutOverride` impose un équipement (le même pour tous) à la place de celui
	    de la base : armes, sans armure, jet pack ou non (lu par WeaponService et GearService) ;
	  - la Vengeance d'un joueur peut être mise en pause (setRevengePaused) : pas d'achat, pas de
	    foudre sur lui, son délai ne s'écoule pas, et ses éliminations n'ouvrent pas de vengeance.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Gear = require(Shared.Gear)
local Net = require(Shared.Net)

local DataService = require(script.Parent.DataService)

local CombatService = {}

-- Équipement imposé pendant un mini-jeu de l'Arène (nil : celui de la base).
export type Loadout = { weapons: { [string]: boolean }, armor: boolean, jetpack: boolean }
CombatService.loadoutOverride = nil :: ((player: Player) -> Loadout?)?

function CombatService.loadoutOf(player: Player): Loadout?
	local override = CombatService.loadoutOverride
	return if override then override(player) else nil
end

export type Source = {
	player: Player?, -- tireur (nil pour une défense)
	plot: any?, -- équipe responsable des dégâts
	label: string, -- "Pistolet laser", "Tour de contrôle Alpha"...
	revenge: boolean?, -- foudre de la Vengeance (pas une élimination)
}

-- Raison d'un échec de vengeance : "none" (plus de cible), "left" (cible partie), "timeout".
export type RevengeFail = (reason: string, targetName: string?) -> ()

local PlotService
local notify: (player: Player, text: string, kind: string?) -> ()
local onDeathCallbacks: { (victim: Player) -> () } = {}
local lastHit: { [Player]: { source: Source, time: number } } = {}
-- victime -> joueur qui l'a éliminée (vengeance possible jusqu'à `expires`, os.clock)
local lastKiller: { [Player]: { killer: Player, expires: number, remaining: number? } } = {}
-- acheteur -> vengeance payée, en attente du retour en jeu de la cible
local pendingRevenge: { [Player]: { target: Player, deadline: number, onFail: RevengeFail } } = {}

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
	-- l'armure de la victime (recherche de sa base) réduit les dégâts, sauf équipement imposé
	local loadout = CombatService.loadoutOf(victim)
	if not loadout or loadout.armor then
		local victimPlot = CombatService.teamOf(victim)
		amount = Gear.reduce(amount, Gear.armorFor(if victimPlot and victimPlot.base then victimPlot.base.research.done else nil))
	end
	lastHit[victim] = { source = source, time = os.clock() }
	humanoid:TakeDamage(amount)
	return true
end

-- Vengeance ---------------------------------------------------------------------------------------

local function clearRevenge(victim: Player)
	lastKiller[victim] = nil
	victim:SetAttribute("RevengeTarget", nil)
	victim:SetAttribute("RevengeUntil", nil)
end

local function revengePaused(player: Player): boolean
	return player:GetAttribute("RevengePaused") == true
end

-- Met en pause (mini-jeu de l'Arène) ou relance la Vengeance d'un joueur : le délai restant est gardé.
function CombatService.setRevengePaused(player: Player, paused: boolean)
	local record = lastKiller[player]
	if paused then
		player:SetAttribute("RevengePaused", true)
		if record and not record.remaining then
			record.remaining = math.max(0, record.expires - os.clock())
		end
	elseif revengePaused(player) then
		player:SetAttribute("RevengePaused", nil)
		if record and record.remaining then
			record.expires = os.clock() + record.remaining
			player:SetAttribute("RevengeUntil", Workspace:GetServerTimeNow() + record.remaining)
			record.remaining = nil
		end
	end
end

-- Le joueur que `victim` peut foudroyer, ou nil (délai passé, en pause, cible partie, sans base ou coéquipière).
function CombatService.revengeTarget(victim: Player): Player?
	local record = lastKiller[victim]
	if not record or record.remaining or revengePaused(victim) or os.clock() > record.expires then
		return nil
	end
	local killer = record.killer
	if killer.Parent ~= Players then
		return nil
	end
	local killerPlot = CombatService.teamOf(killer)
	if not killerPlot or killerPlot == CombatService.teamOf(victim) then
		return nil
	end
	return killer
end

-- Foudroie la cible si elle est en jeu et sans bouclier. Renvoie true si elle a été frappée.
local function strike(buyer: Player, target: Player): boolean
	if revengePaused(target) then
		return false -- la cible joue un mini-jeu : la foudre attend son retour
	end
	local root, humanoid = CombatService.rootOf(target)
	if not root or not humanoid then
		return false
	end
	local character = target.Character
	if character and character:FindFirstChildOfClass("ForceField") then
		return false
	end
	lastHit[target] = { source = { player = buyer, label = "Vengeance", revenge = true }, time = os.clock() }
	Net.get("Effect"):FireAllClients("revenge", root.Position, buyer.DisplayName, target.DisplayName)
	humanoid:TakeDamage(humanoid.Health + humanoid.MaxHealth)
	return true
end

--[[
	Vengeance achetée par `buyer`. Renvoie :
	  "struck"  : la cible est foudroyée tout de suite ;
	  "pending" : la cible est morte ou protégée, la foudre l'attend (onFail si elle ne revient pas) ;
	  "none"    : plus personne à venger (l'appelant compense l'achat).
]]
function CombatService.revenge(buyer: Player, onFail: RevengeFail): string
	local target = CombatService.revengeTarget(buyer)
	clearRevenge(buyer) -- une seule vengeance par mort
	if not target then
		return "none"
	end
	if strike(buyer, target) then
		return "struck"
	end
	pendingRevenge[buyer] = { target = target, deadline = os.clock() + Config.Revenge.pendingTime, onFail = onFail }
	notify(buyer, "La foudre tombera sur " .. target.DisplayName .. " dès qu'il revient.", "info")
	return "pending"
end

-- Frappe les cibles en attente qui sont revenues en jeu (appelé en boucle).
function CombatService.processRevenges()
	for buyer, entry in pendingRevenge do
		local target = entry.target
		local valid = target.Parent == Players and CombatService.teamOf(target) ~= nil
		if valid and revengePaused(target) then
			-- la cible joue un mini-jeu : l'attente ne compte pas
			entry.deadline = math.max(entry.deadline, os.clock() + 1)
		elseif valid and strike(buyer, target) then
			pendingRevenge[buyer] = nil
		elseif not valid or os.clock() > entry.deadline then
			pendingRevenge[buyer] = nil
			task.spawn(entry.onFail, if valid then "timeout" else "left", target.DisplayName)
		end
	end
end

-- Appelé quand un joueur meurt (pour rendre un butin, etc.)
-- `killer` : le joueur crédité de l'élimination (nil : défense, chute, vengeance...).
function CombatService.onDeath(callback: (victim: Player, killer: Player?) -> ())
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
	local credited: Player? = nil

	local victimProfile = DataService.getProfile(victim)
	if victimProfile then
		victimProfile.Data.stats.deaths += 1
	end

	if hit and hit.source.revenge then
		-- foudre de la Vengeance : pas d'élimination comptée, pas de contre-vengeance
		local buyer = hit.source.player
		if buyer then
			notify(victim, buyer.DisplayName .. " s'est vengé.", "error")
			if buyer.Parent == Players then
				notify(buyer, victim.DisplayName .. " est foudroyé.", "success")
			end
		end
	elseif hit and os.clock() - hit.time <= Config.Combat.killCreditTime then
		local killer = hit.source.player
		if killer and killer.Parent == Players then
			credited = killer
			local kills = DataService.bumpStat(killer, "kills")
			if kills then
				setLeaderstat(killer, "Éliminations", kills)
			end
			notify(killer, "Tu as eu " .. victim.DisplayName .. ".", "success")
			notify(victim, killer.DisplayName .. " t'a eu (" .. hit.source.label .. ").", "error")
			-- la victime peut se venger pendant quelques minutes (pas pour une élimination de mini-jeu)
			if not revengePaused(victim) then
				lastKiller[victim] = { killer = killer, expires = os.clock() + Config.Revenge.window }
				victim:SetAttribute("RevengeTarget", killer.DisplayName)
				victim:SetAttribute("RevengeUntil", Workspace:GetServerTimeNow() + Config.Revenge.window)
			end
			-- le tueur s'est vengé à la main : plus besoin de payer (une élimination de mini-jeu ne compte pas)
			local record = lastKiller[killer]
			if record and record.killer == victim and not revengePaused(killer) then
				clearRevenge(killer)
			end
		elseif hit.source.plot then
			local teamName = hit.source.plot.slot.model:GetAttribute("TeamName") or "une équipe"
			notify(victim, "Abattu par la défense de " .. tostring(teamName) .. ".", "error")
		end
	end

	for _, callback in onDeathCallbacks do
		task.spawn(callback, victim, credited)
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
	lastKiller[player] = nil
	pendingRevenge[player] = nil
	for victim, record in lastKiller do
		if record.killer == player then
			clearRevenge(victim)
		end
	end
	for buyer, entry in pendingRevenge do
		if entry.target == player then
			pendingRevenge[buyer] = nil
			task.spawn(entry.onFail, "left", player.DisplayName)
		end
	end
end

function CombatService.init(deps: { PlotService: any, notify: any })
	PlotService = deps.PlotService
	notify = deps.notify
	task.spawn(function()
		while true do
			task.wait(0.5)
			CombatService.processRevenges()
		end
	end)
end

return CombatService
