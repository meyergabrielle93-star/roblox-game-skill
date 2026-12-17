--[[
	WorldBuilder — génère tout le décor au lancement du serveur :
	éclairage spatial, sol lunaire, Arène centrale avec son drapeau, station d'apparition
	(zone sûre), boutique de scientifiques (zone sûre), panneaux, et les 5 bases (vides)
	disposées en arc de cercle autour de l'Arène.

	Vue du dessus (l'Arène est au centre, la station dans l'ouverture de l'arc) :

	            Base 3
	    Base 4          Base 2
	            ARÈNE
	    Base 5          Base 1
	           Boutique
	           Station
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)
local Format = require(Shared.Format)
local Research = require(Shared.Research)
local Spaceships = require(Shared.Spaceships)
local DayNight = require(Shared.DayNight)
local SoftLight = require(Shared.SoftLight)

local ModelLibrary = require(script.Parent.ModelLibrary)
local FloorTiles = require(script.Parent.FloorTiles)
local PlanetSurface = require(script.Parent.PlanetSurface)
local PlanetTerrain = require(script.Parent.PlanetTerrain)
local Soften = require(script.Parent.Soften)
local Detailing = require(script.Parent.Detailing)

local part = ModelLibrary.part
local vcyl = ModelLibrary.vcyl
local ball = ModelLibrary.ball

local WorldBuilder = {}

WorldBuilder.PlotColors = {
	Color3.fromRGB(45, 165, 215), -- cyan
	Color3.fromRGB(205, 80, 165), -- magenta
	Color3.fromRGB(230, 140, 55), -- orange
	Color3.fromRGB(110, 195, 85), -- vert
	Color3.fromRGB(145, 110, 225), -- violet
}
WorldBuilder.PlotColorNames = { "Cyan", "Magenta", "Orange", "Verte", "Violette" }

WorldBuilder.FreeColor = Color3.fromRGB(80, 205, 125)

export type PlotSlot = {
	id: number,
	model: Model,
	origin: CFrame,
	color: Color3,
	colorName: string,
	pads: { [string]: BasePart },
	buildings: Folder,
	drops: Folder,
	meteors: Folder,
	claimPad: BasePart,
	claimLabel: TextLabel,
	signLabels: { TextLabel },
	spawnCFrame: CFrame,
	vault: ModelLibrary.Vault,
	lab: ModelLibrary.Lab,
}

export type ArenaInfo = {
	model: Model,
	flag: BasePart,
	flagLabel: TextLabel,
	flagGui: BillboardGui,
	flagParts: { BasePart },
	captureRing: BasePart,
	center: Vector3,
}

local function hubPosition(): Vector3
	local x, z = Config.hubCenter()
	return Vector3.new(x, 0, z)
end
WorldBuilder.hubPosition = hubPosition

local function shopPosition(): Vector3
	local x, z = Config.shopCenter()
	return Vector3.new(x, 0, z)
end
WorldBuilder.shopPosition = shopPosition

-- Petits utilitaires d'interface 3D -----------------------------------------------------

local function textLabel(parent: Instance, text: string, props: { [string]: any }?): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextScaled = true
	label.Text = text
	local source: { [string]: any } = props or {}
	for key, value in source do
		(label :: any)[key] = value
	end
	label.Parent = parent
	return label
end
WorldBuilder.textLabel = textLabel

local function surfaceGui(target: BasePart, face: Enum.NormalId, pixelsPerStud: number?): SurfaceGui
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelsPerStud or 40
	gui.LightInfluence = 0
	gui.Parent = target
	return gui
end

-- Ambiance -------------------------------------------------------------------------------

-- Couleurs du sol de la planète (sable rouille, roches, cristaux).
local Planet = {
	sand = Color3.fromRGB(212, 100, 56),
	sandLight = Color3.fromRGB(236, 150, 94),
	sandDark = Color3.fromRGB(176, 78, 46),
	rock = Color3.fromRGB(138, 88, 94), -- roches mauves de la maquette, plus naturelles
	rockDark = Color3.fromRGB(98, 64, 72),
	mountain = Color3.fromRGB(150, 80, 70),
	leafTeal = Color3.fromRGB(47, 191, 168),
	leafPurple = Color3.fromRGB(123, 91, 224),
	trunk = Color3.fromRGB(90, 58, 90),
	crystals = { Color3.fromRGB(80, 225, 255), Color3.fromRGB(185, 110, 255), Color3.fromRGB(110, 255, 170) },
}
WorldBuilder.Planet = Planet

local function setupLighting()
	Workspace.Gravity = Config.Gravity
	-- Heure de départ : celle du cycle jour/nuit (shared/DayNight). Chaque joueur fait ensuite
	-- avancer le soleil sur son appareil (DayNightController), sans échange réseau.
	local okNow, now = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	Lighting.ClockTime = if DayNight.Enabled then DayNight.clockAt(if okNow then now else os.time()) else Config.Lighting.clockTime
	Lighting.GeographicLatitude = 20
	-- Rendu « film » : la lumière ambiante est basse et le ciel éclaire les matières
	-- (reflets et lumière d'ambiance réalistes), les ombres du soleil sont nettes.
	local preset = DayNight.presetAt(Lighting.ClockTime)
	Lighting.Brightness = preset.brightness
	Lighting.Ambient = preset.ambient
	Lighting.OutdoorAmbient = preset.outdoorAmbient
	Lighting.ExposureCompensation = preset.exposure
	Lighting.EnvironmentDiffuseScale = 1
	Lighting.EnvironmentSpecularScale = 1
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.12
	Lighting.FogEnd = 100000

	for _, child in Lighting:GetChildren() do
		if child:IsA("Sky") or child:IsA("Atmosphere") or child:IsA("PostEffect") then
			child:Destroy()
		end
	end
	local sky = Instance.new("Sky")
	sky.StarCount = 3000
	sky.SunAngularSize = 11 -- petit soleil net, comme vu à travers une vraie atmosphère
	sky.MoonAngularSize = 11
	sky.Parent = Lighting

	-- Atmosphère de la planète : horizon poussiéreux, profondeur dans les lointains.
	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Density = preset.density
	atmosphere.Offset = 0.25
	atmosphere.Color = preset.atmosphereColor
	atmosphere.Decay = preset.atmosphereDecay
	atmosphere.Glare = preset.glare
	atmosphere.Haze = preset.haze
	atmosphere.Parent = Lighting

	local rays = Instance.new("SunRaysEffect")
	rays.Name = "MapRays"
	rays.Intensity = preset.rays
	rays.Spread = 0.5
	rays.Parent = Lighting

	-- Profondeur de champ : les lointains s'adoucissent un peu (la mise au point suit le
	-- joueur sur son appareil : client/Controllers/FilmLook).
	local focus = Instance.new("DepthOfFieldEffect")
	focus.Name = "MapFocus"
	focus.NearIntensity = 0
	focus.FarIntensity = preset.far
	focus.FocusDistance = 40
	focus.InFocusRadius = 70
	focus.Parent = Lighting

	-- halo léger : les voyants brillent sans éblouir, même la nuit
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.22
	bloom.Size = 20
	bloom.Threshold = 0.95
	bloom.Parent = Lighting

	local color = Instance.new("ColorCorrectionEffect")
	color.Name = "MapGrade"
	color.Brightness = 0
	color.Saturation = preset.saturation
	color.Contrast = preset.contrast
	color.TintColor = preset.tint
	color.Parent = Lighting

	-- nuages (turquoise le jour, bleu nuit la nuit : réglés par le cycle)
	local terrain = Workspace:FindFirstChildOfClass("Terrain")
	if terrain then
		local old = terrain:FindFirstChildOfClass("Clouds")
		if old then
			old:Destroy()
		end
		local clouds = Instance.new("Clouds")
		clouds.Cover = 0.45
		clouds.Density = 0.3
		clouds.Color = Color3.fromRGB(176, 242, 246)
		clouds.Parent = terrain
	end
end

local function buildSkyObjects(parent: Instance)
	-- Planètes lointaines (décor, non solides)
	local planet = ball(parent, CFrame.new(-1300, 420, -1500), 700, {
		Name = "PlanetBlue",
		Color = Color3.fromRGB(60, 120, 220),
		CanCollide = false,
		CastShadow = false,
	})
	planet.Material = Enum.Material.SmoothPlastic
	local ringed = ball(parent, CFrame.new(1500, 520, 900), 420, {
		Name = "PlanetRinged",
		Color = Color3.fromRGB(230, 170, 110),
		CanCollide = false,
		CastShadow = false,
	})
	ringed.Material = Enum.Material.Sand
	part(parent, {
		Name = "Ring",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(4, 1000, 1000),
		CFrame = CFrame.new(1500, 520, 900) * CFrame.Angles(0, math.rad(30), math.rad(70)),
		Color = Color3.fromRGB(240, 210, 160),
		Transparency = 0.55,
		CanCollide = false,
		CastShadow = false,
	})
end

-- Angle (degrés, 0..360) d'une position autour du centre de l'Arène.
local function angleOf(position: Vector3): number
	return math.deg(math.atan2(position.Z, position.X)) % 360
end

-- Vaisseau posé sur une aire d'atterrissage (décor solide).
local function buildLandingPad(parent: Instance, position: Vector3, facing: number, style: Spaceships.Style, color: Color3)
	local pad = Instance.new("Model")
	pad.Name = "LandingPad"
	pad.Parent = parent
	vcyl(pad, CFrame.new(position + Vector3.new(0, 0.3, 0)), 0.6, 34, {
		Color = Color3.fromRGB(70, 74, 86),
		Material = Enum.Material.DiamondPlate,
	})
	vcyl(pad, CFrame.new(position + Vector3.new(0, 0.35, 0)), 0.6, 36, {
		Color = color,
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
	})
	vcyl(pad, CFrame.new(position + Vector3.new(0, 0.4, 0)), 0.6, 33, {
		Color = Color3.fromRGB(70, 74, 86),
		Material = Enum.Material.DiamondPlate,
		CanCollide = false,
	})
	for i = 0, 3 do
		local angle = math.rad(45 + i * 90)
		local spot = position + Vector3.new(math.cos(angle) * 15, 1.2, math.sin(angle) * 15)
		ball(pad, CFrame.new(spot), 1.2, { Color = color, Material = Enum.Material.Neon, CanCollide = false })
	end
	local height = if style == "saucer" then 5 elseif style == "cargo" then 6.5 else 4
	local scale = if style == "cargo" then 1 else 1.5
	local ship = Spaceships.build(style, CFrame.new(position + Vector3.new(0, height, 0)) * CFrame.Angles(0, facing, 0), {
		color = color,
		scale = scale,
		solid = true,
	})
	ship.Parent = pad
	-- trains d'atterrissage
	for _, offset in { Vector3.new(-3, 0, -4), Vector3.new(3, 0, -4), Vector3.new(0, 0, 6) } do
		local foot = CFrame.new(position) * CFrame.Angles(0, facing, 0) * CFrame.new(offset)
		vcyl(pad, foot * CFrame.new(0, height / 2 + 0.3, 0), height - 0.6, 0.8, { Color = Color3.fromRGB(60, 64, 78), Material = Enum.Material.Metal })
	end
end

-- Montagnes en Terrain : boules de roche qui se fondent les unes dans les autres, avec des
-- contreforts de sable. Renvoie false si le Terrain n'est pas disponible (tests hors Roblox).
function WorldBuilder.terrainMountains(terrain: any, rng: Random): boolean
	local ok, err = pcall(function()
		PlanetTerrain.applyPalette(terrain)
		local count = 56
		for i = 1, count do
			local angle = (i / count) * math.pi * 2 + rng:NextNumber(-0.03, 0.03)
			local outward = Vector3.new(math.cos(angle), 0, math.sin(angle))
			local radius = Config.GroundRadius + 85 + rng:NextNumber(0, 50)
			local base = outward * radius
			local size = rng:NextNumber(45, 75)
			terrain:FillBall(base + Vector3.new(0, -size * 0.25, 0), size, Enum.Material.Rock)
			local peak = base + outward * rng:NextNumber(0, 20) + Vector3.new(rng:NextNumber(-15, 15), size * 0.45, rng:NextNumber(-15, 15))
			terrain:FillBall(peak, size * rng:NextNumber(0.4, 0.55), if i % 4 == 0 then Enum.Material.Ground else Enum.Material.Rock)
			-- contrefort de sable au pied, côté bases
			terrain:FillBall(base - outward * size * 0.5 + Vector3.new(0, -size * 0.3, 0), size * 0.55, Enum.Material.Sand)
		end
	end)
	if not ok then
		warn("[WorldBuilder] montagnes en Terrain impossibles : " .. tostring(err))
	end
	return ok
end

-- Montagnes en blocs de roche (secours si le Terrain est indisponible).
local function buildBlockMountains(mountains: Instance, rng: Random)
	local count = 40
	for i = 1, count do
		local angle = (i / count) * math.pi * 2 + rng:NextNumber(-0.04, 0.04)
		local radius = Config.GroundRadius + 75 + rng:NextNumber(0, 40)
		local base = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
		local width = rng:NextNumber(95, 140)
		local height = rng:NextNumber(55, 130)
		local yaw = CFrame.Angles(0, -angle + rng:NextNumber(-0.3, 0.3), 0)
		part(mountains, {
			Name = "Mountain",
			Size = Vector3.new(width * 0.7, height, width),
			CFrame = CFrame.new(base + Vector3.new(0, height * 0.3, 0)) * yaw * CFrame.Angles(rng:NextNumber(-0.12, 0.12), 0, rng:NextNumber(-0.12, 0.12)),
			Color = if i % 3 == 0 then Planet.rockDark else Planet.mountain,
			Material = Enum.Material.Rock,
		})
		local peak = height * rng:NextNumber(0.4, 0.7)
		part(mountains, {
			Name = "Peak",
			Size = Vector3.new(width * 0.4, peak, width * 0.5),
			CFrame = CFrame.new(base + Vector3.new(rng:NextNumber(-15, 15), height * 0.8, rng:NextNumber(-15, 15)))
				* yaw
				* CFrame.Angles(rng:NextNumber(-0.35, 0.35), rng:NextNumber(0, 6.28), rng:NextNumber(-0.35, 0.35)),
			Color = Planet.rock,
			Material = Enum.Material.Rock,
		})
	end
end

-- Sol de planète : sable rouille, plaques de terrain, dunes, cratères, rochers, aiguilles
-- de roche, cristaux lumineux, vaisseaux posés et une ceinture de montagnes à l'horizon.
local function buildGround(parent: Instance, plotCenters: { Vector3 })
	-- sol de secours sous le relief (et l'horizon au-delà de la carte)
	part(parent, {
		Name = "PlanetGround",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(4, Config.GroundRadius * 2, Config.GroundRadius * 2),
		CFrame = CFrame.new(0, -2.8, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Planet.sand,
		Material = Enum.Material.Sand,
	})
	-- au-delà des montagnes : le sol continue jusqu'à l'horizon (plus de vide)
	part(parent, {
		Name = "PlanetHorizon",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(4, (Config.GroundRadius + 450) * 2, (Config.GroundRadius + 450) * 2),
		CFrame = CFrame.new(0, -3, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Planet.sandDark,
		Material = Enum.Material.Sand,
	})

	local rng = Random.new(2026)
	local hub = hubPosition()
	local tower = Items.Layout.Tower
	local padSpots: { { position: Vector3, angle: number, side: number } } = {}
	-- edge = false : ignore le bord de la carte (pour le relief du bourrelet)
	local function isFree(position: Vector3, margin: number, edge: boolean?): boolean
		if position.Magnitude < Config.Arena.radius + 4 + margin then
			return false
		end
		if edge ~= false and position.Magnitude > Config.GroundRadius - margin then
			return false
		end
		if (position - hub).Magnitude < Config.HubRadius + 4 + margin then
			return false
		end
		if (position - shopPosition()).Magnitude < Config.Shop.radius + 4 + margin then
			return false
		end
		-- pas sur les allées (une tous les 60° autour de l'Arène)
		local offset = (angleOf(position) - Config.HubAngleDegrees) % Config.ArcStepDegrees
		local angularGap = math.min(offset, Config.ArcStepDegrees - offset)
		if math.rad(angularGap) * position.Magnitude < 9 + margin then
			return false
		end
		for _, pad in padSpots do
			if (position - pad.position).Magnitude < 20 + margin then
				return false
			end
		end
		for _, center in plotCenters do
			if (position - center).Magnitude < 112 + margin then
				return false
			end
			-- la tour du QG dépasse derrière la base
			local rel = CFrame.lookAt(center, Vector3.new(0, center.Y, 0)):PointToObjectSpace(position)
			if rel.X > tower.x1 - margin - 4 and rel.X < tower.x2 + margin + 4 and rel.Z > tower.z1 - margin - 4 and rel.Z < tower.z2 + margin + 4 then
				return false
			end
		end
		return true
	end

	-- deux vaisseaux posés près de la station (leur place reste plate)
	local hubAngle = math.rad(Config.HubAngleDegrees)
	for _, side in { -1, 1 } do
		for step = 0, 12 do
			local angle = hubAngle + side * math.rad(18 + step * 2)
			local position = Vector3.new(math.cos(angle), 0, math.sin(angle)) * (Config.HubDistance + 20)
			if isFree(position, 20) then
				table.insert(padSpots, { position = position, angle = angle, side = side })
				break
			end
		end
	end

	-- sol : plat dans les zones de jeu, en relief ailleurs.
	-- Distance au plus proche élément de jeu (négative à l'intérieur).
	local halfX, halfZ = Config.PlotSize.x / 2, Config.PlotSize.z / 2
	local plotFrames = {}
	for _, center in plotCenters do
		table.insert(plotFrames, CFrame.lookAt(center, Vector3.new(0, center.Y, 0)))
	end
	local shopCenter = shopPosition()
	local function rectDistance(rel: Vector3, x1: number, x2: number, z1: number, z2: number): number
		local dx = math.max(x1 - rel.X, 0, rel.X - x2)
		local dz = math.max(z1 - rel.Z, 0, rel.Z - z2)
		return math.sqrt(dx * dx + dz * dz)
	end
	local function zoneDistance(position: Vector3): number
		local d = position.Magnitude - (Config.Arena.radius + 4)
		d = math.min(d, (position - hub).Magnitude - (Config.HubRadius + 4))
		d = math.min(d, (position - shopCenter).Magnitude - (Config.Shop.radius + 4))
		if position.Magnitude < Config.HubDistance then -- allées entre l'Arène et les bases
			local offset = (angleOf(position) - Config.HubAngleDegrees) % Config.ArcStepDegrees
			d = math.min(d, math.rad(math.min(offset, Config.ArcStepDegrees - offset)) * position.Magnitude - 9)
		end
		for _, pad in padSpots do
			d = math.min(d, (position - pad.position).Magnitude - 20)
		end
		for _, frame in plotFrames do
			local rel = frame:PointToObjectSpace(Vector3.new(position.X, frame.Position.Y, position.Z))
			d = math.min(d, rectDistance(rel, -halfX - 4, halfX + 4, -halfZ - 4, halfZ + 4))
			d = math.min(d, rectDistance(rel, tower.x1 - 4, tower.x2 + 4, tower.z1 - 4, tower.z2 + 4))
		end
		return d
	end
	-- neige de Noël : par plaques, jamais sur les bases, la station ni la boutique
	local function snowy(point: Vector3): boolean
		return math.noise(point.X / 60 + 0.5, point.Z / 60 - 0.5, 77) > 0.02 and zoneDistance(point) > 6
	end

	-- Dans Roblox : relief lisse en Terrain (dunes, cratères, matériaux variés).
	local terrain = WorldBuilder.Terrain or Workspace:FindFirstChildOfClass("Terrain")
	WorldBuilder.field = nil
	PlanetTerrain.terrain = nil
	PlanetTerrain.field = nil
	PlanetTerrain.features = {}
	PlanetTerrain.snowCells = {}
	if terrain then
		local function flatness(x: number, z: number): number
			local t = math.clamp((zoneDistance(Vector3.new(x, 0, z)) - PlanetTerrain.FlatMargin) / PlanetTerrain.Blend, 0, 1)
			return t * t * (3 - 2 * t)
		end
		-- cratères d'impact, loin des zones de jeu
		local craters: { PlanetTerrain.Crater } = {}
		for _ = 1, 200 do
			if #craters >= 6 then
				break
			end
			local angle = rng:NextNumber(0, math.pi * 2)
			-- jusque sur le bourrelet du bord, visible depuis les bases
			local distance = rng:NextNumber(Config.Arena.radius + 60, Config.GroundRadius + 45)
			local position = Vector3.new(math.cos(angle), 0, math.sin(angle)) * distance
			local radius = rng:NextNumber(12, 24)
			local apart = true
			for _, c in craters do
				if (Vector3.new(c.x, 0, c.z) - position).Magnitude < c.radius + radius + 30 then
					apart = false
				end
			end
			-- assez loin des zones de jeu pour que le relief y soit entier (cuvette bien creusée)
			if apart and zoneDistance(position) > radius * 1.2 + PlanetTerrain.FlatMargin + PlanetTerrain.Blend * 0.6 then
				table.insert(craters, { x = position.X, z = position.Z, radius = radius, depth = rng:NextNumber(3, 5) })
			end
		end
		local field = PlanetTerrain.new(Config.GroundRadius, flatness, 2026, craters)
		local ok, err = pcall(PlanetTerrain.write, terrain, field)
		if ok then
			WorldBuilder.field = field
			PlanetTerrain.terrain = terrain
			PlanetTerrain.field = field
			-- plaques de neige (Noël) : posées et retirées par SeasonDecor
			local cell = PlanetTerrain.SnowCell
			local reach = math.ceil(Config.GroundRadius / cell)
			for i = -reach, reach do
				for j = -reach, reach do
					local point = Vector3.new(i * cell, 0, j * cell)
					if point.Magnitude < Config.GroundRadius - cell and snowy(point) and zoneDistance(point) > 6 + cell * 0.75 then
						table.insert(PlanetTerrain.snowCells, point)
					end
				end
			end
		else
			warn("[WorldBuilder] sol en Terrain impossible, sol en facettes : " .. tostring(err))
		end
	end
	local terrainGround = WorldBuilder.field ~= nil

	-- Hors de Roblox (ou si le Terrain échoue) : sol en facettes.
	-- Tout sommet à moins d'une diagonale de case d'une zone reste plat : aucun triangle
	-- ne dépasse donc sous un sol de bâtiment.
	local flatUntil = PlanetSurface.Cell * (math.sqrt(2) + 2 * PlanetSurface.Jitter) + 4
	local function flatness(x: number, z: number): number
		local t = math.clamp((zoneDistance(Vector3.new(x, 0, z)) - flatUntil) / 45, 0, 1)
		return t * t * (3 - 2 * t)
	end
	local surface = if terrainGround then nil else PlanetSurface.new(Config.GroundRadius, flatness, 2026)
	WorldBuilder.surface = surface
	local function hidden(point: Vector3): boolean
		if point.Magnitude < Config.Arena.radius - 1 then
			return true
		end
		if (point - hub).Magnitude < Config.HubRadius - 1 or (point - shopPosition()).Magnitude < Config.Shop.radius - 1 then
			return true
		end
		for _, center in plotCenters do
			local rel = CFrame.lookAt(center, Vector3.new(0, center.Y, 0)):PointToObjectSpace(Vector3.new(point.X, center.Y, point.Z))
			if math.abs(rel.X) < halfX - 1 and math.abs(rel.Z) < halfZ - 1 then
				return true
			end
		end
		return false
	end
	if surface then
		PlanetSurface.build(surface, parent, hidden, snowy)
	end
	local function grounded(position: Vector3, lift: number): CFrame
		return CFrame.new(position.X, WorldBuilder.groundHeight(position.X, position.Z) + lift, position.Z)
	end

	local function randomSpot(): Vector3
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = rng:NextNumber(Config.Arena.radius, Config.GroundRadius)
		return Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
	end
	-- essaie `tries` positions et appelle build(position, taille) sur les places libres
	local function scatter(count: number, minSize: number, maxSize: number, marginFactor: number, build: (Vector3, number) -> ())
		local placed = 0
		for _ = 1, count * 25 do
			if placed >= count then
				break
			end
			local position = randomSpot()
			local size = rng:NextNumber(minSize, maxSize)
			if isFree(position, size * marginFactor) then
				placed += 1
				build(position, size)
			end
		end
	end

	-- arbres extraterrestres (turquoise ou violets), souvent en petits bosquets
	scatter(16, 7, 12, 0.6, function(position, size)
		local trees = rng:NextInteger(1, 3)
		for k = 1, trees do
			local offset = if k == 1 then Vector3.zero else Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1)).Unit * size * rng:NextNumber(0.9, 1.4)
			local spot = position + offset
			if k == 1 or isFree(spot, size * 0.5) then
				local scale = size / 10 * rng:NextNumber(0.75, 1.15)
				local foliage = if rng:NextNumber() < 0.6 then Planet.leafTeal else Planet.leafPurple
				PlanetSurface.alienTree(parent, grounded(spot, -0.3) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), scale, foliage, Planet.trunk, rng)
			end
		end
	end)

	-- rochers : gros blocs en Terrain (boules fondues), galets ronds à moitié enterrés
	scatter(60, 2, 8, 1, function(position, size)
		if terrainGround and size >= 4.5 then
			local material = if rng:NextNumber() < 0.7 then Enum.Material.Rock else Enum.Material.Basalt
			PlanetTerrain.boulder(terrain, grounded(position, 0).Position, size * 1.25, rng, material)
			return
		end
		local stones = if size >= 4.5 then 1 else rng:NextInteger(1, 3)
		for k = 1, stones do
			local d = if k == 1 then size else size * rng:NextNumber(0.35, 0.6)
			local spot = if k == 1 then position else position + Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1)) * size * 0.8
			part(parent, {
				Name = "Rock",
				Shape = Enum.PartType.Ball,
				Size = Vector3.one * d,
				CFrame = grounded(spot, d * rng:NextNumber(0.05, 0.2)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
				Color = if rng:NextNumber() < 0.5 then Planet.rock else Planet.rockDark,
				Material = if rng:NextNumber() < 0.6 then Enum.Material.Rock else Enum.Material.Slate,
			})
		end
	end)

	-- aiguilles de roche (formations hautes et penchées)
	scatter(12, 8, 14, 1, function(position, size)
		local height = size * rng:NextNumber(2, 3.5)
		if terrainGround then
			PlanetTerrain.spire(terrain, grounded(position, 0).Position, size, height, rng)
			return
		end
		local tilt = CFrame.Angles(rng:NextNumber(-0.12, 0.12), rng:NextNumber(0, 6.28), rng:NextNumber(-0.12, 0.12))
		local foot = grounded(position, 0)
		part(parent, {
			Name = "Spire",
			Size = Vector3.new(size, height, size * 0.8),
			CFrame = foot * CFrame.new(0, height / 2 - 2, 0) * tilt,
			Color = Planet.rock,
			Material = Enum.Material.Rock,
		})
		part(parent, {
			Name = "SpireTop",
			Size = Vector3.new(size * 0.6, height * 0.35, size * 0.5),
			CFrame = foot * CFrame.new(0, height - 2, 0) * tilt * CFrame.new(size * 0.15, height * 0.12, 0),
			Color = Planet.mountain,
			Material = Enum.Material.Rock,
		})
	end)

	-- cristaux lumineux
	scatter(18, 5, 9, 1, function(position, size)
		local color = Planet.crystals[rng:NextInteger(1, #Planet.crystals)]
		local cluster = Instance.new("Model")
		cluster.Name = "Crystals"
		cluster:SetAttribute("Pulse", true) -- respiration lumineuse (client)
		cluster.Parent = parent
		local foot = grounded(position, -0.5)
		local first: Part? = nil
		for i = 1, rng:NextInteger(3, 5) do
			local height = size * rng:NextNumber(0.6, 1.4)
			local width = height * 0.26
			local tip = width * 1.1
			local body = height - tip
			local axis = foot
				* CFrame.new(rng:NextNumber(-1.5, 1.5), 0, rng:NextNumber(-1.5, 1.5))
				* CFrame.Angles(rng:NextNumber(-0.5, 0.5), rng:NextNumber(0, 6.28), rng:NextNumber(-0.5, 0.5))
			-- prisme à huit faces (deux pavés tournés de 45°) et pointe en toit
			local function piece(name: string, size3: Vector3, cf: CFrame, wedge: boolean?): BasePart
				local p: BasePart = Instance.new(if wedge then "WedgePart" else "Part") :: any
				p.Name = name
				p.Anchored = true
				p.TopSurface = Enum.SurfaceType.Smooth
				p.BottomSurface = Enum.SurfaceType.Smooth
				p.Size = size3
				p.CFrame = cf
				p.Color = color
				p.Material = if i == 1 then Enum.Material.Neon else Enum.Material.Glass
				p.Transparency = if i == 1 then 0.15 else 0.3
				p.CastShadow = false
				p.Parent = cluster
				return p
			end
			local crystal = piece("Crystal", Vector3.new(width, body, width), axis * CFrame.new(0, body / 2, 0))
			piece("CrystalFacet", Vector3.new(width, body, width), axis * CFrame.new(0, body / 2, 0) * CFrame.Angles(0, math.rad(45), 0))
			for side = 0, 1 do
				piece("CrystalTip", Vector3.new(width * 0.98, tip, width * 0.49), axis * CFrame.new(0, body + tip / 2, 0) * CFrame.Angles(0, math.pi * side, 0) * CFrame.new(0, 0, -width * 0.245), true)
			end
			first = first or crystal
		end
		if first then
			local light = Instance.new("PointLight")
			light.Color = color
			light.Range = 16
			light.Brightness = 0.9
			SoftLight.nightOnly(light, 0.15) -- les cristaux brillent surtout la nuit
			light.Parent = first
		end
	end)

	for _, pad in padSpots do
		local style: Spaceships.Style = if pad.side < 0 then "fighter" else "cargo"
		local color = if pad.side < 0 then Color3.fromRGB(0, 200, 255) else Color3.fromRGB(255, 170, 60)
		buildLandingPad(parent, pad.position, pad.angle + math.rad(90), style, color)
	end
	if #padSpots == 0 then
		warn("[WorldBuilder] aucune place pour les vaisseaux posés")
	end

	-- ceinture de montagnes à l'horizon
	local mountains = Instance.new("Folder")
	mountains.Name = "Mountains"
	mountains.Parent = parent
	if not (terrain and WorldBuilder.terrainMountains(terrain, rng)) then
		buildBlockMountains(mountains, rng)
	end
	-- limite invisible de la carte (on ne peut pas passer par-dessus les montagnes)
	local boundaryRadius = Config.GroundRadius + 150
	local segments = 48
	for i = 0, segments - 1 do
		local angle = (i + 0.5) / segments * math.pi * 2
		local position = Vector3.new(math.cos(angle), 0, math.sin(angle)) * boundaryRadius
		local w = part(mountains, {
			Name = "Boundary",
			-- X : le long du cercle ; Z : épaisseur (vers le centre)
			Size = Vector3.new(2 * boundaryRadius * math.sin(math.pi / segments) + 2, 400, 4),
			CFrame = CFrame.lookAt(position + Vector3.new(0, 200, 0), Vector3.new(0, 200, 0)),
			Transparency = 1,
			CastShadow = false,
		})
		w.CanQuery = false
		w.CanTouch = false
	end
end

-- Hub central ---------------------------------------------------------------------------

local function boardAt(parent: Instance, center: Vector3, angleDeg: number, radius: number, size: Vector2, name: string): (Part, SurfaceGui)
	local angle = math.rad(angleDeg)
	local position = center + Vector3.new(math.cos(angle) * radius, 1 + size.Y / 2 + 1, math.sin(angle) * radius)
	local board = part(parent, {
		Name = name,
		Size = Vector3.new(size.X, size.Y, 0.6),
		CFrame = CFrame.lookAt(position, Vector3.new(center.X, position.Y, center.Z)),
		Color = Color3.fromRGB(20, 24, 40),
		Material = Enum.Material.SmoothPlastic,
	})
	part(parent, {
		Size = Vector3.new(size.X + 1, 0.6, 1),
		CFrame = board.CFrame * CFrame.new(0, size.Y / 2 + 0.3, 0),
		Color = Color3.fromRGB(95, 102, 116),
		Material = Enum.Material.Metal,
	})
	part(parent, {
		Size = Vector3.new(size.X - 2, 0.15, 1.05),
		CFrame = board.CFrame * CFrame.new(0, size.Y / 2 + 0.05, 0),
		Color = Color3.fromRGB(60, 160, 200),
		Material = Enum.Material.Neon,
	})
	for _, side in { -1, 1 } do
		part(parent, {
			Size = Vector3.new(0.8, size.Y + 2, 0.8),
			CFrame = board.CFrame * CFrame.new(side * (size.X / 2 + 0.4), -1, 0),
			Color = Color3.fromRGB(110, 116, 128),
			Material = Enum.Material.Metal,
		})
	end
	local gui = surfaceGui(board, Enum.NormalId.Front, 30)
	return board, gui
end

local function buildHub(parent: Instance): Instance
	local hub = Instance.new("Model")
	hub.Name = "Hub"
	local c = hubPosition()
	hub:SetAttribute("SafeZone", true)
	vcyl(hub, CFrame.new(c + Vector3.new(0, 0.5, 0)), 1, Config.HubRadius * 2, {
		Name = "Platform",
		Color = Color3.fromRGB(175, 180, 192),
		Material = Enum.Material.DiamondPlate,
	})
	-- liseré : disque un peu plus large, placé sous la plateforme (seul le bord dépasse)
	vcyl(hub, CFrame.new(c + Vector3.new(0, 0.4, 0)), 0.8, Config.HubRadius * 2 + 1.5, {
		Name = "Trim",
		Color = Color3.fromRGB(60, 160, 200),
		Material = Enum.Material.Neon,
	})
	-- marquage du point d'apparition
	vcyl(hub, CFrame.new(c + Vector3.new(0, 1.03, 0)), 0.06, 15, {
		Name = "SpawnRing",
		Color = Color3.fromRGB(70, 150, 185),
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
	})
	vcyl(hub, CFrame.new(c + Vector3.new(0, 1.05, 0)), 0.06, 13, {
		Color = Color3.fromRGB(95, 100, 112),
		Material = Enum.Material.Metal,
		CanCollide = false,
	})

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HubSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(10, 1, 10)
	spawn.CFrame = CFrame.new(c + Vector3.new(0, 1.5, 0))
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Parent = hub

	-- Dôme protecteur (décor) : la station est une zone sûre, personne ne peut s'y battre.
	local dome = ball(hub, CFrame.new(c), Config.HubRadius * 2 + 2, {
		Name = "SafeDome",
		Color = Color3.fromRGB(90, 170, 210),
		Transparency = 0.96,
		CanCollide = false,
		CastShadow = false,
	})
	dome.Material = Enum.Material.ForceField
	local safeGui = Instance.new("BillboardGui")
	safeGui.Size = UDim2.fromOffset(140, 22)
	safeGui.StudsOffsetWorldSpace = Vector3.new(0, 26, 0)
	safeGui.MaxDistance = 180
	safeGui.LightInfluence = 0
	safeGui.Parent = dome
	textLabel(safeGui, "Station · zone sûre", { TextColor3 = Color3.fromRGB(0, 210, 255), TextStrokeTransparency = 0.3 })

	-- Panneaux tournés vers le centre de la station, dos à l'Arène.
	local awayDeg = (Config.HubAngleDegrees) % 360 -- direction Arène -> station = "derrière" la station
	-- Panneau titre + règles
	local _, titleGui = boardAt(hub, c, awayDeg - 40, 32, Vector2.new(26, 14), "InfoBoard")
	local frame = Instance.new("Frame")
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromScale(1, 1)
	frame.Parent = titleGui
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0.04, 0)
	padding.PaddingRight = UDim.new(0.04, 0)
	padding.PaddingTop = UDim.new(0.04, 0)
	padding.Parent = frame
	textLabel(frame, "Base Spatiale Tycoon", {
		Size = UDim2.fromScale(1, 0.18),
		TextColor3 = Color3.fromRGB(0, 210, 255),
	})
	textLabel(
		frame,
		"Prends une base libre (cercle vert).\n"
			.. "Tes revenus vont au coffre. Vide-le pour acheter.\n"
			.. "Les autres peuvent le piller. Défends-le.\n"
			.. "Le drapeau de l'Arène donne +15 %.\n"
			.. "Les scientifiques débloquent armes et défenses.\n"
			.. "La station est une zone sûre.",
		{
			Size = UDim2.fromScale(1, 0.74),
			Position = UDim2.fromScale(0, 0.22),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			Font = Enum.Font.FredokaOne,
			TextWrapped = true,
		}
	)

	-- Classement (rempli par LeaderboardService)
	local leaderboard, boardGui = boardAt(hub, c, awayDeg + 40, 32, Vector2.new(18, 16), "LeaderboardBoard")
	leaderboard:SetAttribute("Leaderboard", true)
	local list = Instance.new("Frame")
	list.Name = "List"
	list.BackgroundTransparency = 1
	list.Size = UDim2.fromScale(1, 1)
	list.Parent = boardGui
	textLabel(list, "Meilleurs bâtisseurs", {
		Name = "Title",
		Size = UDim2.fromScale(1, 0.1),
		Position = UDim2.fromScale(0, 0.02),
		TextColor3 = Color3.fromRGB(255, 200, 60),
	})
	for i = 1, Config.LeaderboardSize do
		textLabel(list, "", {
			Name = "Row" .. i,
			Size = UDim2.new(0.9, 0, 0.075, 0),
			Position = UDim2.new(0.05, 0, 0.13 + (i - 1) * 0.085, 0),
			TextXAlignment = Enum.TextXAlignment.Left,
			Font = Enum.Font.FredokaOne,
		})
	end

	Detailing.apply(hub, nil, c.Y + 1) -- matières, joints de panneaux, sable au pied des murs
	Soften.apply(hub)
	hub.Parent = parent
	return hub
end

-- Boutique de scientifiques ------------------------------------------------------------------
-- Plateforme ronde sur l'allée station -> Arène : 4 présentoirs autour, le Paquet Galactique au centre.
-- Chaque présentoir a une ProximityPrompt "PackPrompt" (attribut PackId) qui ouvre la boutique côté client.

export type ShopInfo = {
	model: Model,
	center: Vector3,
	prompts: { ProximityPrompt },
}

local function packColor(pack: Research.Pack): Color3
	return Color3.fromRGB(pack.color[1], pack.color[2], pack.color[3])
end

local function buildPackStand(parent: Instance, position: Vector3, facing: Vector3, pack: Research.Pack, big: boolean): ProximityPrompt
	local color = packColor(pack)
	local scale = if big then 1.3 else 1
	local stand = Instance.new("Model")
	stand.Name = "Pack_" .. pack.id
	vcyl(stand, CFrame.new(position + Vector3.new(0, 1.6, 0)), 2, 5 * scale, {
		Name = "Pedestal",
		Color = Color3.fromRGB(40, 44, 60),
		Material = Enum.Material.Metal,
	})
	vcyl(stand, CFrame.new(position + Vector3.new(0, 2.5, 0)), 0.2, 5.3 * scale, {
		Color = color,
		Material = Enum.Material.Neon,
	})
	-- la carte géante qui flotte au-dessus du présentoir
	local cardHeight = 5.6 * scale
	local cardCFrame = CFrame.lookAt(position + Vector3.new(0, 3.4 + cardHeight / 2, 0), position + Vector3.new(facing.X, 3.4 + cardHeight / 2, facing.Z))
	local card = part(stand, {
		Name = "Card",
		Size = Vector3.new(4 * scale, cardHeight, 0.3),
		CFrame = cardCFrame,
		Color = Color3.fromRGB(16, 20, 36),
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
	})
	part(stand, {
		Size = Vector3.new(4 * scale + 0.4, cardHeight + 0.4, 0.2),
		CFrame = cardCFrame * CFrame.new(0, 0, 0.1),
		Color = color,
		Material = Enum.Material.Neon,
		CanCollide = false,
	})
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = surfaceGui(card, face, 50)
		local frame = Instance.new("Frame")
		frame.BackgroundTransparency = 1
		frame.Size = UDim2.fromScale(1, 1)
		frame.Parent = gui
		textLabel(frame, "🧪", { Size = UDim2.fromScale(1, 0.3), Position = UDim2.fromScale(0, 0.06) })
		textLabel(frame, string.upper(pack.name), {
			Size = UDim2.fromScale(0.9, 0.26),
			Position = UDim2.fromScale(0.05, 0.38),
			TextColor3 = color,
			Font = Enum.Font.LuckiestGuy,
		})
		textLabel(frame, "5 scientifiques\n" .. Format.cost(pack.cost), {
			Size = UDim2.fromScale(0.9, 0.2),
			Position = UDim2.fromScale(0.05, 0.7),
			TextColor3 = Color3.fromRGB(220, 230, 255),
			Font = Enum.Font.FredokaOne,
		})
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PackPrompt"
	prompt.ActionText = "Voir les paquets"
	prompt.ObjectText = pack.name
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("PackId", pack.id)
	prompt.Parent = stand:FindFirstChild("Pedestal")
	stand.Parent = parent
	return prompt
end

local function buildShop(parent: Instance): ShopInfo
	local shop = Instance.new("Model")
	shop.Name = "ScientistShop"
	shop:SetAttribute("SafeZone", true)
	local c = shopPosition()
	local toArena = -c.Unit
	local radius = Config.Shop.radius
	vcyl(shop, CFrame.new(c + Vector3.new(0, 0.5, 0)), 1, radius * 2, {
		Name = "Platform",
		Color = Color3.fromRGB(60, 52, 88),
		Material = Enum.Material.DiamondPlate,
	})
	vcyl(shop, CFrame.new(c + Vector3.new(0, 0.4, 0)), 0.8, radius * 2 + 1.5, {
		Name = "Trim",
		Color = Color3.fromRGB(190, 100, 170),
		Material = Enum.Material.Neon,
	})
	-- piliers et anneau lumineux (en dehors de l'allée)
	local axis = math.deg(math.atan2(toArena.Z, toArena.X))
	for _, offset in { 40, 90, 140, 220, 270, 320 } do
		local angle = math.rad(axis + offset)
		local at = c + Vector3.new(math.cos(angle) * (radius - 1.5), 0, math.sin(angle) * (radius - 1.5))
		part(shop, {
			Name = "Pillar",
			Size = Vector3.new(1.4, 16, 1.4),
			CFrame = CFrame.new(at + Vector3.new(0, 9, 0)),
			Color = Color3.fromRGB(110, 116, 128),
			Material = Enum.Material.Metal,
		})
	end
	local ringSegments = 24
	for k = 0, ringSegments - 1 do
		local a0 = math.rad(k * 360 / ringSegments)
		local a1 = math.rad((k + 1) * 360 / ringSegments)
		local p0 = c + Vector3.new(math.cos(a0) * (radius - 1.5), 17.5, math.sin(a0) * (radius - 1.5))
		local p1 = c + Vector3.new(math.cos(a1) * (radius - 1.5), 17.5, math.sin(a1) * (radius - 1.5))
		part(shop, {
			Size = Vector3.new(1, 1, (p1 - p0).Magnitude + 0.3),
			CFrame = CFrame.lookAt((p0 + p1) / 2, p1),
			Color = Color3.fromRGB(110, 100, 130),
			Material = Enum.Material.Metal,
			CanCollide = false,
		})
	end
	-- enseigne
	local sign = part(shop, {
		Name = "SignAnchor",
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(c + Vector3.new(0, 22, 0)),
		Transparency = 1,
		CanCollide = false,
	})
	local signGui = Instance.new("BillboardGui")
	signGui.Size = UDim2.fromOffset(170, 34)
	signGui.MaxDistance = 200
	signGui.LightInfluence = 0
	signGui.Parent = sign
	textLabel(signGui, "Boutique\nzone sûre", {
		TextColor3 = Color3.fromRGB(255, 140, 230),
		TextStrokeTransparency = 0.3,
	})

	-- présentoirs : 4 autour (de part et d'autre de l'allée), le plus rare au centre
	local prompts = {}
	local offsets = { -120, -60, 60, 120 } -- degrés autour de la direction de l'Arène
	for index, pack in Research.Packs do
		local position: Vector3
		local big = index == #Research.Packs
		if big then
			position = c
		else
			local angle = math.rad(axis + offsets[index])
			position = c + Vector3.new(math.cos(angle) * 14, 0, math.sin(angle) * 14)
		end
		-- les cartes regardent l'allée (le centre), la carte centrale regarde la station
		local facing = if big then c - toArena * 10 else Vector3.new(c.X, 0, c.Z)
		table.insert(prompts, buildPackStand(shop, position, facing, pack, big))
	end

	Detailing.apply(shop, nil, c.Y + 1)
	Soften.apply(shop)
	shop.Parent = parent
	return { model = shop, center = c, prompts = prompts }
end

-- Bases ---------------------------------------------------------------------------------

function WorldBuilder.createPad(parent: Instance, o: CFrame, item: Items.Item): BasePart
	local pad = vcyl(parent, o * CFrame.new(item.padX, Items.levelY(item.padLevel) + 0.25, item.padZ), 0.5, 5, {
		Name = item.id,
		Color = WorldBuilder.FreeColor,
		Material = Enum.Material.SmoothPlastic,
	})
	pad:SetAttribute("ItemId", item.id)
	pad:SetAttribute("Cost", item.cost)
	pad:SetAttribute("State", "hidden")

	local gui = Instance.new("BillboardGui")
	gui.Name = "PadLabel"
	gui.Size = UDim2.fromOffset(220, 78)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 4.5, 0)
	gui.MaxDistance = 70
	gui.LightInfluence = 0
	gui.Parent = pad
	textLabel(gui, item.name, {
		Name = "NameLabel",
		Size = UDim2.fromScale(1, 0.38),
		TextStrokeTransparency = 0.3,
	})
	textLabel(gui, Format.cost(item.cost), {
		Name = "CostLabel",
		Size = UDim2.fromScale(1, 0.34),
		Position = UDim2.fromScale(0, 0.38),
		TextColor3 = Color3.fromRGB(90, 255, 120),
		TextStrokeTransparency = 0.3,
	})
	textLabel(gui, item.description, {
		Name = "DescLabel",
		Size = UDim2.fromScale(1, 0.26),
		Position = UDim2.fromScale(0, 0.74),
		Font = Enum.Font.FredokaOne,
		TextColor3 = Color3.fromRGB(200, 220, 255),
		TextStrokeTransparency = 0.5,
	})
	return pad
end

-- origin : repère imposé (base de la cinématique, hors carte) ; sinon l'emplacement n° index.
local function buildPlot(parent: Instance, index: number, origin: CFrame?): PlotSlot
	local cx, cz = Config.plotCenter(index)
	local center = if origin then origin.Position else Vector3.new(cx, 1, cz)
	-- L'axe -Z local de la base pointe vers l'Arène : l'entrée est donc en z = -80.
	local o = origin or CFrame.lookAt(center, Vector3.new(0, 1, 0))
	local color = WorldBuilder.PlotColors[index]
	local half = { x = Config.PlotSize.x / 2, z = Config.PlotSize.z / 2 }

	local model = Instance.new("Model")
	model.Name = "Plot" .. index
	model:SetAttribute("PlotId", index)
	model:SetAttribute("Status", "free")

	local static = Instance.new("Folder")
	static.Name = "Static"
	static.Parent = model
	local function folder(name: string): Folder
		local f = Instance.new("Folder")
		f.Name = name
		f.Parent = model
		return f
	end
	local padsFolder = folder("Pads")
	local buildings = folder("Buildings")
	local drops = folder("Drops")
	local meteors = folder("Meteors")

	local floor = part(static, {
		Name = "Floor",
		Size = Vector3.new(Config.PlotSize.x, 1, Config.PlotSize.z),
		CFrame = o * CFrame.new(0, -0.5, 0),
		Color = Color3.fromRGB(82, 86, 96),
		Material = Enum.Material.DiamondPlate,
	})
	model.PrimaryPart = floor
	-- dallage en deux tons et bandes de sécurité (la plaque de fond fait les joints)
	FloorTiles.build(static, o, Vector2.new(Config.PlotSize.x, Config.PlotSize.z))
	FloorTiles.paint(model, Color3.fromRGB(126, 130, 140), Enum.Material.DiamondPlate)
	-- bordure en métal avec un fin filet de la couleur d'équipe
	for _, side in { -1, 1 } do
		part(static, {
			Name = "Edge",
			Size = Vector3.new(Config.PlotSize.x, 0.4, 1.6),
			CFrame = o * CFrame.new(0, 0.2, side * (half.z - 0.8)),
			Color = Color3.fromRGB(88, 94, 106),
			Material = Enum.Material.Metal,
		})
		part(static, {
			Name = "Edge",
			Size = Vector3.new(1.6, 0.4, Config.PlotSize.z),
			CFrame = o * CFrame.new(side * (half.x - 0.8), 0.2, 0),
			Color = Color3.fromRGB(88, 94, 106),
			Material = Enum.Material.Metal,
		})
		part(static, {
			Size = Vector3.new(Config.PlotSize.x - 3.2, 0.06, 0.3),
			CFrame = o * CFrame.new(0, 0.13, side * (half.z - 1.9)),
			Color = color,
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
		})
		part(static, {
			Size = Vector3.new(0.3, 0.06, Config.PlotSize.z - 3.2),
			CFrame = o * CFrame.new(side * (half.x - 1.9), 0.13, 0),
			Color = color,
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
		})
	end

	-- Allée entre l'entrée de la base et l'Arène
	-- (LookVector pointe de la base vers l'Arène)
	local entrance = center + o.LookVector * half.z
	local outward = -Vector3.new(o.LookVector.X, 0, o.LookVector.Z).Unit -- de l'Arène vers la base
	local arenaEdge = outward * Config.Arena.radius + Vector3.new(0, 1, 0)
	if not origin then
		WorldBuilder.path(static, entrance, arenaEdge, color)
	end

	-- Murs d'énergie : on n'entre dans la base que par le portail.
	local wallHeight = Config.WallHeight
	local gateHalf = 14 -- les piliers du portail sont en x = ±14
	local fenceHeight = 3
	local postSpacing = 20
	local function wall(name: string, x: number, z: number, sx: number, sz: number)
		local w = part(static, {
			Name = name,
			Size = Vector3.new(sx, wallHeight, sz),
			CFrame = o * CFrame.new(x, wallHeight / 2, z),
			Color = color,
			Material = Enum.Material.ForceField,
			Transparency = 0.97, -- champ presque invisible : un léger reflet seulement
			CastShadow = false,
		})
		-- les tirs traversent le champ d'énergie (les tours défendent aussi l'allée)
		w.CanQuery = false
		w.CanTouch = false
		-- muret en métal au pied du champ
		part(static, {
			Name = "Fence",
			Size = Vector3.new(math.max(sx, 1.4), fenceHeight, math.max(sz, 1.4)),
			CFrame = o * CFrame.new(x, fenceHeight / 2, z),
			Color = Color3.fromRGB(78, 84, 96),
			Material = Enum.Material.Metal,
		})
		part(static, {
			Name = "FenceCap",
			Size = Vector3.new(math.max(sx, 1.8), 0.3, math.max(sz, 1.8)),
			CFrame = o * CFrame.new(x, fenceHeight + 0.15, z),
			Color = Color3.fromRGB(110, 116, 128),
			Material = Enum.Material.DiamondPlate,
		})
		-- poteaux émetteurs du champ, avec une petite balise de la couleur d'équipe
		local length = math.max(sx, sz)
		local count = math.max(1, math.floor(length / postSpacing))
		for i = 0, count do
			local t = -length / 2 + i * (length / count)
			local px, pz = if sx >= sz then x + t else x, if sx >= sz then z else z + t
			part(static, {
				Name = "FencePost",
				Size = Vector3.new(1.6, 7, 1.6),
				CFrame = o * CFrame.new(px, 3.5, pz),
				Color = Color3.fromRGB(100, 106, 118),
				Material = Enum.Material.Metal,
			})
			part(static, {
				Name = "FenceLamp",
				Size = Vector3.new(1, 0.5, 1),
				CFrame = o * CFrame.new(px, 7.25, pz),
				Color = color,
				Material = Enum.Material.Neon,
			})
		end
	end
	local frontLen = half.x - gateHalf
	wall("WallFrontLeft", -(gateHalf + frontLen / 2), -half.z, frontLen, 1)
	wall("WallFrontRight", gateHalf + frontLen / 2, -half.z, frontLen, 1)
	-- mur du fond : ouvert devant la porte de la tour du QG
	local door = Items.Layout.Tower.door
	local doorLeft, doorRight = door.x - door.width / 2, door.x + door.width / 2
	wall("WallBack", (-half.x + doorLeft) / 2, half.z, doorLeft + half.x, 1)
	wall("WallBackRight", (doorRight + half.x) / 2, half.z, half.x - doorRight, 1)
	wall("WallLeft", -half.x, 0, 1, Config.PlotSize.z)
	wall("WallRight", half.x, 0, 1, Config.PlotSize.z)

	-- Portail d'entrée avec le nom de l'équipe
	local gateZ = Items.Layout.Gate.z
	for _, side in { -1, 1 } do
		part(static, {
			Name = "GatePillar",
			Size = Vector3.new(2.5, 14, 2.5),
			CFrame = o * CFrame.new(side * 14, 7, gateZ),
			Color = Color3.fromRGB(110, 116, 128),
			Material = Enum.Material.Metal,
		})
	end
	local beam = part(static, {
		Name = "GateSign",
		Size = Vector3.new(31, 3.5, 1.5),
		CFrame = o * CFrame.new(0, 15.75, gateZ),
		Color = Color3.fromRGB(20, 24, 40),
	})
	part(static, {
		Size = Vector3.new(31.2, 0.2, 1.6),
		CFrame = o * CFrame.new(0, 13.9, gateZ),
		Color = color,
		Material = Enum.Material.Neon,
	})
	local signLabels = {}
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = surfaceGui(beam, face, 30)
		table.insert(signLabels, textLabel(gui, "Base " .. index .. " · libre", { TextColor3 = color }))
	end

	-- Cercle pour revendiquer la base
	local claimPad = vcyl(static, o * CFrame.new(Items.Layout.ClaimPad.x, 0.2, Items.Layout.ClaimPad.z), 0.4, 10, {
		Name = "ClaimPad",
		Color = WorldBuilder.FreeColor,
		Material = Enum.Material.SmoothPlastic,
	})
	local claimGui = Instance.new("BillboardGui")
	claimGui.Size = UDim2.fromOffset(140, 36)
	claimGui.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
	claimGui.MaxDistance = 110
	claimGui.LightInfluence = 0
	claimGui.Parent = claimPad
	local claimLabel = textLabel(claimGui, "Base libre\nmarche ici", {
		TextStrokeTransparency = 0.3,
		TextColor3 = WorldBuilder.FreeColor,
	})

	-- Ligne de production 1 (toujours présente)
	ModelLibrary.buildLine(static, o, 1, color)

	-- Coffre-fort : reçoit les revenus automatiques (pillable par les autres équipes)
	local vault = ModelLibrary.buildVault(static, o, color)

	-- Centre de recherche : on y recrute des scientifiques
	local lab = ModelLibrary.buildResearchLab(static, o, color)

	-- Tour du QG (rez-de-chaussée + sous-sol) : les étages s'achètent
	ModelLibrary.buildTowerShell(static, o, color)

	-- style de la maquette : clôtures, piliers et lampadaires en blanc et bleu nuit
	-- (le sol, les dalles et les allées gardent leurs teintes de thème)
	ModelLibrary.restyle(static, { Floor = true, Tile = true, Path = true, Hazard = true, ClaimPad = true, GateSign = true })
	-- finitions réalistes puis arêtes arrondies (clôtures, portail, tour) ; le sol et les dalles restent plats
	local flat = { Floor = true, Tile = true, Path = true, Hazard = true, ClaimPad = true }
	Detailing.apply(static, flat, o.Position.Y)
	Soften.apply(static, flat)

	-- Boutons d'achat
	local pads = {}
	for _, item in Items.List do
		pads[item.id] = WorldBuilder.createPad(padsFolder, o, item)
	end

	model.Parent = parent

	local spawnLocal = Items.Layout.Spawn
	return {
		id = index,
		model = model,
		origin = o,
		color = color,
		colorName = WorldBuilder.PlotColorNames[index],
		pads = pads,
		buildings = buildings,
		drops = drops,
		meteors = meteors,
		claimPad = claimPad,
		claimLabel = claimLabel,
		signLabels = signLabels,
		-- regard tourné vers l'intérieur de la base (+Z local)
		spawnCFrame = o * CFrame.new(spawnLocal.x, 4, spawnLocal.z) * CFrame.Angles(0, math.pi, 0),
		vault = vault,
		lab = lab,
	}
end

WorldBuilder.buildPlot = buildPlot

-- Arène centrale ------------------------------------------------------------------------

local function buildArena(parent: Instance): ArenaInfo
	local arena = Instance.new("Model")
	arena.Name = "Arena"
	arena:SetAttribute("OwnerPlotId", 0)
	arena:SetAttribute("CapturePlotId", 0)
	arena:SetAttribute("CaptureProgress", 0)
	arena:SetAttribute("Contested", false)
	local radius = Config.Arena.radius
	local center = Vector3.new(0, 0, 0)

	local floor = vcyl(arena, CFrame.new(0, 0.3, 0), 0.6, radius * 2, {
		Name = "Floor",
		Color = Color3.fromRGB(96, 100, 112),
		Material = Enum.Material.DiamondPlate,
	})
	arena.PrimaryPart = floor
	vcyl(arena, CFrame.new(0, 0.22, 0), 0.44, radius * 2 + 2, {
		Name = "Trim",
		Color = Color3.fromRGB(205, 160, 70),
		Material = Enum.Material.Neon,
		CanCollide = false,
	})
	-- grand anneau intérieur décoratif
	vcyl(arena, CFrame.new(0, 0.62, 0), 0.05, radius * 1.2, {
		Color = Color3.fromRGB(90, 95, 110),
		Material = Enum.Material.Slate,
		CanCollide = false,
	})

	-- Muret circulaire avec 6 ouvertures (une par allée, tous les 60°)
	local step = Config.ArcStepDegrees
	local gap = 9 -- demi-ouverture en degrés
	local panels = 4
	for k = 0, 360 / step - 1 do
		local startDeg = Config.HubAngleDegrees + k * step + gap
		local span = (step - 2 * gap) / panels
		for i = 0, panels - 1 do
			local a = math.rad(startDeg + (i + 0.5) * span)
			local length = 2 * radius * math.sin(math.rad(span / 2)) + 0.6
			local position = Vector3.new(math.cos(a) * radius, 2.5, math.sin(a) * radius)
			part(arena, {
				Name = "Rampart",
				Size = Vector3.new(length, 4, 1.6),
				CFrame = CFrame.lookAt(position, Vector3.new(0, 2.5, 0)),
				Color = Color3.fromRGB(120, 126, 140),
				Material = Enum.Material.Metal,
			})
		end
	end

	-- Abris pour se cacher (caisses et piliers), symétriques
	local rng = Random.new(7)
	for k = 0, 5 do
		local base = math.rad(Config.HubAngleDegrees + k * step + step / 2)
		for _, dist in { 34, 58 } do
			local position = Vector3.new(math.cos(base) * dist, 0, math.sin(base) * dist)
			if dist == 34 then
				local pillar = vcyl(arena, CFrame.new(position + Vector3.new(0, 6, 0)), 12, 5, {
					Name = "Cover",
					Color = Color3.fromRGB(150, 155, 170),
					Material = Enum.Material.Metal,
				})
				pillar:SetAttribute("Cover", true)
				vcyl(arena, CFrame.new(position + Vector3.new(0, 12.2, 0)), 0.4, 5.4, {
					Color = Color3.fromRGB(95, 100, 112),
					Material = Enum.Material.DiamondPlate,
				})
				vcyl(arena, CFrame.new(position + Vector3.new(0, 11.4, 0)), 0.25, 5.15, {
					Color = Color3.fromRGB(205, 160, 70),
					Material = Enum.Material.Neon,
				})
			else
				local size = rng:NextNumber(5, 7)
				local look = CFrame.lookAt(position, Vector3.zero)
				part(arena, {
					Name = "Cover",
					Size = Vector3.new(size * 1.6, size, size),
					CFrame = look + Vector3.new(0, size / 2 + 0.6, 0),
					Color = Color3.fromRGB(84, 92, 104),
					Material = Enum.Material.CorrodedMetal,
				})
				part(arena, {
					Size = Vector3.new(size * 1.6 + 0.2, 0.4, size + 0.2),
					CFrame = look + Vector3.new(0, size + 0.6, 0),
					Color = Color3.fromRGB(120, 126, 138),
					Material = Enum.Material.DiamondPlate,
				})
				part(arena, {
					Size = Vector3.new(size * 1.6 + 0.25, 0.5, 0.15),
					CFrame = look * CFrame.new(0, 0, -size / 2 - 0.05) + Vector3.new(0, size * 0.75 + 0.6, 0),
					Color = Color3.fromRGB(205, 160, 70),
					Material = Enum.Material.SmoothPlastic,
				})
			end
		end
	end

	-- Zone de capture et drapeau
	local captureRing = vcyl(arena, CFrame.new(0, 0.66, 0), 0.1, Config.Arena.captureRadius * 2, {
		Name = "CaptureRing",
		Color = Color3.fromRGB(235, 235, 240),
		Material = Enum.Material.Neon,
		Transparency = 0.8,
		CanCollide = false,
	})
	local podium = vcyl(arena, CFrame.new(0, 1.6, 0), 2, 8, {
		Name = "Podium",
		Color = Color3.fromRGB(60, 64, 76),
		Material = Enum.Material.Metal,
	})
	local poleHeight = 30
	local pole = vcyl(arena, CFrame.new(0, 2.6 + poleHeight / 2, 0), poleHeight, 0.8, {
		Name = "Pole",
		Color = Color3.fromRGB(210, 215, 225),
		Material = Enum.Material.Metal,
	})
	local top = ball(arena, CFrame.new(0, 2.6 + poleHeight + 0.6, 0), 1.6, {
		Color = Color3.fromRGB(255, 200, 60),
		Material = Enum.Material.Neon,
	})
	local flag = part(arena, {
		Name = "Flag",
		Size = Vector3.new(11, 7, 0.3),
		CFrame = CFrame.new(5.9, 2.6 + poleHeight - 4, 0),
		Color = Color3.fromRGB(235, 235, 240),
		Material = Enum.Material.Fabric,
		CanCollide = false,
	})
	local flagGui = Instance.new("BillboardGui")
	flagGui.Name = "FlagGui"
	flagGui.Size = UDim2.fromOffset(160, 36)
	flagGui.StudsOffsetWorldSpace = Vector3.new(0, 4, 0)
	flagGui.MaxDistance = 220
	flagGui.LightInfluence = 0
	flagGui.Parent = top
	local flagLabel = textLabel(flagGui, "Drapeau libre", {
		Name = "FlagLabel",
		TextStrokeTransparency = 0.3,
	})

	arena.Parent = parent
	return {
		model = arena,
		flag = flag,
		flagLabel = flagLabel,
		flagGui = flagGui,
		flagParts = { podium, pole, top, flag }, -- cachés pendant les mini-jeux (et le drapeau à Noël)
		captureRing = captureRing,
		center = center,
	}
end

-- Allée lumineuse entre deux points (sol)
function WorldBuilder.path(parent: Instance, from: Vector3, to: Vector3, color: Color3)
	local length = (to - from).Magnitude
	local cf = CFrame.lookAt((from + to) / 2, to)
	part(parent, {
		Name = "Path",
		Size = Vector3.new(10, 0.4, length),
		CFrame = cf * CFrame.new(0, -0.3, 0),
		Color = Color3.fromRGB(150, 155, 165),
		Material = Enum.Material.DiamondPlate,
	})
	for _, side in { -1, 1 } do
		part(parent, {
			Name = "Curb",
			Size = Vector3.new(0.8, 0.7, length),
			CFrame = cf * CFrame.new(side * 5.4, -0.15, 0),
			Color = Color3.fromRGB(96, 102, 114),
			Material = Enum.Material.Metal,
		})
	end
	-- lampadaires tous les ~24 studs, en quinconce
	local lamps = math.max(1, math.floor(length / 24))
	for i = 1, lamps do
		local side = if i % 2 == 0 then 1 else -1
		local z = -length / 2 + i * (length / (lamps + 1))
		local base = cf * CFrame.new(side * 6.4, 0, z)
		part(parent, {
			Name = "LampPost",
			Size = Vector3.new(0.5, 7.2, 0.5),
			CFrame = base * CFrame.new(0, 2.2, 0), -- descend sous le sol (l'allée est surélevée)
			Color = Color3.fromRGB(80, 86, 98),
			Material = Enum.Material.Metal,
		})
		local head = part(parent, {
			Name = "LampHead",
			Size = Vector3.new(1.6, 0.35, 0.9),
			CFrame = base * CFrame.new(-side * 0.55, 5.8, 0),
			Color = Color3.fromRGB(80, 86, 98),
			Material = Enum.Material.Metal,
		})
		part(parent, {
			Name = "LampGlow",
			Size = Vector3.new(1.3, 0.1, 0.6),
			CFrame = head.CFrame * CFrame.new(0, -0.2, 0),
			Color = Color3.fromRGB(255, 225, 180),
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Bottom
		light.Angle = 100
		light.Range = 16
		light.Brightness = 1.2
		light.Color = Color3.fromRGB(255, 220, 180)
		SoftLight.nightOnly(light, 0) -- lampadaire : éteint le jour
		light.Parent = head
	end
	-- fin filet de la couleur de l'allée, au ras du sol
	for _, side in { -1, 1 } do
		part(parent, {
			Size = Vector3.new(0.25, 0.05, length),
			CFrame = cf * CFrame.new(side * 4.6, -0.08, 0),
			Color = color,
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
		})
	end
end

WorldBuilder.arena = nil :: ArenaInfo?
WorldBuilder.shop = nil :: ShopInfo?
WorldBuilder.surface = nil :: PlanetSurface.Surface?
WorldBuilder.field = nil :: PlanetTerrain.Field?
-- Terrain à utiliser pour le sol : nil = celui du Workspace (les tests en mettent un simulé).
WorldBuilder.Terrain = nil :: any

-- Hauteur du sol en (x, z) ; 0 tant que le monde n'est pas construit.
function WorldBuilder.groundHeight(x: number, z: number): number
	local field = WorldBuilder.field
	if field then
		return PlanetTerrain.heightAt(field, x, z)
	end
	local surface = WorldBuilder.surface
	if surface then
		return PlanetSurface.heightAt(surface, x, z)
	end
	return 0
end

function WorldBuilder.build(): { PlotSlot }
	setupLighting()

	local world = Instance.new("Folder")
	world.Name = "World"
	world.Parent = Workspace

	local plotsFolder = Instance.new("Folder")
	plotsFolder.Name = "Plots"
	plotsFolder.Parent = Workspace

	local slots = {}
	local centers = {}
	for index = 1, Config.PlotCount do
		local slot = buildPlot(plotsFolder, index)
		table.insert(slots, slot)
		table.insert(centers, slot.origin.Position - Vector3.new(0, 1, 0))
	end

	buildGround(world, centers)
	buildHub(world)
	WorldBuilder.arena = buildArena(world)
	WorldBuilder.shop = buildShop(world)
	-- allée station -> boutique -> Arène
	local hub = hubPosition()
	local toArena = -hub.Unit
	local shop = shopPosition()
	local lift = Vector3.new(0, 1, 0)
	WorldBuilder.path(world, hub + toArena * Config.HubRadius + lift, shop - toArena * Config.Shop.radius + lift, Color3.fromRGB(0, 200, 255))
	WorldBuilder.path(world, shop + toArena * Config.Shop.radius + lift, -toArena * Config.Arena.radius + lift, Color3.fromRGB(0, 200, 255))
	buildSkyObjects(world)

	-- Le terrain par défaut d'un nouveau place (Baseplate) n'est pas utile ici.
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end

	return slots
end

return WorldBuilder
