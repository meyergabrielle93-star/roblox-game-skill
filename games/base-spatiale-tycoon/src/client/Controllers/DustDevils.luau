--[[
	DustDevils — tourbillons de poussière qui errent sur les dunes, calculés sur l'appareil
	du joueur (rien ne passe par le serveur).

	Chaque tourbillon naît, traverse lentement une zone dégagée, puis s'éteint et renaît
	ailleurs : deux derrière les bases (devant les montagnes), un entre l'Arène et les bases.
	Une colonne de poussière qui monte en s'élargissant, et une jupe de sable qui roule au sol.
	Le sable prend la couleur du jour, et une teinte grise la nuit (attribut Night de Lighting).
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)

local DustDevils = {}

DustDevils.Lanes = { -- zones dégagées (rayons autour de l'Arène)
	{ inner = Config.RingRadius + 92, outer = Config.GroundRadius - 12 },
	{ inner = Config.RingRadius + 92, outer = Config.GroundRadius - 12 },
	{ inner = 112, outer = 150 },
}
DustDevils.Life = { 38, 64 } -- secondes de vie d'un tourbillon
DustDevils.Speed = 7 -- studs par seconde
DustDevils.Fade = 5 -- secondes pour naître ou s'éteindre
DustDevils.ColumnRate = 26
DustDevils.SkirtRate = 10
DustDevils.DayColor = Color3.fromRGB(196, 148, 112)
DustDevils.NightColor = Color3.fromRGB(122, 120, 138)

local DUST_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"

export type Devil = {
	lane: { inner: number, outer: number },
	angle: number, -- position de départ (radians autour de l'Arène)
	radius: number,
	dir: number, -- sens de marche autour de l'Arène (+1 ou -1)
	wobble: number,
	born: number,
	life: number,
	part: Part?,
	column: ParticleEmitter?,
	skirt: ParticleEmitter?,
}

local devils: { Devil } = {}
local clock = 0
local rng = Random.new()

-- Part de l'intensité (0..1) : montée douce à la naissance, descente à la fin.
function DustDevils.strength(age: number, life: number): number
	if age < 0 or age > life then
		return 0
	end
	return math.clamp(math.min(age, life - age) / DustDevils.Fade, 0, 1)
end

-- Position au sol (x, z) d'un tourbillon à l'âge `age` : il suit le cercle de sa zone en
-- serpentant, sans jamais en sortir.
function DustDevils.positionAt(devil: Devil, age: number): Vector3
	local lane = devil.lane
	local angle = devil.angle + devil.dir * (age * DustDevils.Speed) / devil.radius
	local band = (lane.outer - lane.inner) / 2
	local radius = devil.radius + math.sin(age * 0.17 + devil.wobble) * band * 0.45
	radius = math.clamp(radius, lane.inner + 4, lane.outer - 4)
	local spot = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
	local tangent = Vector3.new(-math.sin(angle), 0, math.cos(angle))
	return spot + tangent * math.sin(age * 0.5 + devil.wobble) * 3
end

-- Tire un nouveau départ dans sa zone.
function DustDevils.respawn(devil: Devil, now: number, random: Random)
	local lane = devil.lane
	devil.angle = random:NextNumber(0, math.pi * 2)
	devil.radius = random:NextNumber(lane.inner + 8, lane.outer - 8)
	devil.dir = if random:NextNumber() < 0.5 then 1 else -1
	devil.wobble = random:NextNumber(0, 10)
	devil.born = now
	devil.life = random:NextNumber(DustDevils.Life[1], DustDevils.Life[2])
end

local function emitter(parent: Instance, name: string): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Name = name
	e.Texture = DUST_TEXTURE
	e.Rotation = NumberRange.new(0, 360)
	e.LightEmission = 0
	e.Parent = parent
	return e
end

local function build(folder: Instance): (Part, ParticleEmitter, ParticleEmitter)
	local p = Instance.new("Part")
	p.Name = "DustDevil"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = Vector3.new(3, 1, 3)
	p.Parent = folder
	-- colonne qui monte en tournoyant et s'évase
	local column = emitter(p, "Column")
	column.Rate = 0
	column.Lifetime = NumberRange.new(3, 4.5)
	column.Speed = NumberRange.new(5, 9)
	column.EmissionDirection = Enum.NormalId.Top
	column.SpreadAngle = Vector2.new(9, 9)
	column.Acceleration = Vector3.new(0, 2.5, 0)
	column.RotSpeed = NumberRange.new(160, 260)
	column.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.6), NumberSequenceKeypoint.new(0.6, 5), NumberSequenceKeypoint.new(1, 9) })
	column.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.12, 0.62),
		NumberSequenceKeypoint.new(0.7, 0.78),
		NumberSequenceKeypoint.new(1, 1),
	})
	-- jupe de sable qui roule au pied
	local skirt = emitter(p, "Skirt")
	skirt.Rate = 0
	skirt.Lifetime = NumberRange.new(1.5, 2.5)
	skirt.Speed = NumberRange.new(4, 7)
	skirt.EmissionDirection = Enum.NormalId.Top
	skirt.SpreadAngle = Vector2.new(80, 80)
	skirt.Acceleration = Vector3.new(0, -3, 0)
	skirt.Drag = 1.5
	skirt.RotSpeed = NumberRange.new(-90, 90)
	skirt.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2), NumberSequenceKeypoint.new(1, 5) })
	skirt.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 1) })
	return p, column, skirt
end

-- Hauteur du sol sous un point (Terrain), ou 0.
local rayParams: RaycastParams? = nil
local function groundAt(position: Vector3): number
	local terrain = Workspace:FindFirstChildOfClass("Terrain")
	if not terrain then
		return 0
	end
	if not rayParams then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { terrain }
		rayParams = params
	end
	local hit = Workspace:Raycast(position + Vector3.new(0, 120, 0), Vector3.new(0, -240, 0), rayParams)
	return if hit then hit.Position.Y else 0
end

-- Met à jour un tourbillon (position, intensité, couleur).
function DustDevils.update(devil: Devil, now: number, night: number)
	local age = now - devil.born
	if age > devil.life then
		DustDevils.respawn(devil, now, rng)
		age = 0
	end
	local k = DustDevils.strength(age, devil.life)
	local spot = DustDevils.positionAt(devil, age)
	local color = ColorSequence.new(DustDevils.DayColor:Lerp(DustDevils.NightColor, math.clamp(night, 0, 1)))
	if devil.part then
		devil.part.CFrame = CFrame.new(spot.X, groundAt(spot) + 0.5, spot.Z)
	end
	if devil.column then
		devil.column.Rate = DustDevils.ColumnRate * k
		devil.column.Color = color
	end
	if devil.skirt then
		devil.skirt.Rate = DustDevils.SkirtRate * k
		devil.skirt.Color = color
	end
end

function DustDevils.count(): number
	return #devils
end

function DustDevils.init()
	local folder = Instance.new("Folder")
	folder.Name = "DustDevils"
	folder.Parent = Workspace
	for index, lane in DustDevils.Lanes do
		local devil: Devil = { lane = lane, angle = 0, radius = 1, dir = 1, wobble = 0, born = 0, life = 1 }
		DustDevils.respawn(devil, 0, rng)
		-- départs décalés : ils ne naissent pas tous en même temps
		devil.born = -(index - 1) * devil.life / #DustDevils.Lanes
		devil.part, devil.column, devil.skirt = build(folder)
		table.insert(devils, devil)
	end
	local elapsed = 1
	RunService.Heartbeat:Connect(function(dt)
		clock += dt
		elapsed += dt
		if elapsed < 0.1 then
			return
		end
		elapsed = 0
		local night = Lighting:GetAttribute("Night")
		for _, devil in devils do
			DustDevils.update(devil, clock, if type(night) == "number" then night else 0)
		end
	end)
end

return DustDevils
