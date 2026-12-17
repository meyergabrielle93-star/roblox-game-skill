--[[
	SeasonDecor — décor de Noël posé sur la carte pendant la saison (retiré automatiquement après) :
	  - un grand sapin hologramme dans la station (sans collision), avec boules et étoile ;
	  - de la neige sur le haut des rochers et des aiguilles de roche, et sur les plaques de sable ;
	  - des guirlandes lumineuses sur les clôtures des bases, des couronnes sur les portails ;
	  - des lampadaires et piliers rayés en sucre d'orge ;
	  - des petits sapins, des bonshommes de neige (station) et des cadeaux (boutique).
	La neige qui tombe et le traîneau du Père Noël dans le ciel sont gérés par chaque client
	(SkyController), selon l'attribut Season de Workspace.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)
local PlanetTerrain = require(script.Parent.PlanetTerrain)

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
				CFrame = CFrame.new(base + Vector3.new(math.cos(angle) * radius, y - 0.9, math.sin(angle) * radius)),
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
		CFrame = CFrame.new(base + Vector3.new(0, 2.5 + levels * 3.2, 0)),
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
		if rock:IsA("Part") and rock.Shape == Enum.PartType.Ball and rock.Name == "Rock" then
			-- galet rond : une boule de neige un peu plus petite, remontée, dépasse en calotte
			local r = rock.Size.X / 2
			part(folder, {
				Name = "SnowCap",
				Shape = Enum.PartType.Ball,
				Size = Vector3.one * r * 1.9,
				CFrame = CFrame.new(rock.CFrame.Position + Vector3.new(0, r * 0.18, 0)),
				Color = SNOW,
				Material = Enum.Material.Snow,
				CanCollide = false,
			})
		elseif rock:IsA("BasePart") and (rock.Name == "Rock" or rock.Name == "SpireTop") then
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

-- Sapin de l'Arène : remplace le drapeau pendant la saison (ArenaService le pose et le retire).
-- La guirlande et l'étoile prennent la couleur de l'équipe qui le tient (SeasonDecor.paintFlagTree).
SeasonDecor.TreeHeight = 30
SeasonDecor.TreeFree = Color3.fromRGB(255, 205, 80)

function SeasonDecor.buildFlagTree(center: Vector3): Model
	local model = Instance.new("Model")
	model.Name = "ChristmasTree"
	local base = center + Vector3.new(0, 2.6, 0) -- sur le podium
	local function vertical(name: string, y: number, height: number, width: number, props: { [string]: any })
		props.Name = name
		props.Shape = Enum.PartType.Cylinder
		props.Size = Vector3.new(height, width, width)
		props.CFrame = CFrame.new(base + Vector3.new(0, y, 0)) * CFrame.Angles(0, 0, math.rad(90))
		return part(model, props)
	end
	vertical("Trunk", 2, 4, 2.2, { Color = Color3.fromRGB(96, 62, 40), Material = Enum.Material.Wood, CanCollide = true })
	local levels = 7
	local greens = { Color3.fromRGB(34, 104, 62), Color3.fromRGB(40, 118, 70) }
	for level = 1, levels do
		local t = (level - 1) / (levels - 1)
		local width = 15 - t * 12
		local y = 4.5 + (level - 1) * 3.3
		vertical("TreeLayer", y, 3.4, width, { Color = greens[level % 2 + 1], Material = Enum.Material.Grass })
		-- neige sur le bord de chaque étage
		vertical("TreeSnow", y + 1.75, 0.3, width * 0.86, { Color = SNOW, Material = Enum.Material.Snow })
		-- boules
		local count = math.max(4, math.floor(width * 0.7))
		for index = 1, count do
			local angle = (index / count) * math.pi * 2 + level * 0.7
			local radius = width / 2
			part(model, {
				Name = "Ornament",
				Shape = Enum.PartType.Ball,
				Size = Vector3.new(1, 1, 1),
				CFrame = CFrame.new(base + Vector3.new(math.cos(angle) * radius, y - 1.2, math.sin(angle) * radius)),
				Color = ORNAMENTS[(index + level) % #ORNAMENTS + 1],
				Material = Enum.Material.Glass,
			})
		end
		-- guirlande lumineuse (couleur de l'équipe)
		local lights = math.max(6, math.floor(width * 1.2))
		for index = 1, lights do
			local angle = (index / lights) * math.pi * 2 - level * 0.4
			local radius = width / 2 + 0.15
			part(model, {
				Name = "Garland",
				Shape = Enum.PartType.Ball,
				Size = Vector3.new(0.45, 0.45, 0.45),
				CFrame = CFrame.new(base + Vector3.new(math.cos(angle) * radius, y + 0.2 + math.sin(index * 1.3) * 0.5, math.sin(angle) * radius)),
				Color = SeasonDecor.TreeFree,
				Material = Enum.Material.Neon,
			})
		end
	end
	local star = part(model, {
		Name = "Star",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(2.6, 2.6, 2.6),
		CFrame = CFrame.new(base + Vector3.new(0, SeasonDecor.TreeHeight - 1, 0)),
		Color = SeasonDecor.TreeFree,
		Material = Enum.Material.Neon,
	})
	local light = Instance.new("PointLight")
	light.Color = star.Color
	light.Range = 30
	light.Brightness = 1.5
	light.Parent = star
	-- cadeaux au pied du sapin (sans collision)
	local gifts = {
		{ 4.5, 0, Color3.fromRGB(200, 50, 60) },
		{ -4, 2.5, Color3.fromRGB(60, 140, 220) },
		{ 1, -5, Color3.fromRGB(240, 200, 70) },
		{ -2.5, -3.5, Color3.fromRGB(110, 200, 120) },
	}
	for index, gift in gifts do
		local size = 1.6 + (index % 2) * 0.6
		local cf = CFrame.new(base + Vector3.new(gift[1], size / 2, gift[2])) * CFrame.Angles(0, index * 0.6, 0)
		part(model, { Name = "Gift", Size = Vector3.new(size, size, size), CFrame = cf, Color = gift[3], Material = Enum.Material.SmoothPlastic })
		part(model, { Name = "Ribbon", Size = Vector3.new(size + 0.05, size + 0.05, 0.3), CFrame = cf, Color = Color3.fromRGB(250, 245, 235), Material = Enum.Material.Fabric })
	end
	model.PrimaryPart = star
	return model
end

-- Guirlande et étoile aux couleurs de l'équipe qui tient le sapin (doré s'il est libre).
function SeasonDecor.paintFlagTree(tree: Model, color: Color3?)
	local tint = color or SeasonDecor.TreeFree
	for _, d in tree:GetDescendants() do
		if d:IsA("BasePart") and (d.Name == "Garland" or d.Name == "Star") then
			d.Color = tint
		elseif d:IsA("PointLight") then
			d.Color = tint
		end
	end
end

-- Pose le décor de Noël (une seule fois). Renvoie le dossier créé.
-- ===== Décor de Noël en plus (tout est sans collision et transparent aux tirs) =====

local RED = Color3.fromRGB(205, 45, 55)
local PINE = Color3.fromRGB(38, 108, 66)
local BULBS = {
	Color3.fromRGB(255, 80, 80),
	Color3.fromRGB(255, 205, 90),
	Color3.fromRGB(110, 220, 140),
	Color3.fromRGB(120, 180, 255),
}

-- Parcourt la carte (World) et les bases (Workspace.Plots, rangées à part).
local function each(world: Instance, name: string, fn: (BasePart) -> ())
	local roots = { world }
	local plots = world.Parent and world.Parent:FindFirstChild("Plots")
	if plots then
		table.insert(roots, plots)
	end
	for _, root in roots do
		for _, descendant in root:GetDescendants() do
			if descendant:IsA("BasePart") and descendant.Name == name then
				fn(descendant)
			end
		end
	end
end

-- Couronne verte avec boules rouges et nœud, posée à plat contre une face (cf = centre, regard = -Z).
local function wreath(parent: Instance, cf: CFrame, radius: number)
	local count = 14
	for index = 1, count do
		local angle = index / count * math.pi * 2
		part(parent, {
			Name = "Wreath",
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * radius * 0.55,
			CFrame = cf * CFrame.new(math.cos(angle) * radius, math.sin(angle) * radius, 0),
			Color = PINE,
			Material = Enum.Material.Grass,
		})
		if index % 3 == 0 then
			part(parent, {
				Name = "WreathBerry",
				Shape = Enum.PartType.Ball,
				Size = Vector3.one * radius * 0.22,
				CFrame = cf * CFrame.new(math.cos(angle) * radius, math.sin(angle) * radius, -radius * 0.25),
				Color = RED,
				Material = Enum.Material.Glass,
			})
		end
	end
	for _, side in { -1, 1 } do
		part(parent, {
			Name = "Bow",
			Size = Vector3.new(radius * 0.7, radius * 0.45, 0.2),
			CFrame = cf * CFrame.new(side * radius * 0.35, -radius, -radius * 0.3) * CFrame.Angles(0, 0, math.rad(side * 20)),
			Color = RED,
			Material = Enum.Material.Fabric,
		})
	end
end

-- Lampadaires des allées et piliers des portails : rayures de sucre d'orge.
local function candyStripes(parent: Instance, pole: BasePart, bands: number)
	local size = pole.Size
	local width = math.max(size.X, size.Z) + 0.12
	local step = size.Y / (bands * 2)
	for index = 1, bands do
		local y = -size.Y / 2 + step * (index * 2 - 1) + step / 2
		part(parent, {
			Name = "CandyStripe",
			Size = Vector3.new(width, step * 0.8, width),
			CFrame = pole.CFrame * CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.rad(12)),
			Color = RED,
			Material = Enum.Material.SmoothPlastic,
		})
	end
end

local function lampsAndGates(parent: Instance, world: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "CandyCanes"
	each(world, "LampPost", function(pole)
		-- seule la partie au-dessus du sol est rayée (le poteau descend sous l'allée)
		local visible = Instance.new("Part")
		visible.Size = Vector3.new(pole.Size.X, 4.6, pole.Size.Z)
		visible.CFrame = pole.CFrame * CFrame.new(0, pole.Size.Y / 2 - 2.3, 0)
		candyStripes(folder, visible, 4)
		visible:Destroy()
	end)
	each(world, "GatePillar", function(pillar)
		candyStripes(folder, pillar, 6)
		-- une couronne sur chaque face du pilier (dedans et dehors)
		for _, face in { -1, 1 } do
			local cf = pillar.CFrame * CFrame.new(0, pillar.Size.Y / 2 - 3.4, face * (pillar.Size.Z / 2 + 0.25))
			wreath(folder, cf * CFrame.Angles(0, if face > 0 then math.pi else 0, 0), 1.3)
		end
	end)
	folder.Parent = parent
end

-- Guirlandes lumineuses le long du haut des clôtures des bases.
local function fenceLights(parent: Instance, world: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "FenceLights"
	local index = 0
	each(world, "FenceCap", function(cap)
		local alongX = cap.Size.X >= cap.Size.Z
		local length = if alongX then cap.Size.X else cap.Size.Z
		local bulbs = math.max(1, math.floor(length / 6))
		for bulb = 0, bulbs do
			local t = -length / 2 + bulb * (length / bulbs)
			local sag = math.sin(bulb * 1.7) * 0.12
			index += 1
			part(folder, {
				Name = "Bulb",
				Shape = Enum.PartType.Ball,
				Size = Vector3.new(0.55, 0.55, 0.55),
				CFrame = cap.CFrame * CFrame.new(if alongX then t else 0, 0.42 + sag, if alongX then 0 else t),
				Color = BULBS[index % #BULBS + 1],
				Material = Enum.Material.Neon,
			})
		end
	end)
	folder.Parent = parent
end

-- Petit sapin enneigé et décoré (position au sol).
local function smallTree(parent: Instance, base: Vector3, height: number, seed: number)
	local model = Instance.new("Model")
	model.Name = "SmallTree"
	part(model, {
		Name = "Trunk",
		Size = Vector3.new(height * 0.12, height * 0.2, height * 0.12),
		CFrame = CFrame.new(base + Vector3.new(0, height * 0.1, 0)),
		Color = Color3.fromRGB(96, 62, 40),
		Material = Enum.Material.Wood,
	})
	local levels = 3
	for level = 1, levels do
		local t = (level - 1) / levels
		local width = height * (0.7 - t * 0.45)
		local y = height * (0.3 + t * 0.6)
		local layerCf = CFrame.new(base + Vector3.new(0, y, 0)) * CFrame.Angles(0, 0, math.rad(90))
		part(model, {
			Name = "TreeLayer",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(height * 0.22, width, width),
			CFrame = layerCf,
			Color = PINE,
			Material = Enum.Material.Grass,
		})
		part(model, {
			Name = "TreeSnow",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.2, width * 0.85, width * 0.85),
			CFrame = layerCf * CFrame.new(height * 0.115, 0, 0),
			Color = SNOW,
			Material = Enum.Material.Snow,
		})
		for ball = 1, 4 do
			local angle = ball / 4 * math.pi * 2 + level + seed
			part(model, {
				Name = "Ornament",
				Shape = Enum.PartType.Ball,
				Size = Vector3.one * math.max(0.4, height * 0.07),
				CFrame = CFrame.new(base + Vector3.new(math.cos(angle) * width / 2, y - height * 0.08, math.sin(angle) * width / 2)),
				Color = ORNAMENTS[(ball + level + seed) % #ORNAMENTS + 1],
				Material = Enum.Material.Neon,
			})
		end
	end
	part(model, {
		Name = "Star",
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * math.max(0.6, height * 0.1),
		CFrame = CFrame.new(base + Vector3.new(0, height * 1.02, 0)),
		Color = Color3.fromRGB(255, 215, 90),
		Material = Enum.Material.Neon,
	})
	model.Parent = parent
end

-- Bonhomme de neige (regarde vers `facing`).
local function snowman(parent: Instance, base: Vector3, facing: Vector3)
	local model = Instance.new("Model")
	model.Name = "Snowman"
	local look = CFrame.lookAt(base, base + Vector3.new(facing.X, 0, facing.Z))
	local function ball(y: number, size: number)
		part(model, {
			Name = "SnowBall",
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * size,
			CFrame = look * CFrame.new(0, y, 0),
			Color = SNOW,
			Material = Enum.Material.Snow,
		})
	end
	ball(1.6, 3.4)
	ball(4.1, 2.6)
	ball(6.1, 1.9)
	part(model, { Name = "Nose", Size = Vector3.new(0.25, 0.25, 0.9), CFrame = look * CFrame.new(0, 6.1, -1.25), Color = Color3.fromRGB(240, 130, 40), Material = Enum.Material.SmoothPlastic })
	for _, side in { -1, 1 } do
		part(model, { Name = "Eye", Shape = Enum.PartType.Ball, Size = Vector3.one * 0.3, CFrame = look * CFrame.new(side * 0.35, 6.4, -0.85), Color = Color3.fromRGB(30, 30, 36), Material = Enum.Material.SmoothPlastic })
		part(model, { Name = "Arm", Size = Vector3.new(2.2, 0.18, 0.18), CFrame = look * CFrame.new(side * 2.2, 4.6, 0) * CFrame.Angles(0, 0, math.rad(side * 25)), Color = Color3.fromRGB(96, 62, 40), Material = Enum.Material.Wood })
	end
	part(model, { Name = "Scarf", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.45, 2.3, 2.3), CFrame = look * CFrame.new(0, 5.2, 0) * CFrame.Angles(0, 0, math.rad(90)), Color = RED, Material = Enum.Material.Fabric })
	part(model, { Name = "Hat", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1.3, 1.4, 1.4), CFrame = look * CFrame.new(0, 7.5, 0) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(30, 30, 36), Material = Enum.Material.SmoothPlastic })
	part(model, { Name = "HatBrim", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.15, 2.2, 2.2), CFrame = look * CFrame.new(0, 6.9, 0) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(30, 30, 36), Material = Enum.Material.SmoothPlastic })
	model.Parent = parent
end

-- Pile de cadeaux.
local function gifts(parent: Instance, base: Vector3, seed: number)
	local model = Instance.new("Model")
	model.Name = "GiftPile"
	local boxColors = { RED, Color3.fromRGB(60, 150, 90), Color3.fromRGB(90, 130, 220), Color3.fromRGB(240, 200, 80) }
	local rng = Random.new(seed)
	for index = 1, 4 do
		local size = rng:NextNumber(1.2, 2.2)
		local angle = index / 4 * math.pi * 2 + rng:NextNumber(0, 0.6)
		local offset = if index == 4 then Vector3.new(0, 0, 0) else Vector3.new(math.cos(angle) * 1.6, 0, math.sin(angle) * 1.6)
		local y = if index == 4 then 2.2 + size / 2 else size / 2
		local cf = CFrame.new(base + offset + Vector3.new(0, y, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
		part(model, { Name = "Gift", Size = Vector3.one * size, CFrame = cf, Color = boxColors[index], Material = Enum.Material.SmoothPlastic })
		part(model, { Name = "Ribbon", Size = Vector3.new(size + 0.06, size + 0.06, size * 0.22), CFrame = cf, Color = Color3.fromRGB(250, 245, 240), Material = Enum.Material.Fabric })
		part(model, { Name = "Ribbon", Size = Vector3.new(size * 0.22, size + 0.06, size + 0.06), CFrame = cf, Color = Color3.fromRGB(250, 245, 240), Material = Enum.Material.Fabric })
	end
	model.Parent = parent
end

-- Neige au sol, sur les plaques de terrain (déjà placées loin des zones de jeu),
-- avec un petit sapin sur une plaque sur trois.
-- Neige au sol : un voile blanc posé sur les facettes marquées SnowCover (même forme,
-- un peu au-dessus), et des petits sapins sur les plaques de neige.
local function snowGround(parent: Instance, world: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "SnowGround"
	local index = 0
	-- sol en Terrain (dans Roblox) : le sable des plaques et le haut des gros rochers deviennent
	-- de la neige (retirée par SeasonDecor.remove), avec un petit sapin sur une plaque sur six
	if PlanetTerrain.terrain then
		local ok, err = pcall(PlanetTerrain.setSnow, true)
		if not ok then
			warn("[SeasonDecor] neige sur le Terrain impossible : " .. tostring(err))
		end
		for _, center in PlanetTerrain.snowCells do
			index += 1
			if index % 6 == 0 then
				local ground = if PlanetTerrain.field then PlanetTerrain.heightAt(PlanetTerrain.field, center.X, center.Z) else 0
				smallTree(folder, Vector3.new(center.X, ground - 0.3, center.Z), 9 + (index % 4) * 2, index)
			end
		end
		folder.Parent = parent
		return
	end
	for _, facet in world:GetDescendants() do
		if facet:IsA("WedgePart") and facet.Name == "Facet" and facet:GetAttribute("SnowCover") then
			index += 1
			local right = facet.CFrame.RightVector
			local normal = if right.Y >= 0 then right else -right
			local snow = facet:Clone()
			snow.Name = "SnowPatch"
			snow:SetAttribute("SnowCover", nil)
			snow.Size = Vector3.new(0.2, facet.Size.Y, facet.Size.Z)
			snow.CFrame = facet.CFrame + normal * (facet.Size.X / 2 + 0.02)
			snow.Color = SNOW
			snow.Material = Enum.Material.Snow
			snow.CanCollide = false
			snow.CanQuery = false
			snow.CanTouch = false
			snow.Parent = folder
			-- un petit sapin de temps en temps, au centre de la plaque (sur le sol)
			if index % 6 == 0 then
				local top = snow.CFrame.Position + normal * 0.1
				smallTree(folder, Vector3.new(top.X, top.Y - 0.2, top.Z), 9 + (index % 4) * 2, index)
			end
		end
	end
	folder.Parent = parent
end

-- Station : deux bonshommes de neige ; boutique : sapins et cadeaux tout autour.
local function hubAndShop(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "HubShopDecor"
	local hx, hz = Config.hubCenter()
	local hub = Vector3.new(hx, 1, hz)
	local away = math.rad(Config.HubAngleDegrees)
	for _, offset in { -100, 100 } do
		local angle = away + math.rad(offset)
		local at = hub + Vector3.new(math.cos(angle) * 34, 0, math.sin(angle) * 34)
		snowman(folder, at, hub - at)
	end
	local sx, sz = Config.shopCenter()
	local shop = Vector3.new(sx, 0, sz)
	local axis = math.atan2(-shop.Z, -shop.X)
	for index, offset in { 65, 115, 245, 295 } do
		local angle = axis + math.rad(offset)
		local at = shop + Vector3.new(math.cos(angle), 0, math.sin(angle)) * (Config.Shop.radius + 6.5)
		smallTree(folder, at, 11, index)
		local beside = angle + math.rad(if offset < 180 then 12 else -12)
		gifts(folder, shop + Vector3.new(math.cos(beside), 0, math.sin(beside)) * (Config.Shop.radius + 7), index * 7)
	end
	folder.Parent = parent
end

function SeasonDecor.build(world: Instance): Folder
	local existing = world:FindFirstChild("SeasonDecor")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "SeasonDecor"
	buildTree(folder)
	snowCaps(folder, world)
	lampsAndGates(folder, world)
	fenceLights(folder, world)
	snowGround(folder, world)
	hubAndShop(folder)
	folder.Parent = world
	return folder
end

function SeasonDecor.remove(world: Instance)
	local existing = world:FindFirstChild("SeasonDecor")
	if existing then
		existing:Destroy()
		if PlanetTerrain.terrain then
			local ok, err = pcall(PlanetTerrain.setSnow, false)
			if not ok then
				warn("[SeasonDecor] retrait de la neige du Terrain impossible : " .. tostring(err))
			end
		end
	end
end

return SeasonDecor
