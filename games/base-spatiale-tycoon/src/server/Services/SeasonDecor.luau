--[[
	SeasonDecor — décor de Noël posé sur la carte pendant la saison (retiré automatiquement après) :
	  - un grand sapin hologramme dans la station (sans collision), avec boules et étoile ;
	  - de la neige sur le haut des rochers et des aiguilles de roche.
	La neige qui tombe et le traîneau du Père Noël dans le ciel sont gérés par chaque client
	(SkyController), selon l'attribut Season de Workspace.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)

local SeasonDecor = {}

local SNOW = Color3.fromRGB(240, 244, 250)
local TREE = Color3.fromRGB(60, 200, 120)
local ORNAMENTS = {
	Color3.fromRGB(230, 60, 70),
	Color3.fromRGB(255, 205, 80),
	Color3.fromRGB(110, 190, 255),
	Color3.fromRGB(240, 240, 255),
}

local function part(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(p :: any)[key] = value
	end
	p.Parent = parent
	return p
end

-- Position du sapin : au fond de la station, entre les deux panneaux, derrière le point d'apparition.
function SeasonDecor.treePosition(): Vector3
	local x, z = Config.hubCenter()
	local angle = math.rad(Config.HubAngleDegrees)
	return Vector3.new(x + math.cos(angle) * 24, 1, z + math.sin(angle) * 24)
end

local function buildTree(parent: Instance)
	local model = Instance.new("Model")
	model.Name = "HoloTree"
	local base = SeasonDecor.treePosition()
	-- pied
	part(model, {
		Name = "Pedestal",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, 9, 9),
		CFrame = CFrame.new(base + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(70, 75, 90),
		Material = Enum.Material.Metal,
		CanCollide = true,
	})
	-- étages du sapin (disques hologrammes de plus en plus petits)
	local levels = 6
	for level = 1, levels do
		local t = (level - 1) / (levels - 1)
		local width = 16 - t * 12
		local y = 2.5 + (level - 1) * 3.2
		part(model, {
			Name = "Layer" .. level,
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(2.6, width, width),
			CFrame = CFrame.new(base + Vector3.new(0, y, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color = TREE,
			Material = Enum.Material.ForceField,
			Transparency = 0.15,
		})
		-- boules autour de l'étage
		local count = math.max(3, math.floor(width * 0.6))
		for index = 1, count do
			local angle = (index / count) * math.pi * 2 + level
			local radius = width / 2 - 0.2
			part(model, {
				Name = "Ornament",
				Shape = Enum.PartType.Ball,
				Size = Vector3.new(0.9, 0.9, 0.9),
				Position = base + Vector3.new(math.cos(angle) * radius, y - 0.9, math.sin(angle) * radius),
				Color = ORNAMENTS[(index + level) % #ORNAMENTS + 1],
				Material = Enum.Material.Neon,
			})
		end
	end
	-- étoile
	local star = part(model, {
		Name = "Star",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(2.4, 2.4, 2.4),
		Position = base + Vector3.new(0, 2.5 + levels * 3.2, 0),
		Color = Color3.fromRGB(255, 215, 90),
		Material = Enum.Material.Neon,
	})
	local light = Instance.new("PointLight")
	light.Color = star.Color
	light.Range = 24
	light.Brightness = 1.2
	light.Parent = star
	local sparkles = Instance.new("ParticleEmitter")
	sparkles.Name = "Sparkles"
	sparkles.Rate = 6
	sparkles.Lifetime = NumberRange.new(1, 2)
	sparkles.Speed = NumberRange.new(1, 3)
	sparkles.SpreadAngle = Vector2.new(180, 180)
	sparkles.LightEmission = 1
	sparkles.Size = NumberSequence.new(0.25)
	sparkles.Color = ColorSequence.new(Color3.fromRGB(255, 230, 150))
	sparkles.Parent = star
	model.Parent = parent
end

-- Neige sur le haut des rochers (pièces fines, sans collision).
local function snowCaps(parent: Instance, world: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "SnowCaps"
	for _, rock in world:GetDescendants() do
		if rock:IsA("BasePart") and (rock.Name == "Rock" or rock.Name == "SpireTop") then
			local size = rock.Size
			part(folder, {
				Name = "SnowCap",
				Size = Vector3.new(size.X * 0.9, 0.35, size.Z * 0.9),
				CFrame = rock.CFrame * CFrame.new(0, size.Y / 2 + 0.1, 0),
				Color = SNOW,
				Material = Enum.Material.Snow,
			})
		end
	end
	folder.Parent = parent
end

-- Pose le décor de Noël (une seule fois). Renvoie le dossier créé.
function SeasonDecor.build(world: Instance): Folder
	local existing = world:FindFirstChild("SeasonDecor")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "SeasonDecor"
	buildTree(folder)
	snowCaps(folder, world)
	folder.Parent = world
	return folder
end

function SeasonDecor.remove(world: Instance)
	local existing = world:FindFirstChild("SeasonDecor")
	if existing then
		existing:Destroy()
	end
end

return SeasonDecor
