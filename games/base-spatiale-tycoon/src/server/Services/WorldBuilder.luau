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

local ModelLibrary = require(script.Parent.ModelLibrary)

local part = ModelLibrary.part
local vcyl = ModelLibrary.vcyl
local ball = ModelLibrary.ball

local WorldBuilder = {}

WorldBuilder.PlotColors = {
	Color3.fromRGB(0, 200, 255), -- cyan
	Color3.fromRGB(255, 80, 200), -- magenta
	Color3.fromRGB(255, 150, 40), -- orange
	Color3.fromRGB(120, 255, 80), -- vert
	Color3.fromRGB(160, 110, 255), -- violet
}
WorldBuilder.PlotColorNames = { "Cyan", "Magenta", "Orange", "Verte", "Violette" }

WorldBuilder.FreeColor = Color3.fromRGB(60, 255, 120)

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
	label.Font = Enum.Font.GothamBold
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

local function setupLighting()
	Workspace.Gravity = Config.Gravity
	Lighting.ClockTime = 0
	Lighting.Brightness = 2
	Lighting.Ambient = Color3.fromRGB(70, 70, 95)
	Lighting.OutdoorAmbient = Color3.fromRGB(95, 95, 125)
	Lighting.EnvironmentDiffuseScale = 0.4
	Lighting.EnvironmentSpecularScale = 0.6
	Lighting.GlobalShadows = true
	Lighting.FogEnd = 100000

	for _, child in Lighting:GetChildren() do
		if child:IsA("Sky") or child:IsA("Atmosphere") or child:IsA("PostEffect") then
			child:Destroy()
		end
	end
	local sky = Instance.new("Sky")
	sky.StarCount = 5000
	sky.MoonAngularSize = 14
	sky.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.7
	bloom.Size = 28
	bloom.Threshold = 0.85
	bloom.Parent = Lighting

	local color = Instance.new("ColorCorrectionEffect")
	color.Saturation = 0.15
	color.Contrast = 0.08
	color.Parent = Lighting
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

local function buildGround(parent: Instance, plotCenters: { Vector3 })
	part(parent, {
		Name = "MoonGround",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(4, Config.GroundRadius * 2, Config.GroundRadius * 2),
		CFrame = CFrame.new(0, -2, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(118, 118, 124),
		Material = Enum.Material.Slate,
	})

	-- Cratères et rochers, placés loin du hub et des bases.
	local rng = Random.new(2026)
	local hub = hubPosition()
	local function isFree(position: Vector3, margin: number): boolean
		if position.Magnitude < Config.Arena.radius + 4 + margin then
			return false
		end
		if position.Magnitude > Config.GroundRadius - margin then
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
		for _, center in plotCenters do
			if (position - center).Magnitude < 112 + margin then
				return false
			end
		end
		return true
	end
	local craters, rocks = 0, 0
	for _ = 1, 400 do
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = rng:NextNumber(Config.Arena.radius, Config.GroundRadius)
		local position = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
		if craters < 18 then
			local size = rng:NextNumber(10, 28)
			if isFree(position, size / 2) then
				craters += 1
				vcyl(parent, CFrame.new(position + Vector3.new(0, 0.05, 0)), 0.1, size + 3, {
					Color = Color3.fromRGB(140, 140, 146),
					Material = Enum.Material.Slate,
					CanCollide = false,
				})
				vcyl(parent, CFrame.new(position + Vector3.new(0, 0.1, 0)), 0.1, size, {
					Color = Color3.fromRGB(85, 85, 92),
					Material = Enum.Material.Slate,
					CanCollide = false,
				})
			end
		elseif rocks < 45 then
			local size = rng:NextNumber(2, 7)
			if isFree(position, size) then
				rocks += 1
				part(parent, {
					Name = "Rock",
					Size = Vector3.new(size, size * rng:NextNumber(0.5, 0.9), size * rng:NextNumber(0.7, 1.2)),
					CFrame = CFrame.new(position + Vector3.new(0, size * 0.25, 0))
						* CFrame.Angles(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0, 6.28), rng:NextNumber(-0.4, 0.4)),
					Color = Color3.fromRGB(100, 100, 106),
					Material = Enum.Material.Basalt,
				})
			end
		end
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
		Size = Vector3.new(size.X + 1, 0.5, 1),
		CFrame = board.CFrame * CFrame.new(0, size.Y / 2 + 0.25, 0),
		Color = Color3.fromRGB(0, 200, 255),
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
	vcyl(hub, CFrame.new(c + Vector3.new(0, 0.55, 0)), 1, Config.HubRadius * 2 + 1.5, {
		Color = Color3.fromRGB(0, 200, 255),
		Material = Enum.Material.Neon,
	})
	vcyl(hub, CFrame.new(c + Vector3.new(0, 1.05, 0)), 0.1, 14, {
		Color = Color3.fromRGB(0, 200, 255),
		Material = Enum.Material.Neon,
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
		Color = Color3.fromRGB(0, 200, 255),
		Transparency = 0.93,
		CanCollide = false,
		CastShadow = false,
	})
	dome.Material = Enum.Material.ForceField
	local safeGui = Instance.new("BillboardGui")
	safeGui.Size = UDim2.fromOffset(260, 40)
	safeGui.StudsOffsetWorldSpace = Vector3.new(0, 26, 0)
	safeGui.MaxDistance = 400
	safeGui.LightInfluence = 0
	safeGui.Parent = dome
	textLabel(safeGui, "STATION — ZONE SÛRE", { TextColor3 = Color3.fromRGB(0, 210, 255), TextStrokeTransparency = 0.3 })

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
	textLabel(frame, "BASE SPATIALE TYCOON", {
		Size = UDim2.fromScale(1, 0.18),
		TextColor3 = Color3.fromRGB(0, 210, 255),
	})
	textLabel(
		frame,
		"1. Marche sur le cercle vert d'une base libre pour la revendiquer.\n"
			.. "2. Les revenus vont dans ton COFFRE : va le vider pour acheter (boutons verts).\n"
			.. "3. Les autres équipes peuvent piller ton coffre ! Achète des barrières laser et des tours.\n"
			.. "4. Tes constructions débloquent des armes. La station est une zone sûre.\n"
			.. "5. Tiens le DRAPEAU au centre de l'Arène : +15 % de revenus pour ton équipe.\n"
			.. "6. Achète des paquets de SCIENTIFIQUES à la Boutique : ils débloquent armes et défenses.\n"
			.. "7. Invite un ami (menu Équipe) et construis la fusée pour le SAUT HYPERESPACE.",
		{
			Size = UDim2.fromScale(1, 0.74),
			Position = UDim2.fromScale(0, 0.22),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			Font = Enum.Font.Gotham,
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
	textLabel(list, "TOP CONSTRUCTEURS", {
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
			Font = Enum.Font.GothamMedium,
		})
	end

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
	vcyl(stand, CFrame.new(position + Vector3.new(0, 2.65, 0)), 0.1, 5.4 * scale, {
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
			Font = Enum.Font.GothamBlack,
		})
		textLabel(frame, "5 scientifiques\n" .. Format.cost(pack.cost), {
			Size = UDim2.fromScale(0.9, 0.2),
			Position = UDim2.fromScale(0.05, 0.7),
			TextColor3 = Color3.fromRGB(220, 230, 255),
			Font = Enum.Font.GothamMedium,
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
	vcyl(shop, CFrame.new(c + Vector3.new(0, 0.55, 0)), 1, radius * 2 + 1.5, {
		Color = Color3.fromRGB(255, 120, 220),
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
			Size = Vector3.new(0.8, 0.8, (p1 - p0).Magnitude + 0.3),
			CFrame = CFrame.lookAt((p0 + p1) / 2, p1),
			Color = Color3.fromRGB(255, 120, 220),
			Material = Enum.Material.Neon,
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
	signGui.Size = UDim2.fromOffset(340, 70)
	signGui.MaxDistance = 500
	signGui.LightInfluence = 0
	signGui.Parent = sign
	textLabel(signGui, "🧪 BOUTIQUE DE SCIENTIFIQUES\nzone sûre", {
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

	shop.Parent = parent
	return { model = shop, center = c, prompts = prompts }
end

-- Bases ---------------------------------------------------------------------------------

local function createPad(parent: Instance, o: CFrame, item: Items.Item): BasePart
	local pad = vcyl(parent, o * CFrame.new(item.padX, 0.25, item.padZ), 0.5, 5, {
		Name = item.id,
		Color = WorldBuilder.FreeColor,
		Material = Enum.Material.Neon,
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
		Font = Enum.Font.GothamMedium,
		TextColor3 = Color3.fromRGB(200, 220, 255),
		TextStrokeTransparency = 0.5,
	})
	return pad
end

local function buildPlot(parent: Instance, index: number): PlotSlot
	local cx, cz = Config.plotCenter(index)
	local center = Vector3.new(cx, 1, cz)
	-- L'axe -Z local de la base pointe vers l'Arène : l'entrée est donc en z = -80.
	local o = CFrame.lookAt(center, Vector3.new(0, 1, 0))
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
		Color = Color3.fromRGB(62, 66, 76),
		Material = Enum.Material.DiamondPlate,
	})
	model.PrimaryPart = floor
	for _, side in { -1, 1 } do
		part(static, {
			Size = Vector3.new(Config.PlotSize.x, 0.3, 0.8),
			CFrame = o * CFrame.new(0, 0.15, side * (half.z - 0.4)),
			Color = color,
			Material = Enum.Material.Neon,
		})
		part(static, {
			Size = Vector3.new(0.8, 0.3, Config.PlotSize.z),
			CFrame = o * CFrame.new(side * (half.x - 0.4), 0.15, 0),
			Color = color,
			Material = Enum.Material.Neon,
		})
	end

	-- Allée entre l'entrée de la base et l'Arène
	-- (LookVector pointe de la base vers l'Arène)
	local entrance = center + o.LookVector * half.z
	local outward = -Vector3.new(o.LookVector.X, 0, o.LookVector.Z).Unit -- de l'Arène vers la base
	local arenaEdge = outward * Config.Arena.radius + Vector3.new(0, 1, 0)
	WorldBuilder.path(static, entrance, arenaEdge, color)

	-- Murs d'énergie : on n'entre dans la base que par le portail.
	local wallHeight = Config.WallHeight
	local gateHalf = 14 -- les piliers du portail sont en x = ±14
	local function wall(name: string, x: number, z: number, sx: number, sz: number)
		local w = part(static, {
			Name = name,
			Size = Vector3.new(sx, wallHeight, sz),
			CFrame = o * CFrame.new(x, wallHeight / 2, z),
			Color = color,
			Material = Enum.Material.ForceField,
			Transparency = 0,
			CastShadow = false,
		})
		-- les tirs traversent le champ d'énergie (les tours défendent aussi l'allée)
		w.CanQuery = false
		w.CanTouch = false
	end
	local frontLen = half.x - gateHalf
	wall("WallFrontLeft", -(gateHalf + frontLen / 2), -half.z, frontLen, 1)
	wall("WallFrontRight", gateHalf + frontLen / 2, -half.z, frontLen, 1)
	wall("WallBack", 0, half.z, Config.PlotSize.x, 1)
	wall("WallLeft", -half.x, 0, 1, Config.PlotSize.z)
	wall("WallRight", half.x, 0, 1, Config.PlotSize.z)

	-- Portail d'entrée avec le nom de l'équipe
	local gateZ = Items.Layout.Gate.z
	for _, side in { -1, 1 } do
		part(static, {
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
		Size = Vector3.new(31.2, 0.5, 1.7),
		CFrame = o * CFrame.new(0, 13.8, gateZ),
		Color = color,
		Material = Enum.Material.Neon,
	})
	local signLabels = {}
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = surfaceGui(beam, face, 30)
		table.insert(signLabels, textLabel(gui, "BASE " .. index .. " — LIBRE", { TextColor3 = color }))
	end

	-- Cercle pour revendiquer la base
	local claimPad = vcyl(static, o * CFrame.new(Items.Layout.ClaimPad.x, 0.2, Items.Layout.ClaimPad.z), 0.4, 10, {
		Name = "ClaimPad",
		Color = WorldBuilder.FreeColor,
		Material = Enum.Material.Neon,
	})
	local claimGui = Instance.new("BillboardGui")
	claimGui.Size = UDim2.fromOffset(240, 60)
	claimGui.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
	claimGui.MaxDistance = 150
	claimGui.LightInfluence = 0
	claimGui.Parent = claimPad
	local claimLabel = textLabel(claimGui, "LIBRE\nMarche ici pour revendiquer !", {
		TextStrokeTransparency = 0.3,
		TextColor3 = WorldBuilder.FreeColor,
	})

	-- Ligne de production 1 (toujours présente)
	ModelLibrary.buildLine(static, o, 1, color)

	-- Coffre-fort : reçoit les revenus automatiques (pillable par les autres équipes)
	local vault = ModelLibrary.buildVault(static, o, color)

	-- Centre de recherche : on y recrute des scientifiques
	local lab = ModelLibrary.buildResearchLab(static, o, color)

	-- Boutons d'achat
	local pads = {}
	for _, item in Items.List do
		pads[item.id] = createPad(padsFolder, o, item)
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
		Color = Color3.fromRGB(70, 74, 88),
		Material = Enum.Material.DiamondPlate,
	})
	arena.PrimaryPart = floor
	vcyl(arena, CFrame.new(0, 0.32, 0), 0.6, radius * 2 + 2, {
		Color = Color3.fromRGB(255, 200, 60),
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
					Color = Color3.fromRGB(255, 200, 60),
					Material = Enum.Material.Neon,
				})
			else
				local size = rng:NextNumber(5, 7)
				local look = CFrame.lookAt(position, Vector3.zero)
				part(arena, {
					Name = "Cover",
					Size = Vector3.new(size * 1.6, size, size),
					CFrame = look + Vector3.new(0, size / 2 + 0.6, 0),
					Color = Color3.fromRGB(95, 85, 70),
					Material = Enum.Material.WoodPlanks,
				})
				part(arena, {
					Size = Vector3.new(size * 1.6 + 0.2, 0.4, size + 0.2),
					CFrame = look + Vector3.new(0, size + 0.6, 0),
					Color = Color3.fromRGB(255, 200, 60),
					Material = Enum.Material.Neon,
				})
			end
		end
	end

	-- Zone de capture et drapeau
	local captureRing = vcyl(arena, CFrame.new(0, 0.66, 0), 0.1, Config.Arena.captureRadius * 2, {
		Name = "CaptureRing",
		Color = Color3.fromRGB(255, 255, 255),
		Material = Enum.Material.Neon,
		Transparency = 0.6,
		CanCollide = false,
	})
	vcyl(arena, CFrame.new(0, 1.6, 0), 2, 8, {
		Name = "Podium",
		Color = Color3.fromRGB(60, 64, 76),
		Material = Enum.Material.Metal,
	})
	local poleHeight = 30
	vcyl(arena, CFrame.new(0, 2.6 + poleHeight / 2, 0), poleHeight, 0.8, {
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
	flagGui.Size = UDim2.fromOffset(300, 70)
	flagGui.StudsOffsetWorldSpace = Vector3.new(0, 4, 0)
	flagGui.MaxDistance = 500
	flagGui.LightInfluence = 0
	flagGui.Parent = top
	local flagLabel = textLabel(flagGui, "DRAPEAU LIBRE\nViens le capturer !", {
		Name = "FlagLabel",
		TextStrokeTransparency = 0.3,
	})

	arena.Parent = parent
	return { model = arena, flag = flag, flagLabel = flagLabel, captureRing = captureRing, center = center }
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
			Size = Vector3.new(0.6, 0.45, length),
			CFrame = cf * CFrame.new(side * 5, -0.25, 0),
			Color = color,
			Material = Enum.Material.Neon,
		})
	end
end

WorldBuilder.arena = nil :: ArenaInfo?
WorldBuilder.shop = nil :: ShopInfo?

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
