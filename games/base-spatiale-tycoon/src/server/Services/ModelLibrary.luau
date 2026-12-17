--[[
	ModelLibrary — fabrique les modèles 3D de chaque objet à partir de pièces simples.

	Aucun modèle à importer : tout est construit par code. Pour remplacer un bâtiment
	par ton propre modèle, place un Model portant le même nom que l'objet (ex. "dome")
	dans ServerStorage > CustomModels. Son pivot sera placé au centre de l'emprise de
	l'objet, au niveau du sol (voir README).
]]

local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)
local SoftLight = require(Shared.SoftLight)
local Research = require(Shared.Research)
local DecorModels = require(script.Parent.DecorModels)
local TowerModels = require(script.Parent.TowerModels)
local Soften = require(script.Parent.Soften)
local Detailing = require(script.Parent.Detailing)
local Realism = require(script.Parent.Realism)

local ModelLibrary = {}

local Layout = Items.Layout

ModelLibrary.TierColors = {
	Color3.fromRGB(210, 215, 225),
	Color3.fromRGB(0, 190, 255),
	Color3.fromRGB(175, 95, 255),
	Color3.fromRGB(255, 195, 40),
}

local DARK = Color3.fromRGB(45, 50, 60)
local MID = Color3.fromRGB(110, 116, 128)
local LIGHT = Color3.fromRGB(205, 210, 220)
local GLASS = Color3.fromRGB(150, 210, 255)

-- Outils de construction --------------------------------------------------------

type PartProps = {
	Name: string?,
	Size: Vector3,
	CFrame: CFrame,
	Color: Color3?,
	Material: Enum.Material?,
	Shape: Enum.PartType?,
	Transparency: number?,
	Reflectance: number?,
	CanCollide: boolean?,
	CastShadow: boolean?,
}

local function part(parent: Instance, props: PartProps): Part
	local p = Instance.new("Part")
	p.Name = props.Name or "Part"
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props.Shape then
		p.Shape = props.Shape
	end
	p.Size = props.Size
	p.CFrame = props.CFrame
	p.Color = props.Color or MID
	p.Material = props.Material or Enum.Material.SmoothPlastic
	p.Transparency = props.Transparency or 0
	p.Reflectance = props.Reflectance or 0
	if props.CanCollide ~= nil then
		p.CanCollide = props.CanCollide
	end
	if props.CastShadow ~= nil then
		p.CastShadow = props.CastShadow
	end
	if props.CanCollide == false then
		p.CanQuery = false
		p.CanTouch = false
	end
	p.Parent = parent
	return p
end
ModelLibrary.part = part

-- Cylindre vertical (les cylindres Roblox sont couchés sur l'axe X par défaut).
local function vcyl(parent: Instance, cf: CFrame, height: number, diameter: number, props: { [string]: any }?): Part
	local merged: { [string]: any } = {}
	local source: { [string]: any } = props or {}
	for k, v in source do
		merged[k] = v
	end
	merged.Shape = Enum.PartType.Cylinder
	merged.Size = Vector3.new(height, diameter, diameter)
	merged.CFrame = cf * CFrame.Angles(0, 0, math.rad(90))
	return part(parent, merged :: any)
end
ModelLibrary.vcyl = vcyl

local function ball(parent: Instance, cf: CFrame, diameter: number, props: { [string]: any }?): Part
	local merged: { [string]: any } = {}
	local source: { [string]: any } = props or {}
	for k, v in source do
		merged[k] = v
	end
	merged.Shape = Enum.PartType.Ball
	merged.Size = Vector3.new(diameter, diameter, diameter)
	merged.CFrame = cf
	return part(parent, merged :: any)
end
ModelLibrary.ball = ball

local function light(parent: Instance, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = SoftLight.cap(brightness)
	l.Shadows = false
	l.Parent = parent
end

--[[
	Style « néon discret » : le néon est réservé aux petits voyants.
	Toute pièce néon plus grande qu'un voyant (bandes, anneaux, rails) devient du métal peint
	de la même couleur : la couleur reste, le halo lumineux disparaît.
	Les lasers (pièces nommées "Laser" ou semi-transparentes) gardent leur éclat.
]]
local NEON_MAX_FACE = 3 -- studs² : au-delà, ce n'est plus un voyant
function ModelLibrary.calmNeon(root: Instance)
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and d.Material == Enum.Material.Neon and d.Name ~= "Laser" and d.Transparency == 0 then
			local size = d.Size
			local face = math.max(size.X * size.Y, size.Y * size.Z, size.X * size.Z)
			if face > NEON_MAX_FACE then
				d.Material = Enum.Material.Metal
			end
		end
	end
end

--[[
	Style réaliste : coque blanc cassé, bandes graphite, détails gris foncé.
	Les gris des recettes sont repeints (clair -> coque blanc cassé, moyen -> acier,
	foncé -> graphite) ; les couleurs franches (paliers, couleur de l'équipe, voyants),
	le verre, le néon, les champs de force et les pièces marquées KeepStyle restent tels quels.
]]
-- Style réaliste : peinture blanc cassé ternie, acier, graphite, béton ; voyants sobres.
ModelLibrary.Hull = Color3.fromRGB(214, 209, 198)
ModelLibrary.Steel = Color3.fromRGB(146, 146, 142)
ModelLibrary.Navy = Color3.fromRGB(54, 57, 62)
ModelLibrary.Band = Color3.fromRGB(86, 96, 108)
ModelLibrary.Concrete = Color3.fromRGB(156, 152, 146)
ModelLibrary.EnergyColor = Color3.fromRGB(122, 200, 220)
ModelLibrary.MoneyColor = Color3.fromRGB(222, 184, 100)
-- teintes déjà réalistes : la palette réaliste (Realism) les laisse telles quelles
ModelLibrary.Palette = { ModelLibrary.Hull, ModelLibrary.Steel, ModelLibrary.Navy, ModelLibrary.Band, ModelLibrary.Concrete }

local KEEP_MATERIALS = {
	[Enum.Material.Neon] = true,
	[Enum.Material.Glass] = true,
	[Enum.Material.ForceField] = true,
}
local PAINTED = { -- matières qui deviennent de la peinture lisse sur la coque blanche
	[Enum.Material.Metal] = true,
	[Enum.Material.Plastic] = true,
	[Enum.Material.SmoothPlastic] = true,
	[Enum.Material.Concrete] = true,
}

-- Teinte de remplacement d'un gris (nil : couleur gardée).
function ModelLibrary.restyleColor(color: Color3): Color3?
	local high = math.max(color.R, color.G, color.B)
	local low = math.min(color.R, color.G, color.B)
	if high <= 0 or (high - low) / high > 0.18 then
		return nil -- couleur franche
	end
	local luminance = 0.299 * color.R + 0.587 * color.G + 0.114 * color.B
	if luminance > 0.62 then
		return ModelLibrary.Hull
	elseif luminance > 0.33 then
		return ModelLibrary.Steel
	elseif luminance > 0.12 then
		return ModelLibrary.Navy
	end
	return nil -- noirs (écrans, ombres) gardés
end

function ModelLibrary.restyle(root: Instance, keepNames: { [string]: boolean }?)
	for _, d in root:GetDescendants() do
		if
			d:IsA("BasePart")
			and d.Transparency < 0.3
			and not KEEP_MATERIALS[d.Material]
			and d.Name ~= "Laser"
			and not d:GetAttribute("KeepStyle")
			and not (keepNames and keepNames[d.Name])
		then
			local color = ModelLibrary.restyleColor(d.Color)
			if color then
				d.Color = color
				if color == ModelLibrary.Hull and PAINTED[d.Material] then
					d.Material = Enum.Material.SmoothPlastic
				end
			end
		end
	end
end

local function newModel(name: string): Model
	local model = Instance.new("Model")
	model.Name = name
	return model
end

-- Recettes ------------------------------------------------------------------------
-- Chaque recette reçoit le repère de la base (o), l'objet et la couleur de la base.

type Recipe = (model: Model, o: CFrame, item: Items.Item, plotColor: Color3) -> ()

local recipes: { [string]: Recipe } = {}

-- Foreuse : une tour à côté du tapis, avec un bras et une buse au-dessus du tapis.
function recipes.dropper(model, o, item, _plotColor)
	local tierColor = ModelLibrary.TierColors[item.tier]
	local x, dz = item.x, item.z
	local lz = Layout.Lines[item.line :: number].z
	local base = part(model, {
		Name = "Base",
		Size = Vector3.new(6, 1.5, 6),
		CFrame = o * CFrame.new(x, 0.75, dz),
		Color = DARK,
		Material = Enum.Material.DiamondPlate,
	})
	model.PrimaryPart = base
	part(model, {
		Size = Vector3.new(4, 10, 4),
		CFrame = o * CFrame.new(x, 6.5, dz),
		Color = MID,
		Material = Enum.Material.Metal,
	})
	part(model, {
		Size = Vector3.new(4.4, 0.6, 4.4),
		CFrame = o * CFrame.new(x, 9, dz),
		Color = tierColor,
		Material = Enum.Material.Neon,
	})
	part(model, {
		Size = Vector3.new(4.4, 0.6, 4.4),
		CFrame = o * CFrame.new(x, 4, dz),
		Color = tierColor,
		Material = Enum.Material.Neon,
	})
	local armLength = math.abs(lz - dz) + 2
	part(model, {
		Size = Vector3.new(3, 1.6, armLength),
		CFrame = o * CFrame.new(x, 11, (dz + lz) / 2),
		Color = MID,
		Material = Enum.Material.Metal,
	})
	vcyl(model, o * CFrame.new(x, 9.4, lz), 2.4, 3, { Color = DARK, Material = Enum.Material.Metal })
	vcyl(model, o * CFrame.new(x, 8.15, lz), 0.4, 2, { Color = tierColor, Material = Enum.Material.Neon })
	-- foret décoratif
	vcyl(model, o * CFrame.new(x, 12.5, dz), 1.5, 2.4, { Color = tierColor, Material = Enum.Material.Neon })
	vcyl(model, o * CFrame.new(x, 14, dz), 1.5, 1.2, { Color = LIGHT, Material = Enum.Material.Metal })
end

-- Scanner : une arche au-dessus du tapis avec un rideau laser.
function recipes.upgrader(model, o, item, _plotColor)
	local tierColor = ModelLibrary.TierColors[item.tier]
	local x, lz = item.x, item.z
	local legA = part(model, {
		Name = "Base",
		Size = Vector3.new(1.5, 9, 1.5),
		CFrame = o * CFrame.new(x, 4.5, lz - 4.6),
		Color = MID,
		Material = Enum.Material.Metal,
	})
	model.PrimaryPart = legA
	part(model, {
		Size = Vector3.new(1.5, 9, 1.5),
		CFrame = o * CFrame.new(x, 4.5, lz + 4.6),
		Color = MID,
		Material = Enum.Material.Metal,
	})
	part(model, {
		Size = Vector3.new(3, 1.5, 11),
		CFrame = o * CFrame.new(x, 9.75, lz),
		Color = DARK,
		Material = Enum.Material.Metal,
	})
	part(model, {
		Size = Vector3.new(2, 0.6, 7),
		CFrame = o * CFrame.new(x, 8.7, lz),
		Color = tierColor,
		Material = Enum.Material.Neon,
	})
	part(model, {
		Name = "Laser",
		Size = Vector3.new(0.4, 4, 6),
		CFrame = o * CFrame.new(x, 6.3, lz),
		Color = tierColor,
		Material = Enum.Material.Neon,
		Transparency = 0.55,
		CanCollide = false,
		CastShadow = false,
	})
end

-- Ligne de production : tapis roulant + raffinerie.
function ModelLibrary.buildLine(parent: Instance, o: CFrame, lineIndex: number, plotColor: Color3): Model
	local model = newModel("Line" .. lineIndex)
	local lz = Layout.Lines[lineIndex].z
	local belt = Layout.Belt
	local length = belt.xMax - belt.xMin
	local centerX = (belt.xMin + belt.xMax) / 2

	local beltPart = part(model, {
		Name = "Belt",
		Size = Vector3.new(length, 1, belt.width),
		CFrame = o * CFrame.new(centerX, belt.topY - 0.5, lz),
		Color = Color3.fromRGB(30, 32, 38),
		Material = Enum.Material.Fabric,
	})
	-- Astuce Roblox : une pièce ancrée avec une vitesse fait avancer ce qui est posé dessus.
	beltPart.AssemblyLinearVelocity = o.RightVector * Config.BeltSpeed
	model.PrimaryPart = beltPart

	for _, side in { -1, 1 } do
		part(model, {
			Name = "Rail",
			Size = Vector3.new(length, 1.2, 0.5),
			CFrame = o * CFrame.new(centerX, belt.topY + 0.4, lz + side * (belt.width / 2 + 0.25)),
			Color = plotColor,
			Material = Enum.Material.Neon,
		})
	end
	local sx = belt.xMin + 4
	while sx < belt.xMax - 2 do
		part(model, {
			Size = Vector3.new(2, belt.topY - 1, belt.width - 1),
			CFrame = o * CFrame.new(sx, (belt.topY - 1) / 2, lz),
			Color = DARK,
			Material = Enum.Material.Metal,
		})
		sx += 12
	end

	-- Raffinerie
	local r = Layout.Refinery
	part(model, {
		Name = "Refinery",
		Size = Vector3.new(r.sizeX, 10, r.sizeZ),
		CFrame = o * CFrame.new(r.x, 5, lz),
		Color = LIGHT,
		Material = Enum.Material.Metal,
	})
	part(model, {
		Size = Vector3.new(r.sizeX + 0.2, 0.8, r.sizeZ + 0.2),
		CFrame = o * CFrame.new(r.x, 10, lz),
		Color = plotColor,
		Material = Enum.Material.Neon,
	})
	part(model, {
		Name = "Intake",
		Size = Vector3.new(0.4, 3.5, belt.width + 0.5),
		CFrame = o * CFrame.new(r.x - r.sizeX / 2 - 0.1, belt.topY + 1.5, lz),
		Color = Color3.fromRGB(255, 120, 30),
		Material = Enum.Material.Neon,
	})
	local chimney = vcyl(model, o * CFrame.new(r.x + 3, 14, lz + 3), 8, 3, { Color = DARK, Material = Enum.Material.Metal })
	local smoke = Instance.new("Smoke")
	smoke.Color = Color3.fromRGB(200, 200, 210)
	smoke.Opacity = 0.15
	smoke.RiseVelocity = 4
	smoke.Size = 2
	smoke.Parent = chimney

	local sign = Instance.new("BillboardGui")
	sign.Name = "Sign"
	sign.Size = UDim2.fromOffset(100, 24)
	sign.StudsOffsetWorldSpace = Vector3.new(0, 8, 0)
	sign.MaxDistance = 80
	sign.Parent = model:FindFirstChild("Refinery")
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = "Raffinerie " .. lineIndex
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.4
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.Parent = sign

	ModelLibrary.calmNeon(model)
	model.Parent = parent
	return model
end

function recipes.line(model, o, item, plotColor)
	local line = ModelLibrary.buildLine(model, o, item.line :: number, plotColor)
	model.PrimaryPart = line.PrimaryPart
end

function recipes.solar(model, o, item, _plotColor)
	local x, z = item.x, item.z
	local base = part(model, {
		Name = "Base",
		Size = Vector3.new(14, 0.4, 12),
		CFrame = o * CFrame.new(x, 0.2, z),
		Color = DARK,
		Material = Enum.Material.DiamondPlate,
	})
	model.PrimaryPart = base
	for _, ox in { -4.6, 0, 4.6 } do
		for _, oz in { -3, 3 } do
			vcyl(model, o * CFrame.new(x + ox, 1.4, z + oz), 2.4, 0.5, { Color = MID })
			part(model, {
				Size = Vector3.new(4.2, 0.3, 5),
				CFrame = o * CFrame.new(x + ox, 2.8, z + oz) * CFrame.Angles(math.rad(-25), 0, 0),
				Color = Color3.fromRGB(25, 40, 95),
				Material = Enum.Material.Glass,
				Reflectance = 0.25,
			})
		end
	end
end

function recipes.habitat(model, o, item, _plotColor)
	local tierColor = ModelLibrary.TierColors[item.tier]
	local x, z = item.x, item.z
	local body = part(model, {
		Name = "Base",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(12, 7, 7),
		CFrame = o * CFrame.new(x, 4.5, z),
		Color = LIGHT,
		Material = Enum.Material.SmoothPlastic,
	})
	model.PrimaryPart = body
	for _, ox in { -6, 6 } do
		ball(model, o * CFrame.new(x + ox, 4.5, z), 7, { Color = LIGHT })
		part(model, {
			Size = Vector3.new(2, 1.5, 6),
			CFrame = o * CFrame.new(x + ox * 0.7, 0.75, z),
			Color = DARK,
			Material = Enum.Material.Metal,
		})
	end
	for _, ox in { -3, 3 } do
		part(model, {
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.6, 7.3, 7.3),
			CFrame = o * CFrame.new(x + ox, 4.5, z),
			Color = tierColor,
			Material = Enum.Material.Neon,
		})
	end
	for ox = -4.5, 4.5, 3 do
		ball(model, o * CFrame.new(x + ox, 5, z - 3.3), 1.2, { Color = Color3.fromRGB(255, 230, 150), Material = Enum.Material.Neon })
	end
end

function recipes.greenhouse(model, o, item, _plotColor)
	local x, z = item.x, item.z
	local base = part(model, {
		Name = "Base",
		Size = Vector3.new(14, 0.6, 12),
		CFrame = o * CFrame.new(x, 0.3, z),
		Color = MID,
		Material = Enum.Material.Metal,
	})
	model.PrimaryPart = base
	part(model, {
		Size = Vector3.new(13, 7, 11),
		CFrame = o * CFrame.new(x, 4.1, z),
		Color = GLASS,
		Material = Enum.Material.Glass,
		Transparency = 0.6,
	})
	for _, oz in { -3, 0, 3 } do
		part(model, {
			Size = Vector3.new(11, 0.8, 1.6),
			CFrame = o * CFrame.new(x, 1, z + oz),
			Color = Color3.fromRGB(80, 55, 35),
			Material = Enum.Material.Ground,
		})
		for ox = -4, 4, 2 do
			ball(model, o * CFrame.new(x + ox, 2.1, z + oz), 1.8, {
				Color = Color3.fromRGB(60, 190, 80),
				Material = Enum.Material.Grass,
			})
		end
	end
	part(model, {
		Size = Vector3.new(11, 0.3, 0.6),
		CFrame = o * CFrame.new(x, 7.3, z),
		Color = Color3.fromRGB(220, 90, 255),
		Material = Enum.Material.Neon,
	})
end

function recipes.lab(model, o, item, _plotColor)
	local tierColor = ModelLibrary.TierColors[item.tier]
	local x, z = item.x, item.z
	local body = part(model, {
		Name = "Base",
		Size = Vector3.new(12, 6, 12),
		CFrame = o * CFrame.new(x, 3, z),
		Color = LIGHT,
		Material = Enum.Material.SmoothPlastic,
	})
	model.PrimaryPart = body
	ball(model, o * CFrame.new(x, 6, z), 9, { Color = GLASS, Material = Enum.Material.Glass, Transparency = 0.35 })
	part(model, {
		Size = Vector3.new(12.2, 0.6, 12.2),
		CFrame = o * CFrame.new(x, 5.4, z),
		Color = tierColor,
		Material = Enum.Material.Neon,
	})
	part(model, {
		Size = Vector3.new(3, 4, 0.3),
		CFrame = o * CFrame.new(x, 2, z - 6.05),
		Color = DARK,
	})
	vcyl(model, o * CFrame.new(x + 4.5, 8, z + 4.5), 4, 0.4, { Color = MID })
	ball(model, o * CFrame.new(x + 4.5, 10.2, z + 4.5), 0.8, { Color = tierColor, Material = Enum.Material.Neon })
end

function recipes.antenna(model, o, item, _plotColor)
	local x, z = item.x, item.z
	local base = part(model, {
		Name = "Base",
		Size = Vector3.new(6, 1, 6),
		CFrame = o * CFrame.new(x, 0.5, z),
		Color = DARK,
		Material = Enum.Material.DiamondPlate,
	})
	model.PrimaryPart = base
	vcyl(model, o * CFrame.new(x, 13, z), 24, 1.2, { Color = MID, Material = Enum.Material.Metal })
	for h = 5, 21, 8 do
		part(model, {
			Size = Vector3.new(5, 0.4, 0.4),
			CFrame = o * CFrame.new(x, h, z),
			Color = MID,
			Material = Enum.Material.Metal,
		})
		part(model, {
			Size = Vector3.new(0.4, 0.4, 5),
			CFrame = o * CFrame.new(x, h, z),
			Color = MID,
			Material = Enum.Material.Metal,
		})
	end
	-- parabole tournée vers le ciel et vers l'entrée de la base
	local dishCf = o * CFrame.new(x, 21, z) * CFrame.Angles(math.rad(-45), 0, 0) * CFrame.Angles(0, 0, math.rad(90))
	part(model, {
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.8, 9, 9),
		CFrame = dishCf,
		Color = LIGHT,
	})
	local beacon = ball(model, o * CFrame.new(x, 25.6, z), 1.4, { Color = Color3.fromRGB(255, 50, 50), Material = Enum.Material.Neon })
	light(beacon, Color3.fromRGB(255, 50, 50), 16, 2)
end

function recipes.dome(model, o, item, _plotColor)
	local x, z = item.x, item.z
	local ring = vcyl(model, o * CFrame.new(x, 0.5, z), 1, 23, { Name = "Base", Color = MID, Material = Enum.Material.Metal })
	model.PrimaryPart = ring
	ball(model, o * CFrame.new(x, 0, z), 22, { Color = GLASS, Material = Enum.Material.Glass, Transparency = 0.6 })
	local treeSpots = { { -4, -3 }, { 3, -4 }, { 5, 3 }, { -3, 4 }, { 0, 0 } }
	for _, spot in treeSpots do
		local tx, tz = x + spot[1], z + spot[2]
		part(model, {
			Size = Vector3.new(0.8, 4, 0.8),
			CFrame = o * CFrame.new(tx, 2, tz),
			Color = Color3.fromRGB(100, 70, 45),
			Material = Enum.Material.Wood,
		})
		ball(model, o * CFrame.new(tx, 5, tz), 3.6, { Color = Color3.fromRGB(50, 170, 70), Material = Enum.Material.Grass })
	end
end

function recipes.reactor(model, o, item, _plotColor)
	local tierColor = ModelLibrary.TierColors[item.tier]
	local x, z = item.x, item.z
	local base = vcyl(model, o * CFrame.new(x, 0.75, z), 1.5, 14, { Name = "Base", Color = DARK, Material = Enum.Material.Metal })
	model.PrimaryPart = base
	local core = vcyl(model, o * CFrame.new(x, 6.5, z), 10, 5, {
		Color = Color3.fromRGB(80, 230, 255),
		Material = Enum.Material.Neon,
	})
	light(core, Color3.fromRGB(80, 230, 255), 28, 2)
	for _, offset in { { 4, 4 }, { -4, 4 }, { 4, -4 }, { -4, -4 } } do
		part(model, {
			Size = Vector3.new(1, 11, 1),
			CFrame = o * CFrame.new(x + offset[1], 7, z + offset[2]),
			Color = MID,
			Material = Enum.Material.Metal,
		})
	end
	for _, h in { 3.5, 7, 10.5 } do
		vcyl(model, o * CFrame.new(x, h, z), 0.5, 10, {
			Color = tierColor,
			Material = Enum.Material.Neon,
			Transparency = 0.4,
			CanCollide = false,
		})
	end
	vcyl(model, o * CFrame.new(x, 12.5, z), 1, 9, { Color = DARK, Material = Enum.Material.Metal })
end

function recipes.launchpad(model, o, item, plotColor)
	local x, z = item.x, item.z
	local base = part(model, {
		Name = "Base",
		Size = Vector3.new(22, 1.5, 22),
		CFrame = o * CFrame.new(x, 0.75, z),
		Color = Color3.fromRGB(120, 120, 126),
		Material = Enum.Material.Concrete,
	})
	model.PrimaryPart = base
	vcyl(model, o * CFrame.new(x, 1.55, z), 0.1, 11, { Color = plotColor, Material = Enum.Material.Neon })
	for _, offset in { { 10, 10 }, { -10, 10 }, { 10, -10 }, { -10, -10 } } do
		local lamp = ball(model, o * CFrame.new(x + offset[1], 2, z + offset[2]), 1.2, {
			Color = Color3.fromRGB(255, 210, 60),
			Material = Enum.Material.Neon,
		})
		light(lamp, Color3.fromRGB(255, 210, 60), 12, 1)
	end
	part(model, {
		Size = Vector3.new(2, 22, 2),
		CFrame = o * CFrame.new(x + 9, 12.5, z + 9),
		Color = Color3.fromRGB(200, 60, 50),
		Material = Enum.Material.Metal,
	})
	part(model, {
		Size = Vector3.new(1, 1, 7),
		CFrame = o * CFrame.new(x + 9, 18, z + 5),
		Color = MID,
		Material = Enum.Material.Metal,
	})
end

function recipes.rocket(model, o, item, plotColor)
	local x, z = item.x, item.z
	local y0 = 1.5 -- dessus de la rampe
	local body = vcyl(model, o * CFrame.new(x, y0 + 11, z), 18, 6, { Name = "Base", Color = Color3.fromRGB(240, 240, 245) })
	model.PrimaryPart = body
	local engine = vcyl(model, o * CFrame.new(x, y0 + 1, z), 2, 4, { Name = "Engine", Color = DARK, Material = Enum.Material.Metal })
	-- vapeur qui s'échappe doucement au pied de la fusée
	local vent = Instance.new("Attachment")
	vent.Name = "Vapor"
	vent.Position = Vector3.new(0, -1, 0)
	vent.Parent = engine
	local vapor = Instance.new("ParticleEmitter")
	vapor.Name = "Vapor"
	vapor.Texture = "rbxasset://textures/particles/smoke_main.dds"
	vapor.Rate = 5
	vapor.Lifetime = NumberRange.new(2, 3.5)
	vapor.Speed = NumberRange.new(1.5, 3)
	vapor.SpreadAngle = Vector2.new(80, 80)
	vapor.EmissionDirection = Enum.NormalId.Bottom
	vapor.Acceleration = Vector3.new(0, 1.2, 0)
	vapor.Drag = 1.5
	vapor.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 5) })
	vapor.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 1) })
	vapor.Color = ColorSequence.new(Color3.fromRGB(235, 238, 245))
	vapor.Rotation = NumberRange.new(0, 360)
	vapor.Parent = vent
	vcyl(model, o * CFrame.new(x, y0 + 15, z), 1, 6.2, { Color = plotColor, Material = Enum.Material.Neon })
	local noseY = y0 + 21
	for i, dia in { 5, 4, 2.8 } do
		vcyl(model, o * CFrame.new(x, noseY + (i - 1) * 2, z), 2, dia, { Color = Color3.fromRGB(220, 50, 50) })
	end
	ball(model, o * CFrame.new(x, noseY + 5.6, z), 2, { Color = Color3.fromRGB(220, 50, 50) })
	ball(model, o * CFrame.new(x, y0 + 17, z - 3), 1.6, { Color = GLASS, Material = Enum.Material.Neon })
	for _, dir in { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) } do
		local size = if dir.X ~= 0 then Vector3.new(3, 6, 0.6) else Vector3.new(0.6, 6, 3)
		part(model, {
			Size = size,
			CFrame = o * CFrame.new(x + dir.X * 3.8, y0 + 4, z + dir.Z * 3.8),
			Color = Color3.fromRGB(220, 50, 50),
		})
	end
end

-- Défenses ----------------------------------------------------------------------------

local LASER = Color3.fromRGB(255, 40, 60)

-- Faisceau laser entre deux points (local à la base), non solide : c'est DefenseService
-- qui blesse les ennemis présents dans la zone de la barrière.
local function laser(model: Model, o: CFrame, a: Vector3, b: Vector3)
	local length = (b - a).Magnitude
	local beam = part(model, {
		Name = "Laser",
		Size = Vector3.new(0.25, 0.25, length),
		CFrame = o * CFrame.lookAt((a + b) / 2, b),
		Color = LASER,
		Material = Enum.Material.Neon,
		Transparency = 0.15,
		CanCollide = false,
		CastShadow = false,
	})
	beam:SetAttribute("Laser", true)
end

function recipes.barrier(model, o, item, _plotColor)
	local zone = item.zone :: { x: number, z: number, sx: number, sz: number, height: number }
	local hx, hz = zone.sx / 2, zone.sz / 2
	local corners: { Vector3 }
	if item.id == "barrier_gate" then
		-- deux émetteurs de part et d'autre de l'entrée, faisceaux horizontaux entre eux
		corners = { Vector3.new(zone.x - hx + 0.6, 0, item.z), Vector3.new(zone.x + hx - 0.6, 0, item.z) }
	else
		corners = {
			Vector3.new(zone.x - hx, 0, zone.z - hz),
			Vector3.new(zone.x + hx, 0, zone.z - hz),
			Vector3.new(zone.x + hx, 0, zone.z + hz),
			Vector3.new(zone.x - hx, 0, zone.z + hz),
		}
	end
	local first: Part? = nil
	for _, corner in corners do
		local pylon = part(model, {
			Name = "Emitter",
			Size = Vector3.new(1.2, zone.height, 1.2),
			CFrame = o * CFrame.new(corner.X, zone.height / 2, corner.Z),
			Color = DARK,
			Material = Enum.Material.Metal,
		})
		first = first or pylon
		ball(model, o * CFrame.new(corner.X, zone.height + 0.5, corner.Z), 1.2, { Color = LASER, Material = Enum.Material.Neon })
	end
	model.PrimaryPart = first
	local heights = {}
	for h = 1.5, zone.height - 0.5, 2.5 do
		table.insert(heights, h)
	end
	local count = #corners
	local segments = if count == 2 then 1 else count
	for i = 1, segments do
		local a = corners[i]
		local b = corners[i % count + 1]
		for _, h in heights do
			laser(model, o, a + Vector3.new(0, h, 0), b + Vector3.new(0, h, 0))
		end
	end
end

-- Tour de contrôle : colonne, plateforme, et un tireur (sous-modèle "Turret") qui pivote vers sa cible.
ModelLibrary.TowerPlatformY = 14

function recipes.tower(model, o, item, plotColor)
	local x, z = item.x, item.z
	local top = ModelLibrary.TowerPlatformY
	local base = part(model, {
		Name = "Base",
		Size = Vector3.new(8, 1.5, 8),
		CFrame = o * CFrame.new(x, 0.75, z),
		Color = DARK,
		Material = Enum.Material.DiamondPlate,
	})
	model.PrimaryPart = base
	for _, dx in { -2.6, 2.6 } do
		for _, dz in { -2.6, 2.6 } do
			part(model, {
				Size = Vector3.new(1, top, 1),
				CFrame = o * CFrame.new(x + dx, top / 2, z + dz),
				Color = MID,
				Material = Enum.Material.Metal,
			})
		end
	end
	part(model, {
		Size = Vector3.new(4, top - 2, 4),
		CFrame = o * CFrame.new(x, top / 2, z),
		Color = LIGHT,
	})
	part(model, {
		Name = "Platform",
		Size = Vector3.new(8, 1, 8),
		CFrame = o * CFrame.new(x, top + 0.5, z),
		Color = DARK,
		Material = Enum.Material.DiamondPlate,
	})
	part(model, {
		Size = Vector3.new(8.2, 0.4, 8.2),
		CFrame = o * CFrame.new(x, top + 1.2, z),
		Color = plotColor,
		Material = Enum.Material.Neon,
	})

	-- Le tireur : un robot avec un canon, qui tourne autour de l'axe vertical.
	local turret = newModel("Turret")
	local pivot = part(turret, {
		Name = "Pivot",
		Size = Vector3.new(1, 1, 1),
		CFrame = o * CFrame.new(x, top + 1, z),
		Transparency = 1,
		CanCollide = false,
	})
	turret.PrimaryPart = pivot
	local p = pivot.CFrame
	part(turret, { Size = Vector3.new(2.2, 2.6, 1.4), CFrame = p * CFrame.new(0, 2, 0), Color = LIGHT })
	part(turret, { Size = Vector3.new(1.6, 1.4, 1.4), CFrame = p * CFrame.new(0, 4, 0), Color = LIGHT })
	part(turret, {
		Name = "Visor",
		Size = Vector3.new(1.3, 0.45, 0.2),
		CFrame = p * CFrame.new(0, 4.1, -0.72),
		Color = plotColor,
		Material = Enum.Material.Neon,
	})
	part(turret, { Size = Vector3.new(0.7, 2.2, 0.7), CFrame = p * CFrame.new(-0.6, 0.1, 0), Color = MID })
	part(turret, { Size = Vector3.new(0.7, 2.2, 0.7), CFrame = p * CFrame.new(0.6, 0.1, 0), Color = MID })
	part(turret, {
		Name = "Gun",
		Size = Vector3.new(0.6, 0.6, 3.2),
		CFrame = p * CFrame.new(1.4, 2.6, -1.2),
		Color = DARK,
		Material = Enum.Material.Metal,
	})
	local muzzle = part(turret, {
		Name = "Muzzle",
		Size = Vector3.new(0.4, 0.4, 0.4),
		CFrame = p * CFrame.new(1.4, 2.6, -2.9),
		Color = LASER,
		Material = Enum.Material.Neon,
		CanCollide = false,
	})
	light(muzzle, LASER, 8, 1)
	turret.Parent = model

	-- Barre de vie (mise à jour par DefenseService)
	local gui = Instance.new("BillboardGui")
	gui.Name = "HealthGui"
	gui.Size = UDim2.fromOffset(110, 14)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 7.5, 0)
	gui.MaxDistance = 120
	gui.LightInfluence = 0
	gui.Adornee = pivot
	local back = Instance.new("Frame")
	back.Name = "Back"
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
	back.BorderSizePixel = 0
	back.Parent = gui
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(80, 230, 110)
	fill.BorderSizePixel = 0
	fill.Parent = back
	gui.Parent = model
end

-- Coffre-fort (toujours présent dans chaque base) : jauge et boutons Récupérer / Piller.
export type Vault = {
	model: Model,
	label: TextLabel,
	collectPrompt: ProximityPrompt,
	raidPrompt: ProximityPrompt,
}

function ModelLibrary.buildVault(parent: Instance, o: CFrame, plotColor: Color3): Vault
	local v = Layout.Vault
	local x, z, size = v.x, v.z, v.size
	local model = newModel("Vault")
	local base = part(model, {
		Name = "Base",
		Size = Vector3.new(size, 1, size),
		CFrame = o * CFrame.new(x, 0.5, z),
		Color = DARK,
		Material = Enum.Material.DiamondPlate,
	})
	model.PrimaryPart = base
	local body = part(model, {
		Name = "Body",
		Size = Vector3.new(size - 2, 7, size - 2),
		CFrame = o * CFrame.new(x, 4.5, z),
		Color = Color3.fromRGB(150, 156, 170),
		Material = Enum.Material.Metal,
	})
	part(model, {
		Size = Vector3.new(size - 1.6, 0.5, size - 1.6),
		CFrame = o * CFrame.new(x, 8.2, z),
		Color = plotColor,
		Material = Enum.Material.Neon,
	})
	-- porte ronde tournée vers l'entrée de la base (-Z)
	local doorZ = z - (size - 2) / 2 - 0.2
	local door = part(model, {
		Name = "Door",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.5, 5, 5),
		CFrame = o * CFrame.new(x, 4.5, doorZ) * CFrame.Angles(0, math.rad(90), 0),
		Color = Color3.fromRGB(90, 96, 110),
		Material = Enum.Material.Metal,
	})
	for angle = 0, 270, 90 do
		part(model, {
			Size = Vector3.new(0.3, 2.2, 0.3),
			CFrame = o * CFrame.new(x, 4.5, doorZ - 0.35) * CFrame.Angles(0, 0, math.rad(angle + 45)) * CFrame.new(0, 1.1, 0),
			Color = Color3.fromRGB(255, 200, 60),
			Material = Enum.Material.Neon,
		})
	end

	-- jauge au-dessus du coffre
	local gui = Instance.new("BillboardGui")
	gui.Name = "VaultGui"
	gui.Size = UDim2.fromOffset(140, 38)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 7, 0)
	gui.MaxDistance = 150
	gui.LightInfluence = 0
	gui.Parent = body
	local label = Instance.new("TextLabel")
	label.Name = "Amount"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 210, 70)
	label.TextStrokeTransparency = 0.3
	label.Text = "Coffre"
	label.Parent = gui

	local function prompt(name: string, action: string, hold: number, key: Enum.KeyCode): ProximityPrompt
		local pp = Instance.new("ProximityPrompt")
		pp.Name = name
		pp.ActionText = action
		pp.ObjectText = "Coffre-fort"
		pp.HoldDuration = hold
		pp.KeyboardKeyCode = key
		pp.MaxActivationDistance = 11
		pp.RequiresLineOfSight = false
		pp.Enabled = true -- chaque client masque le bouton qui ne le concerne pas (voir client/Pads)
		pp.Parent = door
		return pp
	end
	local collectPrompt = prompt("CollectPrompt", "Récupérer", 0, Enum.KeyCode.E)
	local raidPrompt = prompt("RaidPrompt", "Piller", Config.Vault.raidHold, Enum.KeyCode.F)

	ModelLibrary.calmNeon(model)
	model.Parent = parent
	return { model = model, label = label, collectPrompt = collectPrompt, raidPrompt = raidPrompt }
end

-- Centre de recherche ------------------------------------------------------------------

export type Lab = {
	model: Model,
	screen: TextLabel,
	prompt: ProximityPrompt,
	scientists: Folder,
	slots: { CFrame }, -- emplacements des scientifiques à leur poste (au sol)
	waiting: { CFrame }, -- scientifiques sans poste
}

-- Centre de recherche, au sous-sol de la tour : terminal tourné vers l'ascenseur (+X),
-- 8 places de scientifiques (les 3 premiers postes sont fournis, les autres s'achètent).
function ModelLibrary.buildResearchLab(parent: Instance, o: CFrame, plotColor: Color3): Lab
	local l = Layout.Lab
	local lo = o * CFrame.new(0, Items.levelY(l.level), 0) -- repère du sous-sol
	local model = newModel("ResearchLab")
	local t = l.terminal
	local desk = part(model, {
		Name = "Desk",
		Size = Vector3.new(2, 3, 6),
		CFrame = lo * CFrame.new(t.x, 1.5, t.z),
		Color = DARK,
		Material = Enum.Material.Metal,
	})
	model.PrimaryPart = desk
	-- l'écran regarde +X local (vers l'ascenseur) : rotation de -90° autour de Y
	local screenPart = part(model, {
		Name = "Screen",
		Size = Vector3.new(7, 4, 0.4),
		CFrame = lo * CFrame.new(t.x - 0.4, 5.4, t.z) * CFrame.Angles(0, -math.pi / 2, 0) * CFrame.Angles(math.rad(-12), 0, 0),
		Color = Color3.fromRGB(15, 25, 45),
		Material = Enum.Material.Glass,
	})
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Parent = screenPart
	local screen = Instance.new("TextLabel")
	screen.Name = "Status"
	screen.BackgroundTransparency = 1
	screen.Size = UDim2.fromScale(1, 1)
	screen.Font = Enum.Font.FredokaOne
	screen.TextScaled = true
	screen.TextColor3 = Color3.fromRGB(120, 230, 255)
	screen.Text = "Labo"
	screen.Parent = gui
	local holo = ball(model, lo * CFrame.new(t.x, 8.6, t.z), 1.6, {
		Name = "Holo",
		Color = Color3.fromRGB(120, 230, 255),
		Material = Enum.Material.Neon,
		Transparency = 0.2,
		CanCollide = false,
	})
	light(holo, Color3.fromRGB(120, 230, 255), 14, 1.5)
	-- bandeau de la couleur de la base
	part(model, {
		Size = Vector3.new(2.2, 0.3, 6.2),
		CFrame = lo * CFrame.new(t.x, 3.15, t.z),
		Color = plotColor,
		Material = Enum.Material.Metal,
	})

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "LabPrompt"
	prompt.ActionText = "Ouvrir"
	prompt.ObjectText = "Labo"
	prompt.HoldDuration = 0
	prompt.KeyboardKeyCode = Enum.KeyCode.R
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = screenPart

	-- postes fournis (les suivants sont des objets "labslot" achetés)
	local slots = {}
	for index, pos in l.slots do
		if index <= Research.baseSlots then
			TowerModels.workstation(model, lo, pos, plotColor)
		end
		-- le scientifique regarde son écran (+Z local)
		table.insert(slots, lo * CFrame.new(pos.x, 0, pos.z) * CFrame.Angles(0, math.pi, 0))
	end
	local waiting = {}
	for _, pos in l.waiting do
		table.insert(waiting, lo * CFrame.new(pos.x, 0, pos.z) * CFrame.Angles(0, math.pi / 2, 0))
	end
	-- banc d'attente
	part(model, {
		Size = Vector3.new(1.2, 0.4, 8),
		CFrame = lo * CFrame.new(26.6, 1, 109),
		Color = Color3.fromRGB(150, 155, 165),
		Material = Enum.Material.Metal,
	})

	local scientists = Instance.new("Folder")
	scientists.Name = "Scientists"
	scientists.Parent = model

	ModelLibrary.calmNeon(model)
	model.Parent = parent
	return { model = model, screen = screen, prompt = prompt, scientists = scientists, slots = slots, waiting = waiting }
end

-- Un scientifique : petite silhouette en blouse, auréole de la couleur de sa rareté.
-- `hatColor` : couleur du paquet d'origine ; `glow` : halo des Légendaires et Mythiques.
function ModelLibrary.buildScientist(parent: Instance, cf: CFrame, color: Color3, label: string, rarityName: string, hatColor: Color3?, glow: boolean?): Model
	local model = newModel("Scientist")
	local legs = part(model, {
		Name = "Legs",
		Size = Vector3.new(1.2, 1.6, 0.7),
		CFrame = cf * CFrame.new(0, 0.8, 0),
		Color = Color3.fromRGB(50, 60, 90),
		CanCollide = false,
	})
	model.PrimaryPart = legs
	part(model, {
		Name = "Coat",
		Size = Vector3.new(1.6, 1.8, 0.9),
		CFrame = cf * CFrame.new(0, 2.5, 0),
		Color = Color3.fromRGB(245, 245, 250),
		CanCollide = false,
	})
	ball(model, cf * CFrame.new(0, 3.9, 0), 1.2, { Color = Color3.fromRGB(255, 210, 170), CanCollide = false })
	part(model, {
		Name = "Goggles",
		Size = Vector3.new(1, 0.25, 0.2),
		CFrame = cf * CFrame.new(0, 4, -0.55),
		Color = color,
		Material = Enum.Material.Neon,
		CanCollide = false,
	})
	if hatColor then
		vcyl(model, cf * CFrame.new(0, 4.55, 0), 0.35, 1.25, {
			Name = "Hat",
			Color = hatColor,
			CanCollide = false,
		})
	end
	if glow then
		local halo = vcyl(model, cf * CFrame.new(0, 5.2, 0), 0.12, 1.6, {
			Name = "Halo",
			Color = color,
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 8
		light.Brightness = SoftLight.cap(1.5)
		light.Parent = halo
	end
	vcyl(model, cf * CFrame.new(0, 0.05, 0), 0.1, 2.6, {
		Name = "Aura",
		Color = color,
		Material = Enum.Material.Neon,
		Transparency = 0.3,
		CanCollide = false,
	})
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(130, 34)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 5.6, 0)
	gui.MaxDistance = 45
	gui.LightInfluence = 0
	gui.Parent = legs
	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.Font = Enum.Font.FredokaOne
	text.TextScaled = true
	text.TextColor3 = color
	text.TextStrokeTransparency = 0.3
	text.Text = label .. "\n" .. rarityName
	text.Parent = gui
	model.Parent = parent
	return model
end

TowerModels.setHelpers({ part = part, vcyl = vcyl, ball = ball })

-- Coque de la tour du QG (sous-sol + rez-de-chaussée), toujours présente.
function ModelLibrary.buildTowerShell(parent: Instance, o: CFrame, plotColor: Color3): Model
	local model = newModel("Tower")
	TowerModels.buildShell(model, o, plotColor)
	model.PrimaryPart = model:FindFirstChild("TowerFloor") :: BasePart?
	ModelLibrary.calmNeon(model)
	model.Parent = parent
	return model
end

-- Décorations : modèles dans DecorModels.luau
function recipes.decor(model, o, item, plotColor)
	DecorModels.build(model, o, item, plotColor, { part = part, vcyl = vcyl, ball = ball })
end

-- Construction d'un objet acheté ---------------------------------------------------------

local function customTemplate(itemId: string): Model?
	local folder = ServerStorage:FindFirstChild("CustomModels")
	local template = folder and folder:FindFirstChild(itemId)
	if template and template:IsA("Model") then
		return template
	end
	return nil
end

-- Socle sous les bâtiments posés au sol (pas sur les tapis, ni dans la tour) : une plateforme
-- blanche sur une bande bleue, avec un liseré lumineux doux sur le pourtour.
ModelLibrary.PlinthMargin = 1
local PLINTH_KINDS = { passive = true, multiplier = true, research = true, tower = true }

function ModelLibrary.hasPlinth(item: Items.Item): boolean
	return PLINTH_KINDS[item.kind] == true
		and (item.level == nil or item.level == 0)
		and not TowerModels.has(item.id)
		and item.footprint ~= nil
end

-- Emprise du socle (x, z, sx, sz) dans le repère de la base.
function ModelLibrary.plinthArea(item: Items.Item): (number, number, number, number)
	local margin = ModelLibrary.PlinthMargin
	return item.x, item.z, item.footprint.x + margin * 2, item.footprint.z + margin * 2
end

function ModelLibrary.addPlinth(model: Model, o: CFrame, item: Items.Item)
	local x, z, sx, sz = ModelLibrary.plinthArea(item)
	local glow = if item.kind == "multiplier" then ModelLibrary.MoneyColor else ModelLibrary.EnergyColor
	local strip = 0.18
	for _, spec in {
		{ name = "PlinthRim", size = Vector3.new(sx + 0.6, 0.25, sz + 0.6), y = 0.125, color = ModelLibrary.Band, material = Enum.Material.Metal },
		-- dalle de béton coulée sous la machine, cerclée de métal peint
		{ name = "Plinth", size = Vector3.new(sx, 0.45, sz), y = 0.225, color = ModelLibrary.Concrete, material = Enum.Material.Concrete },
		-- liserés lumineux (néon voilé : doux, jamais éblouissant)
		{ name = "PlinthGlow", size = Vector3.new(sx - 1.2, 0.04, strip), y = 0.47, z = sz / 2 - 0.5, color = glow, material = Enum.Material.Neon, transparency = 0.35 },
		{ name = "PlinthGlow", size = Vector3.new(sx - 1.2, 0.04, strip), y = 0.47, z = -(sz / 2 - 0.5), color = glow, material = Enum.Material.Neon, transparency = 0.35 },
		{ name = "PlinthGlow", size = Vector3.new(strip, 0.04, sz - 1.2), y = 0.47, x = sx / 2 - 0.5, color = glow, material = Enum.Material.Neon, transparency = 0.35 },
		{ name = "PlinthGlow", size = Vector3.new(strip, 0.04, sz - 1.2), y = 0.47, x = -(sx / 2 - 0.5), color = glow, material = Enum.Material.Neon, transparency = 0.35 },
	} do
		local p = Instance.new("Part")
		p.Name = spec.name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Size = spec.size
		p.CFrame = o * CFrame.new(x + ((spec :: any).x or 0), spec.y, z + ((spec :: any).z or 0))
		p.Color = spec.color
		p.Material = spec.material
		p.Transparency = (spec :: any).transparency or 0
		p.CastShadow = false
		p.Parent = model
		-- coins arrondis vus du dessus
		if spec.name == "Plinth" then
			Soften.part(p, 2, 1)
		elseif spec.name == "PlinthRim" then
			Soften.part(p, 2, 1.3)
		end
	end
end

--[[
	Câbles lumineux posés au sol, du bâtiment jusqu'au coffre : bleus pour l'énergie, jaunes
	pour les multiplicateurs. Chaque bâtiment des deux rangées a sa voie, décalée des autres
	pour que les câbles courent en faisceau sans se croiser ; trajet en L puis entrée dans
	le coffre par son flanc. Les points du trajet sont gardés en attributs (impulsions
	animées côté client).
]]
ModelLibrary.CableLanes = { solar = 0, habitat = 1, greenhouse = 2, lab = 3, dome = 4, reactor = 5, antenna = 6 }
ModelLibrary.CableSpacing = 0.6
ModelLibrary.CableY = 0.25 -- sur les dalles (dessus à 0,1), sous le dessus des socles (0,45)

function ModelLibrary.cablePath(item: Items.Item): { Vector3 }?
	local lane = ModelLibrary.CableLanes[item.id]
	if lane == nil or item.footprint == nil then
		return nil
	end
	local vault = Layout.Vault
	local offset = (lane - 3) * ModelLibrary.CableSpacing
	local y = ModelLibrary.CableY
	local turnX = vault.x - vault.size / 2 - 2.5 + offset -- loin du bouton de la barrière du coffre
	local endZ = vault.z + offset
	local startX = item.x + item.footprint.x / 2 + ModelLibrary.PlinthMargin + 0.3
	local rowZ = item.z + offset
	return {
		Vector3.new(startX, y, rowZ),
		Vector3.new(turnX, y, rowZ),
		Vector3.new(turnX, y, endZ),
		Vector3.new(vault.x - vault.size / 2, y, endZ),
	}
end

function ModelLibrary.addCable(model: Model, o: CFrame, item: Items.Item)
	local path = ModelLibrary.cablePath(item)
	if not path then
		return
	end
	local glow = if item.kind == "multiplier" then ModelLibrary.MoneyColor else ModelLibrary.EnergyColor
	local cable = Instance.new("Model")
	cable.Name = "Cable"
	cable:SetAttribute("Glow", glow)
	cable:SetAttribute("Points", #path)
	for index = 1, #path - 1 do
		local a, b = o:PointToWorldSpace(path[index]), o:PointToWorldSpace(path[index + 1])
		local length = (b - a).Magnitude
		if length > 0.01 then
			local along = CFrame.lookAt((a + b) / 2, b)
			for _, spec in {
				{ name = "CableSheath", size = Vector3.new(0.42, 0.3, length + 0.42), y = 0, color = ModelLibrary.Navy, material = Enum.Material.Rubber, transparency = 0 },
				{ name = "CableGlow", size = Vector3.new(0.14, 0.04, length + 0.1), y = 0.15, color = glow, material = Enum.Material.Neon, transparency = 0.3 },
			} do
				local p = Instance.new("Part")
				p.Name = spec.name
				p.Anchored = true
				p.CanCollide = false
				p.CanQuery = false
				p.CanTouch = false
				p.CastShadow = false
				p.TopSurface = Enum.SurfaceType.Smooth
				p.BottomSurface = Enum.SurfaceType.Smooth
				p.Size = spec.size
				p.CFrame = along * CFrame.new(0, spec.y, 0)
				p.Color = spec.color
				p.Material = spec.material
				p.Transparency = spec.transparency
				p.Parent = cable
			end
		end
	end
	for index, point in path do
		cable:SetAttribute("P" .. index, o:PointToWorldSpace(point))
	end
	cable.Parent = model
end

function ModelLibrary.buildItem(parent: Instance, o: CFrame, item: Items.Item, plotColor: Color3): Model
	local template = if item.kind ~= "line" then customTemplate(item.id) else nil
	local model: Model
	if template then
		model = template:Clone()
		model.Name = item.id
		model:PivotTo(o * CFrame.new(item.x, Items.levelY(item.level), item.z))
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.Anchored = true
			end
		end
	else
		model = newModel(item.id)
		-- objets de la tour : repère monté à la hauteur de leur niveau
		local levelO = o * CFrame.new(0, Items.levelY(item.level), 0)
		local recipe = if item.kind == "decor" then recipes.decor else recipes[item.id] or recipes[item.kind]
		if TowerModels.has(item.id) or item.kind == "labslot" then
			TowerModels.build(model, levelO, item, plotColor)
		elseif recipe then
			recipe(model, levelO, item, plotColor)
		else
			warn("[ModelLibrary] Pas de recette pour " .. item.id)
			part(model, {
				Size = Vector3.new(item.footprint.x, 4, item.footprint.z),
				CFrame = o * CFrame.new(item.x, 2, item.z),
				Color = plotColor,
			})
		end
	end
	model:SetAttribute("ItemId", item.id)
	if not template then
		ModelLibrary.calmNeon(model)
		ModelLibrary.restyle(model)
		-- teintes sobres et usées (la couleur de l'équipe ou du thème reste : les thèmes la recolorent)
		local keep = table.clone(ModelLibrary.Palette)
		table.insert(keep, plotColor)
		Realism.apply(model, keep)
		-- matières réalistes, joints de panneaux, sable au pied (au rez-de-chaussée, et pas sur
		-- les décorations : elles restent dans leur emprise)
		local onGround = (item.level or 0) == 0 and item.kind ~= "decor"
		Detailing.apply(model, nil, if onGround then o.Position.Y else nil)
		Soften.apply(model) -- arêtes arrondies (pas sur ce qui est animé)
	end
	if ModelLibrary.hasPlinth(item) then
		ModelLibrary.addPlinth(model, o, item)
		ModelLibrary.addCable(model, o, item)
	end
	model.Parent = parent
	return model
end

return ModelLibrary
