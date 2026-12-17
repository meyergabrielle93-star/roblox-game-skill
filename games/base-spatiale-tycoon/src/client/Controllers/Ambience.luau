--[[
	Ambience — la vie du décor, calculée sur l'appareil du joueur (rien ne passe par le serveur) :
	  - poussière fine portée par le vent autour de la caméra, et nappes de poussière au ras du sol ;
	  - petits nuages de poussière sous les pas des joueurs qui marchent sur le sable ;
	  - arbres qui se balancent (modèles marqués Sway), cristaux qui respirent (Pulse) ;
	  - impulsions lumineuses qui courent dans les câbles jusqu'au coffre (modèles « Cable ») ;
	  - spécimens qui flottent dans les cuves du labo (Float), hologrammes qui tournent (Spin).
	La poussière prend la couleur du sable le jour et une teinte lilas la nuit (attribut Night).
	Les animations ne tournent que près de la caméra, pour rester légères sur mobile.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ambience = {}

Ambience.Range = 170 -- studs : au-delà, rien n'est animé
Ambience.PulseSpeed = 12 -- studs par seconde dans les câbles
Ambience.Wind = Vector3.new(0.92, 0, 0.39) -- direction du vent (horizontale)
Ambience.DustDay = Color3.fromRGB(232, 168, 124)
Ambience.DustNight = Color3.fromRGB(150, 142, 190)

local DUST_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"
local DUSTY_FLOORS = {
	[Enum.Material.Sand] = true,
	[Enum.Material.Sandstone] = true,
	[Enum.Material.Ground] = true,
	[Enum.Material.Salt] = true,
	[Enum.Material.Snow] = true,
}

type Tree = { crown: Model, pivot: CFrame, phase: number, position: Vector3 }
type Crystal = { parts: { BasePart }, base: { number }, phase: number, position: Vector3 }
type Mover = { model: Model, pivot: CFrame, phase: number, spin: number?, position: Vector3 }
type Cable = { points: { Vector3 }, lengths: { number }, total: number, pulse: BasePart?, glow: Color3, offset: number }

local trees: { [Model]: Tree } = {}
local crystals: { [Model]: Crystal } = {}
local cables: { [Model]: Cable } = {}
local movers: { [Model]: Mover } = {} -- spécimens qui flottent (Float), hologrammes qui tournent (Spin)
local footsteps: { [Model]: ParticleEmitter } = {}
local folder: Folder? = nil
local dustPart: Part? = nil
local wispPart: Part? = nil
local clock = 0
local rng = Random.new()

local function setShape(emitter: ParticleEmitter, shape: string)
	-- propriétés récentes : ignorées si l'environnement ne les connaît pas
	pcall(function()
		(emitter :: any).Shape = (Enum :: any).ParticleEmitterShape[shape]
		;(emitter :: any).ShapeStyle = (Enum :: any).ParticleEmitterShapeStyle.Volume
	end)
end

local function invisiblePart(name: string, size: Vector3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = size
	return p
end

-- Poussière fine en suspension, poussée par le vent.
local function buildDust(): Part
	local p = invisiblePart("WindDust", Vector3.new(110, 26, 110))
	local e = Instance.new("ParticleEmitter")
	e.Name = "Dust"
	e.Texture = DUST_TEXTURE
	e.Rate = 45
	e.Lifetime = NumberRange.new(4, 7)
	e.Speed = NumberRange.new(3, 6)
	e.EmissionDirection = Enum.NormalId.Right -- la pièce est tournée face au vent
	e.SpreadAngle = Vector2.new(18, 8)
	e.Drag = 0.2
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 0.28) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.55), NumberSequenceKeypoint.new(0.8, 0.65), NumberSequenceKeypoint.new(1, 1) })
	e.LightEmission = 0.1
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-40, 40)
	setShape(e, "Box")
	e.Parent = p
	return p
end

-- Nappes de poussière qui roulent au ras du sol (grandes, très pâles).
local function buildWisps(): Part
	local p = invisiblePart("GroundWisps", Vector3.new(140, 1, 140))
	local e = Instance.new("ParticleEmitter")
	e.Name = "Wisps"
	e.Texture = DUST_TEXTURE
	e.Rate = 5
	e.Lifetime = NumberRange.new(7, 10)
	e.Speed = NumberRange.new(3, 5)
	e.EmissionDirection = Enum.NormalId.Right
	e.SpreadAngle = Vector2.new(10, 2)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 5), NumberSequenceKeypoint.new(1, 13) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.86), NumberSequenceKeypoint.new(0.7, 0.88), NumberSequenceKeypoint.new(1, 1) })
	e.LightEmission = 0
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-8, 8)
	setShape(e, "Box")
	e.Parent = p
	return p
end

local function footstepEmitter(root: BasePart): ParticleEmitter
	local attachment = Instance.new("Attachment")
	attachment.Name = "FootDust"
	attachment.Position = Vector3.new(0, -2.8, 0)
	attachment.Parent = root
	local e = Instance.new("ParticleEmitter")
	e.Name = "FootDust"
	e.Texture = DUST_TEXTURE
	e.Rate = 0
	e.Lifetime = NumberRange.new(0.6, 1.1)
	e.Speed = NumberRange.new(1.5, 3)
	e.EmissionDirection = Enum.NormalId.Top
	e.SpreadAngle = Vector2.new(70, 70)
	e.Acceleration = Vector3.new(0, -2, 0)
	e.Drag = 3
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1.8) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) })
	e.Rotation = NumberRange.new(0, 360)
	e.Parent = attachment
	return e
end

-- Enregistre un élément animé (appelé sur chaque descendant du monde).
function Ambience.track(instance: Instance)
	if not instance:IsA("Model") then
		return
	end
	if instance:GetAttribute("Sway") then
		local crown = instance:FindFirstChild("Crown")
		if crown and crown:IsA("Model") then
			local pivot = crown:GetPivot()
			trees[instance] = { crown = crown, pivot = pivot, phase = rng:NextNumber(0, 6.28), position = pivot.Position }
		end
	elseif instance:GetAttribute("Pulse") then
		local parts, base = {}, {}
		for _, d in instance:GetDescendants() do
			if d:IsA("BasePart") and d.Material == Enum.Material.Neon then
				table.insert(parts, d)
				table.insert(base, d.Transparency)
			end
		end
		local position = instance:GetPivot().Position
		crystals[instance] = { parts = parts, base = base, phase = rng:NextNumber(0, 6.28), position = position }
	elseif instance:GetAttribute("Float") or instance:GetAttribute("Spin") then
		local pivot = instance:GetPivot()
		local spin = instance:GetAttribute("Spin")
		movers[instance] = {
			model = instance,
			pivot = pivot,
			phase = rng:NextNumber(0, 6.28),
			spin = if type(spin) == "number" then spin else nil,
			position = pivot.Position,
		}
	elseif instance.Name == "Cable" then
		local count = instance:GetAttribute("Points")
		if type(count) ~= "number" or count < 2 then
			return
		end
		local points, lengths, total = {}, {}, 0
		for index = 1, count do
			local point = instance:GetAttribute("P" .. index)
			if typeof(point) ~= "Vector3" then
				return
			end
			points[index] = point
			if index > 1 then
				local length = (point - points[index - 1]).Magnitude
				lengths[index - 1] = length
				total += length
			end
		end
		local glow = instance:GetAttribute("Glow")
		cables[instance] = {
			points = points,
			lengths = lengths,
			total = total,
			glow = if typeof(glow) == "Color3" then glow else Color3.fromRGB(56, 232, 255),
			offset = rng:NextNumber(0, math.max(total, 1)),
		}
	end
end

function Ambience.scan(root: Instance)
	for _, d in root:GetDescendants() do
		Ambience.track(d)
	end
end

-- Point du câble à une distance donnée depuis son départ.
function Ambience.cablePoint(cable: Cable, distance: number): Vector3
	local remaining = distance % math.max(cable.total, 1e-6)
	for index, length in cable.lengths do
		if remaining <= length then
			local a, b = cable.points[index], cable.points[index + 1]
			return a:Lerp(b, if length > 0 then remaining / length else 0)
		end
		remaining -= length
	end
	return cable.points[#cable.points]
end

local function pulsePart(cable: Cable): BasePart
	local p = Instance.new("Part")
	p.Name = "CablePulse"
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.new(0.55, 0.55, 0.55)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = cable.glow
	p.Transparency = 0.25
	p.Parent = folder
	return p
end

local function nightLevel(): number
	local night = Lighting:GetAttribute("Night")
	return if type(night) == "number" then math.clamp(night, 0, 1) else 0
end

-- Une étape d'animation autour de la caméra (appelée à chaque image ; testable).
function Ambience.update(dt: number, cameraPosition: Vector3)
	clock += dt
	local range = Ambience.Range
	local night = nightLevel()
	local dustColor = Ambience.DustDay:Lerp(Ambience.DustNight, night)

	-- poussière : suit la caméra, face au vent
	-- repère dont l'axe X (face Right) suit le vent
	local facing = CFrame.lookAt(Vector3.zero, Vector3.new(Ambience.Wind.Z, 0, -Ambience.Wind.X))
	if dustPart then
		dustPart.CFrame = CFrame.new(cameraPosition + Vector3.new(0, 4, 0)) * facing
		local e = dustPart:FindFirstChildOfClass("ParticleEmitter")
		if e then
			e.Color = ColorSequence.new(dustColor)
		end
	end
	if wispPart then
		wispPart.CFrame = CFrame.new(cameraPosition.X, 1, cameraPosition.Z) * facing
		local e = wispPart:FindFirstChildOfClass("ParticleEmitter")
		if e then
			e.Color = ColorSequence.new(dustColor)
		end
	end

	-- arbres : léger balancement du feuillage autour du pied
	for tree, info in trees do
		if tree.Parent == nil then
			trees[tree] = nil
		elseif (info.position - cameraPosition).Magnitude < range then
			local t = clock * 1.4 + info.phase
			info.crown:PivotTo(info.pivot * CFrame.Angles(math.sin(t * 0.8) * 0.02, 0, math.sin(t) * 0.03))
		end
	end

	-- cristaux : respiration lumineuse lente
	for cluster, info in crystals do
		if cluster.Parent == nil then
			crystals[cluster] = nil
		elseif (info.position - cameraPosition).Magnitude < range then
			local k = 0.5 + 0.5 * math.sin(clock * 2.2 + info.phase)
			for index, p in info.parts do
				p.Transparency = math.clamp(info.base[index] + 0.3 * k, 0, 0.9)
			end
		end
	end

	-- spécimens qui flottent dans leur cuve, hologrammes qui tournent
	for model, info in movers do
		if model.Parent == nil then
			movers[model] = nil
		elseif (info.position - cameraPosition).Magnitude < range then
			if info.spin then
				model:PivotTo(info.pivot * CFrame.Angles(0, clock * info.spin, 0))
			else
				local t = clock * 0.9 + info.phase
				model:PivotTo(info.pivot * CFrame.new(0, math.sin(t) * 0.35, 0) * CFrame.Angles(0, math.sin(t * 0.5) * 0.25, 0))
			end
		end
	end

	-- câbles : une impulsion lumineuse court vers le coffre
	for cable, info in cables do
		if cable.Parent == nil then
			if info.pulse then
				info.pulse:Destroy()
			end
			cables[cable] = nil
		else
			local near = (info.points[1] - cameraPosition).Magnitude < range
			if near then
				local pulse = info.pulse or pulsePart(info)
				info.pulse = pulse
				pulse.Parent = folder
				pulse.CFrame = CFrame.new(Ambience.cablePoint(info, clock * Ambience.PulseSpeed + info.offset) + Vector3.new(0, 0.2, 0))
			elseif info.pulse then
				info.pulse.Parent = nil
			end
		end
	end
end

-- Poussière sous les pas : active quand un personnage marche sur le sable.
function Ambience.updateFootsteps(cameraPosition: Vector3)
	local night = nightLevel()
	local color = ColorSequence.new(Ambience.DustDay:Lerp(Ambience.DustNight, night))
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if character and humanoid and root and root:IsA("BasePart") then
			local emitter = footsteps[character]
			if not emitter or emitter.Parent == nil then
				emitter = footstepEmitter(root)
				footsteps[character] = emitter
			end
			local moving = humanoid.MoveDirection.Magnitude > 0.1 and DUSTY_FLOORS[humanoid.FloorMaterial] == true
			local near = (root.Position - cameraPosition).Magnitude < Ambience.Range
			emitter.Rate = if moving and near then 14 else 0
			emitter.Color = color
		end
	end
	for character in footsteps do
		if character.Parent == nil then
			footsteps[character] = nil
		end
	end
end

function Ambience.counts(): (number, number, number, number)
	local t, c, k, m = 0, 0, 0, 0
	for _ in movers do
		m += 1
	end
	for _ in trees do
		t += 1
	end
	for _ in crystals do
		c += 1
	end
	for _ in cables do
		k += 1
	end
	return t, c, k, m
end

function Ambience.init()
	local f = Instance.new("Folder")
	f.Name = "Ambience"
	f.Parent = Workspace
	folder = f
	dustPart = buildDust()
	wispPart = buildWisps()
	;(dustPart :: Part).Parent = f
	;(wispPart :: Part).Parent = f
	Ambience.scan(Workspace)
	Workspace.DescendantAdded:Connect(Ambience.track)
	local stepTimer = 0
	RunService.Heartbeat:Connect(function(dt)
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local position = camera.CFrame.Position
		Ambience.update(dt, position)
		stepTimer += dt
		if stepTimer > 0.2 then
			stepTimer = 0
			Ambience.updateFootsteps(position)
		end
	end)
end

return Ambience
