--[[
	ProductionService — fait tourner l'économie "physique" des bases :
	  - les foreuses font tomber des cristaux sur les tapis roulants ;
	  - les scanners multiplient la valeur des cristaux qui passent dessous ;
	  - la raffinerie transforme les cristaux en crédits ;
	  - les bâtiments passifs rapportent des crédits chaque seconde.
	Tous ces revenus automatiques vont dans le coffre-fort de la base (voir RaidService).

	Une seule boucle gère toutes les bases (pas un thread par foreuse) et les zones
	sont testées par calcul de position (plus fiable que l'événement .Touched).
]]

local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Economy = require(Shared.Economy)
local Items = require(Shared.Items)

local ProductionService = {}

ProductionService.DropGroup = "Drops"
ProductionService.CharacterGroup = "Characters"

local Layout = Items.Layout
local TIER_COLORS = {
	Color3.fromRGB(210, 215, 225),
	Color3.fromRGB(0, 190, 255),
	Color3.fromRGB(175, 95, 255),
	Color3.fromRGB(255, 195, 40),
}
local DROP_PHYSICS = PhysicalProperties.new(0.7, 0.9, 0, 1, 1)

local addToVault: (plot: any, amount: number) -> ()
local activePlots: { [any]: boolean } = {}

type Zone = { cf: CFrame, half: Vector3, id: string, mult: number, color: Color3? }

type Drop = {
	part: BasePart,
	value: number,
	expires: number,
	line: number,
	upgraded: { [string]: boolean },
}

local function inside(zone: Zone, position: Vector3): boolean
	local rel = zone.cf:PointToObjectSpace(position)
	return math.abs(rel.X) <= zone.half.X and math.abs(rel.Y) <= zone.half.Y and math.abs(rel.Z) <= zone.half.Z
end

-- Donne leur vitesse aux tapis roulants de la base (pièces nommées "Belt").
local function ensureBelts(plot: any)
	local velocity = plot.slot.origin.RightVector * Config.BeltSpeed
	for _, container in { plot.slot.model:FindFirstChild("Static"), plot.slot.buildings } do
		if container then
			for _, descendant in container:GetDescendants() do
				if descendant:IsA("BasePart") and descendant.Name == "Belt" then
					descendant.AssemblyLinearVelocity = velocity
				end
			end
		end
	end
end

-- (Re)calcule les foreuses, scanners et raffineries actifs d'une base.
function ProductionService.refresh(plot: any)
	local state = plot.production
	local base = plot.base
	if not state or not base then
		return
	end
	ensureBelts(plot)
	local o: CFrame = plot.slot.origin
	local owned = base.owned
	local now = os.clock()

	local previous = state.droppers
	local droppers = {}
	local upgraders: { [number]: { Zone } } = { {}, {} }
	local collectors: { [number]: Zone } = {}
	local passive = 0

	for line, info in Layout.Lines do
		if Economy.hasLine(owned, line) then
			collectors[line] = {
				cf = o * CFrame.new(Layout.Collector.x, Layout.Belt.topY + 2, info.z),
				half = Vector3.new(Layout.Collector.sizeX / 2, 3.5, Layout.Belt.width / 2 + 1),
				id = "collector" .. line,
				mult = 1,
			}
		end
	end

	for _, item in Items.List do
		if not owned[item.id] then
			continue
		end
		if item.kind == "dropper" and Economy.hasLine(owned, item.line :: number) then
			local lineZ = Layout.Lines[item.line :: number].z
			droppers[item.id] = {
				item = item,
				line = item.line,
				position = (o * CFrame.new(item.x, Layout.DropY, lineZ)).Position,
				-- conserve le rythme des foreuses existantes, décale les nouvelles
				nextAt = if previous and previous[item.id] then previous[item.id].nextAt else now + math.random() * (item.interval :: number),
			}
		elseif item.kind == "upgrader" then
			local lineZ = Layout.Lines[item.line :: number].z
			table.insert(upgraders[item.line :: number], {
				cf = o * CFrame.new(item.x, Layout.Belt.topY + 2, lineZ),
				half = Vector3.new(1.8, 3.5, Layout.Belt.width / 2 + 0.5),
				id = item.id,
				mult = item.mult :: number,
				color = TIER_COLORS[item.tier],
			})
		elseif item.kind == "passive" then
			passive += item.passive :: number
		end
	end

	state.droppers = droppers
	state.upgraders = upgraders
	state.collectors = collectors
	state.passive = passive
end

function ProductionService.attach(plot: any)
	plot.production = {
		droppers = nil,
		upgraders = { {}, {} },
		collectors = {},
		drops = {} :: { Drop },
		passive = 0,
		nextPassive = os.clock() + 1,
	}
	ProductionService.refresh(plot)
	activePlots[plot] = true
end

function ProductionService.detach(plot: any)
	local state = plot.production
	activePlots[plot] = nil
	plot.production = nil
	if state then
		for _, drop in state.drops do
			drop.part:Destroy()
		end
	end
	plot.slot.drops:ClearAllChildren()
end

local function spawnDrop(plot: any, state: any, dropper: any, now: number)
	if #state.drops >= Config.MaxDropsPerPlot then
		return
	end
	local item = dropper.item
	local part = Instance.new("Part")
	part.Name = "Crystal"
	part.Size = Vector3.new(1.1, 1.1, 1.1)
	part.Color = TIER_COLORS[item.tier]
	part.Material = Enum.Material.Neon
	part.CustomPhysicalProperties = DROP_PHYSICS
	part.CollisionGroup = ProductionService.DropGroup
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.CFrame = CFrame.new(dropper.position + Vector3.new(math.random() - 0.5, 0, math.random() - 0.5))
		* CFrame.Angles(math.random() * 3, math.random() * 3, math.random() * 3)
	part.Parent = plot.slot.drops
	-- Le serveur garde l'autorité physique : un tricheur ne peut pas téléporter les cristaux.
	pcall(function()
		part:SetNetworkOwner(nil)
	end)
	table.insert(state.drops, {
		part = part,
		value = item.value,
		expires = now + Config.DropLifetime,
		line = dropper.line,
		upgraded = {},
	})
end

local function stepPlot(plot: any, now: number)
	local state = plot.production
	if not state or plot.status ~= "active" or not plot.base then
		return
	end

	for _, dropper in state.droppers do
		if now >= dropper.nextAt then
			dropper.nextAt = now + dropper.item.interval
			spawnDrop(plot, state, dropper, now)
		end
	end

	local origin: CFrame = plot.slot.origin
	local drops: { Drop } = state.drops
	local earned = 0
	for i = #drops, 1, -1 do
		local drop = drops[i]
		local part = drop.part
		local remove = false
		if not part.Parent or now > drop.expires then
			remove = true
		else
			local position = part.Position
			if origin:PointToObjectSpace(position).Y < -6 then
				remove = true -- tombé du tapis
			else
				local collector = state.collectors[drop.line]
				if collector and inside(collector, position) then
					earned += drop.value
					remove = true
				else
					for _, zone in state.upgraders[drop.line] do
						if not drop.upgraded[zone.id] and inside(zone, position) then
							drop.upgraded[zone.id] = true
							drop.value *= zone.mult
							part.Color = zone.color or part.Color
							part.Size = part.Size + Vector3.new(0.15, 0.15, 0.15)
						end
					end
				end
			end
		end
		if remove then
			part:Destroy()
			drops[i] = drops[#drops]
			drops[#drops] = nil
		end
	end

	if now >= state.nextPassive then
		state.nextPassive = now + 1
		earned += state.passive
	end

	if earned > 0 then
		if plot.addToVault then
			plot.addToVault(earned * plot.multiplier) -- station d'entraînement du tutoriel
		else
			addToVault(plot, earned * plot.multiplier) -- les revenus automatiques vont au coffre-fort
		end
	end
end

function ProductionService.init(deps: { addToVault: any })
	addToVault = deps.addToVault

	PhysicsService:RegisterCollisionGroup(ProductionService.DropGroup)
	PhysicsService:RegisterCollisionGroup(ProductionService.CharacterGroup)
	-- Les joueurs ne peuvent pas pousser les cristaux hors des tapis, et les cristaux ne se bloquent pas entre eux.
	PhysicsService:CollisionGroupSetCollidable(ProductionService.DropGroup, ProductionService.CharacterGroup, false)
	PhysicsService:CollisionGroupSetCollidable(ProductionService.DropGroup, ProductionService.DropGroup, false)

	task.spawn(function()
		while true do
			task.wait(Config.ProductionTick)
			local now = os.clock()
			for plot in activePlots do
				local ok, err = pcall(stepPlot, plot, now)
				if not ok then
					warn("[ProductionService] " .. tostring(err))
				end
			end
		end
	end)
end

return ProductionService
