--[[
	DefenseService — les défenses achetées dans les bases :

	  Barrières laser : blessent les ennemis présents dans leur zone (entrée de la base, autour du coffre).
	  Tours de contrôle : un tireur vise l'ennemi le plus proche à portée (s'il le voit) et tire.
	                      Une tour a des points de vie : détruite par les armes ennemies, elle est
	                      hors service pendant Config.Combat.towerRespawn secondes puis se répare.

	Une seule boucle pour toutes les bases. Les "ennemis" d'une base sont les joueurs d'une AUTRE
	équipe (les joueurs sans base ne sont jamais visés, voir CombatService).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)
local Net = require(Shared.Net)

local CombatService = require(script.Parent.CombatService)
local ModelLibrary = require(script.Parent.ModelLibrary)

local DefenseService = {}

type Tower = {
	item: Items.Item,
	model: Model,
	turret: Model?,
	hp: number,
	disabledUntil: number,
	nextShot: number,
}

type Barrier = {
	item: Items.Item,
	cf: CFrame,
	half: Vector3,
	nextHit: { [Player]: number },
}

local notify: (player: Player, text: string, kind: string?) -> ()
local activePlots: { [any]: boolean } = {}
local plotsById: { [number]: any } = {}

local function setHealthBar(tower: Tower)
	local gui = tower.model:FindFirstChild("HealthGui")
	local back = gui and gui:FindFirstChild("Back")
	local fill = back and back:FindFirstChild("Fill")
	if fill and fill:IsA("Frame") then
		local ratio = math.clamp(tower.hp / (tower.item.health :: number), 0, 1)
		fill.Size = UDim2.fromScale(ratio, 1)
		fill.BackgroundColor3 = if ratio > 0.5
			then Color3.fromRGB(80, 230, 110)
			elseif ratio > 0.25 then Color3.fromRGB(255, 200, 60)
			else Color3.fromRGB(255, 70, 70)
	end
	tower.model:SetAttribute("Health", math.max(0, math.floor(tower.hp)))
end

local function setDestroyedLook(tower: Tower, destroyed: boolean)
	tower.model:SetAttribute("Destroyed", destroyed)
	local turret = tower.turret
	if turret then
		for _, descendant in turret:GetDescendants() do
			if descendant:IsA("BasePart") and descendant.Name ~= "Pivot" then
				descendant.Transparency = if destroyed then 1 else 0
			end
		end
	end
	local platform = tower.model:FindFirstChild("Platform")
	if platform then
		local smoke = platform:FindFirstChild("DestroyedSmoke")
		if destroyed and not smoke then
			local s = Instance.new("Smoke")
			s.Name = "DestroyedSmoke"
			s.Color = Color3.fromRGB(40, 40, 40)
			s.Size = 4
			s.RiseVelocity = 6
			s.Parent = platform
		elseif not destroyed and smoke then
			smoke:Destroy()
		end
	end
end

-- (Re)calcule les défenses d'une base à partir de ce qu'elle possède.
function DefenseService.refresh(plot: any)
	local state = plot.defense
	local base = plot.base
	if not state or not base then
		return
	end
	local o: CFrame = plot.slot.origin
	local towers: { [string]: Tower } = {}
	local barriers: { Barrier } = {}
	for _, item in Items.List do
		if not base.owned[item.id] then
			continue
		end
		if item.kind == "tower" then
			local model = plot.slot.buildings:FindFirstChild(item.id)
			if model and model:IsA("Model") then
				local previous = state.towers[item.id]
				if previous and previous.model == model then
					towers[item.id] = previous
				else
					model:SetAttribute("TowerPlotId", plot.id)
					model:SetAttribute("MaxHealth", item.health)
					local turret = model:FindFirstChild("Turret")
					local tower: Tower = {
						item = item,
						model = model,
						turret = if turret and turret:IsA("Model") then turret else nil,
						hp = item.health :: number,
						disabledUntil = 0,
						nextShot = os.clock() + 1,
					}
					setHealthBar(tower)
					setDestroyedLook(tower, false)
					towers[item.id] = tower
				end
			end
		elseif item.kind == "barrier" and item.zone then
			local zone = item.zone
			-- la zone monte jusqu'en haut des murs : on ne passe pas par-dessus en jet pack
			local height = math.max(zone.height, Config.WallHeight)
			table.insert(barriers, {
				item = item,
				cf = o * CFrame.new(zone.x, height / 2, zone.z),
				half = Vector3.new(zone.sx / 2, height / 2 + 2, zone.sz / 2),
				nextHit = {},
			})
		end
	end
	state.towers = towers
	state.barriers = barriers
end

function DefenseService.attach(plot: any)
	plot.defense = { towers = {}, barriers = {} }
	DefenseService.refresh(plot)
	activePlots[plot] = true
	plotsById[plot.id] = plot
end

function DefenseService.detach(plot: any)
	activePlots[plot] = nil
	plot.defense = nil
end

-- Retrouve la tour (et sa base) à laquelle appartient une pièce touchée par un tir.
function DefenseService.findTower(instance: Instance): (any?, string?)
	local current: Instance? = instance
	while current and current ~= Workspace do
		if current:IsA("Model") then
			local plotId = current:GetAttribute("TowerPlotId")
			if typeof(plotId) == "number" then
				local plot = plotsById[plotId]
				if plot and plot.defense and plot.defense.towers[current.Name] then
					return plot, current.Name
				end
				return nil, nil
			end
		end
		current = current.Parent
	end
	return nil, nil
end

-- Tours ennemies (de `attackerPlot`) dont le pied est à moins de `radius` studs (à plat) de `position`.
function DefenseService.towersNear(position: Vector3, radius: number, attackerPlot: any): { { plot: any, id: string } }
	local list = {}
	for plot in activePlots do
		if plot == attackerPlot or not plot.defense then
			continue
		end
		for id, tower in plot.defense.towers do
			local pivot = tower.model:GetPivot().Position
			local flat = Vector3.new(pivot.X - position.X, 0, pivot.Z - position.Z)
			if flat.Magnitude <= radius + 4 then
				table.insert(list, { plot = plot, id = id })
			end
		end
	end
	return list
end

-- Dégâts d'un joueur sur une tour. Renvoie true si le coup a porté.
function DefenseService.damageTower(plot: any, towerId: string, amount: number, attacker: Player): boolean
	local state = plot.defense
	local tower: Tower? = state and state.towers[towerId]
	if not tower or tower.disabledUntil > 0 or amount <= 0 then
		return false
	end
	local attackerPlot = CombatService.teamOf(attacker)
	if not attackerPlot or attackerPlot == plot then
		return false
	end
	tower.hp -= amount
	setHealthBar(tower)
	if tower.hp <= 0 then
		tower.hp = 0
		tower.disabledUntil = os.clock() + Config.Combat.towerRespawn
		setDestroyedLook(tower, true)
		notify(attacker, "💥 " .. tower.item.name .. " détruite !", "success")
		for _, member in plot.members do
			notify(member, "⚠️ " .. attacker.DisplayName .. " a détruit ta " .. tower.item.name .. " ! Réparation dans " .. Config.Combat.towerRespawn .. " s.", "error")
		end
	end
	return true
end

-- Boucle -------------------------------------------------------------------------------------

type Target = { player: Player, root: BasePart }

local function inside(cf: CFrame, half: Vector3, position: Vector3): boolean
	local rel = cf:PointToObjectSpace(position)
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

local shotRemote: UnreliableRemoteEvent? = nil

local function stepTower(plot: any, tower: Tower, enemies: { Target }, now: number)
	if tower.disabledUntil > 0 then
		if now < tower.disabledUntil then
			return
		end
		tower.disabledUntil = 0
		tower.hp = tower.item.health :: number
		setHealthBar(tower)
		setDestroyedLook(tower, false)
	end
	local turret = tower.turret
	if not turret or not turret.PrimaryPart then
		return
	end
	local pivot = turret:GetPivot()
	local muzzle = turret:FindFirstChild("Muzzle")
	local from = if muzzle and muzzle:IsA("BasePart") then muzzle.CFrame.Position else pivot.Position + Vector3.new(0, 2.6, 0)
	local range = tower.item.range :: number

	local best: Target? = nil
	local bestDistance = range
	for _, enemy in enemies do
		local distance = (enemy.root.Position - from).Magnitude
		if distance <= bestDistance then
			best, bestDistance = enemy, distance
		end
	end
	if not best then
		return
	end

	-- le tireur se tourne vers sa cible
	local look = Vector3.new(best.root.Position.X, pivot.Position.Y, best.root.Position.Z)
	if (look - pivot.Position).Magnitude > 0.1 then
		turret:PivotTo(CFrame.lookAt(pivot.Position, look))
	end

	if now < tower.nextShot then
		return
	end
	-- ligne de vue : rien de solide entre la tour et la cible
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { tower.model }
	local direction = best.root.Position - from
	local result = Workspace:Raycast(from, direction, params)
	local character = best.player.Character
	if result and character and not result.Instance:IsDescendantOf(character) then
		return
	end
	tower.nextShot = now + (tower.item.interval :: number)
	CombatService.damage(best.player, tower.item.damage :: number, { plot = plot, label = tower.item.name })
	if shotRemote then
		shotRemote:FireAllClients(from, best.root.Position, "tower", 0)
	end
end

local function step()
	local now = os.clock()
	-- tous les combattants vivants (joueurs ayant une base)
	local fighters: { { player: Player, root: BasePart, plot: any } } = {}
	for _, player in Players:GetPlayers() do
		local plot = CombatService.teamOf(player)
		if plot then
			local root = CombatService.rootOf(player)
			if root then
				table.insert(fighters, { player = player, root = root, plot = plot })
			end
		end
	end

	for plot in activePlots do
		local state = plot.defense
		if not state or plot.status ~= "active" then
			continue
		end
		local enemies: { Target } = {}
		for _, fighter in fighters do
			if fighter.plot ~= plot and CombatService.isTarget(fighter.player, plot) then
				table.insert(enemies, { player = fighter.player, root = fighter.root })
			end
		end
		if #enemies == 0 then
			continue
		end
		for _, barrier in state.barriers do
			for _, enemy in enemies do
				if inside(barrier.cf, barrier.half, enemy.root.Position) then
					local nextHit = barrier.nextHit[enemy.player] or 0
					if now >= nextHit then
						barrier.nextHit[enemy.player] = now + (barrier.item.cooldown :: number)
						if CombatService.damage(enemy.player, barrier.item.damage :: number, { plot = plot, label = barrier.item.name }) then
							Net.get("Effect"):FireClient(enemy.player, "zap", enemy.root.Position)
						end
					end
				end
			end
		end
		for _, tower in state.towers do
			stepTower(plot, tower, enemies, now)
		end
	end
end

function DefenseService.init(deps: { notify: any })
	notify = deps.notify
	shotRemote = Net.getUnreliable("Shot")
	task.spawn(function()
		while true do
			task.wait(Config.Combat.defenseTick)
			local ok, err = pcall(step)
			if not ok then
				warn("[DefenseService] " .. tostring(err))
			end
		end
	end)
end

-- (utilisé par les tests) hauteur de la plateforme des tours
DefenseService.TowerPlatformY = ModelLibrary.TowerPlatformY

return DefenseService
