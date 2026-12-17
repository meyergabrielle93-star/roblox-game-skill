--[[
	WeaponService — les armes des joueurs.

	  - Chaque membre d'une équipe reçoit les armes débloquées par sa base (avancées scientifiques)
	    (voir shared/Weapons.luau). Les joueurs sans base n'ont pas d'arme.
	  - Le client envoie seulement "je tire avec telle arme vers tel point" (WeaponFire).
	    Le serveur vérifie tout : arme réellement débloquée et en main, cadence, zone sûre,
	    puis lance son propre rayon pour savoir ce qui est touché.
	  - Les effets visuels des tirs sont envoyés à tous les clients (Shot, non fiable).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Weapons = require(Shared.Weapons)

local CombatService = require(script.Parent.CombatService)
local DefenseService = require(script.Parent.DefenseService)
local GearService = require(script.Parent.GearService)

local WeaponService = {}

local lastFire: { [Player]: { [string]: number } } = {}
local shotRemote: UnreliableRemoteEvent

local function color(weapon: Weapons.Weapon): Color3
	return Color3.fromRGB(weapon.color[1], weapon.color[2], weapon.color[3])
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = a
end

local function makeTool(weapon: Weapons.Weapon): Tool
	local tool = Instance.new("Tool")
	tool.Name = weapon.name
	tool.ToolTip = weapon.description
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool:SetAttribute("WeaponId", weapon.id)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.CanCollide = false
	handle.Massless = true
	handle.Material = Enum.Material.Metal
	handle.Color = Color3.fromRGB(55, 60, 72)
	handle.TopSurface = Enum.SurfaceType.Smooth
	handle.BottomSurface = Enum.SurfaceType.Smooth

	local accent = Instance.new("Part")
	accent.Name = "Accent"
	accent.CanCollide = false
	accent.CanQuery = false
	accent.CanTouch = false
	accent.Massless = true
	accent.Material = Enum.Material.Neon
	accent.Color = color(weapon)

	if weapon.kind == "melee" then
		handle.Size = Vector3.new(0.4, 0.4, 2)
		accent.Size = Vector3.new(0.5, 0.5, 2.2)
		accent.CFrame = handle.CFrame * CFrame.new(0, 0, -2.1)
		tool.Grip = CFrame.new(0, 0, 0.6)
	else
		local length = if weapon.id == "railgun" then 4 elseif weapon.id == "pistol" then 1.6 else 3
		handle.Size = Vector3.new(0.5, 0.7, length)
		accent.Size = Vector3.new(0.3, 0.3, length * 0.6)
		accent.CFrame = handle.CFrame * CFrame.new(0, 0.45, -length * 0.15)
		tool.Grip = CFrame.new(0, -0.2, length * 0.25)
		local muzzle = Instance.new("Attachment")
		muzzle.Name = "Muzzle"
		muzzle.Position = Vector3.new(0, 0.1, -length / 2 - 0.1)
		muzzle.Parent = handle
	end
	handle.Parent = tool
	accent.Parent = tool
	weld(handle, accent)
	return tool
end

local function playerTools(player: Player): { Tool }
	local list = {}
	local containers: { Instance } = {}
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		table.insert(containers, backpack)
	end
	if player.Character then
		table.insert(containers, player.Character)
	end
	for _, container in containers do
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and child:GetAttribute("WeaponId") ~= nil then
				table.insert(list, child)
			end
		end
	end
	return list
end

-- Donne/retire les armes d'un joueur selon la base de son équipe.
function WeaponService.syncPlayer(player: Player)
	GearService.syncPlayer(player) -- armure et jet pack suivent les mêmes déblocages
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then
		return
	end
	local plot = CombatService.teamOf(player)
	local desired: { [string]: boolean } = {}
	local loadout = CombatService.loadoutOf(player)
	if loadout then
		desired = loadout.weapons -- mini-jeu de l'Arène : les mêmes armes pour tous
	elseif plot and plot.base then
		for _, weapon in Weapons.unlocked(plot.base.owned, plot.base.research.done) do
			desired[weapon.id] = true
		end
	end
	local have: { [string]: boolean } = {}
	for _, tool in playerTools(player) do
		local id = tool:GetAttribute("WeaponId") :: string
		if desired[id] and not have[id] then
			have[id] = true
		else
			tool:Destroy()
		end
	end
	for _, weapon in Weapons.List do
		if desired[weapon.id] and not have[weapon.id] then
			makeTool(weapon).Parent = backpack
		end
	end
end

function WeaponService.syncPlot(plot: any)
	for _, member in plot.members do
		WeaponService.syncPlayer(member)
	end
end

-- Tirs --------------------------------------------------------------------------------------------

local function playerFromPart(instance: Instance): Player?
	local model = instance:FindFirstAncestorOfClass("Model")
	while model do
		if model:FindFirstChildOfClass("Humanoid") then
			return Players:GetPlayerFromCharacter(model)
		end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return nil
end

local function hitTowers(position: Vector3, radius: number, damage: number, attacker: Player, plot: any)
	for _, entry in DefenseService.towersNear(position, radius, plot) do
		DefenseService.damageTower(entry.plot, entry.id, damage, attacker)
	end
end

local function onFire(player: Player, weaponId: unknown, target: unknown)
	if typeof(weaponId) ~= "string" or typeof(target) ~= "Vector3" then
		return
	end
	local weapon = Weapons.ById[weaponId]
	if not weapon then
		return
	end
	if target.X ~= target.X or target.Y ~= target.Y or target.Z ~= target.Z or target.Magnitude > 1e5 then
		return
	end
	local plot = CombatService.teamOf(player)
	if not plot or not plot.base then
		return
	end
	local loadout = CombatService.loadoutOf(player)
	if loadout then
		if not loadout.weapons[weapon.id] then
			return
		end
	elseif not Weapons.isUnlocked(weapon, plot.base.owned, plot.base.research.done) then
		return
	end
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	if not tool or tool:GetAttribute("WeaponId") ~= weapon.id then
		return
	end
	local root = CombatService.rootOf(player)
	if not root or CombatService.isInSafeZone(root.Position) then
		return
	end
	-- cadence (petite tolérance pour la latence réseau)
	local now = os.clock()
	local times = lastFire[player]
	if not times then
		times = {}
		lastFire[player] = times
	end
	if now - (times[weapon.id] or 0) < weapon.cooldown * 0.85 then
		return
	end
	times[weapon.id] = now

	local head = (character :: Model):FindFirstChild("Head")
	local eye = if head and head:IsA("BasePart") then head.Position else root.Position + Vector3.new(0, 1.5, 0)
	local handle = tool:FindFirstChild("Handle")
	local muzzle = handle and handle:FindFirstChild("Muzzle")
	local visualFrom = if muzzle and muzzle:IsA("Attachment") then muzzle.WorldPosition else eye

	if weapon.kind == "melee" then
		local look = root.CFrame.LookVector
		local best: Player? = nil
		local bestDistance = weapon.range
		for _, other in Players:GetPlayers() do
			if other ~= player and CombatService.isTarget(other, plot) then
				local otherRoot = CombatService.rootOf(other)
				if otherRoot then
					local offset = otherRoot.Position - root.Position
					local distance = offset.Magnitude
					if distance <= bestDistance and (distance < 2 or offset.Unit:Dot(look) > 0.2) then
						best, bestDistance = other, distance
					end
				end
			end
		end
		local hitPosition = root.Position + look * 3
		if best then
			CombatService.damage(best, weapon.damage, { player = player, label = weapon.name })
			local bestRoot = CombatService.rootOf(best)
			if bestRoot then
				hitPosition = bestRoot.Position
			end
		else
			hitTowers(root.Position + look * 3, weapon.range, weapon.damage * weapon.structureMultiplier, player, plot)
		end
		shotRemote:FireAllClients(visualFrom, hitPosition, weapon.id, player.UserId)
		return
	end

	local direction = target - eye
	if direction.Magnitude < 0.5 then
		return
	end
	direction = direction.Unit * weapon.range
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character :: Model }
	local result = Workspace:Raycast(eye, direction, params)
	local hitPosition = if result then result.Position else eye + direction

	local directVictim: Player? = nil
	if result then
		directVictim = playerFromPart(result.Instance)
		if directVictim then
			CombatService.damage(directVictim, weapon.damage, { player = player, label = weapon.name })
		else
			local towerPlot, towerId = DefenseService.findTower(result.Instance)
			if towerPlot and towerId and towerPlot ~= plot then
				DefenseService.damageTower(towerPlot, towerId, weapon.damage * weapon.structureMultiplier, player)
			end
		end
	end

	if weapon.splash > 0 and result then
		for _, other in Players:GetPlayers() do
			if other ~= player and other ~= directVictim and CombatService.isTarget(other, plot) then
				local otherRoot = CombatService.rootOf(other)
				if otherRoot and (otherRoot.Position - hitPosition).Magnitude <= weapon.splash then
					CombatService.damage(other, weapon.damage * 0.6, { player = player, label = weapon.name })
				end
			end
		end
		local towerPlot = DefenseService.findTower(result.Instance)
		if not towerPlot then
			hitTowers(hitPosition, weapon.splash, weapon.damage * 0.6 * weapon.structureMultiplier, player, plot)
		end
	end

	shotRemote:FireAllClients(visualFrom, hitPosition, weapon.id, player.UserId)
end

function WeaponService.clear(player: Player)
	lastFire[player] = nil
end

function WeaponService.init()
	shotRemote = Net.getUnreliable("Shot")
	Net.get("WeaponFire").OnServerEvent:Connect(onFire)

	local function hook(player: Player)
		player.CharacterAdded:Connect(function()
			task.delay(0.5, WeaponService.syncPlayer, player)
		end)
	end
	Players.PlayerAdded:Connect(hook)
	for _, player in Players:GetPlayers() do
		hook(player)
	end

	-- filet de sécurité : resynchronise régulièrement (réapparition, changement d'équipe...)
	task.spawn(function()
		while true do
			task.wait(2)
			for _, player in Players:GetPlayers() do
				local ok, err = pcall(WeaponService.syncPlayer, player)
				if not ok then
					warn("[WeaponService] " .. tostring(err))
				end
			end
		end
	end)
end

return WeaponService
